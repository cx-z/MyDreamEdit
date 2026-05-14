import Foundation

@MainActor
final class FeedEditViewModel {
    let feedItemID: String
    private let repository: FeedEditRepositoryType
    private let defaultTarget = FeedEditTarget(personID: "person-1", garmentPart: "upper", faceID: "face-1")

    private var session: FeedEditSession?
    private var previewListeningTask: Task<Void, Never>?
    private var renderPollingTask: Task<Void, Never>?

    private let viewModelOpenedAt: Date = Date()
    private var operationCount: Int = 0
    private var didCompleteRender: Bool = false

    private(set) var overlayState: FeedCardEditOverlayState = .enabledDefault {
        didSet {
            onStateChanged?(overlayState)
        }
    }

    var onStateChanged: ((FeedCardEditOverlayState) -> Void)?

    init(feedItemID: String, repository: FeedEditRepositoryType) {
        self.feedItemID = feedItemID
        self.repository = repository
    }

    deinit {
        let repository = repository
        let sessionID = session?.sessionID
        let dwellMs = Int(Date().timeIntervalSince(viewModelOpenedAt) * 1000)
        let opCount = operationCount
        let rendered = didCompleteRender
        previewListeningTask?.cancel()
        renderPollingTask?.cancel()
        if let sessionID {
            AnalyticsClient.shared.track(
                AIEditAnalyticsEvent.exited(
                    sessionID: sessionID,
                    dwellMs: dwellMs,
                    opCount: opCount,
                    didRender: rendered
                )
            )
            Task { [repository] in
                await repository.closeSession(sessionID: sessionID)
            }
        }
    }

    func handle(action: FeedCardEditAction) {
        switch action {
        case .togglePanel:
            if overlayState.isPanelVisible {
                overlayState.isPanelVisible = false
                return
            }
            overlayState.isPanelVisible = true
            overlayState.statusText = "Starting session..."
            Task {
                await ensureSessionIfNeeded()
            }
        case .closePanel:
            overlayState.isPanelVisible = false
        case let .applyClothingColor(color):
            Task {
                await applyOperation(
                    type: .changeClothingColor,
                    payload: ["color": color],
                    stateMutation: { state in
                        state.selectedColor = color
                    }
                )
            }
        case let .applyFaceSwap(faceID):
            Task {
                await applyOperation(
                    type: .swapFace,
                    payload: ["face_id": faceID],
                    stateMutation: { state in
                        state.selectedFace = faceID
                    }
                )
            }
        case .confirmRender:
            Task {
                await startHighQualityRender()
            }
        }
    }

    private func ensureSessionIfNeeded() async {
        if let session, session.status == .active {
            overlayState.isSessionReady = true
            overlayState.statusText = "Session ready"
            return
        }

        let startedAt = Date()
        do {
            let opened = try await repository.createSession(feedItemID: feedItemID)
            session = opened
            overlayState.isSessionReady = true
            overlayState.currentVersion = opened.currentVersion
            overlayState.statusText = "Session ready"
            AnalyticsClient.shared.track(
                AIEditAnalyticsEvent.sessionCreated(
                    itemID: feedItemID,
                    durationMs: Int(Date().timeIntervalSince(startedAt) * 1000),
                    succeeded: true,
                    reason: nil
                )
            )
            listenPreview(sessionID: opened.sessionID)
        } catch {
            overlayState.isSessionReady = false
            overlayState.statusText = "Session failed: \(error.localizedDescription)"
            AnalyticsClient.shared.track(
                AIEditAnalyticsEvent.sessionCreated(
                    itemID: feedItemID,
                    durationMs: Int(Date().timeIntervalSince(startedAt) * 1000),
                    succeeded: false,
                    reason: "session_create_failed"
                )
            )
        }
    }

