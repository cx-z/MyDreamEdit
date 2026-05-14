import UIKit
import IGListKit

final class CommentSectionController: ListSectionController {
    private var comment: Comment?

    override init() {
        super.init()
        inset = .zero
        minimumLineSpacing = 0
    }

    override func numberOfItems() -> Int {
        guard let comment else { return 0 }
        return 1 + comment.replies.count
    }

    override func sizeForItem(at index: Int) -> CGSize {
        guard let context = collectionContext else { return .zero }
        if index == 0 {
            return CGSize(width: context.containerSize.width, height: 76)
        }
        return CGSize(width: context.containerSize.width, height: 64)
    }

    override func cellForItem(at index: Int) -> UICollectionViewCell {
        guard let comment else { return UICollectionViewCell() }
        if index == 0 {
            guard let cell = collectionContext?.dequeueReusableCell(
                of: CommentCell.self,
                for: self,
                at: index
            ) as? CommentCell else {
                return UICollectionViewCell()
            }
            cell.configure(with: comment)
            return cell
        }

        guard let cell = collectionContext?.dequeueReusableCell(
            of: ReplyCommentCell.self,
            for: self,
            at: index
        ) as? ReplyCommentCell else {
            return UICollectionViewCell()
        }
        cell.configure(with: comment.replies[index - 1])
        return cell
    }

    override func didUpdate(to object: Any) {
        comment = object as? Comment
    }
}
