import UIKit
import IGListKit

final class CommentBottomSheetViewController: UIViewController, ListAdapterDataSource, UITextFieldDelegate {
    private let feedItem: FeedItem
    private let commentRepository: CommentRepositoryType
    private var comments: [Comment] = []
    private var loadingState: LoadingState = .idle
    private var loadTask: Task<Void, Never>?

    private let titleLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let collectionView: UICollectionView
    private lazy var adapter: ListAdapter = {
        ListAdapter(updater: ListAdapterUpdater(), viewController: self)
    }()

    private let inputContainer = UIView()
    private let inputTextField = UITextField()
    private let sendButton = UIButton(type: .system)
    private let emptyStateLabel = UILabel()
    private var sendTask: Task<Void, Never>?
    var onCommentSent: (() -> Void)?

    init(feedItem: FeedItem, commentRepository: CommentRepositoryType) {
        self.feedItem = feedItem
        self.commentRepository = commentRepository
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupViews()
        setupLayout()

        adapter.collectionView = collectionView
        adapter.dataSource = self
        loadComments()
    }

    deinit {
        loadTask?.cancel()
        sendTask?.cancel()
    }

    func objects(for listAdapter: ListAdapter) -> [ListDiffable] {
        comments
    }

    func listAdapter(_ listAdapter: ListAdapter, sectionControllerFor object: Any) -> ListSectionController {
        CommentSectionController()
    }

    func emptyView(for listAdapter: ListAdapter) -> UIView? {
        if comments.isEmpty {
            return emptyStateLabel
        }
        return nil
    }

    private func setupViews() {
        titleLabel.text = "Comments"
        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)

        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = .secondaryLabel
        closeButton.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)

        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .interactive

        inputContainer.backgroundColor = .secondarySystemBackground

        inputTextField.borderStyle = .roundedRect
        inputTextField.placeholder = "Write a comment..."
        inputTextField.delegate = self
        inputTextField.addTarget(self, action: #selector(inputTextDidChange), for: .editingChanged)

        sendButton.setTitle("Send", for: .normal)
        sendButton.isEnabled = false
        sendButton.addTarget(self, action: #selector(didTapSend), for: .touchUpInside)

        emptyStateLabel.textAlignment = .center
        emptyStateLabel.numberOfLines = 0
        emptyStateLabel.textColor = .secondaryLabel
        emptyStateLabel.font = .systemFont(ofSize: 14)
        updateEmptyStateText()

        view.addSubview(titleLabel)
        view.addSubview(closeButton)
        view.addSubview(collectionView)
        view.addSubview(inputContainer)
        inputContainer.addSubview(inputTextField)
        inputContainer.addSubview(sendButton)
    }

    private func setupLayout() {
        [titleLabel, closeButton, collectionView, inputContainer, inputTextField, sendButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
        }

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            closeButton.widthAnchor.constraint(equalToConstant: 28),
            closeButton.heightAnchor.constraint(equalToConstant: 28),

            inputContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inputContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inputContainer.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            inputContainer.heightAnchor.constraint(equalToConstant: 56),

            inputTextField.leadingAnchor.constraint(equalTo: inputContainer.leadingAnchor, constant: 12),
            inputTextField.centerYAnchor.constraint(equalTo: inputContainer.centerYAnchor),
            inputTextField.trailingAnchor.constraint(equalTo: sendButton.leadingAnchor, constant: -10),

            sendButton.trailingAnchor.constraint(equalTo: inputContainer.trailingAnchor, constant: -12),
            sendButton.centerYAnchor.constraint(equalTo: inputContainer.centerYAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 56),

            collectionView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: inputContainer.topAnchor)
        ])
    }

    @objc private func didTapClose() {
        dismiss(animated: true)
    }

    @objc private func didTapSend() {
        let rawInput = inputTextField.text ?? ""
        let trimmedInput = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else { return }
        sendButton.isEnabled = false
        sendTask?.cancel()
        sendTask = Task { [weak self] in
            guard let self else { return }
            do {
                let newComment = try await commentRepository.postComment(
                    feedItemID: feedItem.id,
                    content: trimmedInput,
                    authorName: "You"
                )
                await MainActor.run {
                    self.comments.append(newComment)
                    self.inputTextField.text = nil
                    self.updateSendButtonState()
                    self.adapter.performUpdates(animated: true)
                    self.onCommentSent?()
                }
            } catch {
                await MainActor.run {
                    self.updateSendButtonState()
                }
            }
        }
    }

    @objc private func inputTextDidChange() {
        updateSendButtonState()
    }

    private func updateSendButtonState() {
        let text = inputTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        sendButton.isEnabled = !text.isEmpty
    }

    private func loadComments() {
        loadTask?.cancel()
        loadingState = .loading
        updateEmptyStateText()
        adapter.performUpdates(animated: false)

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let fetchedComments = try await commentRepository.fetchComments(feedItemID: feedItem.id)
                await MainActor.run {
                    self.comments = fetchedComments
                    self.loadingState = .idle
                    self.updateEmptyStateText()
                    self.adapter.performUpdates(animated: false)
                }
            } catch {
                await MainActor.run {
                    self.comments = []
                    self.loadingState = .error(error.localizedDescription)
                    self.updateEmptyStateText()
                    self.adapter.performUpdates(animated: false)
                }
            }
        }
    }

    private func updateEmptyStateText() {
        switch loadingState {
        case .idle:
            emptyStateLabel.text = "No comments yet."
        case .loading:
            emptyStateLabel.text = "Loading comments..."
        case let .error(message):
            emptyStateLabel.text = "Load failed.\n\(message)"
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        didTapSend()
        return false
    }
}

private extension CommentBottomSheetViewController {
    enum LoadingState {
        case idle
        case loading
        case error(String)
    }
}
