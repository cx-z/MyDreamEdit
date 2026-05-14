import Foundation

struct FeedRequest {
    let tabType: FeedTabType
    let cursor: String?
    let pageSize: Int
    let requestID: String
}

struct FeedResponse {
    let items: [FeedItem]
    let nextCursor: String?
    let hasMore: Bool
    let requestID: String
}

enum FeedAPIError: LocalizedError {
    case timeout
    case unauthorized
    case invalidMediaURL(String)
    case notFound
    case rateLimited(retryAfter: TimeInterval?)
    case server(code: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .timeout:
            return "Request timed out."
        case .unauthorized:
            return "You are not authorized to view this feed."
        case let .invalidMediaURL(url):
            return "Received invalid media URL: \(url)"
        case .notFound:
            return "Feed is not available."
        case let .rateLimited(retryAfter):
            guard let retryAfter else { return "Requests are rate-limited." }
            return "Requests are rate-limited. Retry after \(Int(retryAfter))s."
        case let .server(code, message):
            return "Server error \(code): \(message)"
        }
    }
}

protocol FeedAPI {
    func fetchFeed(request: FeedRequest) async throws -> FeedResponse
}

enum FeedAPIProvider {
    static func makeDefault(environment: AppEnvironment = .live) -> FeedAPI {
        guard
            let baseURLRaw = environment.value(for: "DREAMOVA_FEED_BASE_URL"),
            let baseURL = URL(string: baseURLRaw),
            !baseURLRaw.isEmpty
        else {
            return MockFeedAPI()
        }

        return RemoteFeedAPI(
            configuration: RemoteFeedAPIConfiguration(baseURL: baseURL)
        )
    }
}

final class MockFeedAPI: FeedAPI {
    private let behavior: MockIOBehavior

    init(behavior: MockIOBehavior = .default) {
        self.behavior = behavior
    }

    func fetchFeed(request: FeedRequest) async throws -> FeedResponse {
        try await Task.sleep(nanoseconds: behavior.delayNanoseconds)

        if behavior.shouldFail {
            throw FeedAPIError.server(code: 500, message: "Feed mock failure")
        }

        if behavior.shouldReturnEmpty {
            return FeedResponse(items: [], nextCursor: nil, hasMore: false, requestID: request.requestID)
        }

        let page = FeedMockDataProvider.page(
            for: request.tabType,
            cursor: request.cursor,
            pageSize: request.pageSize
        )
        return FeedResponse(
            items: page.items,
            nextCursor: page.nextCursor,
            hasMore: page.hasMore,
            requestID: request.requestID
        )
    }
}

struct RemoteFeedAPIConfiguration {
    let baseURL: URL
    let feedPath: String
    let timeout: TimeInterval
    let maxRateLimitRetries: Int
    let backoffBaseSeconds: TimeInterval
    let backoffMaxSeconds: TimeInterval
    let backoffJitterRatio: Double

    init(
        baseURL: URL,
        feedPath: String = "/api/feed",
        timeout: TimeInterval = 8,
        maxRateLimitRetries: Int = 2,
        backoffBaseSeconds: TimeInterval = 0.6,
        backoffMaxSeconds: TimeInterval = 6,
        backoffJitterRatio: Double = 0.2
    ) {
        self.baseURL = baseURL
        self.feedPath = feedPath
        self.timeout = timeout
        self.maxRateLimitRetries = max(0, maxRateLimitRetries)
        self.backoffBaseSeconds = max(0.1, backoffBaseSeconds)
        self.backoffMaxSeconds = max(backoffBaseSeconds, backoffMaxSeconds)
        self.backoffJitterRatio = min(max(backoffJitterRatio, 0), 0.6)
    }
}

final class RemoteFeedAPI: FeedAPI {
    private let configuration: RemoteFeedAPIConfiguration
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(
        configuration: RemoteFeedAPIConfiguration,
        session: URLSession = .shared
    ) {
        self.configuration = configuration
        self.session = session
    }

