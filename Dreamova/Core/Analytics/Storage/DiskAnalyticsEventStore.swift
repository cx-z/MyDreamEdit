import Foundation
import os

/// JSON-Lines append-only store backed by a file in
/// `Library/Application Support/Analytics/`.
///
/// `Application Support/` is used instead of `Caches/` because the OS may
/// purge `Caches/` under storage pressure and a queued analytics event must
/// survive across launches.
///
/// All on-disk envelopes are post-redaction; the store never sees raw PII.
actor DiskAnalyticsEventStore: AnalyticsEventStoreType {
    static let defaultFileName = "queue.jsonl"
    static let defaultMaxStoredEvents = 10_000

    private let fileURL: URL
    private let maxStoredEvents: Int
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let logger: Logger
    private var overflowHandler: (@Sendable (Int) -> Void)?

    init(
        fileURL: URL = DiskAnalyticsEventStore.defaultFileURL(),
        maxStoredEvents: Int = DiskAnalyticsEventStore.defaultMaxStoredEvents
    ) {
        self.fileURL = fileURL
        self.maxStoredEvents = maxStoredEvents

        // AnalyticsEnvelope declares explicit snake_case CodingKeys so the
        // on-disk form is fully round-trippable. Date encoding stays ISO-8601
        // for forwards-compatibility with future Date-typed fields.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder

        self.logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "analytics.disk")

        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            }
        } catch {
            self.logger.error("failed to prepare analytics queue directory: \(error.localizedDescription, privacy: .public)")
        }
    }

    nonisolated static func defaultFileURL() -> URL {
        let fm = FileManager.default
        let appSupport = (try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.temporaryDirectory
        return appSupport
            .appendingPathComponent("Analytics", isDirectory: true)
            .appendingPathComponent(defaultFileName, isDirectory: false)
    }

    func setOverflowHandler(_ handler: (@Sendable (Int) -> Void)?) {
        overflowHandler = handler
    }

    func append(_ envelope: AnalyticsEnvelope) async {
        do {
            let data = try encoder.encode(envelope)
            var line = data
            line.append(0x0A) // newline
            try appendBytes(line)
            try await trimIfNeeded()
        } catch {
            logger.error("append failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func loadAll() async -> [AnalyticsEnvelope] {
        do {
            let data = try Data(contentsOf: fileURL)
            return decodeLines(in: data)
        } catch {
            logger.error("loadAll failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    func remove(eventIDs: Set<String>) async {
        guard !eventIDs.isEmpty else { return }
        let surviving = await loadAll().filter { !eventIDs.contains($0.eventID) }
        await rewrite(surviving)
    }

    func count() async -> Int {
        await loadAll().count
    }

    // MARK: - Private

    private func appendBytes(_ bytes: Data) throws {
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: bytes)
        } else {
            try bytes.write(to: fileURL, options: .atomic)
        }
    }

    private func decodeLines(in data: Data) -> [AnalyticsEnvelope] {
        var envelopes: [AnalyticsEnvelope] = []
        envelopes.reserveCapacity(64)
        var cursor = data.startIndex
        while cursor < data.endIndex {
            if let newline = data[cursor..<data.endIndex].firstIndex(of: 0x0A) {
                let lineRange = cursor..<newline
                cursor = data.index(after: newline)
                guard !lineRange.isEmpty else { continue }
                let line = data.subdata(in: lineRange)
                if let envelope = try? decoder.decode(AnalyticsEnvelope.self, from: line) {
                    envelopes.append(envelope)
                }
            } else {
                let line = data.subdata(in: cursor..<data.endIndex)
                if !line.isEmpty, let envelope = try? decoder.decode(AnalyticsEnvelope.self, from: line) {
                    envelopes.append(envelope)
                }
                break
            }
        }
        return envelopes
    }

    private func trimIfNeeded() async throws {
        let current = await loadAll()
        guard current.count > maxStoredEvents else { return }
        let droppedCount = current.count - maxStoredEvents
        let surviving = Array(current.suffix(maxStoredEvents))
        await rewrite(surviving)
        overflowHandler?(droppedCount)
    }

    private func rewrite(_ envelopes: [AnalyticsEnvelope]) async {
        var blob = Data()
        for envelope in envelopes {
            guard let data = try? encoder.encode(envelope) else { continue }
            blob.append(data)
            blob.append(0x0A)
        }
        do {
            try blob.write(to: fileURL, options: .atomic)
        } catch {
            logger.error("rewrite failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
