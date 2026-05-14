import UIKit

final class FeedContainerViewController: UIViewController {
    private let feedRepository: FeedRepositoryType
    private let commentRepository: CommentRepositoryType
    private let feedEditRepository: FeedEditRepositoryType
    private let segmentedControl = UISegmentedControl(items: FeedTabType.allCases.map(\.title))
    private lazy var discoveryVC = FeedListViewController(
        tabType: .discovery,
        feedRepository: feedRepository,
        commentRepository: commentRepository
    )
    private lazy var myWordVC = FeedListViewController(
        tabType: .myWord,
        feedRepository: feedRepository,
        commentRepository: commentRepository,
        feedEditRepository: feedEditRepository
    )

    init(
        feedRepository: FeedRepositoryType,
        commentRepository: CommentRepositoryType,
        feedEditRepository: FeedEditRepositoryType
    ) {
        self.feedRepository = feedRepository
        self.commentRepository = commentRepository
        self.feedEditRepository = feedEditRepository
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Feed"
        view.backgroundColor = .systemBackground
        setupSegmentedControl()
        setupChildControllers()
        show(tab: .discovery)
    }

    private func setupSegmentedControl() {
        segmentedControl.selectedSegmentIndex = FeedTabType.discovery.rawValue
        segmentedControl.addTarget(self, action: #selector(didChangeSegment), for: .valueChanged)
        navigationItem.titleView = segmentedControl
    }

    private func setupChildControllers() {
        [discoveryVC, myWordVC].forEach { child in
            addChild(child)
            view.addSubview(child.view)
            child.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                child.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
                child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            child.didMove(toParent: self)
        }
    }

    private func show(tab: FeedTabType) {
        discoveryVC.view.isHidden = tab != .discovery
        myWordVC.view.isHidden = tab != .myWord
    }

    @objc private func didChangeSegment() {
        let tab = FeedTabType(rawValue: segmentedControl.selectedSegmentIndex) ?? .discovery
        show(tab: tab)
    }
}
