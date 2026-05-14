import UIKit

final class ProfileViewController: UIViewController {
    private let authRepository: AuthRepositoryType

    private let stack = UIStackView()
    private let statusLabel = UILabel()
    private let userInfoLabel = UILabel()
    private let primaryButton = UIButton(type: .system)

    private var authObserver: NSObjectProtocol?

    init(authRepository: AuthRepositoryType) {
        self.authRepository = authRepository
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let authObserver {
            NotificationCenter.default.removeObserver(authObserver)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "Profile"
        configureViews()
        observeAuthState()
        refresh(with: authRepository.currentState)
    }

    private func configureViews() {
        statusLabel.font = .systemFont(ofSize: 22, weight: .semibold)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        userInfoLabel.font = .systemFont(ofSize: 13)
        userInfoLabel.textColor = .secondaryLabel
        userInfoLabel.textAlignment = .center
        userInfoLabel.numberOfLines = 0

        var config = UIButton.Configuration.filled()
        config.title = "Sign in"
        config.cornerStyle = .large
        primaryButton.configuration = config
        primaryButton.addTarget(self, action: #selector(handlePrimaryTap), for: .touchUpInside)

        stack.axis = .vertical
        stack.spacing = 16
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(statusLabel)
        stack.addArrangedSubview(userInfoLabel)
        stack.addArrangedSubview(primaryButton)
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            primaryButton.heightAnchor.constraint(equalToConstant: 50)
        ])
    }

    private func observeAuthState() {
        authObserver = NotificationCenter.default.addObserver(
            forName: .authStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let state = notification.userInfo?[AuthNotificationKey.state] as? AuthState else {
                return
            }
            self?.refresh(with: state)
        }
    }

    private func refresh(with state: AuthState) {
        switch state {
        case .sessionReady(let session):
            statusLabel.text = "Signed in"
            userInfoLabel.text = sessionDescription(for: session)
            updatePrimaryButton(title: "Sign out", style: .gray)
        case .signedOut, .failed:
            statusLabel.text = "You are browsing as a guest"
            userInfoLabel.text = "Sign in to sync your activity across devices."
            updatePrimaryButton(title: "Sign in", style: .filled)
        case .authenticating, .firebaseAuthed, .sessionExchanging:
            statusLabel.text = "Signing in..."
            userInfoLabel.text = nil
            updatePrimaryButton(title: "Signing in...", style: .filled, enabled: false)
        }
    }

    private enum ButtonStyle {
        case filled, gray
    }

    private func updatePrimaryButton(title: String, style: ButtonStyle, enabled: Bool = true) {
        var config: UIButton.Configuration = {
            switch style {
            case .filled: return .filled()
            case .gray: return .gray()
            }
        }()
        config.title = title
        config.cornerStyle = .large
        primaryButton.configuration = config
        primaryButton.isEnabled = enabled
    }

    private func sessionDescription(for session: AppSession) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return """
        user id: \(session.userID)
        firebase uid: \(session.firebaseUID)
        method: \(session.primaryMethod.displayName)
        expires: \(formatter.string(from: session.expiresAt))
        """
    }

    @objc private func handlePrimaryTap() {
        switch authRepository.currentState {
        case .sessionReady:
            Task { [weak self] in await self?.authRepository.logout() }
        default:
            presentLogin()
        }
    }

    private func presentLogin() {
        let nav = LoginViewController.makeNavigationController(repository: authRepository)
        present(nav, animated: true)
    }
}
