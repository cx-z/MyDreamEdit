import UIKit

final class PhoneOTPViewController: AuthBaseViewController {
    private let phoneField = UITextField()
    private let sendCodeButton = CountdownButton(type: .system)
    private let codeField = UITextField()
    private let submitButton = UIButton(type: .system)
    private let hintLabel = UILabel()

    private var verificationID: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Phone"
        configureViews()
    }

    private func configureViews() {
        phoneField.placeholder = "Phone (e.g. +14155552671)"
        phoneField.keyboardType = .phonePad
        phoneField.borderStyle = .roundedRect
        phoneField.autocorrectionType = .no
        phoneField.addTarget(self, action: #selector(phoneChanged), for: .editingChanged)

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

        hintLabel.text = "Demo: any phone works. The code is always 123456."
        hintLabel.font = .systemFont(ofSize: 12)
        hintLabel.textColor = .tertiaryLabel
        hintLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [
            phoneField, sendCodeButton, codeField, submitButton, hintLabel
        ])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 30),
            phoneField.heightAnchor.constraint(equalToConstant: 44),
            codeField.heightAnchor.constraint(equalToConstant: 44),
            sendCodeButton.heightAnchor.constraint(equalToConstant: 44),
            submitButton.heightAnchor.constraint(equalToConstant: 50)
        ])
    }

    @objc private func phoneChanged() {
        let phone = PhoneValidator.normalize(phoneField.text ?? "")
        sendCodeButton.isEnabled = PhoneValidator.isValidE164Like(phone)
    }

    @objc private func codeChanged() {
        submitButton.isEnabled = verificationID != nil
            && VerificationCodeValidator.isValid(codeField.text ?? "")
    }

    @objc private func handleSendCode() {
        let phone = phoneField.text ?? ""
        Task { [weak self] in
            guard let self else { return }
            self.showLoading()
            do {
                let vid = try await self.repository.sendPhoneVerificationCode(phone: phone)
                self.verificationID = vid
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
        guard let vid = verificationID else { return }
        let code = codeField.text ?? ""
        Task { [weak self] in
            guard let self else { return }
            self.showLoading()
            await self.repository.loginWithPhoneOTP(verificationID: vid, code: code)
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
