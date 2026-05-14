# Dreamova 面试材料：项目背景说明

> 这一篇是 `docs/interview/` 文件夹的"说明页"，给其它面试材料兜底背景。后续每篇 interview 文档默认建立在这个上下文之上，不再重复交代。

## 我在做什么

Dreamova 是一款我正在面试的公司的 iOS 产品——一个带 AI 编辑能力的内容 Feed 流 App。这个仓库不是公司源码，而是我对着产品体验 + 公开信息，**在本地从零复现的一份客户端工程**，用来在面试前把自己代入"如果是我从 0 做这款 App，客户端应该长什么样"。

我刻意没有去拿任何内部资料。复现的目标不是像素级还原他们的实现，而是回答两个问题：

1. **这款产品的客户端形态需要什么**：Feed 长列表 + 视频 + 二级评论 + 内嵌 AI 编辑 + 登录态。这套形态在客户端工程上意味着什么决策？
2. **如果我是这家公司的全职 iOS**，我会怎么把这套东西做成一个能演进、能交付、能被多人维护的工程——而不是一个"能跑起来"的 demo。

## 这份工程里有什么

工程本身基于 UIKit + IGListKit，已经把 Feed、Comment、AI 编辑、Auth、Analytics SDK、Remote Config SDK 这几条主链路按 `App / Features / Core` 三层切了出来；Mock IO 严格按真实远端契约约束自己，未来切真后端只动 Composition Root。具体细节散落在以下文档：

- 工程整体结构：`docs/code-architecture.md`
- 产品形态：`docs/product-shape.md`
- Mock IO 约束：`docs/mock-io-guideline.md`

## interview 文件夹里的其它文档

围绕这份工程，我写了几篇思考文档作为面试输出物：

- `interview-product-and-architecture-overview.md`：产品形态与工程架构的宏观概述，以及如果产品形态变化、哪些模块可复用。
- `interview-fulltime-ios-rationale.md`：我作为全职 iOS 加入 Dreamova 能承担什么职责、能交付什么具体价值、以及我和 AI 工具之间的分工。
- `interview-architecture-and-solution.md`：Feed 流（含 AI 编辑）的客户端设计稿，重心在协议契约与失败兜底。
- `interview-tech-map-and-common-questions.md`：技术图谱 + 高频追问清单。
- `interview-growth-pyramid-pick-rewards.md`：从增长视角出发的 Pick 派生 + 金字塔积分方案，用来回应"产品视角"那类追问。

整套材料的写法都是第一人称、表达观点、承担取舍，不是教科书式的功能罗列。我希望面试官读到的不是"我会用 Swift"，而是"我在这套场景下会怎么判断"。
