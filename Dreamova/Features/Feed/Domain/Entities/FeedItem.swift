import Foundation
import IGListKit

final class FeedItem: NSObject, ListDiffable {
    let id: String
    let authorName: String
    let title: String
    let media: FeedMediaResource
    let mediaType: FeedMediaType
    var isPicked: Bool
    var isLiked: Bool
    var likeCount: Int
    var commentCount: Int

    init(
        id: String,
        authorName: String,
        title: String,
        media: FeedMediaResource,
        mediaType: FeedMediaType,
        isPicked: Bool,
        isLiked: Bool,
        likeCount: Int,
        commentCount: Int
    ) {
        self.id = id
        self.authorName = authorName
        self.title = title
        self.media = media
        self.mediaType = mediaType
        self.isPicked = isPicked
        self.isLiked = isLiked
        self.likeCount = likeCount
        self.commentCount = commentCount
    }

    func diffIdentifier() -> NSObjectProtocol {
        id as NSString
    }

    func isEqual(toDiffableObject object: ListDiffable?) -> Bool {
        guard let other = object as? FeedItem else { return false }
        return id == other.id
            && authorName == other.authorName
            && title == other.title
            && media == other.media
            && mediaType == other.mediaType
            && isPicked == other.isPicked
            && isLiked == other.isLiked
            && likeCount == other.likeCount
            && commentCount == other.commentCount
    }
}
