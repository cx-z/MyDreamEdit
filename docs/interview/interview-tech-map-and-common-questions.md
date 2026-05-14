# Dreamova 面试讲解稿（二）：技术图谱与高频问题清单

> 目标：把“用了什么技术”升级成“为什么这样选、常见坑怎么解”。  
> 建议时长：10~15 分钟，可与架构稿组合成 30 分钟完整输出。

---

## 1. 技术图谱总览（从上到下）

可以把 Dreamova 的技术栈分成 6 层来讲：

1. **UI 交互层**：UIKit + IGListKit + UISheetPresentationController  
2. **业务编排层**：Feed / Comment / AIEditing Coordinator + ViewModel  
3. **数据抽象层**：API Protocol + Repository + Mock/Remote Provider  
4. **媒体能力层**：Nuke 图片管线 + AVFoundation 播放 + Playback Coordinator  
5. **运行时与策略层**：Runtime Flags + NWPathMonitor 弱网感知 + 预取/自动播放策略  
6. **可观测与缓存层**：os.Logger 指标 + Bootstrap Cache（UserDefaults）

面试里建议先画这个 6 层，再展开每层关键问题。

---

## 2. 技术栈拆解 + 常见问题

以下每个小节都按“技术定位 -> 高频问题 -> 回答要点”组织，方便你直接对答。

## 2.1 UIKit（纯代码 UI）

### 技术定位

- 用 UIKit 保证列表与媒体场景下的性能可控。
- 纯代码布局，避免 Storyboard 合并冲突和复杂页面维护成本。

### 高频问题

1. 为什么不用 SwiftUI？  
2. 纯代码布局在多人协作时如何保持一致性？  
3. 如何处理复杂页面的状态同步和复用问题？

### 回答要点

- 我这里不是“SwiftUI 不行”，而是“当前目标更适合 UIKit”。这个项目核心是 Feed 长列表 + 视频叠层 + 底部弹层，UIKit 在生命周期、滚动性能、复杂手势协同上更可预测，排障成本也更低。  
- 纯代码布局的关键不是“写得快”，而是“边界清晰”：Cell 只渲染和抛事件，SectionController 做对象绑定，ViewController 做页面级编排，这样多人协作时冲突少、定位快。  
- 为了避免纯代码 UI 难维护，我会强调三条团队规则：统一约束写法（比如先 addSubview 后约束）、统一命名（`setupViews/setupLayout`）、统一复用策略（`prepareForReuse` 必清状态）。  
- 面试官如果追问“状态同步”，可以补一句：我把“状态源”放在上层对象，Cell 每次 `configure` 都是幂等渲染，避免在 Cell 里偷偷存业务状态导致复用污染。

---

## 2.2 IGListKit（列表引擎）

### 技术定位

- 让每个业务对象对应一个 SectionController，天然适配 Feed 多状态卡片。
- 降低大列表中“整页刷新”的成本和抖动。

### 高频问题

1. 为什么不用原生 DiffableDataSource？  
2. IGListKit 在高频更新时如何避免抖动？  
3. SectionController 会不会造成对象过多？

### 回答要点

- 选 IGListKit 的核心原因是“对象级更新”：Feed 卡片里点赞、收藏、评论、编辑态是独立变化的，用 SectionController 可以精准刷新对象，而不是整页抖动。  
- 我会把稳定性重点讲在 `ListDiffable`：`id` 必须稳定，`isEqual` 必须可预期。只要 identity 和 equality 设计对了，局部 reload 的体验会非常稳。  
- 高频更新避免抖动，我通常做三件事：第一，不在 `cellFor` 做重逻辑；第二，状态变更尽量聚合后再触发更新；第三，避免同时发起多次批量刷新。  
- “SectionController 太多会不会重？”这题可以这样答：Controller 实例多不等于重，关键是每个实例只做小职责；真正重的是 Cell 内的媒体加载和布局抖动，这部分才是优化重点。

---

## 2.3 Swift Concurrency（`async/await` + `Task` + `actor`）

