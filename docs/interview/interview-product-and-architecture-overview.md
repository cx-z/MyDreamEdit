# Dreamova 产品形态与工程架构概述

> 阅读前提：先看 `interview-project-background.md` 了解这份工程的来源与目的。

这一篇是宏观视角的概述，不展开任何单个模块的实现细节（那些散落在 `docs/code-architecture.md` 和具体的 spec 里）。我的目标是：**让面试官在 5 分钟内拿到一个稳定的认知锚点——Dreamova 当前是什么形态，工程上为什么这么切，以及如果产品形态明天变了，这套工程里哪些东西还能用。**

## 摘要

如果只看一段：

- **产品形态**：UIKit 的 iOS App，Feed 长列表（Discovery / MyWord）+ 二级评论 + MyWord 卡片上的内嵌 AI 编辑 + 软登录。
- **工程切分**：`App / Features / Core / SharedUI / Resources` 五层，依赖单向，Core 不依赖 Features。
- **Mock 单边界**：每个外部 IO 只有一个 Mock 实现点，所有切换都收敛在 Composition Root。
- **可复用资产**：Analytics SDK、Remote Config SDK、Auth 模块、Media 管线、SharedUI、Composition Root 这六块，**与"内容是什么形态"无关**，是这家公司未来无论做 Feed App、工具 App、社交 App 还是别的都能直接搬走的部分。
- **取舍立场**：当前阶段不追求极致解耦或纯净 Clean Architecture，追求的是"业务变化能局部消化，基础能力能长期复用"。

---

## 1. 产品形态：Dreamova 是什么

从客户端开发的视角看，Dreamova 当前是一款"内容 + AI 创作"双轮驱动的 iOS 原生应用。把它拆到客户端能消化的颗粒度：

- **承载形式**：iOS 原生 App，UIKit + IGListKit，2 个一级 Tab（Feed / Profile）。
- **核心动作**：浏览 Feed → 点 Pick/Like/Comment → 在 MyWord 卡片上触发 AI 编辑（换色 / 换脸 / HQ 渲染）→ 编辑出的成品成为新的 Feed。这条链路在产品上是闭环的，是 Dreamova 区别于普通短视频 App 的关键。
- **登录形态**：软登录——浏览不需要登录，写动作（评论、编辑、Pick 入账等）才要求登录。登录方式覆盖 Apple / Phone OTP / Email OTP / Email-Password，背后挂的是 Firebase + 自家 Token Exchange + Email OTP Broker 这套典型组合。
- **数据形态**：Feed 是个性化推荐下发，**翻页协议必须是 cursor 而不是 offset**——因为客户端拿到的是稀疏个性化子集，没有任何依据能复算"下一条是什么"。
- **媒体形态**：图片 + 视频混合 Feed，自动播放、单实例、首帧超时熔断、弱网降级是产品形态对客户端的硬性要求。

这套形态对客户端工程的最大压力来自三处：**长滚动会话的资源治理**（Feed）、**长链路异步状态机**（AI 编辑）、**多 IO 边界下的可观测性与可切换性**（Mock ↔ Remote / 多登录方式 / 多配置源）。

## 2. 工程架构：宏观分层

我把工程切成五层，依赖严格单向：

```
App         应用入口、依赖装配（Composition Root）
  ↓
Features    业务域（Feed / Comment / Profile / Auth）
  ↓
Core        跨业务基础设施（Analytics / RemoteConfig / Media / Networking / Runtime）
  ↓
SharedUI    跨业务可复用 UI 原子件（loading / error / empty 等）
```

Resources 是 Asset / 本地化资源，独立挂在工程根。

### 2.1 三条不可逆的依赖规则

- **Core 不依赖 Features**：基础设施一旦反向依赖业务，业务变化就会反向污染底座，复用就破了。
- **Features 之间不互相 import**：跨 Feature 协作走 App 层组合，比如 Auth 状态变化通过 `Notification.Name.authStateDidChange` 广播，Analytics / RemoteConfig 通过 App 层的 Bridge 文件订阅（`AnalyticsAuthBridge`、`RemoteConfigAuthBridge`、`RemoteConfigMetricsBridge`），SDK 自身不知道有 Auth 这回事。
- **Feature 内部 Data 不依赖 Presentation**：UI 永远只通过 Repository 拿数据，Data 层只感知 Domain 类型。

### 2.2 Mock 单边界

每个外部 IO（Feed API、Comment API、Edit 三个 API、Firebase 认证、Token Exchange、OTP Broker、Analytics Transport、RemoteConfig Transport）都遵循同一条规则：**只有一个 Mock 实现，且所有切换都发生在 `AppDependencyContainer`**。

带来的直接收益是：将来接入真后端时，UI 和业务逻辑一行都不改，只换 Composition Root 里那一行注入。这条规则在工程的每一处都贯穿——也是后面"可复用资产"能成立的根基。

### 2.3 Core 里的可观测性 / 配置 SDK

