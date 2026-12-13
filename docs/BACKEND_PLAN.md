# Vela 后端约定

更新于 2026-12-13。这是当前方案，后续决策直接修订此页。

## 单人生产 V1 的收尾范围

「测试文字接口」仅在收到有效可见文本后报成功，HTTP 可达与语音连接分别判断。

计时从首次发送非空文字或本人语音字幕首次定稿开始，到挂断结束。未发言不累计。历史记录不重算。

单机词条只累计提及，同一通同一词最多增加一次，不自动改自评。历史计数按提及展示。个人服务按场次与原句归属展示。

**对话入口。** Vela 面向希望在日常对话中用英语、积累表达的人。用户直接开聊，无需选择话题。普通通话沿用已选词单，在话题合适时带出目标词，用户主动问再解释。考研词库是可选词源。首页不预设考试经历、学习计划或练习场景。

首次进入且没有密钥时，通过三步引导完成每日目标与纠错风格、搭子音色与称呼，以及 Gemini API Key 配置（支持复制 AI Studio 地址、点击从剪贴板粘贴、测试文字接口，或暂不配置先试聊文字演示、也可直接跳过）。默认主机与模型无需填写；首次配置真实语音且仍有预置示例时提示一键清空示例（含预置打卡进度，保留自建记录与真实通话）。首次发起 Live 语音前弹出一次麦克风用途与隐私预告知，同意后不再重复打扰，也可切换先打字。Android 未配置 Live 或选择演示时，「更多」显示「文字演示」，键盘可打字，「设置语音」在应用内打开配置。保存后由用户主动开始，连接和麦克风都就绪才提示可以说话（首轮前单机提示今日首词，个人服务提示本通计划首词，空计划不展示，首条字幕到达后收起）。麦克风不可用时提供打字和重试。测试文字接口仅验证 REST。单机未配置个人记忆服务时，记忆页隐藏「云端事实」、词库页无待收项时隐藏「待收表达」，预置数据标注「示例」并可在记忆页一键清空。

首页待机时顶栏左为「今日词单」胶囊、居中为搭子身份胶囊（Live 模式附 `Gemini Live`）、右为「更多」；帆船居中，未配置语音且帆船下方空间充足时显示可点击的「语音未配置」胶囊；底部保留居中融合输入坞（点按打字直接聚焦输入框、左下 `How to say?`、右下语音主按钮）与导航。开始后帆船向上移动，下面显示最近对话。右上角可展开本次对话的全屏字幕，收起或系统返回不挂断。键盘弹出或可用高度不足时优先给字幕与通话操作留空间。字幕只使用现有会话内存，不新增逐字稿存储。