    private func listenPreview(sessionID: String) {
        previewListeningTask?.cancel()
        previewListeningTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = try await repository.previewStream(sessionID: sessionID)
                for try await previewState in stream {
                    guard !Task.isCancelled else { return }
                    let stateCopy = previewState
                    await MainActor.run {
                        self.overlayState.currentVersion = stateCopy.version
                        self.overlayState.statusText = "\(stateCopy.message) (\(stateCopy.latencyMs)ms)"
                    }
                    if stateCopy.status == .stalled {
                        AnalyticsClient.shared.track(
                            AIEditAnalyticsEvent.previewStalled(
                                sessionID: stateCopy.sessionID,
                                version: stateCopy.version
                            )
                        )
                    } else {
                        AnalyticsClient.shared.track(
                            AIEditAnalyticsEvent.previewFrameReceived(
                                sessionID: stateCopy.sessionID,
                                version: stateCopy.version,
                                latencyMs: stateCopy.latencyMs
                            )
                        )
                    }
                }
            } catch {
                await MainActor.run {
                    self.overlayState.statusText = "Preview stream closed: \(error.localizedDescription)"
                }
            }
        }
    }

    private func applyOperation(
        type: FeedEditOperationType,
        payload: [String: String],
        stateMutation: (inout FeedCardEditOverlayState) -> Void
    ) async {
        await ensureSessionIfNeeded()
        guard let session else { return }
        overlayState.statusText = "Applying..."

        let operation = FeedEditOperation(
            operationID: UUID().uuidString,
            sessionID: session.sessionID,
            type: type,
            target: defaultTarget,
            payload: payload,
            expectedVersion: session.currentVersion + 1,
            createdAt: Date()
        )

        let submittedAt = Date()
        AnalyticsClient.shared.track(
            AIEditAnalyticsEvent.operationSubmitted(
                sessionID: operation.sessionID,
                opType: operation.type.rawValue,
                expectedVersion: operation.expectedVersion
            )
        )
        operationCount += 1

        do {
            let response = try await repository.applyOperation(operation)
            self.session = response.session
            var next = overlayState
            next.currentVersion = response.preview.version
            next.statusText = response.preview.message
            stateMutation(&next)
            overlayState = next
            AnalyticsClient.shared.track(
                AIEditAnalyticsEvent.operationAcked(
                    sessionID: operation.sessionID,
                    opType: operation.type.rawValue,
                    version: response.preview.version,
                    durationMs: Int(Date().timeIntervalSince(submittedAt) * 1000)
                )
            )
        } catch {
            overlayState.statusText = "Apply failed: \(error.localizedDescription)"
            AnalyticsClient.shared.track(
                AIEditAnalyticsEvent.operationFailed(
                    sessionID: operation.sessionID,
                    opType: operation.type.rawValue,
                    reasonCode: "operation_failed"
                )
            )
        }
    }

    private func startHighQualityRender() async {
        await ensureSessionIfNeeded()
        guard let session else { return }
        guard !overlayState.isRendering else { return }

        renderPollingTask?.cancel()
        overlayState.isRendering = true
        overlayState.statusText = "Render queued..."

        let renderStartedAt = Date()
        let renderSessionID = session.sessionID
        let renderTargetVersion = session.currentVersion
        AnalyticsClient.shared.track(
            AIEditAnalyticsEvent.renderStarted(
                sessionID: renderSessionID,
                targetVersion: renderTargetVersion
            )
        )

        renderPollingTask = Task { [weak self] in
            guard let self else { return }
            var pollCount = 0
            do {
                var job = try await repository.startRender(
                    sessionID: renderSessionID,
                    targetVersion: renderTargetVersion
                )
                pollCount += 1

                while !Task.isCancelled {
                    switch job.status {
                    case .queued, .running:
                        let progress = job.progress
                        await MainActor.run {
                            self.overlayState.statusText = "Rendering \(Int(progress * 100))%"
                        }
                        job = try await repository.fetchRenderJob(jobID: job.jobID)
                        pollCount += 1
                    case .succeeded:
                        let artifactURL = job.artifact?.playURL
                        let quality = job.artifact?.qualityScore ?? 0
                        let jobID = job.jobID
                        let durationMs = Int(Date().timeIntervalSince(renderStartedAt) * 1000)
                        let finalPollCount = pollCount
                        await MainActor.run {
                            self.overlayState.isRendering = false
                            self.overlayState.renderedArtifactURL = artifactURL
                            self.overlayState.statusText = "Render ready (q=\(String(format: "%.2f", quality)))"
                            self.didCompleteRender = true
                        }
                        AnalyticsClient.shared.track(
                            AIEditAnalyticsEvent.renderSucceeded(
                                sessionID: renderSessionID,
                                jobID: jobID,
                                durationMs: durationMs,
                                pollCount: finalPollCount
                            )
                        )
                        return
                    case .failed:
                        let message = job.errorMessage ?? "Render failed"
                        let jobID = job.jobID
                        let finalPollCount = pollCount
                        await MainActor.run {
                            self.overlayState.isRendering = false
                            self.overlayState.statusText = message
                        }
                        AnalyticsClient.shared.track(
                            AIEditAnalyticsEvent.renderFailed(
                                sessionID: renderSessionID,
                                jobID: jobID,
                                reasonCode: "render_failed",
                                pollCount: finalPollCount
                            )
                        )
                        return
                    }
                }
            } catch {
                let finalPollCount = pollCount
                await MainActor.run {
                    self.overlayState.isRendering = false
                    self.overlayState.statusText = "Render error: \(error.localizedDescription)"
                }
                AnalyticsClient.shared.track(
                    AIEditAnalyticsEvent.renderFailed(
                        sessionID: renderSessionID,
                        jobID: "unknown",
                        reasonCode: "render_error",
                        pollCount: finalPollCount
                    )
                )
            }
        }
    }
}
