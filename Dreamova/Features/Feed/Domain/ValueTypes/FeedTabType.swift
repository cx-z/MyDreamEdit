import Foundation

enum FeedTabType: Int, CaseIterable {
    case discovery
    case myWord

    var title: String {
        switch self {
        case .discovery:
            return "Discovery"
        case .myWord:
            return "MyWord"
        }
    }
}