**12 月 13 日 · 已完成真实 Gemini 四阶段核心验收，进入可日常试用候选阶段（未签收完整 1 小时真人长聊与正式发布）。** 首版供一人使用。证据和复跑入口见[后端推进记录](BACKEND_PROGRESS.md#生产验收边界)。服务商、主机选型和启停策略暂不评估。

| 验收项 | 已验证 | 签收还需要 |
| --- | --- | --- |
| 1. 前后端约定 | 本机 HTTP、回执、事实、原句、借词与进度，以及 **Android 真机 + PC HTTP 连同一临时个人服务** 的真实写入、冷重启读回、跨端修改、`412` 版本冲突与撤回。详见[原反馈清单](BACKEND_FOLLOWUPS_FROM_FRONTEND.md)。 | 原生 Windows 桌面客户端构建就绪后的双端实机交叉读写。 |
| 2. 客户端 | Flutter 分析、163 项单测、舞台脚本、独立 profile 包切页/滚动，以及 **V2307A 真机麦克风/原生 `AudioTrack` 无卡顿流式播音/打断/静音/切文字/3s 退后台返回/挂断重拨**；Live 已迁至 `realtimeInput.audio`、REST 连通性探针已对 2.5/3/4 模型关闭思考预算。 | 正式发布签名、Windows Visual Studio C++ 工具链与原生端构建，以及本人开口的口音/外放回声/偶发慢帧主观验收。 |
| 3. 数据恢复 | 隔离库备份、恢复接管与退回。 | 在另一物理介质上演练还原和回读。本机 C、D 同盘。 |
| 4. 真实使用 | 免费层额度已核对（`2.5-native-audio` 1M TPM、`3.8/4-live` 65K TPM）；**九大真实 Gemini 对话场景（含 3 次重复对比）、240 轮密集全词表落盘，以及 17.26 分钟真实 Live 会话（实测 1 次 `GoAway` 与 1.1s 续接及轮换后记忆召回）** 均已完成。 | 约一小时连续多轮换真实语音与耗电验收、真人开口实测、以及 2027-03-31 默认预览模型到期前的替代模型复跑。 |

长聊遵循 [Gemini 会话管理](https://ai.google.dev/gemini-api/docs/live-session)，开启上下文压缩和会话恢复，GoAway 后尽量等最新恢复点。[模型生命周期](https://ai.google.dev/gemini-api/docs/deprecations)和实际可用性应在签收时按项目核对，需同时验证文字回退与结构化润色。

**停止线。** 跨端接入、凭据与隐私、数据误写或丢失、无法挂断保存或恢复、关键接口契约和长聊续接方面的发布阻断项必须关闭。上述四项在同一候选上签收后封版。词性提示微调、扩充罕见措辞、Graphiti 再选型、滚动摘要和「接着聊这件事」留给以后。词义偶有偏差已知；若真实使用出现系统性错归用户、未确认改事实，或建议频繁打断聊天，按主流程缺陷处理。Android 本机录音是独立客户端事项。

`POST /v1/recall` 对“最初的口语目标”取查询时刻以前最早有值的记录与来源。普通提问只看当前版本，撤回后当前未知，永久删除后也查不到旧记录。只把本人明确表达的学习目标或话题写入现有字段，暂不自动收集其他生活事件。

首版的跨会话记忆承诺限于当前可验证的搭档、住址、练习安排、学习偏好和词汇证据。开放生活话题仍待产品决定。历史独立英文小样本中，12 道可答题均未取回所需来源，2 道未知题正确拒答。扩大该承诺会改变首版验收范围。[公开样本与逐题结果](MEMORY_CONTEXT.md#longmemeval-公开小样本的首次来源检查)

### 给前端的 V1 接口样例

#### Antigravity 联调交接

**V2 接入现状。** 云端事实的加号在个人模式下新建结构化事实，「本机记忆」仍在设备上新增。词条原句删除附当前版本，冲突后重读再确认。挂断请求已带 timing。记忆页「通话记录 → 跨设备通话与进度」打开时读取最近七天与前 25 通，按需加载更早记录。这里按北京时间和本机目标分钟数统计，Windows 和 Android 需使用同一目标。词库首页和对话页即时练习进度仍属本机，避免把本机历史再加到共享统计中。共享词单后台逐页读取并按视口渲染，大词单的服务端筛选尚未做成前端控件。

跨设备历史用 `GET /v1/episodes?limit=25`。每项含 session_id、首末发言时间、user_turns、saved、limited_turns 及可空的 finished_at、duration_seconds。下一页原样发送 next 对象里的 before、before_id。摘要可由页面按计数展示。挂断时向原 PUT 请求附可选 `timing: {"finished_at":"2026-12-10T08:10:00Z","duration_seconds":180}`，重试复用同一请求。旧客户端的日期取末次发言，时长显示未知；最早期连日期也缺的回执仅支持按会话核对。

保底页用 `GET /v1/progress/daily?timezone=Asia%2FShanghai&floor_minutes=3`。读最近七日的 turns、known_seconds、untimed_calls、floor_met 和 confirmed_streak_days。两端使用同一时区和目标。跨午夜的整通归到结束当地日，以会话 UUID 去重，当前通话挂断提交后才计入。旧记录如有未计时通话，只有已知秒数或轮数足以证明达标时才返回 true，否则返回 null，界面显示“时长未记录”。本机 Demo、未上传的旧记录和润色卡仍留在本机。

删除原句时把列表中显示的 revision 以一个带双引号的正整数放进 `If-Match`（例如 `"2"`）。匹配返回 204，旧版或已被另一端删除返回 409，重新读取后交由用户决定。原句接口沿用编辑冲突的 409；个人事实的条件写继续使用 412。旧版无请求头删除继续按原契约执行。

`GET /v1/vocab/plan` 最多返回三个勾选词，未入选过的优先，随后按上次入选时间从早到晚轮换。同一时间组内把自评已内化的词放到后面，再按最近编辑、词条顺序排列。

个人词单 `GET /v1/vocab/targets` 接受可组合的 `q`（英文词条或中文释义子串）、`selected`（true/false）和 `self_status`（queued/spokenInChat/naturalized）。首屏请求一页，后续沿用相同筛选条件把 `next` 传到 `after`；切换筛选时从第一页开始。

记忆页手动新增用 `POST /v1/facts`，请求示例 `{"subject":"user","field":"feedback_timing","value":"after_chat"}`。field 的八个选项为 home_city、practice_partner、practice_date、database_exam、feedback_timing、speaking_goal、preferred_topic、used_expression；subject 默认 user，home_city 也可指定人名。每次新增生成一个 UUID 作为 `Idempotency-Key` 并在重试时复用。201 返回事实、Location 和 ETag，重试返回 200 和当前版本。409 时重读现有事实再编辑，410 表示此前创建的事实已删除，422 包含字段和原因。

以下路径以个人服务根地址为起点。通话控制器已负责开场、挂断和回执重试，页面直接订阅它的状态。词汇与事实页面需要补齐以下读取和编辑动作。可用同一组 [44 个 HTTP 样例](V1_API_EXAMPLES.json) 开发。

| 页面 | 方法与路径 | 页面验收 |
| --- | --- | --- |
| 词汇选择 | `GET /v1/vocab/catalog?q=…`，`GET /v1/vocab/targets`，`PUT` 或 `DELETE /v1/vocab/targets/{word}` | 词库按 `next_offset` 翻页，个人词单按 `next` 传 `after`。编辑时保留词条完整字段，`selected` 控制后续通话，`meaning_zh` 可填“推迟”。 |
| 原句记录 | `GET /v1/vocab/targets/{word}/examples`、`GET /v1/vocab/targets/{word}/practice`，`PATCH` 或 `DELETE /v1/vocab/targets/{word}/examples/{id}` | 原句使用 `sentence`、`spoken_at`、`session_id`、`role` 和 `kind`。报名例应见搭子的提问和本人的跟说；隔天体检应见本人原句。编辑带 `revision`，409 时刷新；删除成功为 204。原句按 `next_offset` 翻页。 |
| 借半句 | 明确求助后 `POST /v1/vocab/wording`；回顾用 `GET /v1/vocab/borrowed?session_id={uuid}`；`PUT /v1/vocab/borrowed/{id}/accept` 或 `DELETE /v1/vocab/borrowed/{id}`；已收入来源用 `GET /v1/vocab/targets/{word}/borrowed` | 搭子给的表达由本人选择收入；收入后可回查来源。词汇复习用 `GET /v1/vocab/review` 和 `PUT /v1/vocab/targets/{word}/reviews/{review_id}`，同一次评分重试复用 UUID 和 `previous_review`。 |
| 个人记忆 | `GET /v1/facts`、`GET /v1/facts/{ref}`、`GET /v1/facts/{ref}/history`、`PATCH` 或 `DELETE /v1/facts/{ref}` | 用返回的 `version` 作为 ref。编辑、撤回和删除传最近读出的 `ETag` 到 `If-Match`。412 时重读后让用户复核；删除成功为 204。 |
| 通话与挂断 | `GET /v1/ready`、`GET /v1/vocab/plan`、`POST /v1/recall`、`POST /v1/clarification`；`PUT /v1/sessions/{uuid}`、`GET /v1/sessions/{uuid}/receipt`、`POST /v1/sessions/receipts` | 设置更改在下一通生效。回顾使用 `ConversationEpisode.memoryCountLabel` 和 `memoryReceiptDetail`，本机写入问题来自 `SessionReflectionBundle.localSaveIssue`。勿从本地提取列表长度推断服务端条数。 |

原句分类：`assistant_use` 表示搭子在语境中用过；只有 `assistant_first == true` 才能标“搭子先用”。`user_followup` 是接着搭子的提示说，`user_after_cue` 是本通稍后用出，`user_first` 是本通本人先用。要显示“过几天自己用出”，需要结合另一场较早的搭子用例和时间；`user_order_unknown` 应展示“先后未确定”。保留借词来源，避免将一次跟说显示成已掌握。

[合成 HTTP 请求与响应](V1_API_EXAMPLES.json)可直接用于实现页面、错误态和本机模拟服务。每项包含操作标签、HTTP 方法、路径、返回状态及响应体，带输入的请求另有 `request`。日期与 UUID 是这次临时库生成的示例值。实际连接由用户设备带 `Authorization: Bearer <个人服务令牌>`；示例不含令牌。目标词作为 URL 路径段编码。

**跨页约定。** 同一会话重试复用 UUID，查询回执只发会话编号并核对指纹。分开显示未确认、部分提取和已确认零条。个人事实的分页沿用 next → after，缺条件为 428，撤回用 PATCH 传 `value: null`。删除词条返回 200 和 removed，其他删除成功返回 204。401 检查凭据，404 按已删除处理，422 核对输入，502、503 或离线时保留待确认，恢复后核对。

复跑命令为 `.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py --frontend-contract <输出文件>`。沿用本机评测的 PostgreSQL、推理服务和模型文件，临时新建数据库并在退出时清理；不会连接个人数据卷。程序从 HTTP 记录真实字段，后端整套验收也会在临时目录生成并检查样例。[验收入口](../backend/eval/frontend_contract.py)

## 已定的产品与技术约定

| 主题 | 当前约定 |
| --- | --- |
| 使用方式 | 首版单人，Android 和 Windows 共用记忆。偶尔通话一小时，允许短暂停顿，恢复后应能接上上一句话。 |
| 数据 | 个人记忆服务在内存处理整场话轮。长期记忆保存可修订的事实、学习线索、时间、来源及提交回执。词汇页另存有限的目标词原句与本人明确求助后搭子给出的短表达，可删除。原句每场最多八条，每句最多 240 字符。服务端不存整场逐字稿或录音。情景回顾按需由会话时间和事实更新组装。模型供应商的数据处理规则另计。[原句与借词](BACKEND_PROGRESS.md#词条里的原句) |
| 可选录音 | Android 客户端设计待实现、真机待验收。每通默认关闭。选择手动保存时，在本机按实际播放时间混合双方声音，采用单声道 M4A（AAC-LC，64 kbps，约 29 MB/小时），便于在手机和 Windows 回听。设计要求排除自动云备份并支持主动导出。 |
| 预算与部署 | 目标零自费。服务器和启停方案暂不指定。现有[本机验证入口](BACKEND_PROGRESS.md#个人服务的-compose-入口)可独立使用。 |
| 云额度 | 用户确认截图币种为日元。Welcome credit 47,462 日元至 2027-02-19，单列为合资格云资源预算。Developer Program 1,583 日元至 2027-11-20。模型可用额度以实际项目为准；方案不依赖更换账号或充值。 |
| 记忆引擎 | 首版选用 PostgreSQL + pgvector。由结构化查询处理关系、变更和撤回，由向量检索补充候选。本地模型负责提取。Graphiti 保留为评测对照。 |
| 提交与恢复 | 会话结束时同步提交，事实、向量、词汇证据和回执在同一事务写入。设备先记录请求指纹。回包丢失、损坏或计数异常时凭会话 ID 与指纹核对，话轮仍在内存时可重发一次。重开后按 ID 查询已提交的回执，指纹匹配才更新本机记录。后端未收到且应用已关闭的话轮无法补交。[实测与复跑](BACKEND_PROGRESS.md#重开应用后核对挂断时的保存结果) |

## 进度和验收

2026-12-09 核对了项目默认的语音模型 `gemini-2.5-flash-native-audio-preview-12-2025`。Google 当前定价表将该模型的免费层输入、输出均列为免费，同时另列付费层价格。具体项目的层级与可用限额需到 AI Studio 查看。个人 Google AI Pro 订阅和截图里的日元余额都不足以证明某个 API 项目能免费连续通话一小时。官方列出的该预览模型停用日期为 2027-03-31，届时应在候选模型上复跑澄清和重连验收。[模型定价](https://ai.google.dev/gemini-api/docs/pricing#gemini-2.5-flash-native-audio) · [项目配额](https://aistudio.google.com/rate-limit) · [模型生命周期](https://ai.google.dev/gemini-api/docs/deprecations#live-api-models)

当前进度、各步提交、个人服务启动方式与待决定事项见[后端推进记录](BACKEND_PROGRESS.md)。下文保留各轮实验当时的结果。

- 已在 PostgreSQL 18.6 验证首批结构化事实的写入和查询，覆盖当前事实、历史事实、来源、未知、乱序补录、撤回和重复写入。运行方式见本文末尾。
- 已完成首轮中英混聊提取和真实数据库对照。12 场对话有 11 条标准更新，本地 Qwen 1.5B 输出 17 条，其中 5 条严格匹配。用同一批预测做结构化写入，两种引擎均答对 5/12；换成正确事实后均为 7/12。下一轮优先验证人物归属、否定和取消的写入质量，并测试跨人物关系的检索。保留 PostgreSQL + pgvector 为默认候选。详见[评测记录](../backend/eval/mixed/README.md)。
- Graphiti 原生建图也已实跑，同一批提炼结果答对 4/12，额外调用本地模型 66 次。本轮保留为后续模型升级时的对照。
- 当前采用 PostgreSQL + pgvector。第二轮已落实归属与否定校验、带来源的撤回、按时间查询当前搭档及其住址。原样例 11 条记忆全部正确写入，问答从 5/12 提升到 11/12。剩余 q10 已取回正确证据，通用回答模型仍答未知。以上是已知样例回归；泛化与真实通话接入仍待验证。
- 记忆评测采用 LongMemEval 子集和合成的中英混聊样例。分别统计提取遗漏、回答正确率、过期事实误用、召回耗时和模型调用量。英语学习样例区分“助手说过”和“用户自己用对过”。
- Windows 实测来自用户反馈：已接入 API，能进行语音对话；录音延迟感明显，对用户说话的识别也不够清楚。网络环境近期有变化，原因未定位，按用户要求暂缓排查。Android 真机和一小时断线续聊待验证。

## 本地验证

在仓库根目录的 PowerShell 运行下面这条命令。它在隔离的临时 PostgreSQL 实例上安装迁移并执行回归，不需要模型密钥。首次运行需要本机已有镜像或能获取镜像。

```powershell
docker run --rm --network none --user postgres --mount "type=bind,source=$PWD/backend,target=/vela,readonly" --entrypoint bash postgres:18.6 /vela/eval/run.sh
```
