# Dreamova 接入 Firebase 技术方案（Auth + Analytics + Crashlytics）

## 1. 文档目标

本方案面向此前未使用过 Firebase 的团队成员，目标是帮助 Dreamova 在尽量低风险、可快速上线的前提下，完成以下能力建设：

1. 使用 Firebase Auth 承载登录认证能力（重点支持 Apple，兼容 Instagram 登录扩展）。
2. 使用 Firebase Analytics 建立登录漏斗与核心行为埋点。
3. 使用 Firebase Crashlytics 建立崩溃监控与定位闭环。
4. 保持 Dreamova 现有业务后端与架构边界，避免一次性重构为 Firebase 全家桶。

> 方案定位：托管认证与观测优先，业务数据与业务 API 继续由现有后端负责。

---

## 2. 为什么选这条路径

结合 Dreamova 当前阶段（原型向可上线演进）与现有架构（`App -> Features + Core`），推荐以下原则：

- **快上线**：登录与观测优先，不引入过多新后端子系统。
- **低耦合**：Firebase 仅承担认证与观测，不侵入 Feed/Comment 业务域模型。
- **可迁移**：未来若切换认证底座，仅需替换 Auth 基础设施，不影响业务域接口。
- **可度量**：用 Analytics + Crashlytics 先把“可见性”做起来，便于后续优化转化。

---

## 3. Firebase 是什么（给第一次接触的同学）

Firebase 是 Google 提供的一套 BaaS（Backend as a Service）。本方案只使用其中 3 个组件：

- **Firebase Authentication**
  - 提供用户身份认证能力（邮箱、手机号、第三方登录等）。
  - 生成 `Firebase ID Token`，可被后端校验用户身份。
- **Firebase Analytics**
  - 采集事件和用户属性，形成转化漏斗与行为分析。
- **Firebase Crashlytics**
  - 上报崩溃与非致命异常，定位问题机型、系统版本、触发路径。

本方案不首期引入 Firestore/Functions/Storage，以减少学习成本和架构耦合。

---

## 4. Dreamova 目标架构（接入后）

### 4.1 架构分层位置

遵循现有架构规则，新增登录能力建议拆分为：

- `Features/Auth/*`
  - `Domain`：认证实体、状态模型、用例协议（登录、登出、绑定）。
  - `Data`：FirebaseAuthAdapter、AuthRepository、BackendTokenVerifierClient。
  - `Presentation`：登录页控制器、登录方式组件、状态管理。
- `Core/Observability/*`
  - 在现有指标记录器旁增加 `AuthMetricsRecorder`（包装 Analytics 与 Crashlytics）。
- `App/Composition/AppDependencyContainer.swift`
  - 统一注入 Auth Repository、Metrics Recorder、Session Manager。

### 4.2 责任边界

- Firebase 负责：
  - 用户认证流程
  - ID Token 签发
  - 基础身份态保持（SDK）
- Dreamova 后端负责：
  - 业务用户主档（Profile、权限、内容关系）
  - Firebase Token 校验后的会话与业务授权
  - 第三方扩展登录（例如 Instagram Broker）与风控

---

## 5. 登录产品形态设计（首版）

### 5.1 登录入口

建议登录页主入口顺序：

1. `Continue with Apple`（iOS 首选，审核友好）
2. `Continue with Instagram`（增长导向，可后置灰度）
3. `More options`（邮箱验证码/手机号验证码/账号密码）

### 5.2 用户感知规则

- 用户不区分“注册/登录”，统一文案为“继续”。
- 第三方身份首次出现自动建档，后续直接登录。
- 若检测到同邮箱/同手机号已存在用户，进入“账号合并与绑定”流程。
- 首次登录后使用“渐进式资料补全”，避免在登录环节阻塞转化。

### 5.3 三种普通登录方式的产品形态

`More options` 建议展开为 3 个常规入口：

1. `手机号 + 验证码`
2. `邮箱 + 验证码`
3. `账号 + 密码`

产品层建议：

- `手机号 + 验证码`
  - 默认国家区号自动识别，手机号输入统一转 E.164。
  - 发送验证码后进入 60 秒倒计时，可重发。
  - 验证成功后直接进入应用，不额外弹“注册成功”。
