import Foundation

protocol VideoPlayable: AnyObject {
    func startVideoPlayback()
    func stopVideoPlayback()
}

@MainActor
final class VideoPlaybackCoordinator {
    static let shared = VideoPlaybackCoordinator()

    private var playables: [String: WeakVideoPlayable] = [:]
    private var activeItemID: String?

    private init() {}

    func registerPlayback(for itemID: String, playable: VideoPlayable) {
        playables[itemID] = WeakVideoPlayable(value: playable)
    }

    func unregisterPlayback(for itemID: String) {
        playables.removeValue(forKey: itemID)
        if activeItemID == itemID {
            activeItemID = nil
        }
    }

    func activatePlayback(for itemID: String) {
        if activeItemID != itemID {
            if let activeItemID, let activePlayable = playables[activeItemID]?.value {
                activePlayable.stopVideoPlayback()
            }
            activeItemID = itemID
        }

        playables[itemID]?.value?.startVideoPlayback()
        cleanupReleasedReferences()
    }

    func stopActivePlayback() {
        guard let activeItemID else { return }
        playables[activeItemID]?.value?.stopVideoPlayback()
        self.activeItemID = nil
    }

    private func cleanupReleasedReferences() {
        playables = playables.filter { $0.value.value != nil }
    }
}

private struct WeakVideoPlayable {
    weak var value: VideoPlayable?
}
