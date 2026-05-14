import UIKit

final class PasswordLoginViewController: AuthBaseViewController {
    private let emailField = UITextField()
    private let passwordField = UITextField()
    private let submitButton = UIButton(type: .system)
    private let hintLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Password"
        configureViews()
    }

    private func configureViews() {
        emailField.placeholder = "Email"
        emailField.keyboardType = .emailAddress
        emailField.autocapitalizationType = .none
        emailField.autocorrectionType = .no
        emailField.borderStyle = .roundedRect
        emailField.addTarget(self, action: #selector(formChanged), for: .editingChanged)

        passwordField.placeholder = "Password"
        passwordField.isSecureTextEntry = true
        passwordField.borderStyle = .roundedRect
        passwordField.autocorrectionType = .no
        passwordField.autocapitalizationType = .none
        passwordField.addTarget(self, action: #selector(formChanged), for: .editingChanged)

        var submitConfig = UIButton.Configuration.filled()
        submitConfig.title = "Sign in"
        submitConfig.cornerStyle = .large
        submitButton.configuration = submitConfig
        submitButton.isEnabled = false
        submitButton.addTarget(self, action: #selector(handleSubmit), for: .touchUpInside)

        hintLabel.text = "Demo: password must be 6+ chars. Use \"wrong\" to trigger a failure."
        hintLabel.font = .systemFont(ofSize: 12)
        hintLabel.textColor = .tertiaryLabel
        hintLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [
            emailField, passwordField, submitButton, hintLabel
        ])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 30),
            emailField.heightAnchor.constraint(equalToConstant: 44),
            passwordField.heightAnchor.constraint(equalToConstant: 44),
            submitButton.heightAnchor.constraint(equalToConstant: 50)
        ])
    }

    @objc private func formChanged() {
        let email = (emailField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordField.text ?? ""
        submitButton.isEnabled = EmailValidator.isValid(email)
            && PasswordValidator.isAcceptable(password)
    }

    @objc private func handleSubmit() {
        let email = (emailField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordField.text ?? ""
        Task { [weak self] in
            guard let self else { return }
            self.showLoading()
            await self.repository.loginWithPassword(email: email, password: password)
            self.hideLoading()
            switch self.repository.currentState {
            case .sessionReady:
                self.dismissLoginFlow()
            case let .failed(error, _):
                self.showError(error)
            default:
                break
            }
        }
    }
}