- `邮箱 + 验证码`
  - 邮箱输入后发送一次性验证码（或魔法链接，见技术实现说明）。
  - 支持粘贴验证码、自动读取邮件深链跳转。
  - 明确展示“未收到邮件”的重发与垃圾箱提示。
- `账号 + 密码`
  - 首期建议将“账号”定义为邮箱（可最小化复杂度）。
  - 提供显示/隐藏密码、忘记密码（走邮箱或短信找回）。
  - 连续失败触发轻量风控（冷却时间或验证码挑战）。

统一交互规范：

- 所有方式成功后都进入同一后置流程：`Firebase 身份态 -> 后端 exchange -> 业务会话`
- 错误提示统一映射成可恢复动作：重试 / 换方式 / 找回账号
- 首次登录与回访登录在 UI 体验上尽量一致，减少认知负担

---

## 6. 技术方案细节

### 6.1 Firebase 项目与环境规划

至少准备 3 套环境，避免测试污染生产数据：

- `dreamova-dev`
- `dreamova-staging`
- `dreamova-prod`

每套环境都要独立配置：

- Firebase Project
- iOS App（Bundle ID）
- Apple Provider 配置
- Analytics 数据流
- Crashlytics 应用实例

配置管理原则：

- `GoogleService-Info.plist` 按环境区分，不混放。
- CI/CD 按构建环境注入对应配置。
- Bundle ID 与 Firebase App 一一对应，禁止复用。

### 6.2 iOS 客户端集成流程

这一节聚焦“客户端怎么做”，并且默认你是 UIKit 项目（Dreamova 当前形态）。

#### 6.2.1 推荐目录与模块划分（iOS）

建议新增（或等价）结构：

- `Features/Auth/Domain`
  - `AuthSession.swift`
  - `AuthProvider.swift`
  - `AuthState.swift`
  - `AuthError.swift`
- `Features/Auth/Data`
  - `FirebaseAuthService.swift`
  - `AuthRepository.swift`
  - `AuthTokenExchangeClient.swift`
  - `AuthSecureStore.swift`
- `Features/Auth/Presentation`
  - `LoginViewController.swift`
  - `LoginActionView.swift`
  - `AuthViewModel.swift`
- `Core/Observability`
  - `AuthMetricsRecorder.swift`

关键思想：把 Firebase SDK 包在 Data 层，Presentation/Domain 不直接感知 SDK 类型。

#### 6.2.2 SDK 接入（SPM）

通过 Swift Package Manager 接入 Firebase iOS SDK，最小依赖建议：

- `FirebaseCore`
- `FirebaseAuth`
- `FirebaseAnalytics`
- `FirebaseCrashlytics`

如果你后续要做邮箱链接登录，再补 `FirebaseDynamicLinks`（首期可不加）。

#### 6.2.3 多环境配置策略（Dev/Staging/Prod）

建议每个环境准备一份独立 `GoogleService-Info.plist`，例如：

- `Config/Firebase/dev/GoogleService-Info.plist`
- `Config/Firebase/staging/GoogleService-Info.plist`
- `Config/Firebase/prod/GoogleService-Info.plist`

通过 Build Phase 或 CI 在构建时拷贝为最终产物，避免手工替换。

伪代码示例：

```swift
enum AppEnv {
    case dev, staging, prod
}

struct FirebaseConfigLocator {
    static func plistPath(for env: AppEnv) -> String {
        switch env {
        case .dev: return "Config/Firebase/dev/GoogleService-Info"
        case .staging: return "Config/Firebase/staging/GoogleService-Info"
        case .prod: return "Config/Firebase/prod/GoogleService-Info"
        }
    }
}
```

#### 6.2.4 启动初始化（只做一次）

初始化建议发生在 `AppDelegate`，并通过 `AppDependencyContainer` 注入包装层。

伪代码示例：

```swift
final class FirebaseBootstrapper {
    private var configured = false

    func configureIfNeeded(env: AppEnv) {
        guard !configured else { return }
        guard let path = Bundle.main.path(
            forResource: FirebaseConfigLocator.plistPath(for: env),
            ofType: "plist"
        ),
        let options = FirebaseOptions(contentsOfFile: path) else {
            fatalError("Missing Firebase plist for env: \(env)")
        }
        FirebaseApp.configure(options: options)
        configured = true
    }
}
```

#### 6.2.5 认证状态机（客户端必须有）

不要让界面层直接读 `Auth.auth().currentUser`。建议统一状态机：

