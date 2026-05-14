import Foundation

enum FeedMockDataProvider {
    static func page(for tabType: FeedTabType, cursor: String?, pageSize: Int) -> (items: [FeedItem], nextCursor: String?, hasMore: Bool) {
        let allItems = items(for: tabType)
        let startIndex = Int(cursor ?? "") ?? 0
        guard startIndex < allItems.count else {
            return ([], nil, false)
        }

        let endIndex = min(startIndex + max(1, pageSize), allItems.count)
        let slicedItems = Array(allItems[startIndex..<endIndex])
        let hasMore = endIndex < allItems.count
        let nextCursor = hasMore ? String(endIndex) : nil
        return (slicedItems, nextCursor, hasMore)
    }

    private static func items(for tabType: FeedTabType) -> [FeedItem] {
        switch tabType {
        case .discovery:
            return generateItems(prefix: "discovery", count: 60)
        case .myWord:
            return generateItems(prefix: "myword", count: 40)
        }
    }

    private static func generateItems(prefix: String, count: Int) -> [FeedItem] {
        (0..<count).map { index in
            let mediaType: FeedMediaType = index % 3 == 0 ? .video : .image
            let media = makeMedia(prefix: prefix, index: index, mediaType: mediaType)
            return FeedItem(
                id: "\(prefix)-\(index)",
                authorName: "Author \(index + 1)",
                title: "\(prefix.capitalized) Feed Title \(index + 1)",
                media: media,
                mediaType: mediaType,
                isPicked: index % 4 == 0,
                isLiked: index % 5 == 0,
                likeCount: 8 + index * 3,
                commentCount: 3 + (index % 3)
            )
        }
    }

    private static func makeMedia(prefix: String, index: Int, mediaType: FeedMediaType) -> FeedMediaResource {
        let imageURL = URL(string: "https://picsum.photos/id/\((index % 100) + 10)/960/1280")
        if mediaType == .image {
            return FeedMediaResource(
                coverURL: imageURL,
                playURL: nil,
                width: 960,
                height: 1280,
                duration: nil,
                bitrate: nil,
                mimeType: "image/jpeg"
            )
        }

        let videoSamples = [
            "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4",
            "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4",
            "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4"
        ]
        let playURL = URL(string: videoSamples[index % videoSamples.count])
        return FeedMediaResource(
            coverURL: imageURL,
            playURL: playURL,
            width: 1280,
            height: 720,
            duration: 30,
            bitrate: 3_000_000,
            mimeType: "video/mp4"
        )
    }
}
