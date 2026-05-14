# Dreamova 埋点 SDK 技术方案

> 设计文档（SSOT）：`docs/superpowers/specs/2026-05-14-analytics-sdk-design.md`
> 配套兄弟方案：`docs/superpowers/techsolutions/firebase-auth-analytics-crashlytics-solution.md`（Firebase Auth/Analytics/Crashlytics 接入路径）

## 1. 这份方案的目标

把 Dreamova 现在分散在 `FeedMetricsRecorder` 和 `AuthMetricsRecorder` 的两套观测代码、加上首期所有新增的埋点诉求，统一收编到一套埋点 SDK。SDK 在 demo 阶段不接真服务端，但调用形态、信封、批上传、重试、磁盘持久化、采样、脱敏全部按生产级实现；只有 transport 一个文件是 mock。

设计目标可以浓缩为一句话：

> **调用链路按生产标准搭，数据后端按 demo 标准 mock。**

这与 `docs/mock-io-guideline.md` 的原则一致。

## 2. 适用读者

- 第一次接 Dreamova 埋点的同学
- 未来要把 mock transport 换成真实 Analytics 后端的同学
- 设计新事件、新调用点、新跨域上下文字段的同学

下面三节回答的就是这三类同学最容易问的问题。

## 3. SDK 是什么、不是什么

**SDK 是**：

- 一个**应用内**的事件管道，由 8 个子模块组成（`Client` / `Envelope` / `Transport` / `Queue` / `Storage` / `Redaction` / `Debug` / `Lifecycle`），全部位于 `Core/Analytics/*`。
- 一个**协议层**，业务侧定义 `Trackable` 枚举即可接入，不需要碰 SDK 内部。
- 一个**Mock 上报 + 本地镜像**的可视化测试床。

**SDK 不是**：

- 不是 Crashlytics 替代品。fatal crash 不在范围内（参见 §10 与 Firebase 方案）。
- 不是远程配置 / 实验分组下发系统。只在信封里预留 `ab_variants` 字段。
- 不是 BI 报表系统。事件是原子事件，漏斗/留存在分析侧（未来真后端到位后）拼出。

## 4. 设计的几个关键决策（速通版）

| 决策 | 选择 | 为什么不选另一种 |
| --- | --- | --- |
| 与现有 Recorder 关系 | **收编**：新 SDK 是底层管道；老 Recorder 改成薄壳 | 并存 → 长期两套信封，未来漏斗难拼；独立 → 调用点彻底分裂 |
| 事件类型系统 | **核心松类型 + 领域 `Trackable` 协议** | 核心强类型 enum 会让 Core 反向依赖 Features，破坏现有架构边界 |
| Mock 边界 | **只 mock `MockAnalyticsTransport` 一个文件** | 本地 HTTP server 复杂度太高；只落盘偏离生产形态 |
| 持久化 | **JSONL 落盘 + 启动重投** | SQLite 在 demo 阶段维护成本高；仅内存丢失太严重 |
| 重试模型 | **指数退避 + Retry-After + 频控 + 死信** | 与现有 `FeedAPI` 限流重试同构 |
| 用户身份 | **device_id（IDFV）始终带；user_id 在 sessionReady 后带** | 仅 device_id 无法做跨设备分析；仅 user_id 在登录前事件全丢 |
| 隐私 | **schema 白名单 + PII 正则 + 启动级 redactor 闸门** | 宽松策略容易遗留事故，初创 App 早期建立边界更便宜 |
| 采样 | **静态表 V1；远程配置 SDK 接入后切 RemoteConfigSampler** | 已和你确认 |
| `os.Logger` | **保留为 SDK 内 sink** | 移除会让 Xcode Console 失去现在的可视性 |

## 5. 模块走读

下面按数据流方向把每个子模块的职责讲清楚。spec 已有完整文件清单，这里给"读者第一次看 SDK 时该按什么顺序读源码"的导航。

### 5.1 入口：`AnalyticsClient`

调用方只看这一个文件：

```swift
AnalyticsClient.shared.track(FeedAnalyticsEvent.firstPageLoaded(...))
```

`AnalyticsClient` 持有：