- `signedOut`
- `authenticating(provider)`
- `firebaseAuthed(firebaseUID)`
- `sessionExchanging(firebaseUID)`
- `sessionReady(appUserID)`
- `failed(error, recoverable)`

伪代码示例：

```swift
enum AuthState {
    case signedOut
    case authenticating(provider: AuthProvider)
    case firebaseAuthed(uid: String)
    case sessionExchanging(uid: String)
    case sessionReady(appUserID: String)
    case failed(AuthError, recoverable: Bool)
}
```

#### 6.2.6 Repository + Service 抽象（可测试）

建议接口先行，便于单测与替换实现。

```swift
protocol FirebaseAuthService {
    func signInWithApple(from vc: UIViewController) async throws -> FirebaseAuthResult
    func signInWithCustomToken(_ token: String) async throws -> FirebaseAuthResult
    func currentIDToken(forceRefresh: Bool) async throws -> String
    func signOut() throws
}

protocol AuthTokenExchangeClient {
    func exchange(firebaseIDToken: String) async throws -> AppSession
}

protocol AuthRepository {
    var authState: AsyncStream<AuthState> { get }
    func loginWithApple(from vc: UIViewController) async
    func loginWithInstagram(from vc: UIViewController) async
    func logout() async
}
```

#### 6.2.7 登录主流程（Apple 为例）

推荐链路：

1. iOS 调起 Apple 授权。
2. credential 交给 Firebase 完成 sign-in。
3. 取 Firebase ID Token。
4. 调 Dreamova `/auth/exchange` 换业务 session。
5. 持久化业务 session（Keychain）。
6. 切换 App 主界面。

完整伪代码：

```swift
final class DefaultAuthRepository: AuthRepository {
    private let firebase: FirebaseAuthService
    private let exchange: AuthTokenExchangeClient
    private let secureStore: AuthSecureStore
    private let metrics: AuthMetricsRecorder
    private let stateStore: AuthStateStore

    func loginWithApple(from vc: UIViewController) async {
        stateStore.send(.authenticating(provider: .apple))
        metrics.log(event: .authStart(method: .apple))

        do {
            let firebaseResult = try await firebase.signInWithApple(from: vc)
            stateStore.send(.firebaseAuthed(uid: firebaseResult.uid))

            stateStore.send(.sessionExchanging(uid: firebaseResult.uid))
            let idToken = try await firebase.currentIDToken(forceRefresh: true)
            let appSession = try await exchange.exchange(firebaseIDToken: idToken)

            try secureStore.save(session: appSession) // Keychain
            metrics.log(event: .authSuccess(method: .apple, isNew: appSession.isNewUser))
            stateStore.send(.sessionReady(appUserID: appSession.userID))
        } catch let error as AuthError {
            metrics.log(event: .authFail(method: .apple, reason: error.code))
            metrics.recordNonFatal(error: error)
            stateStore.send(.failed(error, recoverable: error.isRecoverable))
        } catch {
            let mapped = AuthError.unknown(error)
            metrics.log(event: .authFail(method: .apple, reason: mapped.code))
            metrics.recordNonFatal(error: mapped)
            stateStore.send(.failed(mapped, recoverable: true))
        }
    }
}
```

#### 6.2.8 Token 存储与刷新策略

- `Firebase ID Token`：短生命周期，按需获取，不建议自行长期缓存。
- `App access token`：内存 + Keychain（由网络层注入请求头）。
- `App refresh token`：仅 Keychain，且需要后端支持轮换与撤销。

伪代码示例：

```swift
protocol AuthSecureStore {
    func save(session: AppSession) throws
    func loadSession() throws -> AppSession?
    func clearSession() throws
}

struct AppSession: Codable {
    let userID: String
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    let isNewUser: Bool
}
```

#### 6.2.9 错误处理与 UI 映射

建议将错误分三层映射：

- Provider 层（用户取消、系统授权失败）
- Firebase 层（凭证无效、账号禁用）
- 业务后端层（exchange 失败、风控拦截）

最终在 UI 层映射为稳定文案与恢复动作：

- 重试
- 切换登录方式
- 联系支持

---

### 6.3 登录 Provider 设计

#### 6.3.1 Apple 登录（首发必上）

实现要点：

