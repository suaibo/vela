# Vela 后端约定

更新于 2026-12-11。这是当前方案，后续决策直接修订此页。

## 单人生产 V1 的收尾范围

**12 月 11 日 · 联调候选，生产未签收。** 独立分支 `mint/backend-frontend-followups` 已合入 V2 前端 `7b7642c`。本轮代码候选为 `40cd7bd`。依据[本机对照和发布检查](BACKEND_PROGRESS.md#生产验收边界)，后端可进入两端联调。主工作区未切分支，未推送或部署。

目前不能保证直接完成一小时真实通话。Vela 默认打开上下文压缩和会话恢复，协议侧处理 GoAway。根据 [Gemini 会话管理](https://ai.google.dev/gemini-api/docs/live-session)，长聊还要跨连接续接。当前只能证明模拟传输续接、文本长聊和挂断存取分别成立。实际麦克风、识别、真实模型上下文、网络、后台切回与计费额度仍未联合验证。按本人要求，本次不做真实长通话。

正式验收先确认个人 API 项目的可用模型、剩余额度与费用边界。按 [Google 模型生命周期](https://ai.google.dev/gemini-api/docs/deprecations)，当前语音默认值 `gemini-2.5-flash-native-audio-preview-12-2025` 的计划停用日为 2027-03-31。文字服务默认值 `gemini-2.5-flash` 自 2026-12-01 起由 Google 路由到 `gemini-3.5-flash-lite`。需验证实际返回、结构化润色解析与项目计费，本轮未自行改用其他付费服务。

**12 月 10 日复查结论。** 四项发布缺陷已逐项修复并按原场景复测。挂断和切换模式的行为已在客户端控制器验证；词汇原句通过 PostgreSQL 读回；回执已经覆盖本地写失败后重开。前端可接原句、借半句与个人事实，在 Android、Windows 和目标主机上做最后的跨端签收。[前后对照](BACKEND_PROGRESS.md#2026-12-10-四项发布缺陷复测)

首版交给一位真实使用者。Windows 与 Android 从同一台指定主机读写个人数据；服务可按需启停。完成的判断看发布包、目标主机、两端的真实行为和恢复结果。采用 Google SRE 按实际服务裁剪发布检查的做法，结合 FastAPI 的 HTTPS、进程启停和启动前步骤。以下四项为本版收尾清单。[Google SRE 发布检查](https://sre.google/sre-book/reliable-product-launches/) · [FastAPI 部署要点](https://fastapi.tiangolo.com/deployment/concepts/)

| 收尾事项 | 现状和退出条件 | 预计投入 |
| --- | --- | --- |
| 1. 冻结前端接口并给出对接样例 | 已从全新的临时数据库经真实 HTTP 生成 44 组请求与响应，涵盖当前全部 30 个方法和路径组合。前端可并行用其接页面。正式联调时仍需用两端发布包验证。 | 本轮已交付 |
| 2. 打通个人生产部署和两端接入 | 已在干净发布目录通过官方全量下载、离线安装和正常启动。令牌在线及离线轮换均已实测，旧令牌读写均被拒。选定日常主机和手机可用的受保护 HTTPS 入口，核对两端凭据交付、存储和清理。 | 1～2 个工程日 |
| 3. 实际接管恢复库和定位故障 | [恢复库接管与退回](BACKEND_PROGRESS.md#在正常启动入口接管恢复库)与[停模型、停数据库](BACKEND_PROGRESS.md#挂断保存遇到服务故障)均已实测，核对两库数据、回执、重试及日志。剩下在目标主机确定异盘备份位置、访问权限和可接受的恢复点，实际从该副本还原。 | 本机演练已通过；目标环境约半天 |
| 4. 锁定候选版本并签收 | 合并期间本机验收通过 60 组，最新客户端另跑静态检查、页面、回执和服务读回。联调后在选定主机上用 Windows 与 Android 各完成一次实际调用，跨端读写同一词条和记忆。在已确认费用的项目先短聊，再实际聊约一小时，中间短暂停顿或重连，核对续接、挂断回执、双方原句和未确认更名。 | 本机回归完成，联调及真机签收约 1～2 个工程日 |

**当前估算。** 复用现有主机、本人两台设备、沿用现有 Gemini 直连方式时，**正式联调前余约 1～2 个工程日，联调及真机签收另计 1～2 个工程日**。第 2 项约半天至一天，用于私网 HTTPS、设备配置交付及前端凭据约定。第 3 项约半天，用于异盘副本、权限、恢复与目标机重启。此前 2～3 天的估算含本机故障和全量回归，现已完成。等待设备、主机和项目额度的时间另计，实测发现阻断项则修复后复验。如果改为由后端代管 Google 密钥，还涉及 Live 临时令牌和 REST 回退两条调用链，此项单独评估。

**停止线。** 跨端接入、凭据与隐私、数据误写或丢失、无法挂断保存或恢复、关键接口契约和长聊续接方面的发布阻断项必须关闭。上述四项在同一候选上签收后封版。词性提示微调、扩充罕见措辞、Graphiti 再选型、滚动摘要和「接着聊这件事」留给以后。词义偶有偏差已知；若真实使用出现系统性错归用户、未确认改事实，或建议频繁打断聊天，按主流程缺陷处理。Android 本机录音是独立客户端事项。

`POST /v1/recall` 对“最初的口语目标”取查询时刻以前最早有值的记录与来源。普通提问只看当前版本，撤回后当前未知，永久删除后也查不到旧记录。只把本人明确表达的学习目标或话题写入现有字段，暂不自动收集其他生活事件。

首版的跨会话记忆承诺限于当前可验证的搭档、住址、练习安排、学习偏好和词汇证据。开放生活话题仍待产品决定。历史独立英文小样本中，12 道可答题均未取回所需来源，2 道未知题正确拒答。扩大该承诺会改变首版验收范围。[公开样本与逐题结果](MEMORY_CONTEXT.md#longmemeval-公开小样本的首次来源检查)

**发布前需本人提供的条件。** 确定首个实际运行主机（建议先复用 Windows 主机，GCP 仅在确定费用后启用），提供可参加联调的 Android 设备，确认实际 Gemini API 项目的模型可用性、免费层与剩余额度。当前测试进程没有 Google API 密钥，ADB 未列出连接设备。主机的 HTTPS 接入与凭据轮换方案需在目标环境复核。Windows 与 Android 已接入个人服务令牌和 Gemini 配置的系统保护存储，普通设置导出省略密钥。旧版配置在首次成功读取时迁移。还需用两端正式发布包验收。若选择由服务端持有 Google 密钥，Live 的短期令牌适用于实时链路，REST 回退还需单独处理。[设备迁移实测](BACKEND_PROGRESS.md#单人生产-v1-收尾) · [Google Live 短期令牌](https://ai.google.dev/gemini-api/docs/ephemeral-tokens)

### 给前端的 V1 接口样例

#### Antigravity 联调交接

**V2 接入现状。** 云端事实的加号在个人模式下新建结构化事实，核心记忆页继续本机新增。词条原句删除附当前版本，冲突后重读再确认。挂断请求已带 timing。记忆页「航行轨迹 → 跨设备通话与保底」打开时读取最近七天与前 25 通，按需加载更早记录。这里按北京时间和本机目标分钟数统计，Windows 和 Android 需使用同一目标。词库首页和对话页即时练习进度仍属本机，避免把本机历史再加到共享统计中。共享词单后台逐页读取并按视口渲染，大词单的服务端筛选尚未做成前端控件。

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

**现在即可并行接页面。** 后端提供事实、词条原句、借词和回执的接口及真实样例。Flutter 已能连接个人服务、读取共享目标词和提交会话。记忆页当前展示本机数据，词汇页还需接入原句与借词列表。前端接好后用两个设备核对同一条事实、词条、来源和回执。页面可提前开发，最终产品签收须使用同一服务与正式设备包。

**目标环境还缺的交付条件。** 这台 Windows 的 C、D 盘都是磁盘 0 的分区。抵御整盘故障需本人指定另一物理盘或受保护的独立备份位置，并确定能接受丢失多久的数据。Windows 构建机还需 Flutter 可识别的 Visual Studio C++ 工具链。Android 已验证持有人签名与离线签名两条出包路径。当前留存的 release APK 是供离线签名的未签名包。正式设备签收前需持有人签名并核对证书指纹。[Android 出包步骤与实测](BACKEND_PROGRESS.md#android-发布签名)

**正式联调的前置条件。** Windows 和 Android 的记忆页要能显示同一服务的事实、原句与回执；个人服务令牌可替换和清除。用个人配置生成的开发包仅用于本地验证。发布包由本人在运行时提供个人凭据，或从受保护的设备配置读取；退出或移除配置后重开应无法继续访问。若批准设备自带 Google 密钥，交接验收需验证普通设置导出和日志均不含密钥，清除或迁移旧明文设置后仍能按选定方式通话。Android 可使用 Keystore 保护加密密钥，Windows 可用当前用户范围的 DPAPI。若选择由主机代管 Google 密钥，前端需对接新的授权流程，主机停机期间也会影响通话授权。[Android Keystore](https://developer.android.com/privacy-and-security/keystore) · [Windows DPAPI](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata) · [Gemini API 密钥](https://ai.google.dev/gemini-api/docs/api-key)

**两端接入的待决定项。** 如果选择现有 Windows 主机，可复用 Tailscale Serve 把主机的 `http://127.0.0.1:56441` 转成个人网络内的 HTTPS 地址，数据库和模型仍只在 Compose 网络内。2026-12-10 最近一次主机核对显示 Tailscale 报告 `NoState`，证书域名数为 0，ADB 在线设备数为 0。选此方案后由本人确认网络成员、设备访问规则及启用 HTTPS 证书；设备名会进入公开的证书透明度日志。在主机先执行 `tailscale serve status` 确认既有用途，再选择空闲的 HTTPS 端口做联调。手机仅接收服务 HTTPS 地址和个人访问令牌。验收用正常受信的证书，手机关闭 Wi-Fi 后读出 Windows 刚写入的词条，换过令牌后旧值应得到 401。确认云端费用前可完全在个人主机推进。[Serve 的接入要求](https://tailscale.com/docs/features/tailscale-serve) · [证书域名的公开范围](https://tailscale.com/kb/1153/enabling-https)

[合成 HTTP 请求与响应](V1_API_EXAMPLES.json)可直接用于实现页面、错误态和本机模拟服务。每项包含操作标签、HTTP 方法、路径、返回状态及响应体，带输入的请求另有 `request`。日期与 UUID 是这次临时库生成的示例值。实际连接由用户设备带 `Authorization: Bearer <个人服务令牌>`；示例不含令牌。目标词作为 URL 路径段编码。

| 入口 | 调用约定 |
| --- | --- |
| 通话 | 开场从 `GET /v1/vocab/plan` 取本场候选。只有用户明确求助才请求 `POST /v1/vocab/wording`。更名澄清与查询分别走 `/v1/clarification` 和 `/v1/recall`。挂断用同一会话 UUID 提交，待确认查询只传会话编号，用指纹核对已提交回执。显示未确认、部分提取和已确认零条三种不同状态。 |
| 词汇页 | 用 `/v1/vocab/catalog` 搜词、`/v1/vocab/targets` 读个人词单。例句按 `role`、`kind`、`assistant_first` 和来源会话显示；未知先后或旧记录不作本人先用展示。一场内本人第一个说出仅表示本场先后。改句带旧 `revision`，409 时重读。待收表达与自己说过的例句分别读取；主动收入后仍标注搭子来源。复习写入按同一评分 UUID 重试，带上次评分 ID。 |
| 记忆页 | 用 `GET /v1/facts` 载入个人服务的事实；`next` 用作列表下一页的 `after`。读单项取得含引号的 `ETag`，写入时原样带 `If-Match`。428 表示缺条件，412 表示版本已变。撤回用 PATCH 并传 `value: null`，永久删除用 DELETE，204 无响应正文。个人服务模式下，云端事实列表与本机旧演示记忆要标明来源。 |
| 连接与异常 | `/v1/ready` 检查数据库、提取模型、向量模型。401 要检查令牌，404 处理条目已删除，422 检查输入。502/503 或无连接时保留未确认状态，服务恢复后核对。Flutter 现有私有 `_send` 仅接收 200，接入返回 204 的删除操作时需要按接口声明处理成功码。 |

复跑命令为 `.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py --frontend-contract <输出文件>`。沿用本机评测的 PostgreSQL、推理服务和模型文件，临时新建数据库并在退出时清理；不会连接个人数据卷。程序从 HTTP 记录真实字段，后端整套验收也会在临时目录生成并检查样例。[验收入口](../backend/eval/frontend_contract.py)

## 已定的产品与技术约定

| 主题 | 当前约定 |
| --- | --- |
| 使用方式 | 首版单人，Android 和 Windows 共用记忆。偶尔通话一小时，允许短暂停顿，恢复后应能接上上一句话。 |
| 数据 | 个人记忆服务在内存处理整场话轮。长期记忆保存可修订的事实、学习线索、时间、来源及提交回执。词汇页另存有限的目标词原句与本人明确求助后搭子给出的短表达，可删除。原句每场最多八条，每句最多 240 字符。服务端不存整场逐字稿或录音。情景回顾按需由会话时间和事实更新组装。模型供应商的数据处理规则另计。[原句与借词](BACKEND_PROGRESS.md#词条里的原句) |
| 可选录音 | Android 客户端设计待实现、真机待验收。每通默认关闭。选择手动保存时，在本机按实际播放时间混合双方声音，采用单声道 M4A（AAC-LC，64 kbps，约 29 MB/小时），便于在手机和 Windows 回听。设计要求排除自动云备份并支持主动导出。 |
| 预算与部署 | 目标零自费，先在本机运行，用个人服务启动器按需启停。需要远程服务时再按需启停单台 GCP VM，记忆保存在持久盘。关机前确认本次记忆已提交。磁盘、快照、保留的外部 IP 可能持续计费，额度失效后可迁回本机。[本机使用方式](BACKEND_PROGRESS.md#个人服务的-compose-入口) |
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
