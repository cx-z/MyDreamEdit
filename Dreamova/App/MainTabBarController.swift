import UIKit

final class MainTabBarController: UITabBarController {
    private let dependencyContainer: AppDependencyContainer

    init(dependencyContainer: AppDependencyContainer) {
        self.dependencyContainer = dependencyContainer
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViewControllers()
    }

    private func setupViewControllers() {
        let feedVC = FeedContainerViewController(
            feedRepository: dependencyContainer.makeFeedRepository(),
            commentRepository: dependencyContainer.makeCommentRepository(),
            feedEditRepository: dependencyContainer.makeFeedEditRepository()
        )
        let feedNav = UINavigationController(rootViewController: feedVC)
        feedNav.tabBarItem = UITabBarItem(
            title: "Feed",
            image: UIImage(systemName: "house"),
            selectedImage: UIImage(systemName: "house.fill")
        )

        let profileVC = ProfileViewController(
            authRepository: dependencyContainer.makeAuthRepository()
        )
        let profileNav = UINavigationController(rootViewController: profileVC)
        profileNav.tabBarItem = UITabBarItem(
            title: "Profile",
            image: UIImage(systemName: "person"),
            selectedImage: UIImage(systemName: "person.fill")
        )

        viewControllers = [feedNav, profileNav]
    }
}
