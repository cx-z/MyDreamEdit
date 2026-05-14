import UIKit
import AVFoundation
import Nuke

enum FeedVideoFirstFrameEvent {
    case succeeded(itemID: String)
    case failed(itemID: String, reason: String)
}

final class FeedItemCell: UICollectionViewCell, VideoPlayable {
    static let reuseIdentifier = "FeedItemCell"

    private let cardView = UIView()
    private let mediaContainerView = UIView()
    private let mediaImageView = UIImageView()
    private let mediaIconImageView = UIImageView()
    private let mediaTypeLabel = UILabel()
    private let authorLabel = UILabel()
    private let titleLabel = UILabel()

    private let pickButton = UIButton(type: .system)
    private let likeButton = UIButton(type: .system)
    private let commentButton = UIButton(type: .system)
    private let editButton = UIButton(type: .system)
    private let buttonStack = UIStackView()
    private let editOverlayView = FeedEditOverlayView()

    var onTapPick: (() -> Void)?
    var onTapLike: (() -> Void)?
    var onTapComment: (() -> Void)?
    var onTapEditAction: ((FeedCardEditAction) -> Void)?
    var onVideoFirstFrameEvent: ((FeedVideoFirstFrameEvent) -> Void)?

    private let imagePipeline: ImagePipelineType
    private var imageTask: ImageTaskType?
    private var imageRetryCount = 0
    private var currentItemID: String?
    private var currentMediaType: FeedMediaType?
    private var currentVideoURL: URL?
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var playerItemStatusObservation: NSKeyValueObservation?
    private var playerTimeControlObservation: NSKeyValueObservation?
    private var firstFrameTimeoutWorkItem: DispatchWorkItem?
    private var activeVideoSessionID: UUID?
    private var videoPlaybackStartedAt: Date?
    private var isFirstFrameSettled = false

    override init(frame: CGRect) {
        self.imagePipeline = ImagePipeline.shared
        super.init(frame: frame)
        setupViews()
        setupLayout()
    }

    init(frame: CGRect, imagePipeline: ImagePipelineType) {
        self.imagePipeline = imagePipeline
        super.init(frame: frame)
        setupViews()
        setupLayout()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onTapPick = nil
        onTapLike = nil
        onTapComment = nil
        onTapEditAction = nil
        onVideoFirstFrameEvent = nil
        imageTask?.cancel()
        imageTask = nil
        imageRetryCount = 0
        mediaImageView.image = nil
        currentItemID = nil
        currentMediaType = nil
        currentVideoURL = nil
        stopVideoPlayback()
        applyEditOverlay(state: nil)
    }

    func configure(with item: FeedItem, editOverlayState: FeedCardEditOverlayState?) {
        currentItemID = item.id
        currentMediaType = item.mediaType
        currentVideoURL = item.media.playURL
        authorLabel.text = item.authorName
        titleLabel.text = item.title
        mediaTypeLabel.text = item.mediaType == .image ? "Image Loading..." : "Video Cover Loading..."
        mediaIconImageView.image = UIImage(systemName: item.mediaType == .image ? "photo" : "play.rectangle")
        mediaIconImageView.isHidden = false
        stopVideoPlayback()

        loadCoverImage(for: item)

        let pickTitle = item.isPicked ? "Picked" : "Pick"
        let pickIcon = item.isPicked ? "bookmark.fill" : "bookmark"
        pickButton.setTitle(" \(pickTitle)", for: .normal)
        pickButton.setImage(UIImage(systemName: pickIcon), for: .normal)

        let likeTitle = item.isLiked ? "Liked \(item.likeCount)" : "Like \(item.likeCount)"
        let likeIcon = item.isLiked ? "heart.fill" : "heart"
        likeButton.setTitle(" \(likeTitle)", for: .normal)
        likeButton.setImage(UIImage(systemName: likeIcon), for: .normal)

        commentButton.setTitle(" Comment \(item.commentCount)", for: .normal)
        commentButton.setImage(UIImage(systemName: "text.bubble"), for: .normal)

        applyEditOverlay(state: editOverlayState)
    }