- 使用 `ASAuthorizationAppleIDProvider` 获取 Apple credential。
- 生成并传递 nonce，防重放攻击。
- credential 转成 Firebase OAuthCredential 后完成 `signIn`.
- 首登拿到的邮箱仅作展示或补全参考，不可做唯一主键。

Apple 伪代码：

```swift
func signInWithApple(from vc: UIViewController) async throws -> FirebaseAuthResult {
    let rawNonce = NonceGenerator.random()
    let hashedNonce = SHA256.hash(rawNonce)

    let appleCredential = try await appleSignInController.start(
        from: vc,
        nonce: hashedNonce
    )

    let firebaseCredential = OAuthProvider.credential(
        withProviderID: "apple.com",
        idToken: appleCredential.identityTokenString,
        rawNonce: rawNonce
    )

    let result = try await Auth.auth().signIn(with: firebaseCredential)
    return FirebaseAuthResult(uid: result.user.uid)
}
```

#### 6.3.2 Instagram 登录（Broker + Custom Token）

Firebase 没有官方内建 Instagram Provider，客户端建议只做两件事：

1. 完成 OAuth 授权，拿到 authorization code。
2. 把 code 发给 Dreamova Auth Broker，换取 Firebase custom token。

Instagram 伪代码：

```swift
func loginWithInstagram(from vc: UIViewController) async {
    stateStore.send(.authenticating(provider: .instagram))
    metrics.log(event: .authStart(method: .instagram))

    do {
        let authCode = try await instagramOAuthClient.authorize(from: vc)
        let customToken = try await brokerClient.exchangeInstagramCode(authCode)
        let firebaseResult = try await firebase.signInWithCustomToken(customToken)

        stateStore.send(.firebaseAuthed(uid: firebaseResult.uid))
        let idToken = try await firebase.currentIDToken(forceRefresh: true)
        let appSession = try await exchange.exchange(firebaseIDToken: idToken)
        try secureStore.save(session: appSession)

        metrics.log(event: .authSuccess(method: .instagram, isNew: appSession.isNewUser))
        stateStore.send(.sessionReady(appUserID: appSession.userID))
    } catch {
        let mapped = AuthError.map(error)
        metrics.log(event: .authFail(method: .instagram, reason: mapped.code))
        metrics.recordNonFatal(error: mapped)
        stateStore.send(.failed(mapped, recoverable: mapped.isRecoverable))
    }
}
```

#### 6.3.3 Provider 抽象（便于扩展）

建议使用统一枚举，支持后续新增 Google/Facebook 等：

```swift
enum AuthProvider: String {
    case apple
    case instagram
    case emailOTP
    case phoneOTP
    case password
}
```

这样可以让埋点、错误码、UI 状态共享同一套分发逻辑。

#### 6.3.4 手机号 + 验证码（Firebase 原生 Phone Auth）

技术要点：

- 使用 Firebase Phone Auth 发送验证码并完成二次校验。
- iOS 端要正确配置 APNs，Firebase 会优先走静默推送校验，失败时回退 reCAPTCHA。
- 手机号统一规范化为 E.164（例如 `+8613xxxxxxxxx`）。

详细流程：

1. 用户输入手机号并点击“发送验证码”。
2. 客户端调用 Firebase 发送验证码，拿到 `verificationID`。
3. 用户输入 6 位验证码。
4. 客户端用 `verificationID + code` 构造 credential 并登录 Firebase。
5. 登录成功后拿 `ID Token` 调后端 `/auth/exchange`，建立业务会话。

伪代码：

```swift
func startPhoneOTP(phone: String) async throws -> String {
    let e164 = PhoneFormatter.toE164(phone)
    return try await withCheckedThrowingContinuation { cont in
        PhoneAuthProvider.provider().verifyPhoneNumber(e164, uiDelegate: nil) { verificationID, error in
            if let error { cont.resume(throwing: error); return }
            guard let verificationID else {
                cont.resume(throwing: AuthError.phoneVerificationIDMissing)
                return
            }
            cont.resume(returning: verificationID)
        }
    }
}

func loginWithPhoneOTP(verificationID: String, code: String) async {
    stateStore.send(.authenticating(provider: .phoneOTP))
    metrics.log(event: .authStart(method: .phoneOTP))
    do {
        let credential = PhoneAuthProvider.provider().credential(
            withVerificationID: verificationID,
            verificationCode: code
        )
        let result = try await Auth.auth().signIn(with: credential)
        try await finalizeAfterFirebaseSignIn(uid: result.user.uid, method: .phoneOTP)
    } catch {
        let mapped = AuthError.map(error)
        metrics.log(event: .authFail(method: .phoneOTP, reason: mapped.code))
        metrics.recordNonFatal(error: mapped)
        stateStore.send(.failed(mapped, recoverable: mapped.isRecoverable))
    }
}
```

