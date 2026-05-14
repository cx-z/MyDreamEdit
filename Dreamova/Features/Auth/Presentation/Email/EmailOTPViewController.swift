import UIKit

final class EmailOTPViewController: AuthBaseViewController {
    private let emailField = UITextField()
    private let sendCodeButton = CountdownButton(type: .system)
    private let codeField = UITextField()
    private let submitButton = UIButton(type: .system)
    private let hintLabel = UILabel()

    private var codeSentForEmail: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Email"
        configureViews()
    }

    private func configureViews() {
        emailField.placeholder = "Email"
        emailField.keyboardType = .emailAddress
        emailField.autocapitalizationType = .none
        emailField.autocorrectionType = .no
        emailField.borderStyle = .roundedRect
        emailField.addTarget(self, action: #selector(emailChanged), for: .editingChanged)

        sendCodeButton.setDefaultTitle("Send Code")
        var sendConfig = UIButton.Configuration.tinted()
        sendConfig.title = "Send Code"
        sendConfig.cornerStyle = .large
        sendCodeButton.configuration = sendConfig
        sendCodeButton.isEnabled = false
        sendCodeButton.addTarget(self, action: #selector(handleSendCode), for: .touchUpInside)

        codeField.placeholder = "6-digit code"
        codeField.keyboardType = .numberPad
        codeField.borderStyle = .roundedRect
        codeField.isEnabled = false
        codeField.addTarget(self, action: #selector(codeChanged), for: .editingChanged)

        var submitConfig = UIButton.Configuration.filled()
        submitConfig.title = "Continue"
        submitConfig.cornerStyle = .large
        submitButton.configuration = submitConfig
        submitButton.isEnabled = false
        submitButton.addTarget(self, action: #selector(handleSubmit), for: .touchUpInside)

        hintLabel.text = "Demo: any email works. The code is always 123456."
        hintLabel.font = .systemFont(ofSize: 12)
        hintLabel.textColor = .tertiaryLabel
        hintLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [
            emailField, sendCodeButton, codeField, submitButton, hintLabel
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
            codeField.heightAnchor.constraint(equalToConstant: 44),
            sendCodeButton.heightAnchor.constraint(equalToConstant: 44),
            submitButton.heightAnchor.constraint(equalToConstant: 50)
        ])
    }

    @objc private func emailChanged() {
        let email = (emailField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        sendCodeButton.isEnabled = EmailValidator.isValid(email)
    }

    @objc private func codeChanged() {
        submitButton.isEnabled = codeSentForEmail != nil
            && VerificationCodeValidator.isValid(codeField.text ?? "")
    }

    @objc private func handleSendCode() {
        let email = (emailField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        Task { [weak self] in
            guard let self else { return }
            self.showLoading()
            do {
                try await self.repository.sendEmailVerificationCode(email: email)
                self.codeSentForEmail = email
                self.codeField.isEnabled = true
                self.codeField.becomeFirstResponder()
                self.sendCodeButton.startCountdown(seconds: 60)
            } catch {
                self.showError(AuthError.map(error))
            }
            self.hideLoading()
        }
    }

    @objc private func handleSubmit() {
        guard let email = codeSentForEmail else { return }
        let code = codeField.text ?? ""
        Task { [weak self] in
            guard let self else { return }
            self.showLoading()
            await self.repository.loginWithEmailOTP(email: email, code: code)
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
