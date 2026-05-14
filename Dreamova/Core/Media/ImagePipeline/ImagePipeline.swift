import Foundation
import UIKit
import Nuke

typealias FeedImageLoadResult = Result<UIImage, Error>

enum ImageRequestPriority {
    case low
    case normal
    case high
}

protocol ImageTaskType {
    func cancel()
}

protocol ImagePipelineType: AnyObject {
    @discardableResult
    func loadImage(
        from url: URL,
        priority: ImageRequestPriority,
        completion: @escaping (FeedImageLoadResult) -> Void
    ) -> ImageTaskType

    func prefetch(urls: [URL])
    func stopPrefetching(urls: [URL])
}

final class ImagePipeline: ImagePipelineType {
    static let shared = ImagePipeline()

    private let pipeline: Nuke.ImagePipeline
    private let lock = NSLock()
    private var prefetchTasks: [URL: Nuke.ImageTask] = [:]
    private let maxConcurrentPrefetchTasks = 4

    init(pipeline: Nuke.ImagePipeline = ImagePipeline.makePipeline()) {
        self.pipeline = pipeline
    }

    @discardableResult
    func loadImage(
        from url: URL,
        priority: ImageRequestPriority,
        completion: @escaping (FeedImageLoadResult) -> Void
    ) -> ImageTaskType {
        var request = Nuke.ImageRequest(url: url)
        request.priority = priority.asNukePriority

        let task = pipeline.loadImage(with: request) { result in
            switch result {
            case let .success(response):
                completion(.success(response.image))
            case let .failure(error):
                completion(.failure(error))
            }
        }
        return NukeImageTaskAdapter(task: task)
    }

    func prefetch(urls: [URL]) {
        for url in deduplicated(urls: urls) {
            lock.lock()
            let alreadyPrefetching = prefetchTasks[url] != nil
            let hasCapacity = prefetchTasks.count < maxConcurrentPrefetchTasks
            lock.unlock()
            if alreadyPrefetching || !hasCapacity {
                continue
            }

            var request = Nuke.ImageRequest(url: url)
            request.priority = Nuke.ImageRequest.Priority.low
            let task = pipeline.loadImage(with: request) { [weak self] _ in
                self?.removePrefetchTask(for: url)
            }

            lock.lock()
            prefetchTasks[url] = task
            lock.unlock()
        }
    }

    func stopPrefetching(urls: [URL]) {
        for url in urls {
            lock.lock()
            let task = prefetchTasks.removeValue(forKey: url)
            lock.unlock()
            task?.cancel()
        }
    }

    private func removePrefetchTask(for url: URL) {
        lock.lock()
        prefetchTasks.removeValue(forKey: url)
        lock.unlock()
    }

    private func deduplicated(urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        var output: [URL] = []
        for url in urls where !seen.contains(url) {
            seen.insert(url)
            output.append(url)
        }
        return output
    }

    private static func makePipeline() -> Nuke.ImagePipeline {
        var configuration = Nuke.ImagePipeline.Configuration()
        configuration.imageCache = Nuke.ImageCache()
        configuration.dataCache = try? Nuke.DataCache(name: "app.baifenmao.com.Dreamova.feed-media")
        return Nuke.ImagePipeline(configuration: configuration)
    }
}

private struct NukeImageTaskAdapter: ImageTaskType {
    let task: Nuke.ImageTask

    func cancel() {
        task.cancel()
    }
}

private extension ImageRequestPriority {
    var asNukePriority: Nuke.ImageRequest.Priority {
        switch self {
        case .low:
            return .low
        case .normal:
            return .normal
        case .high:
            return .high
        }
    }
}