#### 6.3.5 邮箱 + 验证码（两种实现）

Firebase 原生更偏向“邮箱链接登录（magic link）”，而你们提到的是“邮箱验证码”。建议按产品要求二选一：

- 路径 A（推荐成本最低）：邮箱链接登录（用户点击邮件链接完成登录）
- 路径 B（保持 6 位验证码体验）：后端 OTP Broker 校验后签发 Firebase Custom Token

如果你坚持“输入验证码”产品形态，建议采用路径 B。

路径 B 详细流程：

1. 用户输入邮箱并点击发送验证码。
2. 客户端调后端 `/auth/email-otp/send` 发码。
3. 用户输入验证码。
4. 客户端调后端 `/auth/email-otp/verify`，后端校验通过后返回 Firebase Custom Token。
5. 客户端 `signInWithCustomToken` 登录 Firebase。
6. 继续走 `/auth/exchange` 建业务会话。

伪代码：

```swift
func loginWithEmailOTP(email: String, code: String) async {
    stateStore.send(.authenticating(provider: .emailOTP))
    metrics.log(event: .authStart(method: .emailOTP))
    do {
        let customToken = try await brokerClient.verifyEmailOTPAndIssueCustomToken(
            email: email,
            code: code
        )
        let result = try await firebase.signInWithCustomToken(customToken)
        try await finalizeAfterFirebaseSignIn(uid: result.uid, method: .emailOTP)
    } catch {
        let mapped = AuthError.map(error)
        metrics.log(event: .authFail(method: .emailOTP, reason: mapped.code))
        metrics.recordNonFatal(error: mapped)
        stateStore.send(.failed(mapped, recoverable: mapped.isRecoverable))
    }
}
```

#### 6.3.6 账号 + 密码（Firebase Email/Password）

这个方式有两种产品定义：

- 定义 1（推荐首期）：账号 = 邮箱，直接用 Firebase Email/Password。
- 定义 2（账号是自定义用户名）：后端先校验用户名密码，再返回 Firebase Custom Token。

定义 1 详细流程（首期推荐）：

1. 用户输入邮箱和密码。
2. 客户端调用 Firebase `signIn(withEmail:password:)`。
3. 成功后取 `ID Token` 调 `/auth/exchange`。
4. 后端返回业务会话，客户端落 Keychain。

伪代码：

```swift
func loginWithPassword(account: String, password: String) async {
    stateStore.send(.authenticating(provider: .password))
    metrics.log(event: .authStart(method: .password))
    do {
        let email = account.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = try await Auth.auth().signIn(withEmail: email, password: password)
        try await finalizeAfterFirebaseSignIn(uid: result.user.uid, method: .password)
    } catch {
        let mapped = AuthError.map(error)
        metrics.log(event: .authFail(method: .password, reason: mapped.code))
        metrics.recordNonFatal(error: mapped)
        stateStore.send(.failed(mapped, recoverable: mapped.isRecoverable))
    }
}
```

#### 6.3.7 三类方式共用的后置收口（建议抽公共方法）

为了避免每个登录方式重复写 exchange 与存储逻辑，建议统一为一个收口函数。

```swift
private func finalizeAfterFirebaseSignIn(uid: String, method: AuthProvider) async throws {
    stateStore.send(.firebaseAuthed(uid: uid))
    stateStore.send(.sessionExchanging(uid: uid))

    let idToken = try await firebase.currentIDToken(forceRefresh: true)
    let appSession = try await exchange.exchange(firebaseIDToken: idToken)
    try secureStore.save(session: appSession)

    metrics.log(event: .authSuccess(method: method, isNew: appSession.isNewUser))
    stateStore.send(.sessionReady(appUserID: appSession.userID))
}
```

### 6.4 账号系统与绑定策略

建议后端建立以下模型：

- `users`：业务用户主档（内部 user_id）
- `identity_bindings`：
  - `firebase_uid`
  - `provider`（apple / instagram / email / phone）
  - `provider_subject`
  - `verified_flags`
  - `linked_at`