- `AnalyticsSamplerType`（被采样掉的事件**完全不入队**）
- `AnalyticsRedactor`（白名单 + PII 拦截）
- `AnalyticsEnvelopeAssembler`（拼信封）
- 多个 `AnalyticsContextProviderType`（来自业务侧的反转依赖，提供 `user_id` / `network_quality` 等跨域信息）
- `AnalyticsEventQueue`（内存批 + 调度）
- `AnalyticsEventStoreType`（落盘）
- `AnalyticsTransportType`（mock 或真实）
- `AnalyticsDebugMirror` + `AnalyticsLogSink`（副作用通道）

`track(_:)` 是同步、非阻塞的：把事件交给串行队列后立即返回。所有后续工作都在 SDK 自己的 `DispatchQueue` 上。

### 5.2 信封：`AnalyticsEnvelopeAssembler`

每个事件都会包一个固定的信封，字段清单在 spec §5.1。其中两个字段不是常量：

- `session_id`：由 `AnalyticsSessionTracker` 维护。规则：进入前台时如果距离上次后台超过 30 分钟，开启新 session；否则沿用旧 session。
- `user_id`：由 `AuthAnalyticsContextProvider` 实时读 `AuthRepository.currentState`，只有 `.sessionReady(appUserID)` 时才返回非空。

### 5.3 上报：`AnalyticsTransportType`（**唯一 mock 边界**）

```swift
protocol AnalyticsTransportType {
    func upload(_ batch: AnalyticsBatch) async throws  // 仅 throws AnalyticsTransportError
}
```

`MockAnalyticsTransport` 复用 `Core/Networking/Mock/MockIOBehavior.swift`：

- 默认延时 `80ms + uniform(0, 120ms)`
- 默认成功率 100%
- 可注入 `networkErrorRate` / `rateLimitedEveryNBatches` / `serverErrorRate`，注入项通过 `DREAMOVA_ANALYTICS_MOCK_*` runtime flag 控制
- 不发任何网络包

未来换成真后端时，新增 `HTTPAnalyticsTransport`（`URLSession.shared.data(for:)` 真发 `/v1/events:batch`），在 `AppDependencyContainer` 替换一行注入即可。`HTTPAnalyticsTransport` 内部要做的事：把 `URLError` / 4xx / 5xx 映射成同样的 `AnalyticsTransportError` 四个 case。**所有上层文件 0 改动。**

### 5.4 队列与批次：`AnalyticsEventQueue` + `AnalyticsBatcher`

触发组批的条件四选一：

- 队列内事件数达到 `N=20`
- 上一次 batch 完成后过了 `T=5s`
- 收到 `applicationDidEnterBackground` 通知（best-effort 800ms 内 flush）
- 调用 `AnalyticsClient.shared.flush()`

每个 batch 最多 50 条事件，超过则拆批顺序上报。

### 5.5 重试 / 退避 / 频控：`AnalyticsRetryPolicy` + `AnalyticsRateLimiter`

错误分四类，分别走不同路径：

| 错误类型 | 处理 |
| --- | --- |
| `network` | 退避重试，最多 6 次，退避 `500ms × 2^attempt` + jitter ±20%，上限 30s |
| `rateLimited(retryAfter)` | `retryAfter` 优先；不计入失败次数 |
| `serverFailure(5xx)` | 退避重试（同 network） |
| `clientFailure(4xx)` | 直接丢弃，发 `error_non_fatal(domain=analytics, code=client_failure_{xxx})` |
| 超过最大重试 | 进死信（内存 + 日志），不再尝试 |

`AnalyticsRateLimiter`：60 秒滑动窗口里失败 ≥5 次，整个上报通道暂停 30 秒，避免失败风暴。

### 5.6 持久化：`DiskAnalyticsEventStore`

- 格式：JSONL，每行一个 `AnalyticsEnvelope`
- 路径：`Library/Application Support/Analytics/queue.jsonl`
- 写入时机：每条事件入队即追加写
- 上报成功后 compaction：整体重写文件，去掉已上报条目
- 启动重投：`AnalyticsClient.boot(environment:)` 读盘 → 合并到新内存队列 → 触发首次 batch
- 上限：10_000 条；超过 FIFO 淘汰，并发 `error_non_fatal(code=queue_overflow)`

接口 `AnalyticsEventStoreType` 保留，未来切 SQLite 或加密存储时业务无感。

