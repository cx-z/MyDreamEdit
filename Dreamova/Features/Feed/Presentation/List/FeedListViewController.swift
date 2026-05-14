import UIKit
import IGListKit

final class FeedListViewController: UIViewController, ListAdapterDataSource, UIScrollViewDelegate, AnalyticsScreenTrackable {
    private let tabType: FeedTabType
    private let feedRepository: FeedRepositoryType
    private let commentRepository: CommentRepositoryType
    private let imagePipeline: ImagePipelineType
    private let networkConditionMonitor: FeedNetworkConditionMonitorType
    private let networkExperienceEvaluator: FeedNetworkExperienceEvaluatorType
    private let bootstrapCache: FeedBootstrapCacheType
    private let playbackCoordinator = VideoPlaybackCoordinator.shared
    private let pageSize = 20
    private let autoplayVisibleRatioThreshold = FeedRuntimeFlags.autoplayVisibleRatioThreshold
    private let feedEditCoordinator: FeedEditCoordinator?

    private var items: [FeedItem] = []
    private var nextCursor: String?
    private var hasMore = true
    private var currentGeneration = 0
    private var requestedLoadMoreCursor: String?
    private var inFlightInitialRequestID: String?
    private var inFlightLoadMoreRequestID: String?
    private var loadingState: LoadingState = .idle
    private var initialLoadTask: Task<Void, Never>?
    private var loadMoreTask: Task<Void, Never>?
    private var networkObserverToken: UUID?
    private var networkExperienceObserverToken: UUID?
    private var prefetchedCoverURLs: Set<URL> = []
    private var networkExperienceSnapshot = FeedNetworkExperienceSnapshot(
        state: .healthy,
        pathSignal: .normal,
        hasUsableCache: false,
        requestFailureRate: 0,
        videoFirstFrameFailureRate: 0
    )
    private let collectionView: UICollectionView
    private let emptyStateLabel = UILabel()
    private let footerLoadingLabel = UILabel()
    private let refreshControl = UIRefreshControl()
    private let impressionTracker = FeedImpressionTracker()

    private lazy var adapter: ListAdapter = {
        ListAdapter(updater: ListAdapterUpdater(), viewController: self)
    }()

    init(
        tabType: FeedTabType,
        feedRepository: FeedRepositoryType,
        commentRepository: CommentRepositoryType,
        feedEditRepository: FeedEditRepositoryType? = nil,
        imagePipeline: ImagePipelineType = ImagePipeline.shared,
        networkConditionMonitor: FeedNetworkConditionMonitorType = FeedNetworkConditionMonitor.shared,
        networkExperienceEvaluator: FeedNetworkExperienceEvaluatorType = FeedNetworkExperienceEvaluator.shared,
        bootstrapCache: FeedBootstrapCacheType = FeedBootstrapCache.shared
    ) {
        self.tabType = tabType
        self.feedRepository = feedRepository
        self.commentRepository = commentRepository
        self.imagePipeline = imagePipeline
        self.networkConditionMonitor = networkConditionMonitor
        self.networkExperienceEvaluator = networkExperienceEvaluator
        self.bootstrapCache = bootstrapCache
        if tabType == .myWord, let feedEditRepository {
            self.feedEditCoordinator = FeedEditCoordinator(repository: feedEditRepository)
        } else {
            self.feedEditCoordinator = nil
        }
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
        setupCollectionView()
        setupEmptyStateLabel()
        setupFooterLoadingLabel()
        setupAdapter()
        setupEditCoordinatorObserver()
        setupNetworkExperienceObserver()
        setupNetworkObserver()
        loadInitialFeed()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        trackScreenAppear()
        updatePrefetchWindow()
        updateAutoPlaybackIfNeeded()
        updateImpressionTracking()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        trackScreenDisappear()
    }

    var analyticsScreenName: String {
        "feed_\(tabType.title.lowercased())"
    }

    deinit {
        initialLoadTask?.cancel()
        loadMoreTask?.cancel()
        if let networkObserverToken {
            networkConditionMonitor.removeObserver(networkObserverToken)
        }
        if let networkExperienceObserverToken {
            networkExperienceEvaluator.removeObserver(networkExperienceObserverToken)
        }
        imagePipeline.stopPrefetching(urls: Array(prefetchedCoverURLs))
        Task { @MainActor [playbackCoordinator] in
            playbackCoordinator.stopActivePlayback()
        }
    }

    func objects(for listAdapter: ListAdapter) -> [ListDiffable] {
        items
    }