`Core/Analytics` 和 `Core/RemoteConfig` 是两个独立、可独立测试、可独立编译的子系统（参见根目录 `Package.swift` 里的 headless 测试 harness，能直接 `swift test`，不依赖 iOS Simulator）。它们之间**不互相 import**——Analytics 不知道有 Config，Config 不知道有 Analytics，两者的耦合点全部在 App 层的 Bridge 文件里。这是我刻意守的边界：两个 SDK 都是这家公司未来产品矩阵的横向资产，不能让它们之间发生不必要的耦合。

---

## 3. 对一款初创产品的几条工程判断

下面这几条不是"理论上应该这样"，而是我代入这家公司的阶段、对客户端工程做的几条具体判断：

**判断 1：当前阶段不值得做纯净 Clean Architecture，但必须守住"边界"**

初创产品早期最大的成本是迭代速度，不是结构纯净度。所以 UI 层我保留 UIKit + IGListKit 的迭代效率，Presentation 直接调 ViewModel / Repository，不强行套 UseCase。但**跨域、有清晰契约的位置（Repository、API 协议、播放协调器、Analytics / RemoteConfig Client）必须做严格抽象**——这些边界一旦松，将来想紧就紧不回来了。

**判断 2：基础设施投入要往"产品无关"的方向上压**

初创公司产品形态会变，能确定的是 Analytics 永远要、远端配置 / AB 永远要、登录永远要、列表 / 媒体管线永远要。**这些东西做扎实，比把当前产品的某个具体功能做完美收益高一个数量级**——因为它们能跨产品形态复用。这条判断直接驱动了把 Analytics 和 RemoteConfig 做成独立 SDK 而不是 Feed 内部的工具类。

**判断 3：从第一天开始做可观测性**

不是开发完再补，而是从写第一段网络代码起就把 `requestID` / 端到端 join / 关键事件埋点带上。原因写在了 architecture-and-solution 那篇：**没法测量的链路就是没法维护的链路**。对初创产品来说，"上线后排查不出问题"的成本远高于"早期多写一些埋点代码"。

**判断 4：Mock 不是"假数据"，是"待替换的真接口"**

这条是 `mock-io-guideline.md` 的核心立场：mock 实现必须按真实远端的契约形态来写——`async throws`、错误码、超时、延迟、429 重试、分页 cursor、版本号 OCC——一项都不能省。否则 mock 阶段写出来的代码切真后端时会大面积重写，前期投入全废。

**判断 5：依赖注入要在一个地方完成，不要散落**

`AppDependencyContainer` 是唯一的 Composition Root。所有 Repository、Service、SDK 都在这里组装。这条规则换来的是"换实现"成本极低——Mock 切 Remote、A 实现换 B 实现、登录方式增减，全是改这一个文件。

---

## 4. 可复用资产：如果产品形态明天变了

这家公司还在早期，产品形态发生重大变化是大概率事件——可能从内容 Feed 转向工具向 App，可能从单 Feed 流转向社交化产品，可能跨出 iOS 做 iPad / macOS / watchOS。我把这份工程里的资产按"产品形态依赖度"分了三档：

### 4.1 强复用：产品形态变了也能直接搬

这一档资产**不依赖"内容是什么"这个事实**，是任何 C 端产品都需要的横向基础设施：

#### Analytics SDK（`Core/Analytics`）

完整的事件采集 SDK：Envelope 封装、Queue 批处理、Transport 抽象、磁盘持久化（JSONL）、Redaction（邮箱/手机号/JWT/Bearer 脱敏）、采样、Debug Mirror、Lifecycle 观察。

**产品形态变化下的可复用性**：100%。事件名称会变（`feed_item_exposure` → 别的），但 SDK 本身的事件契约、队列模型、传输边界、redaction 规则、采样策略对任何产品都适用。换产品只需要新写一组 `Trackable` 实现，SDK 一行不动。

#### Remote Config / AB SDK（`Core/RemoteConfig`）

完整的远端配置 + AB SDK：typed `RemoteConfigKey<T>` + 默认值、DID/UID 双 scope、active/pending 双快照（原子切换）、apply policy、磁盘持久化、Auth-driven UID reset、Mock 单边界。

**产品形态变化下的可复用性**：100%。配置 key 列表会变（`feed.prefetch.window` → 别的），但 SDK 的 scope 模型、快照模型、apply 策略、auth 联动对任何产品都适用。

#### Auth 模块（`Features/Auth`）

完整的多渠道登录：Apple / Phone OTP / Email OTP / Email-Password，状态机（`signedOut → authenticating → firebaseAuthed → sessionExchanging → sessionReady|failed`），Firebase ID Token → 自家 Session Token 的 exchange 链路，本地 session 持久化（demo 阶段 UserDefaults，生产换 Keychain）。

