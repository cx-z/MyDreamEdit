import Foundation

@MainActor
final class FeedEditCoordinator {
    private let repository: FeedEditRepositoryType
    private var viewModels: [String: FeedEditViewModel] = [:]
    private var enteredItemIDs: Set<String> = []

    var onOverlayStateChanged: ((String, FeedCardEditOverlayState) -> Void)?

    init(repository: FeedEditRepositoryType) {
        self.repository = repository
    }

    func overlayState(for feedItemID: String) -> FeedCardEditOverlayState {
        viewModels[feedItemID]?.overlayState ?? .enabledDefault
    }

    func handle(action: FeedCardEditAction, for feedItemID: String) {
        // Emit `ai_edit_entered` once per item across the coordinator's
        // lifetime — opening the panel is the first user-visible AI
        // editing step. Subsequent panel toggles do not re-emit.
        if case .togglePanel = action, !enteredItemIDs.contains(feedItemID) {
            enteredItemIDs.insert(feedItemID)
            AnalyticsClient.shared.track(AIEditAnalyticsEvent.entered(itemID: feedItemID))
        }
        let viewModel = resolveViewModel(for: feedItemID)
        viewModel.handle(action: action)
    }

    private func resolveViewModel(for feedItemID: String) -> FeedEditViewModel {
        if let existing = viewModels[feedItemID] {
            return existing
        }
        let viewModel = FeedEditViewModel(feedItemID: feedItemID, repository: repository)
        viewModel.onStateChanged = { [weak self] state in
            self?.onOverlayStateChanged?(feedItemID, state)
        }
        viewModels[feedItemID] = viewModel
        return viewModel
    }
}