绑定原则：

- 一个 `firebase_uid` 只映射一个主用户。
- 同一 provider_subject 不可重复绑定到多个主用户。
- 发生冲突时进入合并流程（需二次验证）。

### 6.5 客户端到后端的授权链路

推荐采用“Firebase 身份 + 后端业务会话”双层模型：

1. 客户端通过 Firebase 登录后拿到 `ID Token`。
2. 调用后端 `/auth/exchange`，携带 `ID Token`。
3. 后端通过 Firebase Admin SDK 校验 token。
4. 校验通过后签发 Dreamova 自己的业务 access/refresh token。
5. 后续业务 API 使用 Dreamova 业务 token（而非直接用 Firebase token）。

优点：

- 与现有后端鉴权体系对齐。
- 可以在后端做统一权限和风控策略。
- 若未来迁移认证供应商，业务 API 层改动较小。

### 6.6 Analytics 事件方案（登录闭环）

建议首批事件：

- `auth_view_exposed`
- `auth_method_tapped`（参数：apple / instagram / email / phone）
- `auth_start`
- `auth_success`
- `auth_fail`（参数：reason_code）
- `auth_account_link_start`
- `auth_account_link_success`
- `auth_account_link_fail`

建议用户属性：

- `auth_primary_method`
- `is_new_user`
- `login_days_7d`

漏斗目标：

- 登录页曝光 -> 点击登录方式 -> 授权成功 -> 业务会话建立成功 -> 进入 Feed 首屏

iOS 侧建议统一封装，避免业务代码散落参数拼接。

伪代码示例：

```swift
enum AuthEvent {
    case authViewExposed
    case authMethodTapped(method: AuthProvider)
    case authStart(method: AuthProvider)
    case authSuccess(method: AuthProvider, isNew: Bool)
    case authFail(method: AuthProvider, reason: String)
}

protocol AuthMetricsRecorder {
    func log(event: AuthEvent)
    func recordNonFatal(error: AuthError)
}

final class FirebaseAuthMetricsRecorder: AuthMetricsRecorder {
    func log(event: AuthEvent) {
        switch event {
        case .authViewExposed:
            Analytics.logEvent("auth_view_exposed", parameters: nil)
        case .authMethodTapped(let method):
            Analytics.logEvent("auth_method_tapped", parameters: ["method": method.rawValue])
        case .authStart(let method):
            Analytics.logEvent("auth_start", parameters: ["method": method.rawValue])
        case .authSuccess(let method, let isNew):
            Analytics.logEvent("auth_success", parameters: [
                "method": method.rawValue,
                "is_new_user": isNew ? 1 : 0
            ])
        case .authFail(let method, let reason):
            Analytics.logEvent("auth_fail", parameters: [
                "method": method.rawValue,
                "reason_code": reason
            ])
        }
    }

    func recordNonFatal(error: AuthError) {
        // 这里由 6.7 的 Crashlytics 封装承接
    }
}
```

### 6.7 Crashlytics 接入策略

关键实践：

- 登录成功后设置匿名化用户标识（建议内部 user_id 的 hash）。
- 在认证关键节点记录 breadcrumb（例如 provider、流程阶段、错误码）。
- 区分致命崩溃与非致命异常（网络失败、三方取消授权等上报为 non-fatal）。
- 禁止上报明文邮箱、手机号、token。

伪代码示例：

```swift
final class FirebaseCrashReporter {
    func setUser(userID: String) {
        let hashed = SHA256.hash(userID)
        Crashlytics.crashlytics().setUserID(hashed)
    }

    func recordAuthContext(provider: AuthProvider, stage: String) {
        Crashlytics.crashlytics().setCustomValue(provider.rawValue, forKey: "auth_provider")
        Crashlytics.crashlytics().setCustomValue(stage, forKey: "auth_stage")
    }

    func recordNonFatal(_ error: AuthError) {
        let nsError = NSError(
            domain: "com.dreamova.auth",
            code: error.intCode,
            userInfo: [
                "reason_code": error.code,
                "recoverable": error.isRecoverable
            ]
        )
        Crashlytics.crashlytics().record(error: nsError)
    }
}
```

建议在登录关键路径打点顺序：