### 技术定位

- 请求链路统一用异步语义，Mock 和 Remote 保持同一调用形状。
- `actor` 用于请求合并，减少并发竞态。

### 高频问题

1. 你们怎么处理并发请求重复发起？  
2. 如何防止“旧请求覆盖新状态”？  
3. 什么时候用 `actor`，什么时候只用锁？

### 回答要点

- 并发重复请求我分两层处理：仓库层用 `actor` 做请求合并（同一个 key 共享同一个 in-flight task），页面层再做 generation 防过期覆盖。两层叠加后，重复请求和乱序覆盖都能被挡住。  
- generation 的价值在于“用户动作优先级”：比如用户先触发 A 请求又马上下拉刷新触发 B，请求 A 晚到时必须丢弃，不能回写旧数据。  
- `actor` vs `lock` 的判断标准是：如果只是一个同步临界区，锁够用；如果是“异步任务状态 + 生命周期 + 去重”这种跨 await 的共享状态，`actor` 更安全也更易读。  

**伪代码（请求合并 + 过期响应拦截）**

```swift
actor RequestCoalescer {
  var inFlight: [String: Task<Response, Error>] = [:]

  func execute(key: String, op: @escaping () async throws -> Response) async throws -> Response {
    if let task = inFlight[key] { return try await task.value }
    let task = Task { try await op() }
    inFlight[key] = task
    defer { inFlight[key] = nil }
    return try await task.value
  }
}

// 页面层
currentGeneration += 1
let g = currentGeneration
let resp = try await repo.fetch()
guard g == currentGeneration else { return /* 丢弃过期响应 */ }
apply(resp)
```

---

## 2.4 数据层（Repository + API 协议抽象）

### 技术定位

- UI 不直接依赖具体数据源；
- 通过 `FeedAPI` 协议在 Mock 与 Remote 之间平滑切换；
- Repository 统一收口请求、映射、并发控制。

### 高频问题

1. 为什么不让 VC 直接调 API？  
2. Mock 和真实 API 怎么做到可切换？  
3. Repository 会不会变成“大杂烩”？

### 回答要点

- 如果 VC 直接调 API，短期看省代码，长期会出现三个问题：一是页面知道太多协议细节；二是 Mock 切 Remote 时要改很多 UI；三是测试粒度只能做到页面级，很难做数据层验证。  
- 我把切换点收敛在 Composition Root（依赖注入），业务层只依赖 `FeedAPI` 协议。这样面试时可直接说“替换实现，不改调用方”，这就是可演进架构的价值。  
- Repository 的边界我会明确：只做“请求编排、DTO->Domain 映射、并发去重、错误归一化”；不放 UI 状态，不放页面文案，不放视图逻辑。  
- 如果面试官问“Repository 会膨胀吗”，可补充：当仓库出现明显业务分叉时，往上拆 use case service，而不是继续把所有逻辑塞在一个 repository 里。

---

## 2.5 分页技术（Cursor + Load More + Retry）

### 技术定位

- 使用 cursor 分页模型，支持 feed 数据动态变化。
- 支持首屏缓存水合、下拉刷新、滚动触底加载。

### 高频问题

1. 为什么选择 cursor，而不是 page number？  
2. 如何避免 load more 重复触发？  
3. 429 限流如何处理？  
4. 刷新和加载更多并发时如何保证一致性？

### 回答要点

- cursor 分页比 page number 更适合 Feed：因为 Feed 数据会被插入和重排，page=3 在下一秒可能不再是同一批数据，cursor 能更稳定表达“从哪里继续读”。  
- load more 幂等我会讲成“多重闸门”：`hasMore`、`loadingMore`、`nextCursor`、`requestedLoadMoreCursor` 四个条件共同决定是否发请求，避免滚动抖动造成的重复触发。  
- 刷新和加载更多并发时，靠 generation + cursor 一致性双保险：generation 防旧请求覆盖新刷新，cursor 检查防 append 到错误位置。  
- 限流处理强调工程性：优先遵守 `Retry-After`，否则指数退避加 jitter，避免客户端集体同一时刻重试导致二次雪崩。  

