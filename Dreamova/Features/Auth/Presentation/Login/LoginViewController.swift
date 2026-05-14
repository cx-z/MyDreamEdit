import UIKit

final class LoginViewController: AuthBaseViewController, AnalyticsScreenTrackable {
    var analyticsScreenName: String { "auth_login" }

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let appleButton = UIButton(type: .system)
    private let phoneButton = UIButton(type: .system)
    private let emailButton = UIButton(type: .system)
    private let passwordButton = UIButton(type: .system)
    private let demoHintLabel = UILabel()

    static func makeNavigationController(
        repository: AuthRepositoryType,
        metrics: AuthMetricsRecorderType = AuthMetricsRecorder.shared
    ) -> UINavigationController {
        let loginVC = LoginViewController(repository: repository, metrics: metrics)
        let nav = UINavigationController(rootViewController: loginVC)
        nav.modalPresentationStyle = .fullScreen
        return nav
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Sign in"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close,
            target: self,
            action: #selector(handleClose)
        )
        configureViews()
        metrics.log(.authViewExposed)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        trackScreenAppear()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        trackScreenDisappear()
    }

    private func configureViews() {
        titleLabel.text = "Welcome to Dreamova"
        titleLabel.font = .systemFont(ofSize: 26, weight: .bold)
        titleLabel.textAlignment = .center

        subtitleLabel.text = "Choose how you want to continue."
        subtitleLabel.font = .systemFont(ofSize: 15)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        configureAppleButton()
        configureSecondaryButton(phoneButton, title: "Continue with Phone")
        configureSecondaryButton(emailButton, title: "Continue with Email")
        configureSecondaryButton(passwordButton, title: "Use Email & Password")

        appleButton.addTarget(self, action: #selector(handleApple), for: .touchUpInside)
        phoneButton.addTarget(self, action: #selector(handlePhone), for: .touchUpInside)
        emailButton.addTarget(self, action: #selector(handleEmail), for: .touchUpInside)
        passwordButton.addTarget(self, action: #selector(handlePassword), for: .touchUpInside)

        demoHintLabel.text = """
        Demo mode
        • Verification code is always 123456
        • Any email/phone is accepted
        • Password must be 6+ chars (use "wrong" to simulate failure)
        """
        demoHintLabel.font = .systemFont(ofSize: 12)
        demoHintLabel.textColor = .tertiaryLabel
        demoHintLabel.textAlignment = .center
        demoHintLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [
            titleLabel,
            subtitleLabel,
            appleButton,
            phoneButton,
            emailButton,
            passwordButton,
            demoHintLabel
        ])
        stack.axis = .vertical
        stack.spacing = 14
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(28, after: subtitleLabel)
        stack.setCustomSpacing(36, after: passwordButton)
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 60),
            appleButton.heightAnchor.constraint(equalToConstant: 50),
            phoneButton.heightAnchor.constraint(equalToConstant: 50),
            emailButton.heightAnchor.constraint(equalToConstant: 50),
            passwordButton.heightAnchor.constraint(equalToConstant: 50)
        ])
    }

    private func configureAppleButton() {
        var config = UIButton.Configuration.filled()
        config.title = "Continue with Apple"
        config.baseBackgroundColor = .label
        config.baseForegroundColor = .systemBackground
        config.image = UIImage(systemName: "applelogo")
        config.imagePadding = 10
        config.cornerStyle = .large
        appleButton.configuration = config
    }

    private func configureSecondaryButton(_ button: UIButton, title: String) {
        var config = UIButton.Configuration.tinted()
        config.title = title
        config.baseForegroundColor = .label
        config.cornerStyle = .large
        button.configuration = config
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }

    @objc private func handleApple() {
        metrics.log(.authMethodTapped(method: .apple))
        Task { [weak self] in await self?.runAppleLogin() }
    }

    @objc private func handlePhone() {
        metrics.log(.authMethodTapped(method: .phoneOTP))
        let vc = PhoneOTPViewController(repository: repository, metrics: metrics)
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func handleEmail() {
        metrics.log(.authMethodTapped(method: .emailOTP))
        let vc = EmailOTPViewController(repository: repository, metrics: metrics)
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func handlePassword() {
        metrics.log(.authMethodTapped(method: .password))
        let vc = PasswordLoginViewController(repository: repository, metrics: metrics)
        navigationController?.pushViewController(vc, animated: true)
    }

    private func runAppleLogin() async {
        showLoading()
        await repository.loginWithApple()
        hideLoading()
        switch repository.currentState {
        case .sessionReady:
            dismissLoginFlow()
        case let .failed(error, _):
            showError(error)
        default:
            break
        }
    }
}
