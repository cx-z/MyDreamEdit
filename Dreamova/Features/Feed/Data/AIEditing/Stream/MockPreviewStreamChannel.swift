import Foundation

actor MockPreviewStreamChannel {
    private var continuations: [UUID: AsyncThrowingStream<FeedEditPreviewState, Error>.Continuation] = [:]
    private var latestState: FeedEditPreviewState?

    func stream() -> AsyncThrowingStream<FeedEditPreviewState, Error> {
        AsyncThrowingStream { [weak self] continuation in
            let streamID = UUID()
            Task {
                guard let self else { return }
                await self.register(continuation: continuation, id: streamID)
            }

            continuation.onTermination = { [weak self] _ in
                Task {
                    await self?.unregister(id: streamID)
                }
            }
        }
    }

    func publish(_ state: FeedEditPreviewState) {
        latestState = state
        continuations.values.forEach { continuation in
            continuation.yield(state)
        }
    }

    func finish() {
        continuations.values.forEach { continuation in
            continuation.finish()
        }
        continuations.removeAll()
    }

    private func register(
        continuation: AsyncThrowingStream<FeedEditPreviewState, Error>.Continuation,
        id: UUID
    ) {
        continuations[id] = continuation
        if let latestState {
            continuation.yield(latestState)
        }
    }

    private func unregister(id: UUID) {
        continuations[id] = nil
    }
}