**伪代码（加载更多幂等 + 限流重试）**

```swift
func loadMoreIfNeeded() {
  guard hasMore else { return }
  guard loadingState != .loadingMore else { return }
  guard let cursor = nextCursor else { return }
  guard requestedLoadMoreCursor != cursor else { return }

  requestedLoadMoreCursor = cursor
  loadingState = .loadingMore
  requestPage(cursor: cursor)
}

func requestWithRetry() async throws -> Response {
  var attempt = 0
  while true {
    do { return try await api.fetch() }
    catch let .rateLimited(retryAfter) where attempt < maxRetries {
      let delay = (retryAfter ?? backoff(attempt)) + jitter()
      try await sleep(delay)
      attempt += 1
    }
  }
}
```

---

## 2.6 媒体栈（Nuke + AVFoundation）

### 技术定位

- 封面图由 Nuke 统一加载与缓存；
- 视频由 AVPlayer 播放，配合 Coordinator 管理单活播放；
- 首帧有超时兜底与指标记录。

### 高频问题

1. 为什么视频场景还要重点做封面预取？  
2. 自动播放策略怎么避免性能抖动？  
3. 首帧超时如何处理用户体验？  
4. 为什么要限制同时只播放一个视频？

### 回答要点

- 为什么先做封面预取：因为用户感知的是“能不能顺畅刷”，不是“是否每张都秒播”。先把封面稳定展示，可以显著降低卡顿和白屏感。  
- 自动播放策略我会强调“选择机制”而不是“见到就播”：只从可见视频里选一个可见面积最高的候选，达到阈值才播放，不达阈值就全部停止。  
- 单活播放（同一时刻一个视频）是很实用的工程折中：CPU/GPU、解码器、带宽占用都可控，滚动时也不会出现多路音画竞争。  
- 首帧超时兜底是稳定性关键：到达超时上限仍未进入播放，就主动熔断并回退封面，避免 cell 长时间处于“假播放”状态。  

**伪代码（候选播放 + 首帧超时兜底）**

```swift
func updateAutoplay() {
  let candidate = visibleVideoCells.max(by: { $0.visibleRatio < $1.visibleRatio })
  guard let c = candidate, c.visibleRatio >= threshold else {
    playback.stopActive()
    return
  }
  playback.activate(itemID: c.itemID) // 内部会先停掉旧 active
}

func startPlayback(itemID: String) {
  scheduleTimeout(seconds: 2.5) { fail("first_frame_timeout") }
  player.play()
}

func onPlayerStatusPlaying() {
  cancelTimeout()
  markFirstFrameSuccess()
}
```

---

## 2.7 网络状态评估与运行时策略（Path + Request + Media + Flags）

### 技术定位

- 用 `NWPathMonitor` 提供路径信号（offline/constrained/expensive/normal）；
- 请求层通过超时/429/服务失败滑动窗口评估可用性；
- 媒体层通过视频首帧失败率评估可播放性；
- Runtime Flags 控制自动播放、预取窗口、超时阈值等策略。

### 高频问题

1. 为什么不用固定策略，而要动态策略？  
2. 为什么不用单一弱网布尔值？  
3. Runtime Flags 会不会引入配置混乱？

### 回答要点

- 动态策略的本质是“按风险分配资源”：状态健康时追求体验上限（更大预取窗口、可自动播放），状态退化时优先保可浏览。  
- `NWPathMonitor` 给的不是精确带宽，而是路径环境信号，所以只能回答“连通风险”，不能单独回答“服务能否稳定响应”。  
- 需要把路径 + 请求 + 媒体三类信号合并成统一状态，才能覆盖“有网但被限流”“有数据但视频首帧失败”等中间态。  
- Runtime Flags 的价值在于“无代码改动调策略”：阈值、窗口、超时都可配置，便于压测和灰度。  
- 为了防止配置失控，我会加三条约束：有默认值、有限制区间、命名可读（例如 `DREAMOVA_PREFETCH_WINDOW_WEAK` 一眼看出作用域）。