    func listAdapter(_ listAdapter: ListAdapter, sectionControllerFor object: Any) -> ListSectionController {
        let sectionController = FeedItemSectionController()
        sectionController.onCommentTapped = { [weak self] item in
            self?.presentCommentSheet(for: item)
        }
        sectionController.onEditAction = { [weak self] item, action in
            self?.handleEditAction(action, for: item)
        }
        sectionController.onVideoFirstFrameEvent = { [weak self] event in
            self?.handleVideoFirstFrameEvent(event)
        }
        sectionController.editOverlayStateProvider = { [weak self] item in
            self?.feedEditCoordinator?.overlayState(for: item.id)
        }
        return sectionController
    }

    func emptyView(for listAdapter: ListAdapter) -> UIView? {
        if items.isEmpty {
            return emptyStateLabel
        }
        return nil
    }

    private func setupCollectionView() {
        collectionView.backgroundColor = .systemBackground
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .onDrag
        refreshControl.addTarget(self, action: #selector(didPullToRefresh), for: .valueChanged)
        collectionView.refreshControl = refreshControl
        view.addSubview(collectionView)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setupAdapter() {
        adapter.collectionView = collectionView
        adapter.dataSource = self
        adapter.scrollViewDelegate = self
    }

    private func setupEditCoordinatorObserver() {
        feedEditCoordinator?.onOverlayStateChanged = { [weak self] itemID, state in
            guard let self else { return }
            self.applyRenderedArtifactIfNeeded(for: itemID, state: state)
            self.reloadFeedItemSection(itemID: itemID)
        }
    }

    private func setupEmptyStateLabel() {
        emptyStateLabel.textAlignment = .center
        emptyStateLabel.numberOfLines = 0
        emptyStateLabel.textColor = .secondaryLabel
        emptyStateLabel.font = .systemFont(ofSize: 14, weight: .regular)
        updateEmptyStateText()
    }

    private func setupFooterLoadingLabel() {
        footerLoadingLabel.textAlignment = .center
        footerLoadingLabel.textColor = .secondaryLabel
        footerLoadingLabel.font = .systemFont(ofSize: 13, weight: .medium)
        footerLoadingLabel.text = "Loading more..."
        footerLoadingLabel.isHidden = true
        view.addSubview(footerLoadingLabel)
        footerLoadingLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            footerLoadingLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footerLoadingLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footerLoadingLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            footerLoadingLabel.heightAnchor.constraint(equalToConstant: 20)
        ])
    }

    @objc private func didPullToRefresh() {
        impressionTracker.reset()
        refreshFeed()
    }

    private func setupNetworkExperienceObserver() {
        networkExperienceObserverToken = networkExperienceEvaluator.observe { [weak self] snapshot in
            guard let self else { return }
            self.networkExperienceSnapshot = snapshot
            self.updatePrefetchWindow()
            self.updateAutoPlaybackIfNeeded()
            self.updateImpressionTracking()
        }
    }

    private func setupNetworkObserver() {
        networkObserverToken = networkConditionMonitor.observe { [weak self] pathSignal in
            self?.networkExperienceEvaluator.updatePathSignal(pathSignal)
        }
    }