### 5.7 脱敏：`AnalyticsRedactor`

两道闸门：

1. **白名单**：每个 `Trackable` 枚举的 case 通过 `parameters: [String: AnalyticsValue]` 隐式声明了允许的键。assembler 在拼信封时丢掉未声明键。
2. **PII 正则**：对所有 `string` 类型的 value，扫描以下模式并替换为 `__redacted__`：
   - 邮箱：`[\w._%+-]+@[\w.-]+\.[A-Za-z]{2,}`
   - E.164 手机号：`\+?[1-9]\d{6,14}`
   - JWT：`eyJ\w*\.\w*\.\w*`
   - Bearer：`(?i)bearer\s+[A-Za-z0-9._-]+`

业务侧因此可以放心把 user-facing error message 透传过来，不会带出敏感字段。

### 5.8 调试镜像：`AnalyticsDebugMirror` + `AnalyticsLogSink`

- Ring buffer 默认 200 条最新事件，便于未来加 Debug 面板（V1 不做）。
- 可选 JSONL 镜像，gate by `DREAMOVA_ANALYTICS_DEBUG_MIRROR_FILE`。
- `AnalyticsLogSink` 默认开启，等价于现在所有 `os.Logger.info(...)` 输出，Xcode Console 体验 0 退化。

### 5.9 生命周期：`AnalyticsLifecycleObserver` + `AnalyticsScreenTracker`

- `AnalyticsLifecycleObserver` 桥接 `UIApplication` 通知，发 `app_launched` / `app_foregrounded` / `app_backgrounded` / `session_started` / `session_ended`。
- `AnalyticsScreenTracker` 维护 `screen_name` / `referrer_screen` 当前值。
- 业务 VC 通过 `AnalyticsScreenTrackable` 协议**显式声明**屏幕名（不做 swizzling）：

  ```swift
  extension FeedContainerViewController: AnalyticsScreenTrackable {
      var screenName: String { "feed_container" }
  }
  ```

  在 `viewDidAppear` / `viewDidDisappear` 触发 `ui_page_viewed` / `ui_page_left`。

### 5.10 曝光助手：`AnalyticsImpressionTracker`

- 由 `FeedItemSectionController` 在 `willDisplayCell` / `didEndDisplayingCell` 喂入。
- 内部用 `[itemID -> firstSeenAt]` map 计算 dwell。
- 满足最小阈值（V1 默认 500ms）时才发 `feed_item_exposure`，避免飞滚抖动产生噪声事件。

## 6. 业务侧接入步骤（写新事件的标准做法）

举例：要新增"用户在 Profile 页点击退出登录"事件。

1. **决定事件名**：`profile_logout_tapped`。
2. **决定参数**：除信封外只要 `trigger`（`button`/`expired`）。
3. **找 / 建领域事件枚举**：因为 Profile 当前没有自己的 Analytics 文件，在 `Features/Profile/Data/Observability/ProfileAnalyticsEvent.swift` 新建：

   ```swift
   enum ProfileAnalyticsEvent: Trackable {
       case logoutTapped(trigger: String)

       var name: String {
           switch self {
           case .logoutTapped: return "profile_logout_tapped"
           }
       }

       var parameters: [String: AnalyticsValue] {
           switch self {
           case let .logoutTapped(trigger):
               return ["trigger": .string(trigger)]
           }
       }
   }
   ```

4. **找调用点**：调用必须在 ViewController / Coordinator / Repository 一层，不能在 view。`ProfileViewController` 的退出按钮回调里：

   ```swift
   AnalyticsClient.shared.track(ProfileAnalyticsEvent.logoutTapped(trigger: "button"))
   ```

5. **更新 spec §5**：把新事件加入对应 domain 表格（保持 spec 和事件目录同步）。

不需要改 SDK 内部任何文件。

## 7. 跨域上下文字段的接入

举例：未来想在每条事件里都带 `experiment_bucket`。

1. 在 `Features/<Domain>/Data/Observability/` 加一个 `<Domain>AnalyticsContextProvider`：

   ```swift
   final class ExperimentAnalyticsContextProvider: AnalyticsContextProviderType {
       func currentContext() -> [String: AnalyticsValue] {
           guard let bucket = ExperimentService.shared.currentBucket() else { return [:] }
           return ["experiment_bucket": .string(bucket)]
       }
   }
   ```

