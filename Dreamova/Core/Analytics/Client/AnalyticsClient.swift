import Foundation
import os

/// SDK facade and shared singleton.
///
/// Public surface stays minimal: `track(_:)` is a synchronous, non-blocking
/// enqueue; all pipeline work happens on a dedicated actor so the calling
/// thread (often the main thread) never waits for IO.
///
/// The composition root is expected to call `install(transport:)` exactly
/// once during scene setup, then `boot(environment:)` to load any persisted
/// queue and start the batcher.
nonisolated final class AnalyticsClient: AnalyticsClientType, @unchecked Sendable {
    static let shared: AnalyticsClient = AnalyticsClient()

    private let pipeline: AnalyticsPipelineActor
    private let batcher: AnalyticsBatcher
    private let sampler: AnalyticsSamplerType
    private let redactor: AnalyticsRedactor
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "analytics.client")

    init(
        store: AnalyticsEventStoreType = DiskAnalyticsEventStore(),
        sampler: AnalyticsSamplerType = StaticAnalyticsSampler(),
        redactor: AnalyticsRedactor = AnalyticsRedactor(),
        debugMirror: AnalyticsDebugMirror = AnalyticsDebugMirror(),
        logSink: AnalyticsLogSink = AnalyticsLogSink(),
        retryPolicy: AnalyticsRetryPolicy = .default,
        rateLimiter: AnalyticsRateLimiter = AnalyticsRateLimiter(),
        batcher: AnalyticsBatcher = AnalyticsBatcher(),
        maxBatchSize: Int = 50,
        defaultAppContext: AnalyticsAppContext = AnalyticsAppContext.snapshot(environment: .live)
    ) {
        self.sampler = sampler
        self.redactor = redactor
        self.batcher = batcher
        self.pipeline = AnalyticsPipelineActor(
            store: store,
            debugMirror: debugMirror,
            logSink: logSink,
            retryPolicy: retryPolicy,
            rateLimiter: rateLimiter,
            assembler: AnalyticsEnvelopeAssembler(appContext: defaultAppContext),
            maxBatchSize: maxBatchSize
        )
        self.batcher.onDrainSignal = { [weak self] in
            await self?.pipeline.drainAndUpload()
        }
    }

    // MARK: - AnalyticsClientType

    func boot(environment: AppEnvironment) async {
        let appContext = AnalyticsAppContext.snapshot(environment: environment)
        await pipeline.boot(appContext: appContext)
        batcher.start()
    }

    func install(transport: AnalyticsTransportType) {
        Task { [pipeline] in
            await pipeline.install(transport: transport)
        }
    }

    func track(_ event: Trackable) {
        guard sampler.shouldSample(eventName: event.name) else { return }
        let scrubbed = redactor.redact(parameters: event.parameters)
        let payload = AnalyticsEventPayload(name: event.name, parameters: scrubbed)
        Task { [pipeline, batcher] in
            let count = await pipeline.ingest(payload)
            batcher.signalEventEnqueued(currentCount: count)
        }
    }

    func setUserID(_ id: String?) {
        Task { [pipeline] in await pipeline.setUserID(id) }
    }

    func register(contextProvider: AnalyticsContextProviderType) {
        Task { [pipeline] in await pipeline.register(provider: contextProvider) }
    }

    func flush() async {
        await pipeline.drainAndUpload()
    }

    func shutdown() async {
        batcher.stop()
        await pipeline.shutdown()
    }
}

/// Internal payload carried between the synchronous `track(_:)` entry point
/// and the async pipeline actor. The scrubbed parameter dictionary is owned
/// by this struct so the actor sees the same values across the await point.
private nonisolated struct AnalyticsEventPayload: Trackable, Sendable {
    let name: String
    let parameters: [String: AnalyticsValue]
}

