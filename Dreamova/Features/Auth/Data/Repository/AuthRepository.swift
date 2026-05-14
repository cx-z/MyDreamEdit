import Foundation

final class AuthRepository: AuthRepositoryType {
    private let firebase: FirebaseAuthServiceType
    private let exchange: AuthTokenExchangeAPIType
    private let emailBroker: AuthOTPBrokerAPIType
    private let secureStore: AuthSecureStoreType
    private let metrics: AuthMetricsRecorderType

    private(set) var currentState: AuthState = .signedOut
    private(set) var currentSession: AppSession?

    init(
        firebase: FirebaseAuthServiceType,
        exchange: AuthTokenExchangeAPIType,
        emailBroker: AuthOTPBrokerAPIType,
        secureStore: AuthSecureStoreType,
        metrics: AuthMetricsRecorderType
    ) {
        self.firebase = firebase
        self.exchange = exchange
        self.emailBroker = emailBroker
        self.secureStore = secureStore
        self.metrics = metrics
    }

    // MARK: - Session Restore

    func restoreSessionIfAvailable() async {
        guard let session = try? secureStore.loadSession(), !session.isExpired else { return }
        currentSession = session
        let ageDays: Int
        if let issuedAt = session.issuedAt {
            ageDays = max(0, Int(Date().timeIntervalSince(issuedAt) / 86_400))
        } else {
            ageDays = 0
        }
        metrics.log(.authSessionRestored(ageDays: ageDays))
        transition(to: .sessionReady(session: session))
    }

    // MARK: - Apple

    func loginWithApple() async {
        let startedAt = Date()
        transition(to: .authenticating(provider: .apple))
        metrics.log(.authStart(method: .apple))
        do {
            let result = try await firebase.signInWithApple()
            try await finalize(uid: result.uid, method: .apple, startedAt: startedAt)
        } catch let staged as StagedAuthFailure {
            handleFailure(method: .apple, stage: staged.stage, error: staged.underlying)
        } catch {
            // Apple Sign-In sheet / native provider step
            handleFailure(method: .apple, stage: .provider, error: error)
        }
    }

    // MARK: - Phone OTP

    func sendPhoneVerificationCode(phone: String) async throws -> String {
        metrics.log(.authSendCodeRequested(method: .phoneOTP))
        let normalized = PhoneValidator.normalize(phone)
        guard PhoneValidator.isValidE164Like(normalized) else {
            let error = AuthError.invalidInput(reason: "Invalid phone number format.")
            metrics.log(.authSendCodeFailed(method: .phoneOTP, reasonCode: error.code))
            throw error
        }
        do {
            let verificationID = try await firebase.sendPhoneVerificationCode(phone: normalized)
            metrics.log(.authSendCodeSucceeded(method: .phoneOTP))
            return verificationID
        } catch {
            let mapped = AuthError.map(error)
            metrics.log(.authSendCodeFailed(method: .phoneOTP, reasonCode: mapped.code))
            throw error
        }
    }

    func loginWithPhoneOTP(verificationID: String, code: String) async {
        let startedAt = Date()
        transition(to: .authenticating(provider: .phoneOTP))
        metrics.log(.authStart(method: .phoneOTP))
        do {
            guard VerificationCodeValidator.isValid(code) else {
                throw AuthError.invalidInput(reason: "Verification code must be 6 digits.")
            }
            let result: FirebaseAuthResult
            do {
                result = try await firebase.verifyPhoneCode(
                    verificationID: verificationID,
                    code: code
                )
            } catch {
                let mapped = AuthError.map(error)
                if mapped == .verificationCodeInvalid {
                    metrics.log(.authVerifyCodeFailed(method: .phoneOTP, reasonCode: mapped.code))
                }
                throw StagedAuthFailure(stage: .firebase, underlying: mapped)
            }
            try await finalize(uid: result.uid, method: .phoneOTP, startedAt: startedAt)
        } catch let staged as StagedAuthFailure {
            handleFailure(method: .phoneOTP, stage: staged.stage, error: staged.underlying)
        } catch {
            handleFailure(method: .phoneOTP, stage: .firebase, error: error)
        }
    }

    // MARK: - Email OTP

    func sendEmailVerificationCode(email: String) async throws {
        metrics.log(.authSendCodeRequested(method: .emailOTP))
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard EmailValidator.isValid(trimmed) else {
            let error = AuthError.invalidInput(reason: "Invalid email address.")
            metrics.log(.authSendCodeFailed(method: .emailOTP, reasonCode: error.code))
            throw error
        }
        do {
            try await emailBroker.sendEmailOTP(email: trimmed)
            metrics.log(.authSendCodeSucceeded(method: .emailOTP))
        } catch {
            let mapped = AuthError.map(error)
            metrics.log(.authSendCodeFailed(method: .emailOTP, reasonCode: mapped.code))
            throw error
        }
    }

