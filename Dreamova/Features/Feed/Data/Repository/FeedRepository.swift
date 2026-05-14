import Foundation

struct FeedPage {
    let items: [FeedItem]
    let nextCursor: String?
    let hasMore: Bool
    let requestID: String
}

protocol FeedRepositoryType {
    func fetchFeed(tabType: FeedTabType, cursor: String?, pageSize: Int) async throws -> FeedPage
}

final class FeedRepository: FeedRepositoryType {
    private let api: FeedAPI
    private let requestCoalescer = FeedRequestCoalescer()

    init(api: FeedAPI) {
        self.api = api
    }

    func fetchFeed(tabType: FeedTabType, cursor: String?, pageSize: Int = 20) async throws -> FeedPage {
        let requestKey = FeedRequestKey(
            tabType: tabType,
            cursor: cursor,
            pageSize: pageSize
        )
        let response = try await requestCoalescer.execute(key: requestKey.stringKey) { [api] in
            let requestID = UUID().uuidString
            return try await api.fetchFeed(
                request: FeedRequest(tabType: tabType, cursor: cursor, pageSize: pageSize, requestID: requestID)
            )
        }
        return FeedPage(
            items: response.items,
            nextCursor: response.nextCursor,
            hasMore: response.hasMore,
            requestID: response.requestID
        )
    }
}

private actor FeedRequestCoalescer {
    private var inFlightTasks: [String: Task<FeedResponse, Error>] = [:]

    func execute(
        key: String,
        operation: @escaping () async throws -> FeedResponse
    ) async throws -> FeedResponse {
        if let task = inFlightTasks[key] {
            return try await task.value
        }

        let task = Task {
            try await operation()
        }
        inFlightTasks[key] = task
        defer {
            inFlightTasks[key] = nil
        }
        return try await task.value
    }
}

private struct FeedRequestKey {
    let tabType: FeedTabType
    let cursor: String?
    let pageSize: Int

    var stringKey: String {
        let cursorValue = cursor ?? "initial"
        return "\(tabType.rawValue)|\(cursorValue)|\(pageSize)"
    }
}
