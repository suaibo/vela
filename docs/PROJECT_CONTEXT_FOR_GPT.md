# Vela 项目完整上下文交接文档（给 GPT 的背景同步）

## 2026-12-11 交接重点

Vela 服务于想通过日常聊天练习英语的中文学习者。首版供一人使用，Windows 和 Android 共用个人服务。当前分支 `mint/backend-frontend-followups` 已合入前端 `7b7642c`，适合联调，尚未完成真机签收。服务器提供商及启停方案暂搁置。

- **先听人把话说完。** 聊到报名拖到最后一天，搭子可以顺口问 “What made you put it off?”。只有本人追问才解释。词汇页分清搭子先用、本人跟说、后来在新场景自己用出。保留少量原句和「借半句」，不保存整通逐字稿。真实模型能否自然带词仍需确认。
- **记得准确。** PostgreSQL + pgvector 维护有来源、可更正的事实。用户说“刚才那个名字说错了”，涉及两人时先问清再改。学习目标可以追溯到最初，当前只采信有效版本。任意生活事件的长期留存尚未决定。详见[记忆与上下文](MEMORY_CONTEXT.md)。
- **长聊要能接上。** 已实现上下文压缩、恢复点与本通回查。暂不加滚动摘要。加速测试和本机回放无法确认真实一小时麦克风、识别质量及连接连续性。本人曾在 Windows 反馈语音延迟和辨识不清，按要求暂缓排查。