/// Owns all mutable analytics state. Isolated as an actor so producers and
/// the upload loop can run concurrently without a manual lock.
actor AnalyticsPipelineActor {
    private let store: AnalyticsEventStoreType
    private let debugMirror: AnalyticsDebugMirror
    private let logSink: AnalyticsLogSink
    private let retryPolicy: AnalyticsRetryPolicy
    private let rateLimiter: AnalyticsRateLimiter
    private let queue = AnalyticsEventQueue()
    private let maxBatchSize: Int
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "analytics.pipeline")

    private var assembler: AnalyticsEnvelopeAssembler
    private var transport: AnalyticsTransportType = NullAnalyticsTransport()
    private var providers: [AnalyticsContextProviderType] = []
    private var currentUserID: String?
    private var isShuttingDown: Bool = false
    private var isDraining: Bool = false

    init(
        store: AnalyticsEventStoreType,
        debugMirror: AnalyticsDebugMirror,
        logSink: AnalyticsLogSink,
        retryPolicy: AnalyticsRetryPolicy,
        rateLimiter: AnalyticsRateLimiter,
        assembler: AnalyticsEnvelopeAssembler,
        maxBatchSize: Int
    ) {
        self.store = store
        self.debugMirror = debugMirror
        self.logSink = logSink
        self.retryPolicy = retryPolicy
        self.rateLimiter = rateLimiter
        self.assembler = assembler
        self.maxBatchSize = maxBatchSize
    }

    // MARK: Configuration

    func boot(appContext: AnalyticsAppContext) async {
        assembler = AnalyticsEnvelopeAssembler(appContext: appContext)
        await store.setOverflowHandler { [weak self] dropped in
            guard let self = self else { return }
            Task { await self.handleQueueOverflow(droppedCount: dropped) }
        }
        let persisted = await store.loadAll()
        if !persisted.isEmpty {
            await queue.enqueue(contentsOf: persisted)
        }
    }

    func install(transport: AnalyticsTransportType) {
        self.transport = transport
    }

    func register(provider: AnalyticsContextProviderType) {
        providers.append(provider)
    }

    func setUserID(_ id: String?) {
        currentUserID = id
    }

    func shutdown() async {
        isShuttingDown = true
        await drainAndUpload()
    }

    // MARK: Ingest

    /// Returns the new in-memory queue count after enqueue.
    func ingest(_ event: Trackable) async -> Int {
        guard !isShuttingDown else { return 0 }
        let envelope = assembler.assemble(
            event: event,
            userID: currentUserID,
            contextProviders: providers
        )
        await store.append(envelope)
        debugMirror.record(envelope)
        logSink.record(envelope)
        await queue.enqueue(envelope)
        return await queue.count
    }

    // MARK: Drain

    /// Drain the in-memory queue and upload all events in 50-event batches.
    /// Safe to call concurrently; only one drain runs at a time.
    func drainAndUpload() async {
        guard !isDraining else { return }
        isDraining = true
        defer { isDraining = false }

        let pause = await rateLimiter.pauseRemaining()
        if pause > 0 {
            try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
        }

        while true {
            let envelopes = await queue.drain(maxSize: maxBatchSize)
            if envelopes.isEmpty { break }
            let batch = AnalyticsBatch(
                batchID: UUID().uuidString,
                createdAt: Date(),
                events: envelopes
            )

            let outcome = await uploadWithRetries(batch: batch)
            let eventIDs = Set(envelopes.map { $0.eventID })

            switch outcome {
            case .success:
                await rateLimiter.recordSuccess()
                await store.remove(eventIDs: eventIDs)
            case .deadLetter:
                await rateLimiter.recordFailure()
                await store.remove(eventIDs: eventIDs)
                await emitDeadLetterEvent(count: envelopes.count, terminal: true)
                return
            case .paused:
                // Re-queue at front, let next trigger pick it up
                await queue.requeueAtFront(envelopes)
                return
            }
        }
    }

    // MARK: Private

    private enum UploadOutcome {
        case success
        case deadLetter
        case paused
    }

    private func uploadWithRetries(batch: AnalyticsBatch) async -> UploadOutcome {
        var attempt = 0
        while true {
            do {
                try await transport.upload(batch)
                return .success
            } catch let error as AnalyticsTransportError {
                if !error.isRetryable {
                    return .deadLetter
                }
                if !retryPolicy.canRetry(currentAttempt: attempt) {
                    return .deadLetter
                }
                var retryAfter: TimeInterval?
                if case let .rateLimited(value) = error {
                    retryAfter = value
                }
                let delay = retryPolicy.nextDelay(attempt: attempt, retryAfter: retryAfter)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                attempt += 1
            } catch {
                logger.error("unknown transport error: \(error.localizedDescription, privacy: .public)")
                return .deadLetter
            }
        }
    }

    private func handleQueueOverflow(droppedCount: Int) async {
        await emitErrorEvent(
            domain: "analytics",
            code: "queue_overflow",
            recoverable: false,
            contextJSON: #"{"dropped":\#(droppedCount)}"#
        )
    }

    private func emitDeadLetterEvent(count: Int, terminal: Bool) async {
        await emitErrorEvent(
            domain: "analytics",
            code: terminal ? "dead_letter" : "upload_failed",
            recoverable: false,
            contextJSON: #"{"event_count":\#(count)}"#
        )
    }

    /// Bypasses sampler/redactor (these would create a recursive loop) and
    /// goes directly into the queue. The synthetic error event has no PII so
    /// the redactor would be a no-op anyway.
    private func emitErrorEvent(domain: String, code: String, recoverable: Bool, contextJSON: String?) async {
        let event = ErrorAnalyticsEvent.nonFatal(
            domain: domain,
            code: code,
            recoverable: recoverable,
            contextJSON: contextJSON
        )
        let envelope = assembler.assemble(
            event: event,
            userID: currentUserID,
            contextProviders: providers
        )
        await store.append(envelope)
        debugMirror.record(envelope)
        logSink.record(envelope)
        await queue.enqueue(envelope)
    }
}
