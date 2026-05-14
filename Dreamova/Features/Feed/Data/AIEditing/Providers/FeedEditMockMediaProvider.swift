import Foundation

enum FeedEditMockMediaProvider {
    static func renderedArtifact(for feedItemID: String, version: Int) -> FeedRenderArtifact {
        let videoSamples = [
            "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4",
            "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4",
            "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerMeltdowns.mp4"
        ]
        let coverSeed = (abs(feedItemID.hashValue) + version) % 90 + 10
        let videoURLString = videoSamples[(abs(feedItemID.hashValue) + version) % videoSamples.count]
        let playURL = URL(string: videoURLString) ?? URL(string: videoSamples[0])!
        let coverURL = URL(string: "https://picsum.photos/id/\(coverSeed)/960/1280")
        let qualityScore = min(0.98, 0.83 + (Double(version % 5) * 0.03))
        return FeedRenderArtifact(playURL: playURL, coverURL: coverURL, qualityScore: qualityScore)
    }
}
