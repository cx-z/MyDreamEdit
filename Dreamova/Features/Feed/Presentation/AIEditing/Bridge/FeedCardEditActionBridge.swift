import Foundation

enum FeedCardEditAction {
    case togglePanel
    case applyClothingColor(String)
    case applyFaceSwap(String)
    case confirmRender
    case closePanel
}

struct FeedCardEditOverlayState {
    var isFeatureEnabled: Bool
    var isPanelVisible: Bool
    var isSessionReady: Bool
    var isRendering: Bool
    var statusText: String
    var selectedColor: String?
    var selectedFace: String?
    var currentVersion: Int
    var renderedArtifactURL: URL?

    static var disabled: FeedCardEditOverlayState {
        FeedCardEditOverlayState(
            isFeatureEnabled: false,
            isPanelVisible: false,
            isSessionReady: false,
            isRendering: false,
            statusText: "AI edit unavailable",
            selectedColor: nil,
            selectedFace: nil,
            currentVersion: 0,
            renderedArtifactURL: nil
        )
    }

    static var enabledDefault: FeedCardEditOverlayState {
        FeedCardEditOverlayState(
            isFeatureEnabled: true,
            isPanelVisible: false,
            isSessionReady: false,
            isRendering: false,
            statusText: "Tap Edit to start AI session",
            selectedColor: nil,
            selectedFace: nil,
            currentVersion: 0,
            renderedArtifactURL: nil
        )
    }
}