| 接手时要确认的事 | 查阅 |
| --- | --- |
| 当前实现、接口及数据边界 | [后端约定](BACKEND_PLAN.md) · [HTTP 样例](V1_API_EXAMPLES.json) |
| 前端原反馈、当前状态、待决定项 | [九项联调反馈](BACKEND_FOLLOWUPS_FROM_FRONTEND.md) |
| 测了什么、哪里没通过、还缺什么 | [后端推进记录](BACKEND_PROGRESS.md#生产验收边界) · [需要本人参与](BACKEND_PROGRESS.md#待本人决定或参与) |

以下是项目起步时的历史原文。其代码现状、选型和下一步均以以上当前约定为准。早期逐步交接记录可用 `git show 811f498:docs/PROJECT_CONTEXT_FOR_GPT.md` 查阅。

## 项目起步时的交接原文

> **阅读前重要说明**：本文档仅用于完整同步我们此前的全部对话背景、用户真实需求、仓库现有代码现状，以及已经聊到的技术思考方向。**后端架构、数据库选型、开源框架取舍、部署方式与开发细节目前均未最终拍板**——请先基于本文信息与用户充分讨论、给出你的独立判断并共同定调，再进入具体设计与实现。

---

## 1. 项目缘起与用户核心诉求

1. **用户背景与环境**
   - 计算机相关专业在校生，目前在准备考研（刚刚考完数据库系统课程考试），日常主力设备为 **Windows 11 电脑 + Android 手机**。
   - 位于**中国大陆网络环境**（本地有 Clash 等代理工具），并且**有条件在 Google Cloud (GCP) 上部署后端服务**。
   - 本机已有 Flutter 3.38.7 / Dart 3.10.7、Android SDK 36、Python 3.14、Node.js、Chrome（未装 Visual Studio C++ 桌面工具链）。

2. **产品诞生的真实痛点**
   - **长周期坚持痛点**：临近考试（如数据库考试）时目标清晰、人很清醒；面对考研背单词和长期学英语这类战线长的目标，容易陷入“学两天放几天”的内耗与空虚感。因此需要**低门槛、无愧疚感的日常“保底不断链”机制**（例如每天保底 3 分钟或 3 轮对话）。
   - **口语练习核心渴望**：非常想练出一口自然流利的英语、未来能轻松和外国人交流。讨厌枯燥的雅思模板题，想要**像朋友打电话一样的日常吐槽/聊天**；卡壳时允许中英夹杂或随时问“这句英文怎么说”；聊天中**不要每说一句就被打断纠错**，聊完再看地道表达润色卡；同时希望顺手把平时背的考研/高频词汇自然织进对话里逼自己说出口。
   - **“一直在线 + 记得很多东西”的 AI 伙伴愿望**：
     - 希望突破官方 Gemini Live App 单次约 10–15 分钟自然断开的限制，实现**可长时间连续对话**的语音陪伴。
     - 希望它**真正记住关于自己的很多事情**（生活近况、情绪变化、学业目标、人际故事、聊天偏好、英语表达习惯），并且随着时间推移越聊越懂自己。

3. **当前阶段诉求**
   - 用户已经完成了前端 v0.1 雏形体验，明确表示**不想停留在 Demo 玩具级别**，接下来要认真做**生产级、工程化扎实**的后端与记忆系统，再配合客户端做功能与页面升级。

---

## 2. 当前仓库（`D:\english`）的代码现状（客观摸底）

仓库已初始化 Git（`main` 分支），目前只有 **Flutter 客户端 v0.1**，**尚无任何后端代码**。

### 2.1 客户端已具备的部分
- **应用名**：**Vela**（Flutter 包名 `vela`，跨平台脚手架 `android / ios / web / windows`，本地打包了离线字体 `PlusJakartaSans` + `JetBrainsMono`）。
- **设计审美偏好（用户很注重细节与克制感）**：
  - 视觉风格：冷调深空曜石黑（Nocturne Ceramic：`#090A0F` + 克莱因钴蓝 `#2E6BFF` + 冰川青 `#5CE1E6`）与冷白瓷浅色主题（Porcelain Editorial）。
  - **强文案约束**：用户明确反感“AI 味”冗余中文解释、多余英文眉标（Eyebrow）和中英重复贴标签，要求 UI 文案简短有力、自解释。
  - **动效质感**：包含 7 套自研 60fps Bodymovin Lottie 动效（`assets/animations/*.json`，生成脚本在 `tool/generate_lottie_assets.py`）和 60fps 逐字液态柔光流式字幕组件（`lib/widgets/liquid_streaming_text.dart`）。
- **已写的 4 个页面**：
  - `lib/screens/talk_screen.dart`：核心语音光球舞台、场景切换、实时字幕、卡壳求助（`How to say?`）、外放/静音控制、通话结束复盘卡片。
  - `lib/screens/memory_screen.dart`：记忆列表展示、分类筛选、置顶/编辑/删除、查看当前注入的 System Instruction、历史对话摘要列表。
  - `lib/screens/vocab_screen.dart`：7 天保底打卡进度、活跃词库（开关控制是否注入对话）、收藏的地道润色卡。
  - `lib/screens/settings_screen.dart`：Demo/Live 模式切换、Gemini API Key 与自定义反代 Host 配置、人设音色、主题切换、AE 动效实验室。
- **已写的客户端核心服务**：
  - `lib/services/gemini_live_service.dart`：实现了 Gemini Live `BidiGenerateContent` WebSocket 协议客户端（支持自定义反代 Host/TLS，首帧顶层带 `contextWindowCompression.slidingWindow` 与 `sessionResumption`，支持解析音频/转录/打断/`sessionResumptionUpdate`/`goAway` 自动重连）。**注意**：尚未接入 Gemini Live Function Calling（`tools` / `toolCall` / `toolResponse`）。
  - `lib/services/gemini_rest_service.dart`：客户端直连 Gemini REST 的基础封装（文本对话兜底、结束单次 JSON 抽记忆、生成润色卡、How to say）。
  - `lib/services/audio_engine.dart` & `audio_player_web.dart` / `audio_player_io.dart`：麦克风 16kHz PCM 采集与 24kHz PCM 播放；另配了 `speech_synthesizer_web.dart` 仅用于离线 Demo / REST 模式的本地英文朗读（与真实 Live 音频管线隔离）。
  - `lib/models/vela_models.dart`：客户端当前数据结构（`MemoryItem`, `MemoryCategory`, `VocabItem`, `NativePolishCard`, `TranscriptTurn`, `ConversationEpisode`, `DailyProgress`, `AppSettings` 等，可按需演进重构）。

### 2.2 当前记忆实现的真实局限（为什么只是 v0.1 原型）
- **存储极简且单机割裂**：Android 端仅为本地扁平 SQLite 6 张表（`lib/data/vela_storage_io.dart`），Web 端为 `SharedPreferences` JSON，**手机与电脑完全不同步**。
- **零向量、零图谱、零全文检索**：没有任何 Embedding、向量相似度、图关系或 BM25 索引。
- **写入非常粗糙**：只在结束对话时用单次 Prompt（`lib/services/prompt_builder.dart`）让 LLM 看着前 20 条旧记忆肉眼防重输出 JSON；**没有时间锚定、实体消歧、冲突消解或历史状态失效机制**。
- **零生命周期管理**：没有 `last_accessed_at`、没有召回统计、没有艾宾浩斯衰减/冷归档、没有碎片事件向上归纳压缩。
- **零动态召回**：开场把 `pinned + 最近 12 条 + 最近 5 场摘要` 直接硬拼进 `systemInstruction`，通话中途无法按话题检索久远记忆，也没有 Token 预算控制。

---

## 3. 用户关心的核心后端与记忆工程议题（待与你深入讨论定调）

用户明确提出，后端绝不能随便糊弄，希望和你重点探讨并敲定以下几大板块的架构基调：

### 3.1 数据库与存储选型（结合 Google Cloud 部署）
- 用户问及的候选方向：**SQLite 普通关系库、Qdrant 向量数据库、Neo4j 图数据库**（以及 PostgreSQL + `pgvector` 等单库/多库混合方案），选其中一个还是组合方案？各自在个人长期伴侣规模、延迟、开发复杂度与 GCP 成本/内存占用上的利弊是什么？
- 部署载体可能放在 **Google Cloud**（例如单机 VM Docker Compose vs Cloud Run + 托管库，以及是否顺便承担国内网络访问 Gemini API 的中转代理角色）。

### 3.2 完整的记忆工程化链路
用户特别强调要认真设计每一段工程步骤，包括但不限于：
1. **记忆分层（Memory Stratification）**：如何划分短期工作记忆、情景记忆（Episode）、长期语义/事实记忆、核心画像、以及面向英语口语学习的词汇/错因记忆层。
2. **生命周期、遗忘与压缩（Lifecycle）**：
   - 模仿人类**艾宾浩斯遗忘曲线**，定期对长期未被召回（`last_accessed_at` 过久）且权重低的边缘节点进行归档或剪枝；
   - 将高频出现的零散事件合并归纳为更高维度的摘要/洞察节点。
3. **Ingestion（写入与加工管线）**：触发时机（会话中 vs 会话后异步）、相对时间解析、信息抽取、实体消歧与去重、事实冲突消解与版本/时态演进、向量化与入库等完整步骤。
4. **Retrieval（召回与重排管线）**：多路召回（向量/关键词/图扩展）、融合重排（相关性 + 时效衰减 + 重要度等）、实时语音场景下的低延迟控制、以及在 Gemini Live 实时通话中如何触发动态回忆（如 Function Calling）。
5. **Prompt Assembly（提示词装配）**：如何把不同层级、不同时间状态的记忆在有限 Token 预算内干净、不冲突地装配给模型。

### 3.3 成熟开源方案的参考与取舍
- 用户主动了解过 **Graphiti（Zep）**、**Cognee** 等开源记忆框架，希望结合 Vela（实时语音口语陪伴 + 个人长期记忆演化）的产品方向来评估：
  - 我们此前初步聊过的一个观点供参考（**非定论**）：Graphiti 的双时态图谱与事实冲突失效理念非常贴合动态个人对话，而 Cognee 更偏向静态文档语料的 ETL/GraphRAG；同时原生框架往往缺少艾宾浩斯遗忘归档和英语学习专属层。
  - 请你独立给出你的判断与足够充分的理由：是直接引入某个框架二次封装、借鉴其核心思路自研、还是结合其他成熟方案（如 Mem0 / Letta 等）？

---

## 4. 协作起点建议

你现在已经掌握了我们此前全部值得知道的背景。建议下一步先：
1. 按需快速浏览仓库里的 `lib/models/vela_models.dart`、`lib/services/gemini_live_service.dart`、`lib/services/prompt_builder.dart` 确认前端现状；
2. 针对第 3 节的几个架构基调问题，和用户把**存储方案、开源框架取舍、记忆全链路设计与 GCP 部署方式**讨论透彻并共同拍板；
3. 定好基调后再分阶段落地后端工程。
