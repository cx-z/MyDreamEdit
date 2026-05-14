import Foundation

enum FeedMediaType: String {
    case image
    case video
}

struct FeedMediaResource: Equatable {
    let coverURL: URL?
    let playURL: URL?
    let width: Int
    let height: Int
    let duration: TimeInterval?
    let bitrate: Int?
    let mimeType: String
}