    private func loadInitialFeed() {
        initialLoadTask?.cancel()
        imagePipeline.stopPrefetching(urls: Array(prefetchedCoverURLs))
        prefetchedCoverURLs.removeAll()
        currentGeneration += 1
        loadingState = .loadingInitial
        nextCursor = nil
        hasMore = true
        requestedLoadMoreCursor = nil
        inFlightLoadMoreRequestID = nil
        updateEmptyStateText()
        footerLoadingLabel.isHidden = true
        networkExperienceEvaluator.resetSignalHistory()
        networkExperienceEvaluator.reportCacheAvailability(hasUsableCache: false)

        if let cachedPage = bootstrapCache.loadPage(tabType: tabType) {
            items = cachedPage.page.items
            nextCursor = cachedPage.page.nextCursor
            hasMore = cachedPage.page.hasMore
            networkExperienceEvaluator.reportCacheAvailability(hasUsableCache: true)
            FeedMetricsRecorder.shared.record(
                .firstPageCacheHydrated(
                    tab: tabType.title,
                    itemCount: cachedPage.page.items.count,
                    cacheAge: cachedPage.age
                )
            )
        }

        adapter.performUpdates(animated: false)
        let startedAt = Date()
        let generation = currentGeneration

        initialLoadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await feedRepository.fetchFeed(tabType: tabType, cursor: nil, pageSize: pageSize)
                networkExperienceEvaluator.reportRequestSucceeded()
                await MainActor.run {
                    guard generation == self.currentGeneration else {
                        FeedMetricsRecorder.shared.record(
                            .requestDropped(requestID: page.requestID, reason: "stale_initial_response")
                        )
                        return
                    }
                    self.inFlightInitialRequestID = page.requestID
                    self.items = page.items
                    self.nextCursor = page.nextCursor
                    self.hasMore = page.hasMore
                    self.loadingState = .idle
                    self.updateEmptyStateText()
                    self.adapter.performUpdates(animated: false)
                    self.updatePrefetchWindow()
                    self.updateAutoPlaybackIfNeeded()
                    self.updateImpressionTracking()
                    self.bootstrapCache.saveFirstPage(tabType: self.tabType, page: page)
                    self.networkExperienceEvaluator.reportCacheAvailability(hasUsableCache: true)
                    FeedMetricsRecorder.shared.record(
                        .firstPageLoaded(
                            duration: Date().timeIntervalSince(startedAt),
                            itemCount: page.items.count,
                            requestID: page.requestID
                        )
                    )
                }
            } catch {
                networkExperienceEvaluator.reportRequestFailed(error: error)
                await MainActor.run {
                    guard generation == self.currentGeneration else { return }
                    self.items = []
                    self.nextCursor = nil
                    self.hasMore = false
                    self.loadingState = .error(error.localizedDescription)
                    self.updateEmptyStateText()
                    self.adapter.performUpdates(animated: false)
                    self.imagePipeline.stopPrefetching(urls: Array(self.prefetchedCoverURLs))
                    self.prefetchedCoverURLs.removeAll()
                    self.playbackCoordinator.stopActivePlayback()
                    FeedMetricsRecorder.shared.record(
                        .requestDropped(
                            requestID: self.inFlightInitialRequestID ?? "unknown",
                            reason: "initial_failed:\(error.localizedDescription)"
                        )
                    )
                }
            }
        }
    }

    private func refreshFeed() {
        initialLoadTask?.cancel()
        currentGeneration += 1
        let generation = currentGeneration
        loadingState = .refreshing
        requestedLoadMoreCursor = nil
        inFlightLoadMoreRequestID = nil
        let startedAt = Date()

        initialLoadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await feedRepository.fetchFeed(tabType: tabType, cursor: nil, pageSize: pageSize)
                networkExperienceEvaluator.reportRequestSucceeded()
                await MainActor.run {
                    guard generation == self.currentGeneration else {
                        FeedMetricsRecorder.shared.record(
                            .requestDropped(requestID: page.requestID, reason: "stale_refresh_response")
                        )
                        return
                    }
                    self.inFlightInitialRequestID = page.requestID
                    self.items = page.items
                    self.nextCursor = page.nextCursor
                    self.hasMore = page.hasMore
                    self.loadingState = .idle
                    self.refreshControl.endRefreshing()
                    self.updateEmptyStateText()
                    self.adapter.performUpdates(animated: false)
                    self.updatePrefetchWindow()
                    self.updateAutoPlaybackIfNeeded()
                    self.updateImpressionTracking()
                    self.bootstrapCache.saveFirstPage(tabType: self.tabType, page: page)
                    self.networkExperienceEvaluator.reportCacheAvailability(hasUsableCache: true)
                    FeedMetricsRecorder.shared.record(
                        .firstPageLoaded(
                            duration: Date().timeIntervalSince(startedAt),
                            itemCount: page.items.count,
                            requestID: page.requestID
                        )
                    )
                }
            } catch {
                networkExperienceEvaluator.reportRequestFailed(error: error)
                await MainActor.run {
                    guard generation == self.currentGeneration else { return }
                    self.loadingState = self.items.isEmpty ? .error(error.localizedDescription) : .idle
                    self.refreshControl.endRefreshing()
                    self.updateEmptyStateText()
                    FeedMetricsRecorder.shared.record(
                        .requestDropped(
                            requestID: self.inFlightInitialRequestID ?? "unknown",
                            reason: "refresh_failed:\(error.localizedDescription)"
                        )
                    )
                }
            }
        }
    }

    private func loadMoreIfNeeded() {
        guard hasMore else { return }
        if case .loadingMore = loadingState {
            return
        }
        guard let cursor = nextCursor else { return }
        guard requestedLoadMoreCursor != cursor else { return }

        requestedLoadMoreCursor = cursor
        loadingState = .loadingMore
        footerLoadingLabel.isHidden = false
        let startedAt = Date()

        loadMoreTask = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await feedRepository.fetchFeed(tabType: tabType, cursor: cursor, pageSize: pageSize)
                networkExperienceEvaluator.reportRequestSucceeded()
                await MainActor.run {
                    guard self.requestedLoadMoreCursor == cursor else {
                        FeedMetricsRecorder.shared.record(
                            .requestDropped(requestID: page.requestID, reason: "stale_load_more_cursor")
                        )
                        return
                    }
                    self.inFlightLoadMoreRequestID = page.requestID
                    self.items.append(contentsOf: page.items)
                    self.nextCursor = page.nextCursor
                    self.hasMore = page.hasMore
                    self.loadingState = .idle
                    self.requestedLoadMoreCursor = nil
                    self.footerLoadingLabel.isHidden = true
                    self.updateEmptyStateText()
                    self.adapter.performUpdates(animated: false)
                    self.updatePrefetchWindow()
                    self.updateAutoPlaybackIfNeeded()
                    self.updateImpressionTracking()
                    FeedMetricsRecorder.shared.record(
                        .loadMoreCompleted(
                            duration: Date().timeIntervalSince(startedAt),
                            itemCount: page.items.count,
                            requestID: page.requestID
                        )
                    )
                }
            } catch {
                networkExperienceEvaluator.reportRequestFailed(error: error)
                await MainActor.run {
                    guard self.requestedLoadMoreCursor == cursor else { return }
                    self.loadingState = .idle
                    self.requestedLoadMoreCursor = nil
                    self.footerLoadingLabel.isHidden = true
                    self.updateEmptyStateText()
                    FeedMetricsRecorder.shared.record(
                        .requestDropped(
                            requestID: self.inFlightLoadMoreRequestID ?? "unknown",
                            reason: "load_more_failed:\(error.localizedDescription)"
                        )
                    )
                }
            }
        }
    }

    private func updateEmptyStateText() {
        switch loadingState {
        case .idle:
            emptyStateLabel.text = "No feed yet."
        case .loadingInitial:
            emptyStateLabel.text = "Loading feed..."
        case .loadingMore:
            emptyStateLabel.text = items.isEmpty ? "Loading feed..." : nil
        case .refreshing:
            emptyStateLabel.text = items.isEmpty ? "Refreshing feed..." : nil
        case let .error(message):
            emptyStateLabel.text = "Load failed.\n\(message)"
        }
    }

    private func presentCommentSheet(for item: FeedItem) {
        let vc = CommentBottomSheetViewController(feedItem: item, commentRepository: commentRepository)
        vc.onCommentSent = { [weak self, weak item] in
            guard let self, let item else { return }
            item.commentCount += 1
            self.adapter.performUpdates(animated: true)
        }
        vc.modalPresentationStyle = .pageSheet
        if let sheet = vc.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.selectedDetentIdentifier = .medium
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 16
        }
        present(vc, animated: true)
    }

    private func handleEditAction(_ action: FeedCardEditAction, for item: FeedItem) {
        guard tabType == .myWord else { return }
        feedEditCoordinator?.handle(action: action, for: item.id)
    }

    private func handleVideoFirstFrameEvent(_ event: FeedVideoFirstFrameEvent) {
        switch event {
        case .succeeded(itemID: _):
            networkExperienceEvaluator.reportVideoFirstFrame(succeeded: true)
        case .failed(itemID: _, reason: _):
            networkExperienceEvaluator.reportVideoFirstFrame(succeeded: false)
        }
    }

    private func applyRenderedArtifactIfNeeded(for itemID: String, state: FeedCardEditOverlayState) {
        guard let renderedURL = state.renderedArtifactURL else { return }
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return }

        let original = items[index]
        let updatedMedia = FeedMediaResource(
            coverURL: original.media.coverURL,
            playURL: renderedURL,
            width: original.media.width,
            height: original.media.height,
            duration: original.media.duration,
            bitrate: original.media.bitrate,
            mimeType: original.media.mimeType
        )
        items[index] = FeedItem(
            id: original.id,
            authorName: original.authorName,
            title: original.title,
            media: updatedMedia,
            mediaType: original.mediaType,
            isPicked: original.isPicked,
            isLiked: original.isLiked,
            likeCount: original.likeCount,
            commentCount: original.commentCount
        )
    }

    private func reloadFeedItemSection(itemID: String) {
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return }
        adapter.reloadObjects([items[index]])
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let triggerThreshold: CGFloat = 320
        let distanceToBottom = scrollView.contentSize.height - (scrollView.contentOffset.y + scrollView.bounds.height)
        if distanceToBottom <= triggerThreshold {
            loadMoreIfNeeded()
        }
        updatePrefetchWindow()
        updateAutoPlaybackIfNeeded()
        updateImpressionTracking()
    }

    private func updatePrefetchWindow() {
        guard !items.isEmpty else {
            imagePipeline.stopPrefetching(urls: Array(prefetchedCoverURLs))
            prefetchedCoverURLs.removeAll()
            return
        }

        let visibleSections = collectionView.indexPathsForVisibleItems.map(\.section)
        let maxVisibleIndex = visibleSections.max() ?? 0
        let prefetchStart = min(maxVisibleIndex + 1, items.count)
        let prefetchWindowSize = effectivePrefetchWindowSize
        let prefetchEnd = min(prefetchStart + prefetchWindowSize, items.count)
        guard prefetchStart < prefetchEnd else {
            imagePipeline.stopPrefetching(urls: Array(prefetchedCoverURLs))
            prefetchedCoverURLs.removeAll()
            return
        }

        let nextWindowURLs = Set(items[prefetchStart..<prefetchEnd].compactMap { $0.media.coverURL })
        let urlsToStart = nextWindowURLs.subtracting(prefetchedCoverURLs)
        let urlsToStop = prefetchedCoverURLs.subtracting(nextWindowURLs)

        imagePipeline.prefetch(urls: Array(urlsToStart))
        imagePipeline.stopPrefetching(urls: Array(urlsToStop))
        prefetchedCoverURLs = nextWindowURLs
    }

    private var isWeakNetworkDegradationActive: Bool {
        FeedRuntimeFlags.enableWeakNetworkDegradation && networkExperienceSnapshot.state != .healthy
    }

    private var effectivePrefetchWindowSize: Int {
        guard isWeakNetworkDegradationActive else {
            return FeedRuntimeFlags.normalPrefetchWindowSize
        }
        switch networkExperienceSnapshot.state {
        case .healthy:
            return FeedRuntimeFlags.normalPrefetchWindowSize
        case .weakConnection, .serviceRateLimited, .mediaDegraded:
            return FeedRuntimeFlags.weakNetworkPrefetchWindowSize
        case .serviceUnavailable, .offlineWithCache, .offlineNoCache:
            return 0
        }
    }

    private var shouldDisableAutoplay: Bool {
        guard isWeakNetworkDegradationActive else {
            return false
        }
        switch networkExperienceSnapshot.state {
        case .healthy:
            return false
        case .weakConnection:
            return FeedRuntimeFlags.disableVideoAutoplayOnWeakNetwork
        case .serviceRateLimited, .serviceUnavailable, .mediaDegraded, .offlineWithCache, .offlineNoCache:
            return true
        }
    }

    private func updateImpressionTracking() {
        guard isViewLoaded else { return }
        let tabName = tabType.title.lowercased()
        var visibleItems: [FeedImpressionTracker.VisibleItem] = []
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard indexPath.section < items.count else { continue }
            let item = items[indexPath.section]
            guard let cell = collectionView.cellForItem(at: indexPath) else { continue }
            let ratio = Double(visibleRatio(for: cell))
            visibleItems.append(
                FeedImpressionTracker.VisibleItem(
                    itemID: item.id,
                    tab: tabName,
                    position: indexPath.section,
                    ratio: ratio
                )
            )
        }
        impressionTracker.update(visibleItems: visibleItems)
    }

    private func updateAutoPlaybackIfNeeded() {
        if shouldDisableAutoplay {
            playbackCoordinator.stopActivePlayback()
            return
        }

        var candidate: (itemID: String, ratio: CGFloat)?
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard indexPath.section < items.count else { continue }
            let item = items[indexPath.section]
            guard item.mediaType == .video else { continue }
            guard let cell = collectionView.cellForItem(at: indexPath) else { continue }
            let ratio = visibleRatio(for: cell)
            if let current = candidate {
                if ratio > current.ratio {
                    candidate = (item.id, ratio)
                }
            } else {
                candidate = (item.id, ratio)
            }
        }

        guard let candidate else {
            playbackCoordinator.stopActivePlayback()
            return
        }

        if candidate.ratio >= autoplayVisibleRatioThreshold {
            playbackCoordinator.activatePlayback(for: candidate.itemID)
        } else {
            playbackCoordinator.stopActivePlayback()
        }
    }

    private func visibleRatio(for cell: UICollectionViewCell) -> CGFloat {
        let cellFrame = cell.convert(cell.bounds, to: collectionView)
        let intersection = collectionView.bounds.intersection(cellFrame)
        guard !intersection.isNull, !intersection.isEmpty else {
            return 0
        }
        let cellArea = max(cellFrame.width * cellFrame.height, 1)
        let visibleArea = intersection.width * intersection.height
        return min(max(visibleArea / cellArea, 0), 1)
    }
}

private extension FeedListViewController {
    enum LoadingState {
        case idle
        case loadingInitial
        case loadingMore
        case refreshing
        case error(String)
    }
}