2. `AppDependencyContainer` 启动时注册：

   ```swift
   AnalyticsClient.shared.register(contextProvider: ExperimentAnalyticsContextProvider())
   ```

3. 完成。所有后续事件信封都会自动带上这个字段。SDK 内部不动。

## 8. 切换到真实 Analytics 后端的清单

### 8.1 切到自建 HTTP 后端

1. 新建 `Core/Analytics/Transport/HTTPAnalyticsTransport.swift` 实现 `AnalyticsTransportType`：
   - 构造 `URLRequest(url: baseURL.appendingPathComponent("v1/events:batch"))`
   - `POST` JSON `AnalyticsBatch`
   - 把 `URLError` / 4xx / 5xx 映射为 `AnalyticsTransportError`
   - `Retry-After` 头透传到 `AnalyticsTransportError.rateLimited`
2. `AppDependencyContainer` 把 `MockAnalyticsTransport()` 换成 `HTTPAnalyticsTransport(baseURL: env.analyticsBaseURL)`。
3. 其他文件 0 改动。

### 8.2 切到 Firebase Analytics

Firebase Analytics 的 API 是 `Analytics.logEvent(name, parameters)`，没有 batch 的概念。把它包成 transport：

```swift
final class FirebaseAnalyticsTransport: AnalyticsTransportType {
    func upload(_ batch: AnalyticsBatch) async throws {
        for envelope in batch.events {
            Analytics.logEvent(envelope.eventName, parameters: envelope.flatParameters())
        }
    }
}
```

注意事项：

- Firebase 限制事件名 ≤ 40 字符、参数 key ≤ 40 字符、value ≤ 100 字符。我们当前 schema 满足。如果未来事件名加长，需要走 schema 升级流程。
- Firebase 自己维护 `app_*` 和 `session_*` 事件。**接 Firebase 时建议关掉 SDK 内的 `app_*` 与 `session_*` 事件**，避免重复。具体做法：在 `AppDependencyContainer` 用一个特殊的 sampler 把这些事件名采样到 0%。
- `device_id` / `user_id` 用 Firebase 的 `setUserID` 同步：在 `AuthAnalyticsContextProvider` 旁边再加一个 listener，sessionReady 时调 `Analytics.setUserID(id)`。

参考 `firebase-auth-analytics-crashlytics-solution.md` 第 6.6 节"Analytics 事件方案（登录闭环）"——里面的事件列表是本 SDK schema 的一个子集，迁移时直接复用。

### 8.3 双写策略（可选）

刚切 Firebase 时可以同时上报到自建后端做对账：用一个 `MultiplexTransport` 把 batch 同时投递给两个 transport，任一失败不影响另一个。

```swift
struct MultiplexAnalyticsTransport: AnalyticsTransportType {
    let transports: [AnalyticsTransportType]
    func upload(_ batch: AnalyticsBatch) async throws {
        await withTaskGroup(of: Void.self) { group in
            for t in transports {
                group.addTask { try? await t.upload(batch) }
            }
        }
    }
}
```

不是 V1 的事，列在这里只是给未来留路径。

## 9. 与 Firebase 方案的边界与互链

| 关注点 | 谁负责 |
| --- | --- |
| Auth 登录漏斗事件命名、参数 | 本 SDK（spec §5.6 是单一来源） |
| Auth 登录漏斗最终上报 | 本 SDK transport（可后续切 Firebase Analytics） |
| Firebase Auth 接入（ID Token、custom token） | `firebase-auth-analytics-crashlytics-solution.md` §6 |
| Firebase Crashlytics（fatal crash） | `firebase-auth-analytics-crashlytics-solution.md` §6.7 |
| 非致命错误（`error_non_fatal` 事件） | 本 SDK |
| 多环境 Firebase 配置 | `firebase-auth-analytics-crashlytics-solution.md` §6.1 / §6.2.3 |

`firebase-auth-analytics-crashlytics-solution.md` §12（"Demo 工程当前落地与 Mock 边界"）会新增一个小节，登记本 SDK 的 mock 边界条目，保持文档间引用同步。

## 10. 不在 V1 范围（仅声明，不实现）