**伪代码（分级降级决策）**

```swift
state = evaluate(pathSignal, requestWindow, videoFirstFrameWindow, cacheAvailability)
switch state {
case .healthy:
  prefetchWindow = normalWindow
  shouldAutoplay = true
case .weakConnection, .serviceRateLimited, .mediaDegraded:
  prefetchWindow = weakWindow
  shouldAutoplay = !disableAutoplayOnWeakNetwork
case .offlineWithCache, .offlineNoCache, .serviceUnavailable:
  prefetchWindow = 0
  shouldAutoplay = false
}
```

---

## 2.8 可观测性（os.Logger 指标埋点）

### 技术定位

- 记录关键链路：首屏、加载更多、重试、丢弃、图片加载、视频首帧。
- 支持采样率控制，兼顾可观测性和成本。

### 高频问题

1. 你们如何证明方案有效？  
2. 指标埋点和业务代码耦合如何控制？  
3. 为什么原型阶段就做指标？

### 回答要点

- 我把指标分成三类：性能类（首屏耗时、加载更多耗时）、稳定性类（请求失败/重试/丢弃）、体验类（图片成功率、视频首帧成功率）。三类合起来才足够解释“用户到底顺不顺”。  
- 埋点不分散在各处字符串拼接，而是统一收口到 `FeedMetricsRecorder` 的事件枚举，后续加字段或改日志平台时成本低很多。  
- 原型阶段就埋点不是“过度设计”，而是为了更早发现架构短板：比如没有 requestID 时你根本追不清哪个响应覆盖了哪个状态。  
- 面试可加一句：采样率可控（`0~1`），能在调试期全量、生产期采样，兼顾诊断能力和成本。

---

## 2.9 本地缓存（Bootstrap Cache）

### 技术定位

- 将首屏分页结果按 tab 缓存在 UserDefaults；
- 有 TTL 约束，过期自动失效。

### 高频问题

1. 为什么不用数据库？  
2. 缓存一致性怎么保证？  
3. 这算离线能力吗？

### 回答要点

- 这个缓存设计目标非常克制：只解决“首屏体感速度”，不解决离线一致性，所以选 UserDefaults 足够，复杂度和收益比最高。  
- 一致性策略是“短期可用 + 快速校准”：先展示缓存，再回源拉首屏覆盖；同时用 TTL 控制生命周期，避免陈旧数据长期驻留。  
- 如果面试官追问为什么不是数据库：可以回答“数据库适合复杂查询和离线优先，这里是单页快照缓存，数据库反而增加维护负担”。  
- 后续若演进到离线能力，可以平滑升级：保留缓存接口不变，把存储从 UserDefaults 换成更强的持久层即可。

**伪代码（首屏缓存水合）**

```swift
if let page = cache.load(tab), page.age < ttl {
  render(page.items)              // 快速出首屏
}
let fresh = try await repo.fetchFirstPage(tab)
render(fresh.items)               // 回源校准
cache.save(tab, fresh)
```

---

## 2.10 AI 编辑链路（Session + Operation + Preview Stream + Render Job）

### 技术定位

- 在 MyWord Feed 卡片里提供可交互 AI 编辑体验（改服装颜色、换脸、HQ 渲染）。
- 链路形态与生产系统同构：`createSession -> applyOperation -> streamPreview -> startRender/pollJob`。
- 通过 Repository 把 SessionAPI / PreviewAPI / RenderAPI 编排起来，UI 只处理状态。

### 高频问题

1. 这是真 AI 还是 UI 演示？  
2. 为什么要拆成 session / operation / preview / render 四段？  
3. 如何保证编辑状态一致，不被异步时序搞乱？  
4. 预览为什么用 stream，渲染为什么用 polling？  
5. 失败场景怎么测，不会只测 happy path 吧？

### 回答要点