    func fetchFeed(request: FeedRequest) async throws -> FeedResponse {
        let endpoint = makeEndpointURL()
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = makeQueryItems(request: request)

        guard let requestURL = components?.url else {
            throw FeedAPIError.server(code: 0, message: "Invalid feed endpoint URL")
        }

        var urlRequest = URLRequest(url: requestURL)
        urlRequest.httpMethod = "GET"
        urlRequest.timeoutInterval = configuration.timeout

        var retryAttempt = 0
        while true {
            do {
                let (data, response) = try await session.data(for: urlRequest)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw FeedAPIError.server(code: 0, message: "Invalid feed response")
                }

                if httpResponse.statusCode != 200 {
                    throw mapHTTPError(response: httpResponse, data: data)
                }

                let payload = try decoder.decode(RemoteFeedResponseDTO.self, from: data)
                let items = try payload.items.map { dto in
                    try dto.asFeedItem()
                }

                return FeedResponse(
                    items: items,
                    nextCursor: payload.nextCursor,
                    hasMore: payload.hasMore ?? (payload.nextCursor != nil),
                    requestID: request.requestID
                )
            } catch let error as FeedAPIError {
                guard shouldRetryForRateLimit(error: error, retryAttempt: retryAttempt) else {
                    throw error
                }

                let delay = makeRateLimitBackoffDelay(
                    error: error,
                    retryAttempt: retryAttempt
                )
                FeedMetricsRecorder.shared.record(
                    .requestRetried(
                        requestID: request.requestID,
                        reason: "rate_limited",
                        attempt: retryAttempt + 1,
                        delay: delay
                    )
                )
                retryAttempt += 1
                try await sleep(seconds: delay)
            } catch let error as URLError where error.code == .timedOut {
                throw FeedAPIError.timeout
            } catch {
                throw FeedAPIError.server(code: 0, message: error.localizedDescription)
            }
        }
    }

    private func makeEndpointURL() -> URL {
        let normalizedPath = configuration.feedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if normalizedPath.isEmpty {
            return configuration.baseURL
        }
        return configuration.baseURL.appendingPathComponent(normalizedPath)
    }

    private func makeQueryItems(request: FeedRequest) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "tab", value: request.tabType.apiValue),
            URLQueryItem(name: "page_size", value: String(request.pageSize)),
            URLQueryItem(name: "request_id", value: request.requestID)
        ]
        if let cursor = request.cursor, !cursor.isEmpty {
            items.append(URLQueryItem(name: "cursor", value: cursor))
        }
        return items
    }

    private func mapHTTPError(response: HTTPURLResponse, data: Data) -> FeedAPIError {
        let statusCode = response.statusCode
        switch statusCode {
        case 401, 403:
            return .unauthorized
        case 404:
            return .notFound
        case 429:
            return .rateLimited(retryAfter: retryAfterSeconds(response: response))
        default:
            let message = (String(data: data, encoding: .utf8) ?? "HTTP \(statusCode)").trimmingCharacters(in: .whitespacesAndNewlines)
            return .server(code: statusCode, message: message.isEmpty ? "HTTP \(statusCode)" : message)
        }
    }

    private func retryAfterSeconds(response: HTTPURLResponse) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After") else { return nil }
        return TimeInterval(raw)
    }

    private func shouldRetryForRateLimit(error: FeedAPIError, retryAttempt: Int) -> Bool {
        guard retryAttempt < configuration.maxRateLimitRetries else { return false }
        if case .rateLimited = error {
            return true
        }
        return false
    }

    private func makeRateLimitBackoffDelay(error: FeedAPIError, retryAttempt: Int) -> TimeInterval {
        let computedBackoff = min(
            configuration.backoffBaseSeconds * pow(2.0, Double(retryAttempt)),
            configuration.backoffMaxSeconds
        )
        let jitter = computedBackoff * Double.random(in: 0...configuration.backoffJitterRatio)

        if case let .rateLimited(retryAfter) = error, let retryAfter, retryAfter > 0 {
            return retryAfter + jitter
        }
        return computedBackoff + jitter
    }

    private func sleep(seconds: TimeInterval) async throws {
        let bounded = max(0, seconds)
        let nanoseconds = UInt64(bounded * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoseconds)
    }
}

private struct RemoteFeedResponseDTO: Decodable {
    let items: [RemoteFeedItemDTO]
    let nextCursor: String?
    let hasMore: Bool?

    private enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
    }
}

private struct RemoteFeedItemDTO: Decodable {
    let id: String
    let authorName: String
    let title: String
    let mediaType: String?
    let media: RemoteFeedMediaDTO
    let isPicked: Bool?
    let isLiked: Bool?
    let likeCount: Int?
    let commentCount: Int?

    private enum CodingKeys: String, CodingKey {
        case id
        case authorName = "author_name"
        case title
        case mediaType = "media_type"
        case media
        case isPicked = "is_picked"
        case isLiked = "is_liked"
        case likeCount = "like_count"
        case commentCount = "comment_count"
    }

    func asFeedItem() throws -> FeedItem {
        let resolvedMediaType = FeedMediaType(rawValue: mediaType ?? "") ?? media.fallbackMediaType
        let resolvedMedia = try media.asResource()
        return FeedItem(
            id: id,
            authorName: authorName,
            title: title,
            media: resolvedMedia,
            mediaType: resolvedMediaType,
            isPicked: isPicked ?? false,
            isLiked: isLiked ?? false,
            likeCount: likeCount ?? 0,
            commentCount: commentCount ?? 0
        )
    }
}

private struct RemoteFeedMediaDTO: Decodable {
    let coverURL: String?
    let playURL: String?
    let width: Int?
    let height: Int?
    let duration: TimeInterval?
    let bitrate: Int?
    let mimeType: String?

    private enum CodingKeys: String, CodingKey {
        case coverURL = "cover_url"
        case playURL = "play_url"
        case width
        case height
        case duration
        case bitrate
        case mimeType = "mime_type"
    }

    var fallbackMediaType: FeedMediaType {
        if let playURL, !playURL.isEmpty {
            return .video
        }
        return .image
    }

    func asResource() throws -> FeedMediaResource {
        let resolvedCoverURL = try parseURL(raw: coverURL)
        let resolvedPlayURL = try parseURL(raw: playURL)
        return FeedMediaResource(
            coverURL: resolvedCoverURL,
            playURL: resolvedPlayURL,
            width: width ?? 0,
            height: height ?? 0,
            duration: duration,
            bitrate: bitrate,
            mimeType: mimeType ?? (resolvedPlayURL == nil ? "image/jpeg" : "video/mp4")
        )
    }

    private func parseURL(raw: String?) throws -> URL? {
        guard let raw, !raw.isEmpty else { return nil }
        guard let url = URL(string: raw) else {
            throw FeedAPIError.invalidMediaURL(raw)
        }
        return url
    }
}

private extension FeedTabType {
    var apiValue: String {
        switch self {
        case .discovery:
            return "discovery"
        case .myWord:
            return "my_word"
        }
    }
}