- 远程配置 SDK → `RemoteConfigAnalyticsSampler` 实现：spec §6.4 已留接口。
- 磁盘加密：spec §6.5 已留接口（`AnalyticsEventStoreType`）。
- 用户 ID 哈希化：组合根换 `AuthAnalyticsContextProvider` 实现。
- on-device Debug UI 面板：ring buffer 已暴露。
- Fatal crash 监控：交给 Crashlytics，本 SDK 不处理。
- FPS 监控 / 卡顿监控：未来由 `perf_*` 域扩展。
- A/B 实验分组：信封字段 `ab_variants` 已预留。

## 11. 主要风险与应对

| 风险 | 应对 |
| --- | --- |
| 曝光事件量级过大 | 静态采样表 0.5；曝光助手要求最低 dwell 阈值 |
| 入队即写盘的 IO 开销 | 写盘发生在 SDK 的 serial dispatch queue，主线程零阻塞 |
| 业务方误在 Cell 里发埋点 | spec §7.3 规则 + 评审检查；后续可加 SwiftLint 自定义规则 |
| Provider 返回过期数据（如登出后还带旧 user_id） | Provider 永远从源头读（`AuthRepository.currentState`）；`auth_logout` 时显式 `setUserID(nil)` |
| 持久化文件被 OS 清理 | 路径放 `Application Support/`，不放 `Caches/` |
| Mock 行为和真后端行为漂移 | 错误类型 / Retry-After 等所有"协议层语义"对齐；mock 仅在"行为概率"维度发挥 |

## 12. 验收与切换 SOP（与 spec §11 同步）

接入后请逐项跑通：

- [ ] 现有 `FeedMetricsRecorder.shared.record(...)` 与 `AuthMetricsRecorder.shared.log(...)` 在 Xcode Console 仍能看到等价输出
- [ ] `FeedMetricsRecorder.swift` 已迁到 `Features/Feed/Data/Observability/`，`Core/Observability/` 目录已删
- [ ] V1 schema 全部事件可在 demo 内被触发并出现在 ring buffer
- [ ] Kill app 前的事件能在下次启动后上报
- [ ] 注入 mock 失败率后 UI 不阻塞、事件不静默丢失
- [ ] Redactor 命中邮箱 / 手机号 / Bearer / JWT
- [ ] 把 `MockAnalyticsTransport` 换成 `HTTPAnalyticsTransport` 时，仅 `AppDependencyContainer` 改动
- [ ] `docs/code-architecture.md` / `docs/product-shape.md` / `docs/ai-context-index.md` / `firebase-auth-analytics-crashlytics-solution.md` 同步更新

## 13. 给第一次接 Dreamova 埋点的同学的最短路径

1. 先看 spec §3（模块布局）和 §4（公共 API）：你只需要懂 `Trackable` 和 `AnalyticsClient.track` 这一个动作。
2. 再看 spec §5：所有事件长什么样、属于哪个域。
3. 想发新事件？看本文档 §6。
4. 想加跨域上下文？看 §7。
5. 想换真实 Analytics 后端？看 §8。

其余所有 SDK 内部细节都不需要知道。

## 14. 测试与无 iOS 模拟器的开发回路

### 14.1 为什么是 Swift Package 不是 XCTest target

工程是 Xcode 26 的 file-system-synced 项目。给它加 XCTest target 需要在 `project.pbxproj` 里手动注入 native target、build phases、scheme test action，每一步都容易把"凭一个 root group 自动收文件"的好处破坏掉。SDK 的核心逻辑又恰好是平台中立的（除了 5 个 UIKit-bound 的文件：lifecycle observer、screen trackable、device context、batcher、session tracker），所以更划算的做法是：

- 工程根目录放一个 `Package.swift`，声明一个 `DreamovaAnalyticsCore` library target；
- `path: "Dreamova"` + `sources: ["Core/Analytics", "Core/Runtime/AppEnvironment.swift"]` + `exclude:` 排除 5 个 UIKit 文件以及它们的传递依赖（`AnalyticsClient`、`AnalyticsEnvelopeAssembler`）；
- 测试代码放 `Tests/DreamovaAnalyticsCoreTests/`，用 `@testable import DreamovaAnalyticsCore` 进入；
- 命令一致：`swift test`。