    func loginWithEmailOTP(email: String, code: String) async {
        let startedAt = Date()
        transition(to: .authenticating(provider: .emailOTP))
        metrics.log(.authStart(method: .emailOTP))
        do {
            let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
            guard EmailValidator.isValid(trimmed) else {
                throw AuthError.invalidInput(reason: "Invalid email address.")
            }
            guard VerificationCodeValidator.isValid(code) else {
                throw AuthError.invalidInput(reason: "Verification code must be 6 digits.")
            }
            let customToken: String
            do {
                customToken = try await emailBroker.verifyEmailOTPAndIssueCustomToken(
                    email: trimmed,
                    code: code
                )
            } catch {
                let mapped = AuthError.map(error)
                if mapped == .verificationCodeInvalid {
                    metrics.log(.authVerifyCodeFailed(method: .emailOTP, reasonCode: mapped.code))
                }
                throw StagedAuthFailure(stage: .provider, underlying: mapped)
            }
            let result: FirebaseAuthResult
            do {
                result = try await firebase.signInWithCustomToken(customToken)
            } catch {
                throw StagedAuthFailure(stage: .firebase, underlying: AuthError.map(error))
            }
            try await finalize(uid: result.uid, method: .emailOTP, startedAt: startedAt)
        } catch let staged as StagedAuthFailure {
            handleFailure(method: .emailOTP, stage: staged.stage, error: staged.underlying)
        } catch {
            handleFailure(method: .emailOTP, stage: .firebase, error: error)
        }
    }

    // MARK: - Password

    func loginWithPassword(email: String, password: String) async {
        let startedAt = Date()
        transition(to: .authenticating(provider: .password))
        metrics.log(.authStart(method: .password))
        do {
            let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
            guard EmailValidator.isValid(trimmed) else {
                throw AuthError.invalidInput(reason: "Invalid email address.")
            }
            guard PasswordValidator.isAcceptable(password) else {
                throw AuthError.invalidInput(
                    reason: "Password must be at least \(PasswordValidator.minimumLength) characters."
                )
            }
            let result: FirebaseAuthResult
            do {
                result = try await firebase.signInWithPassword(email: trimmed, password: password)
            } catch {
                throw StagedAuthFailure(stage: .firebase, underlying: AuthError.map(error))
            }
            try await finalize(uid: result.uid, method: .password, startedAt: startedAt)
        } catch let staged as StagedAuthFailure {
            handleFailure(method: .password, stage: staged.stage, error: staged.underlying)
        } catch {
            handleFailure(method: .password, stage: .firebase, error: error)
        }
    }

    // MARK: - Logout

    func logout() async {
        try? secureStore.clearSession()
        try? firebase.signOut()
        currentSession = nil
        metrics.log(.authLogout(trigger: .user))
        transition(to: .signedOut)
    }

    // MARK: - Shared finalize

    private func finalize(uid: String, method: AuthProvider, startedAt: Date) async throws {
        transition(to: .firebaseAuthed(uid: uid))
        transition(to: .sessionExchanging(uid: uid))

        let idToken: String
        do {
            idToken = try await firebase.currentIDToken(forceRefresh: true)
        } catch {
            throw StagedAuthFailure(stage: .firebase, underlying: AuthError.map(error))
        }

        let session: AppSession
        do {
            session = try await exchange.exchange(
                firebaseUID: uid,
                firebaseIDToken: idToken,
                method: method
            )
        } catch {
            throw StagedAuthFailure(stage: .exchange, underlying: AuthError.map(error))
        }

        try secureStore.save(session: session)
        currentSession = session
        let durationMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        metrics.log(.authSuccess(method: method, isNew: session.isNewUser, durationMs: durationMs))
        transition(to: .sessionReady(session: session))
    }

    private func handleFailure(method: AuthProvider, stage: AuthFailureStage, error: Error) {
        let mapped = AuthError.map(error)
        metrics.log(.authFail(method: method, reasonCode: mapped.code, stage: stage))
        metrics.recordNonFatal(error: mapped)
        currentSession = nil
        transition(to: .failed(mapped, recoverable: mapped.isRecoverable))
    }

    private func transition(to newState: AuthState) {
        currentState = newState
        let userInfo: [AnyHashable: Any] = [AuthNotificationKey.state: newState]
        DispatchQueue.main.async { [weak self] in
            NotificationCenter.default.post(
                name: .authStateDidChange,
                object: self,
                userInfo: userInfo
            )
        }
    }
}

/// Thrown by the steps inside `finalize` (and by the verify-step blocks in
/// `loginWith*`) to carry the `stage` upward so the single top-level
/// `handleFailure` can attribute the failure correctly.
private struct StagedAuthFailure: Error {
    let stage: AuthFailureStage
    let underlying: Error
}
