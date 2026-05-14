import Foundation

enum FeedRenderJobStatus: String {
    case queued
    case running
    case succeeded
    case failed
}

struct FeedRenderArtifact: Equatable {
    let playURL: URL
    let coverURL: URL?
    let qualityScore: Double
}

struct FeedRenderJob: Equatable {
    let jobID: String
    let sessionID: String
    let targetVersion: Int
    let status: FeedRenderJobStatus
    let progress: Double
    let artifact: FeedRenderArtifact?
    let errorMessage: String?
}
