import UIKit
import IGListKit

final class FeedItemSectionController: ListSectionController, ListDisplayDelegate {
    private var item: FeedItem?
    private let playbackCoordinator = VideoPlaybackCoordinator.shared

    var onCommentTapped: ((FeedItem) -> Void)?
    var onEditAction: ((FeedItem, FeedCardEditAction) -> Void)?
    var onVideoFirstFrameEvent: ((FeedVideoFirstFrameEvent) -> Void)?
    var editOverlayStateProvider: ((FeedItem) -> FeedCardEditOverlayState?)?

    override init() {
        super.init()
        inset = .zero
        minimumLineSpacing = 0
        displayDelegate = self
    }

    override func sizeForItem(at index: Int) -> CGSize {
        guard let context = collectionContext else { return .zero }
        return CGSize(width: context.containerSize.width, height: 520)
    }

    override func cellForItem(at index: Int) -> UICollectionViewCell {
        guard
            let item = item,
            let cell = collectionContext?.dequeueReusableCell(
                of: FeedItemCell.self,
                for: self,
                at: index
            ) as? FeedItemCell
        else {
            return UICollectionViewCell()
        }

        let overlayState = editOverlayStateProvider?(item)
        cell.configure(with: item, editOverlayState: overlayState)
        cell.onTapPick = { [weak self] in
            self?.togglePick()
        }
        cell.onTapLike = { [weak self] in
            self?.toggleLike()
        }
        cell.onTapComment = { [weak self] in
            guard let self, let current = self.item else { return }
            self.onCommentTapped?(current)
        }
        cell.onTapEditAction = { [weak self] action in
            guard let self, let current = self.item else { return }
            self.onEditAction?(current, action)
        }
        cell.onVideoFirstFrameEvent = { [weak self] event in
            guard let self, self.item != nil else { return }
            self.onVideoFirstFrameEvent?(event)
        }
        return cell
    }

    override func didUpdate(to object: Any) {
        item = object as? FeedItem
    }

    private func togglePick() {
        guard let item else { return }
        item.isPicked.toggle()
        reloadSection()
    }

    private func toggleLike() {
        guard let item else { return }
        item.isLiked.toggle()
        if item.isLiked {
            item.likeCount += 1
        } else {
            item.likeCount = max(0, item.likeCount - 1)
        }
        reloadSection()
    }

    private func reloadSection() {
        collectionContext?.performBatch(animated: true, updates: { batchContext in
            batchContext.reload(self)
        })
    }

    func listAdapter(_ listAdapter: ListAdapter, willDisplay sectionController: ListSectionController) {}

    func listAdapter(_ listAdapter: ListAdapter, didEndDisplaying sectionController: ListSectionController) {}

    func listAdapter(
        _ listAdapter: ListAdapter,
        willDisplay sectionController: ListSectionController,
        cell: UICollectionViewCell,
        at index: Int
    ) {
        guard let item, item.mediaType == .video, let feedCell = cell as? FeedItemCell else { return }
        playbackCoordinator.registerPlayback(for: item.id, playable: feedCell)
    }

    func listAdapter(
        _ listAdapter: ListAdapter,
        didEndDisplaying sectionController: ListSectionController,
        cell: UICollectionViewCell,
        at index: Int
    ) {
        guard let item, let feedCell = cell as? FeedItemCell else { return }
        feedCell.stopVideoPlayback()
        playbackCoordinator.unregisterPlayback(for: item.id)
    }
}