1. 登录按钮点击 -> Analytics `auth_method_tapped`
2. 授权流程开始 -> Crashlytics `auth_stage=provider_start`
3. Firebase 登录成功 -> Crashlytics `auth_stage=firebase_ok`
4. exchange 成功 -> Analytics `auth_success`
5. 任意失败 -> Analytics `auth_fail` + Crashlytics non-fatal

### 6.8 安全与合规要求

必须落实：

- OAuth 全链路 `state` 防 CSRF。
- iOS 端敏感 token 仅存 Keychain。
- 后端校验 Firebase token 的 `iss/aud/exp/sub`。
- 登录接口限流、防爆破、防重放。
- 审计日志记录绑定/解绑/合并关键事件。

海外合规建议：

- 隐私政策中明确第三方登录与数据用途。
- 支持用户请求删除账号时同步处理绑定关系。
- 观测数据按最小化原则采集，避免敏感个人信息进入 Analytics/Crashlytics。

---

## 7. 分阶段实施计划（建议）

### Phase 1（1-2 周）

- 接入 Firebase Core/Auth。
- 上线 Apple 登录（完整登录闭环）。
- 后端实现 Firebase token 校验与业务 token 交换接口。

### Phase 2（1 周）

- 接入 Analytics 登录漏斗埋点。
- 接入 Crashlytics 与关键路径异常上报。
- 建立认证看板（转化率、失败率、崩溃率）。

### Phase 3（1-2 周）

- 接入 Instagram Broker + Custom Token 流程。
- 上线账号绑定/冲突合并流程。
- 灰度放量并评估转化收益与失败原因分布。

---

## 8. 验收清单

- [ ] iOS 可在 Dev/Staging/Prod 分别登录，不串环境。
- [ ] Apple 登录可稳定完成，失败可回退并有可观测错误码。
- [ ] Firebase ID Token 可被后端正确校验并交换业务会话。
- [ ] Analytics 可完整看到登录漏斗与失败分布。
- [ ] Crashlytics 可定位登录链路崩溃/异常，不含敏感信息。
- [ ] Instagram Broker 流程在灰度环境可用并具备回滚开关。

---

## 9. 主要风险与应对

- **风险：Instagram 登录稳定性与政策变化**
  - 应对：通过 Broker 后端抽象隔离，保留下线开关。
- **风险：把 Firebase token 直接用于业务 API 导致权限失控**
  - 应对：坚持 token exchange 双层会话模型。
- **风险：首期埋点过多、口径混乱**
  - 应对：先固化登录关键事件最小集，再逐步扩展。
- **风险：多环境配置错误导致“连错 Firebase 项目”**
  - 应对：CI 校验 + 启动时打印环境指纹 + 预发冒烟流程。

---

## 10. 团队角色分工建议

- iOS：Firebase SDK 封装、登录 UI 流程、状态管理、埋点触发。
- 后端：Auth Broker、token 校验/交换、账号绑定与合并、审计日志。
- QA：多 Provider 回归、异常场景（取消授权/网络抖动/token 失效）测试矩阵。
- 产品/数据：漏斗定义、事件口径、灰度策略与成功阈值。

---

## 11. 给 Firebase 新手的最小学习路径

1. 先理解 Firebase Auth 的 `uid` 与 `ID Token` 概念。
2. 再理解“客户端认证成功 != 业务授权完成”，需要后端 exchange。
3. 学会查看 Analytics DebugView，验证事件是否按预期上报。
4. 学会在 Crashlytics 中按版本/设备/用户分群定位问题。

完成以上四步，就能支撑 Dreamova 首期 Firebase 上线。

---

## 12. Demo 工程当前落地（与 Mock 边界）

Dreamova 是 demo 工程、没有服务端，所以**没有真接 Firebase SDK**。当前仓库已经按本方案的架构（Domain/Data/Presentation 三层 + 后端 token exchange 模型）完整实现了登录链路，仅有 3 个文件是 mock，未来替换它们即可无缝切到真实 Firebase + 真实后端。

### 12.1 已实现登录方式

- Apple（mock 路径，UI 不调起真实 ASAuthorization）
- 手机号 + 验证码
- 邮箱 + 验证码（走 Broker + Custom Token 路径 B）
- 邮箱 + 密码

V1 暂未实现 Instagram；架构上 `AuthProvider` 枚举与 `AuthRepository` 流程已经留出位置。

### 12.2 Mock 边界（仅三个文件）

