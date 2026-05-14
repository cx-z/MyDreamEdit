import Foundation

struct FeedBootstrapCachedPage {
    let page: FeedPage
    let age: TimeInterval
}

protocol FeedBootstrapCacheType: AnyObject {
    func loadPage(tabType: FeedTabType) -> FeedBootstrapCachedPage?
    func saveFirstPage(tabType: FeedTabType, page: FeedPage)
    func clear(tabType: FeedTabType)
}

final class FeedBootstrapCache: FeedBootstrapCacheType {
    static let shared = FeedBootstrapCache()

    private let userDefaults: UserDefaults
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func loadPage(tabType: FeedTabType) -> FeedBootstrapCachedPage? {
        let key = cacheKey(for: tabType)
        guard let data = userDefaults.data(forKey: key) else { return nil }
        do {
            let snapshot = try decoder.decode(FeedBootstrapSnapshot.self, from: data)
            let age = Date().timeIntervalSince(snapshot.savedAt)
            if age > FeedRuntimeFlags.bootstrapCacheTTLSeconds {
                userDefaults.removeObject(forKey: key)
                return nil
            }

            let page = FeedPage(
                items: snapshot.items.map { $0.asFeedItem() },
                nextCursor: snapshot.nextCursor,
                hasMore: snapshot.hasMore,
                requestID: snapshot.requestID
            )
            return FeedBootstrapCachedPage(page: page, age: age)
        } catch {
            userDefaults.removeObject(forKey: key)
            return nil
        }
    }

    func saveFirstPage(tabType: FeedTabType, page: FeedPage) {
        let key = cacheKey(for: tabType)
        let snapshot = FeedBootstrapSnapshot(
            savedAt: Date(),
            requestID: page.requestID,
            nextCursor: page.nextCursor,
            hasMore: page.hasMore,
            items: page.items.map(FeedBootstrapItemSnapshot.init)
        )
        guard let data = try? encoder.encode(snapshot) else { return }
        userDefaults.set(data, forKey: key)
    }

    func clear(tabType: FeedTabType) {
        userDefaults.removeObject(forKey: cacheKey(for: tabType))
    }

    private func cacheKey(for tabType: FeedTabType) -> String {
        "app.baifenmao.com.Dreamova.feed.bootstrap.\(tabType.rawValue)"
    }
}

private struct FeedBootstrapSnapshot: Codable {
    let savedAt: Date
    let requestID: String
    let nextCursor: String?
    let hasMore: Bool
    let items: [FeedBootstrapItemSnapshot]
}

private struct FeedBootstrapItemSnapshot: Codable {
    let id: String
    let authorName: String
    let title: String
    let mediaType: String
    let media: FeedBootstrapMediaSnapshot
    let isPicked: Bool
    let isLiked: Bool
    let likeCount: Int
    let commentCount: Int

    init(item: FeedItem) {
        id = item.id
        authorName = item.authorName
        title = item.title
        mediaType = item.mediaType.rawValue
        media = FeedBootstrapMediaSnapshot(media: item.media)
        isPicked = item.isPicked
        isLiked = item.isLiked
        likeCount = item.likeCount
        commentCount = item.commentCount
    }

    func asFeedItem() -> FeedItem {
        FeedItem(
            id: id,
            authorName: authorName,
            title: title,
            media: media.asMediaResource(),
            mediaType: FeedMediaType(rawValue: mediaType) ?? .image,
            isPicked: isPicked,
            isLiked: isLiked,
            likeCount: likeCount,
            commentCount: commentCount
        )
    }
}

private struct FeedBootstrapMediaSnapshot: Codable {
    let coverURL: String?
    let playURL: String?
    let width: Int
    let height: Int
    let duration: TimeInterval?
    let bitrate: Int?
    let mimeType: String

    init(media: FeedMediaResource) {
        coverURL = media.coverURL?.absoluteString
        playURL = media.playURL?.absoluteString
        width = media.width
        height = media.height
        duration = media.duration
        bitrate = media.bitrate
        mimeType = media.mimeType
    }

    func asMediaResource() -> FeedMediaResource {
        FeedMediaResource(
            coverURL: coverURL.flatMap(URL.init(string:)),
            playURL: playURL.flatMap(URL.init(string:)),
            width: width,
            height: height,
            duration: duration,
            bitrate: bitrate,
            mimeType: mimeType
        )
    }
}