    private func setupViews() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = .secondarySystemBackground
        cardView.layer.cornerRadius = 14
        cardView.layer.masksToBounds = true

        mediaContainerView.backgroundColor = .systemGray5
        mediaImageView.contentMode = .scaleAspectFill
        mediaImageView.clipsToBounds = true
        mediaIconImageView.tintColor = .systemGray
        mediaIconImageView.contentMode = .scaleAspectFit

        mediaTypeLabel.font = .systemFont(ofSize: 14, weight: .medium)
        mediaTypeLabel.textColor = .secondaryLabel
        mediaTypeLabel.textAlignment = .center

        authorLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.font = .systemFont(ofSize: 15, weight: .regular)
        titleLabel.numberOfLines = 2

        [pickButton, likeButton, commentButton, editButton].forEach { button in
            button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        }
        editButton.setTitle(" Edit", for: .normal)
        editButton.setImage(UIImage(systemName: "slider.horizontal.3"), for: .normal)

        pickButton.addTarget(self, action: #selector(didTapPick), for: .touchUpInside)
        likeButton.addTarget(self, action: #selector(didTapLike), for: .touchUpInside)
        commentButton.addTarget(self, action: #selector(didTapComment), for: .touchUpInside)
        editButton.addTarget(self, action: #selector(didTapEdit), for: .touchUpInside)

        editOverlayView.onAction = { [weak self] action in
            self?.onTapEditAction?(action)
        }

        buttonStack.axis = .horizontal
        buttonStack.spacing = 12
        buttonStack.distribution = .fillEqually

        contentView.addSubview(cardView)
        cardView.addSubview(mediaContainerView)
        mediaContainerView.addSubview(mediaImageView)
        mediaContainerView.addSubview(mediaIconImageView)
        mediaContainerView.addSubview(mediaTypeLabel)
        cardView.addSubview(authorLabel)
        cardView.addSubview(titleLabel)
        [pickButton, likeButton, commentButton, editButton].forEach(buttonStack.addArrangedSubview(_:))
        cardView.addSubview(buttonStack)
        mediaContainerView.addSubview(editOverlayView)
    }

    private func setupLayout() {
        [cardView, mediaContainerView, mediaImageView, mediaIconImageView, mediaTypeLabel, authorLabel, titleLabel, buttonStack, editOverlayView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
        }

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),

            mediaContainerView.topAnchor.constraint(equalTo: cardView.topAnchor),
            mediaContainerView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            mediaContainerView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            mediaContainerView.heightAnchor.constraint(equalToConstant: 320),

            mediaImageView.topAnchor.constraint(equalTo: mediaContainerView.topAnchor),
            mediaImageView.leadingAnchor.constraint(equalTo: mediaContainerView.leadingAnchor),
            mediaImageView.trailingAnchor.constraint(equalTo: mediaContainerView.trailingAnchor),
            mediaImageView.bottomAnchor.constraint(equalTo: mediaContainerView.bottomAnchor),

            mediaIconImageView.centerXAnchor.constraint(equalTo: mediaContainerView.centerXAnchor),
            mediaIconImageView.centerYAnchor.constraint(equalTo: mediaContainerView.centerYAnchor, constant: -14),
            mediaIconImageView.widthAnchor.constraint(equalToConstant: 56),
            mediaIconImageView.heightAnchor.constraint(equalToConstant: 56),

            mediaTypeLabel.topAnchor.constraint(equalTo: mediaIconImageView.bottomAnchor, constant: 10),
            mediaTypeLabel.centerXAnchor.constraint(equalTo: mediaContainerView.centerXAnchor),

            authorLabel.topAnchor.constraint(equalTo: mediaContainerView.bottomAnchor, constant: 14),
            authorLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 14),
            authorLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),

            titleLabel.topAnchor.constraint(equalTo: authorLabel.bottomAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),

            buttonStack.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 14),
            buttonStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),
            buttonStack.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -14),
            buttonStack.heightAnchor.constraint(equalToConstant: 34),

            editOverlayView.topAnchor.constraint(equalTo: mediaContainerView.topAnchor, constant: 10),
            editOverlayView.trailingAnchor.constraint(equalTo: mediaContainerView.trailingAnchor, constant: -10),
            editOverlayView.widthAnchor.constraint(equalToConstant: 182)
        ])
    }

    @objc private func didTapPick() {
        onTapPick?()
    }

    @objc private func didTapLike() {
        onTapLike?()
    }

    @objc private func didTapComment() {
        onTapComment?()
    }

    @objc private func didTapEdit() {
        onTapEditAction?(.togglePanel)
    }

    func startVideoPlayback() {
        guard currentMediaType == .video, let videoURL = currentVideoURL else { return }
        if player != nil { return }

        let sessionID = UUID()
        activeVideoSessionID = sessionID
        videoPlaybackStartedAt = Date()
        isFirstFrameSettled = false

        let playerItem = AVPlayerItem(url: videoURL)
        let player = AVPlayer(playerItem: playerItem)
        player.isMuted = true
        player.actionAtItemEnd = .pause

        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = mediaContainerView.bounds
        mediaContainerView.layer.insertSublayer(layer, above: mediaImageView.layer)

        attachVideoObservers(player: player, playerItem: playerItem, sessionID: sessionID)
        scheduleFirstFrameTimeout(sessionID: sessionID)

        self.player = player
        self.playerLayer = layer
        mediaIconImageView.isHidden = true
        mediaTypeLabel.text = "Video Buffering..."
        player.play()

        if let currentItemID {
            FeedMetricsRecorder.shared.record(.mediaVideoStarted(itemID: currentItemID))
        }
    }

    func stopVideoPlayback() {
        teardownVideoPlayback(shouldResetToReadyState: true)
    }

    private func teardownVideoPlayback(shouldResetToReadyState: Bool) {
        firstFrameTimeoutWorkItem?.cancel()
        firstFrameTimeoutWorkItem = nil
        playerItemStatusObservation = nil
        playerTimeControlObservation = nil
        player?.pause()
        player = nil
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        activeVideoSessionID = nil
        videoPlaybackStartedAt = nil
        isFirstFrameSettled = false
        mediaIconImageView.isHidden = false
        if shouldResetToReadyState, currentMediaType == .video {
            mediaTypeLabel.text = "Video Ready"
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer?.frame = mediaContainerView.bounds
    }

    private func loadCoverImage(for item: FeedItem) {
        imageTask?.cancel()
        imageTask = nil
        imageRetryCount = 0

        guard let coverURL = item.media.coverURL else {
            mediaTypeLabel.text = item.mediaType == .image ? "Image Unavailable" : "Video Cover Unavailable"
            mediaIconImageView.isHidden = false
            return
        }
        loadCoverImage(from: coverURL, item: item)
    }

    private func loadCoverImage(from url: URL, item: FeedItem) {
        let startedAt = Date()
        imageTask = imagePipeline.loadImage(from: url, priority: .high) { [weak self] result in
            guard let self else { return }
            DispatchQueue.main.async {
                switch result {
                case let .success(image):
                    self.mediaImageView.image = image
                    self.mediaTypeLabel.text = item.mediaType == .image ? "Image" : "Video Ready"
                    self.mediaIconImageView.isHidden = item.mediaType == .image
                    FeedMetricsRecorder.shared.record(
                        .mediaImageLoaded(
                            itemID: item.id,
                            duration: Date().timeIntervalSince(startedAt),
                            succeeded: true
                        )
                    )
                case .failure:
                    if self.imageRetryCount < 1 {
                        self.imageRetryCount += 1
                        self.loadCoverImage(from: url, item: item)
                        return
                    }
                    self.mediaImageView.image = nil
                    self.mediaTypeLabel.text = item.mediaType == .image ? "Image Load Failed" : "Video Cover Failed"
                    self.mediaIconImageView.isHidden = false
                    FeedMetricsRecorder.shared.record(
                        .mediaImageLoaded(
                            itemID: item.id,
                            duration: Date().timeIntervalSince(startedAt),
                            succeeded: false
                        )
                    )
                }
            }
        }
    }

    private func attachVideoObservers(player: AVPlayer, playerItem: AVPlayerItem, sessionID: UUID) {
        playerItemStatusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard let self else { return }
            DispatchQueue.main.async {
                self.handlePlayerItemStatus(item.status, sessionID: sessionID)
            }
        }

        playerTimeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            guard let self else { return }
            DispatchQueue.main.async {
                self.handlePlayerTimeControlStatus(player.timeControlStatus, sessionID: sessionID)
            }
        }
    }

    private func scheduleFirstFrameTimeout(sessionID: UUID) {
        firstFrameTimeoutWorkItem?.cancel()
        let timeoutWorkItem = DispatchWorkItem { [weak self] in
            self?.settleVideoFirstFrameFailure(reason: "first_frame_timeout", sessionID: sessionID)
        }
        firstFrameTimeoutWorkItem = timeoutWorkItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + FeedRuntimeFlags.videoFirstFrameTimeoutSeconds,
            execute: timeoutWorkItem
        )
    }

    private func handlePlayerItemStatus(_ status: AVPlayerItem.Status, sessionID: UUID) {
        guard activeVideoSessionID == sessionID else { return }
        if status == .failed {
            settleVideoFirstFrameFailure(reason: "player_item_failed", sessionID: sessionID)
        }
    }

    private func handlePlayerTimeControlStatus(_ status: AVPlayer.TimeControlStatus, sessionID: UUID) {
        guard activeVideoSessionID == sessionID else { return }
        guard status == .playing else { return }
        settleVideoFirstFrameSuccess(sessionID: sessionID)
    }

    private func settleVideoFirstFrameSuccess(sessionID: UUID) {
        guard activeVideoSessionID == sessionID else { return }
        guard !isFirstFrameSettled else { return }
        isFirstFrameSettled = true
        firstFrameTimeoutWorkItem?.cancel()
        firstFrameTimeoutWorkItem = nil

        mediaTypeLabel.text = "Video Playing"
        if let currentItemID {
            FeedMetricsRecorder.shared.record(
                .mediaVideoFirstFrame(
                    itemID: currentItemID,
                    duration: elapsedSinceVideoStart,
                    succeeded: true,
                    reason: nil
                )
            )
            onVideoFirstFrameEvent?(.succeeded(itemID: currentItemID))
        }
    }

    private func settleVideoFirstFrameFailure(reason: String, sessionID: UUID) {
        guard activeVideoSessionID == sessionID else { return }
        guard !isFirstFrameSettled else { return }
        isFirstFrameSettled = true
        firstFrameTimeoutWorkItem?.cancel()
        firstFrameTimeoutWorkItem = nil

        if let currentItemID {
            FeedMetricsRecorder.shared.record(
                .mediaVideoFirstFrame(
                    itemID: currentItemID,
                    duration: elapsedSinceVideoStart,
                    succeeded: false,
                    reason: reason
                )
            )
            onVideoFirstFrameEvent?(.failed(itemID: currentItemID, reason: reason))
        }

        teardownVideoPlayback(shouldResetToReadyState: false)
        mediaTypeLabel.text = "Video Playback Failed"
    }

    private var elapsedSinceVideoStart: TimeInterval {
        guard let videoPlaybackStartedAt else { return 0 }
        return Date().timeIntervalSince(videoPlaybackStartedAt)
    }

    private func applyEditOverlay(state: FeedCardEditOverlayState?) {
        guard let state, state.isFeatureEnabled else {
            editButton.isHidden = true
            editOverlayView.isHidden = true
            return
        }
        editButton.isHidden = false
        editOverlayView.apply(state: state)
    }
}