| 文件 | 模拟的远端 | 替换为真实实现时的动作 |
| --- | --- | --- |
| `Features/Auth/Data/Mock/MockFirebaseAuthService.swift` | Firebase iOS SDK | 用真实 Firebase SDK 包装实现 `FirebaseAuthServiceType` |
| `Features/Auth/Data/Mock/MockAuthTokenExchangeAPI.swift` | Dreamova 后端 `/auth/exchange` | 替换成真实 HTTP 客户端实现 `AuthTokenExchangeAPIType` |
| `Features/Auth/Data/Mock/MockAuthOTPBrokerAPI.swift` | Dreamova 后端邮箱 OTP Broker | 替换成真实 HTTP 客户端实现 `AuthOTPBrokerAPIType` |

`AuthRepository`、状态机、UI、表单校验、Keychain/Secure Store 抽象、埋点抽象等都是正常实现，不存在“demo 专属逻辑”。

### 12.3 Demo 行为约定（mock 约定）

- 任意手机号、任意邮箱均接受。
- 短信/邮件验证码恒为 `123456`。
- 密码必须 6+ 字符；输入字面值 `wrong` 触发凭证失败。
- 登录成功后 `AppSession` 会持久化到 `UserDefaults`（生产应换 Keychain）。
- App 启动调用 `restoreSessionIfAvailable()` 自动恢复 30 天内的有效 session。

### 12.4 切换到真实 Firebase 的清单

1. 通过 Swift Package Manager 添加 `FirebaseCore`、`FirebaseAuth`、`FirebaseAnalytics`、`FirebaseCrashlytics`。
2. 准备 dev/staging/prod 三套 `GoogleService-Info.plist`，按构建配置注入。
3. 新增 `FirebaseAuthService.swift` 实现 `FirebaseAuthServiceType`（包装 SDK）。
4. 新增 `HTTPAuthTokenExchangeAPI.swift`、`HTTPAuthOTPBrokerAPI.swift` 调用真实后端。
5. 在 `AppDependencyContainer` 把这三个 mock 替换为真实实现。
6. 把 `UserDefaultsAuthSecureStore` 换成基于 Keychain 的实现。
7. `AuthMetricsRecorder` 是 `AnalyticsClient` 的薄壳；切 Firebase Analytics 时只需在 `AppDependencyContainer` 用 `FirebaseAnalyticsTransport` 替换 `MockAnalyticsTransport`，业务层 0 改动。Crashlytics 由 `ErrorAnalyticsEvent` + 真实 SDK 接管：在新的 transport 里把 `error_non_fatal` 透传到 `Crashlytics.record(error:)`。

业务层（Repository、状态机、UI、Notification）完全不需要改动。

### 12.5 Analytics SDK Mock 边界（与本仓库实际实现一致）

埋点 SDK 的设计与实现细节由 `docs/superpowers/specs/2026-05-14-analytics-sdk-design.md` 与 `docs/superpowers/techsolutions/analytics-sdk-solution.md` 双文档承载。本节登记两件事，避免本文档与那两份文档信息漂移：

- **唯一 mock 文件**：`Dreamova/Core/Analytics/Transport/MockAnalyticsTransport.swift`。其余子模块（envelope / queue / batcher / disk store / retry / rate limiter / redactor / sampler / debug mirror / lifecycle observer / impression tracker）都是生产级实现。
- **切到 Firebase Analytics 的最小 diff**：在 `AppDependencyContainer.installAnalyticsPipeline()` 中把 `MockAnalyticsTransport()` 替换为 `FirebaseAnalyticsTransport()`；后者实现 `AnalyticsTransportType.upload(_:)`，在内部把 `AnalyticsEnvelope.flatParameters()` 喂给 `Analytics.logEvent`。Auth/Feed/AI Edit 等所有调用点不动。
- **`device_id` / `user_id` 同步给 Firebase**：在 `AuthAnalyticsContextProvider` 旁再加一个监听器，登录成功时调用 `Analytics.setUserID(id)`、登出时调用 `Analytics.setUserID(nil)`。
- **避免双计数**：接 Firebase 后建议把本 SDK 的 `app_launch` / `app_foreground` / `app_background` / `session_started` / `session_ended` 通过 sampler 把采样率设为 0，让 Firebase 自带的 `app_*` / `session_start` 事件成为唯一来源。

