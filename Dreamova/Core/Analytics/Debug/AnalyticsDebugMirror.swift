import Foundation
import os

/// Side-channel that retains the most recent envelopes for in-app inspection.
///
/// Reflects what is actually emitted to the transport (post-sampling, post-
/// redaction), so it is the canonical surface for "what did my taps record?"
/// during demos and development.
///
/// Optional JSONL mirror file (gated by
/// `DREAMOVA_ANALYTICS_DEBUG_MIRROR_FILE`) is independent of the main upload
/// queue file. The mirror file never participates in retry / replay.
nonisolated final class AnalyticsDebugMirror: @unchecked Sendable {
    static let defaultCapacity = 200

    private let capacity: Int
    private let lock = os_unfair_lock_t.allocate(capacity: 1)
    private var ringBuffer: [AnalyticsEnvelope]
    private let mirrorFileEnabled: Bool
    private let mirrorFileURL: URL?
    private let encoder: JSONEncoder
    private let writeQueue = DispatchQueue(label: "app.baifenmao.com.Dreamova.analytics.mirror", qos: .utility)
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "analytics.mirror")

    init(
        capacity: Int = AnalyticsDebugMirror.defaultCapacity,
        mirrorFileEnabled: Bool = AnalyticsRuntimeFlags.debugMirrorFileEnabled,
        mirrorFileURL: URL? = AnalyticsDebugMirror.defaultMirrorURL()
    ) {
        self.capacity = max(1, capacity)
        self.ringBuffer = []
        self.ringBuffer.reserveCapacity(self.capacity)
        self.mirrorFileEnabled = mirrorFileEnabled
        self.mirrorFileURL = mirrorFileURL
        lock.initialize(to: os_unfair_lock())

        // Snake-case schema keys come from AnalyticsEnvelope.CodingKeys; we
        // intentionally skip `.convertToSnakeCase` so that user-supplied
        // dictionary keys (already snake_case per spec §5.6/§5.7) are not
        // double-transformed.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        if mirrorFileEnabled, let url = mirrorFileURL {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
        }
    }

    deinit {
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    static func defaultMirrorURL() -> URL? {
        let fm = FileManager.default
        guard let appSupport = try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        return appSupport
            .appendingPathComponent("Analytics", isDirectory: true)
            .appendingPathComponent("debug-mirror.jsonl", isDirectory: false)
    }

    func record(_ envelope: AnalyticsEnvelope) {
        os_unfair_lock_lock(lock)
        if ringBuffer.count >= capacity {
            ringBuffer.removeFirst(ringBuffer.count - capacity + 1)
        }
        ringBuffer.append(envelope)
        os_unfair_lock_unlock(lock)

        guard mirrorFileEnabled, let url = mirrorFileURL else { return }
        writeQueue.async { [weak self] in
            self?.appendToFile(envelope: envelope, url: url)
        }
    }

    func snapshot() -> [AnalyticsEnvelope] {
        os_unfair_lock_lock(lock)
        let copy = ringBuffer
        os_unfair_lock_unlock(lock)
        return copy
    }

    private func appendToFile(envelope: AnalyticsEnvelope, url: URL) {
        do {
            var data = try encoder.encode(envelope)
            data.append(0x0A)
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: url, options: .atomic)
            }
        } catch {
            logger.error("mirror write failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