- 这不是“只改按钮文案”的演示，而是完整异步状态机。后端和模型是 mock，但调用链路、时序关系、错误模型都按真实系统设计。  
- 四段拆分的原因是解耦职责：session 管上下文生命周期，operation 管增量编辑意图，preview 管低延迟反馈，render 管高质量离线计算。这样每段都可以独立演进。  
- 一致性靠 version 驱动。每次操作提交都会带 `expectedVersion`，服务端（mock 引擎）返回 ack 后推进 `currentVersion`，UI 以 ack/preview 的版本为准，不靠“谁先回来”。  
- 预览用 stream 是因为用户要“马上看到变化”；渲染用 job/polling 是因为它天然是长任务，且 polling 方案对 demo 环境和弱网更稳。  
- 可测性来自场景化 mock：可配置 session/ack/preview/render 的延迟和失败注入（比如每第 N 次操作失败、第 2 次 poll 后 render fail），能稳定复现实战问题。  

**伪代码（AI 编辑主链路）**

```swift
session = await repo.createSession(feedItemID)
stream = await repo.previewStream(session.sessionID)

op = FeedEditOperation(expectedVersion: session.currentVersion + 1, ...)
ack = await repo.applyOperation(op)
state.version = ack.preview.version

job = await repo.startRender(session.sessionID, targetVersion: state.version)
repeat { job = await repo.fetchRenderJob(job.jobID) } until terminal(job.status)
if job.status == .succeeded { card.playURL = job.artifact.playURL }
```

**伪代码（失败注入与演练）**

```swift
if flag.failOperation && expectedVersion % 4 == 0 {
  throw operationRejected
}
if flag.failRender && pollCount >= 2 {
  return .failed("Mock render failure")
}
```

---

## 3. 跨技术栈综合追问（最常见）

这些是面试官很爱问的综合题，可以提前准备：

1. **“Feed 在弱网下卡顿严重，你会先看哪里？”**  
   - 先看指标（首帧、图片失败率、重试次数）  
   - 再看策略（预取窗口、自动播放是否禁用）  
   - 最后看资源抢占（是否多视频并发播放）

2. **“你怎么平衡用户体验和资源消耗？”**  
   - 可见比例门控播放  
   - 单活播放协调  
   - 弱网降级 + 预取窗口动态调整

3. **“如果明天接入真实后端，改动会很大吗？”**  
   - 主要改 Composition Root 注入和 `FeedAPI` 实现  
   - UI 与交互主逻辑几乎不动  
   - 这是协议抽象与仓库边界的直接收益

4. **“为什么这个项目值得拿来聊工程能力？”**  
   - 不只是功能完成，而是把竞态、错误、弱网、可观测性提前工程化  
   - 体现了从 demo 到 production-ready 的迁移思维

5. **“AI 编辑这块如果切真后端，要改多少？”**  
   - 主要替换 `MockFeedEditSessionAPI/PreviewAPI/RenderAPI` 的实现  
   - `FeedEditRepository`、`FeedEditViewModel`、卡片交互入口基本保持不变  
   - 这正是“接口稳定 + 实现可替换”架构的收益

---

## 4. 面试表达模板（可直接复述）

你可以用下面这段作为技术图谱开场：

“这个项目我重点做了两件事：第一，把 Feed 数据链路从 UI 直读 mock，升级成 API 协议 + Repository 的真实 IO 形态；第二，把媒体链路做成了可控策略系统，包括封面预取、自动播放门控、首帧超时兜底和弱网降级。这样它既能快速演示，也能平滑接线上。”

然后接一句：

“如果您愿意，我可以先展开分页和视频方案，这两块最能体现并发控制和性能取舍。”

---

## 5. 30 分钟组合建议

把本稿和《工程架构与技术方案》组合时：

- 前 18 分钟讲架构 + 分页 + 视频  
- 后 12 分钟按技术图谱回答追问  

这样可以做到：

- 有系统视角（架构）  
- 有硬细节（分页与媒体）  
- 有工程深度（竞态、降级、观测）  
- 有可迁移思路（Mock 到 Remote）