`swift test` 在 macOS 上跑、不需要 iOS 模拟器、不需要 `xcodebuild`，几百毫秒完成一次全量回归。Xcode CLI 工具链坏掉时（实际开发环境里出现过）也能继续推进。

未来需要测 UIKit-bound 部分（lifecycle / screen / device / batcher）时，再在 `Dreamova.xcodeproj` 里加一个 XCTest target——SPM 的现有测试不需要迁移，两套测试是并行存在的关系。

### 14.2 测试覆盖矩阵（V1）

| 测试文件 | 覆盖目标 |
| --- | --- |
| `AnalyticsValueTests` | `AnalyticsValue` 的四种 case Codable 往返；序列化为裸标量而非 tagged wrapper |
| `AnalyticsRedactorTests` | 邮箱 / E.164 手机号 / JWT / Bearer 四类 PII 命中；非字符串 value 原样穿透；自定义 pattern 注入 |
| `AnalyticsRetryPolicyTests` | `Retry-After` 覆盖；指数公式正确性；`maxDelay` 上限；jitter 落在 ±fraction 区间；`canRetry` 边界 |
| `AnalyticsRateLimiterTests` | 阈值前不暂停；跨阈值进入 30s 暂停；时间漂移后自愈；窗口外失败被剔除；`recordSuccess` 清空历史 |
| `AnalyticsEventQueueTests` | FIFO 顺序；`drain(maxSize:)` 上限裁剪；空队列 drain 安全；`requeueAtFront` 排在已有项前 |
| `AnalyticsImpressionTrackerTests` | dwell 满足后才发；ratio 不足永远不发；滚出再回必须重新计时；同一 ID 只发一次；`resetEmittedRecords()` 允许下一轮再发 |
| `DiskAnalyticsEventStoreTests` | append → loadAll 全量回放；按 eventID 删除保留剩余；超容量 FIFO 淘汰 + overflow callback 触发；新建实例可读到上一实例写的文件；磁盘格式必须是 snake_case（spec §5.1） |
| `MockAnalyticsTransportTests` | 全部 error rate=0 时永远成功；`rateLimitedEveryN=1` 触发 `.rateLimited(1.0)`；network/server error rate=1 时分别抛对应错误 |
| `StaticAnalyticsSamplerTests` | rate=1 永真 / rate=0 永假；未声明事件回退默认；4000 次抽样后接近声明 fraction；spec §6.3 sampling table 覆盖率断言 |

### 14.3 这一轮捕获的真实 bug

`JSONEncoder.keyEncodingStrategy = .convertToSnakeCase` 把 `eventID` 编码成 `event_id`；但 `JSONDecoder.keyDecodingStrategy = .convertFromSnakeCase` 把 `event_id` 解回的是 `eventId`（小写 d），不是 `eventID`。结果是 `DiskAnalyticsEventStore` 写入的所有 envelope 在下次 `loadAll()` 时全部因 `keyNotFound("eventID")` 静默丢弃，启动重投永远空跑。

修复方式：`AnalyticsEnvelope` 显式声明 `CodingKeys` 把每个属性映射到自己的 snake_case 键名；同时移除 `DiskAnalyticsEventStore` 与 `AnalyticsDebugMirror` 中的 `convertToSnakeCase` / `convertFromSnakeCase` 策略——这两个策略对显式 `CodingKeys` 无效，留着只会让阅读者误以为它们在起作用。

启示：以后 `AnalyticsEnvelope` 新增字段时，**禁止**临时加属性而忘记同步 `CodingKeys`；测试套件里有一条断言专门盯 `event_id` / `session_id` / `device_id` / `bundle_id` 必须出现在磁盘 JSON 里，可以兜底。

## 15. 文档间互链

- 设计真理：`docs/superpowers/specs/2026-05-14-analytics-sdk-design.md`
- 配套姐妹方案：`docs/superpowers/techsolutions/firebase-auth-analytics-crashlytics-solution.md`
- 现有架构约束：`docs/code-architecture.md`
- Mock IO 约定：`docs/mock-io-guideline.md`
- 落地任务计划：`docs/superpowers/plans/2026-05-14-analytics-sdk.md`（由 writing-plans 接手生成）
- 测试 harness 入口：仓库根 `Package.swift` + `Tests/DreamovaAnalyticsCoreTests/`，命令 `swift test`