**产品形态变化下的可复用性**：≥ 90%。Domain（`AppSession` / `AuthState` / `AuthProvider`）、Data（state machine、3 个 service 协议、validator）几乎不变；只有 Presentation 层的视觉风格（按钮样式、文案、品牌色）会随产品换皮。这是"业务无关、产品有关"的典型 case——状态机和协议是 0 替换成本，UI 层按需重做。

#### Media 管线（`Core/Media`）

`ImagePipeline`（基于 Nuke 封装的封面加载 + 缓存 + 失败兜底）和 `VideoPlaybackCoordinator`（单实例播放编排 + 首帧超时熔断）。

**产品形态变化下的可复用性**：≥ 80%。如果新产品也涉及图片 / 视频（大多数 C 端产品都会涉及），ImagePipeline 几乎零修改可用；播放协调器的"单实例 + 可见门控 + 首帧超时"心智对任何视频场景都成立。

#### SharedUI

当前还相对薄，但定位明确：跨业务可复用的 loading / error / empty / toast 等 UI 原子件。

**产品形态变化下的可复用性**：与产品视觉风格深度耦合，但**接口契约可以保持稳定**——新品换肤时换实现，调用方不动。

#### Composition Root 与 App 层 Bridges

`AppDependencyContainer` 这个文件本身代表的是一种"组装方式"——它在新产品里会被完全重写，但**"用一个 Container 把所有 Mock/Remote 切换、跨 SDK Bridge 装配收敛在一个文件"这套做法是可继承的**。

### 4.2 中复用：产品形态相近就能直接用

#### `App/Composition/AnalyticsAuthBridge` / `RemoteConfigAuthBridge` / `RemoteConfigMetricsBridge`

这三个 Bridge 文件解决的是"跨 SDK 协作但不允许双向 import"的问题。模式（pattern）可复用，**具体文件需要按新产品的 SDK 组合重新写一遍**——但写起来很快，因为模式是明确的。

#### Feed 域的"长列表治理"心智

三页滑动窗口 + 主动驱逐、cursor opaque token 翻页、`FeedRequestCoalescer`（actor 合并请求）、generation 防过期覆盖、网络状态分级降级——**这套机制是"长滚动会话"场景的通用方案**。新产品如果还是 Feed 形态（即使内容变了），代码可以直接搬；如果变成工具向、列表稀疏的场景，这套机制不再需要，但思路（三层乱序防护、资源主动治理）依然可迁移。

#### Mock-as-Real-IO 工程约束

这不是代码，是一份工程契约（`docs/mock-io-guideline.md`）。任何新产品都可以直接继承这套约束——因为它本质上是"如何让 mock 阶段写出可切线上的代码"，与具体业务无关。

### 4.3 弱复用：与当前产品强耦合

#### Feed 主链路（`Features/Feed`）

`FeedItem` 实体结构、Feed 推荐协议、`FeedListViewController` 的列表组织方式——这些都是 Dreamova 当前内容形态的具体投射。**如果产品形态发生质变（不再是 Feed），这一层基本要重写**。但需要强调：底下用到的 Repository 模式、cursor 翻页、actor 合并、generation 防护——这些"方法"会迁到新产品，只是当前的 `FeedItem` 这个具体类型不会迁。

#### AI 编辑链路（`Features/Feed/AIEditing`）

`session → operation ack → preview stream → render job` 这套链路是和服务端 AI 编辑服务的具体契约。**如果产品里不再有 AI 编辑（或者 AI 编辑形态变化很大），这块也要重写**。但"长链路异步 + OCC 版本驱动 + 双通道（stream + polling）+ 失败注入演练"这套设计模式，对任何同类问题（视频转码、图片处理、ML 推理）都成立。

#### Comment 模块（`Features/Comment`）

二级评论结构、bottom sheet 呈现——典型的"内容互动"模块。如果新产品的互动形态变化（比如从评论变成 reactions 或 chat），这块要重写。

### 4.4 一句话总结

**底座（Analytics / RemoteConfig / Auth / Media / SharedUI / Composition 模式）是横向资产，业务功能（Feed / Comment / AI 编辑）是纵向投入。横向资产的设计质量决定了这家公司未来 N 款产品的迭代成本下界，纵向投入只决定当前产品的体验上界。**

这就是我把 Analytics 和 RemoteConfig 做成独立 SDK、把 Auth 模块按"业务无关 Domain + 业务有关 UI"切分、把 Composition Root 收敛到一个文件——这些事情值得在初创阶段投入的根本原因。

---

## 5. 接下来怎么读

- 如果要深入工程结构：`docs/code-architecture.md`
- 如果要看产品行为细节：`docs/product-shape.md`
- 如果要看 Mock 工程约束：`docs/mock-io-guideline.md`
- 如果要看具体技术决策的展开：`interview-architecture-and-solution.md`（Feed + AI 编辑）和 `interview-tech-map-and-common-questions.md`
- 如果要看"我作为全职 iOS 加入之后能做什么、能交付什么价值"：`interview-fulltime-ios-rationale.md`
