# 前端联调发现的后端待改与增强项

> 本文档在前端完成个人服务 V1 全量接口联调与回归测试期间整理，仅记录后端需补齐、统一或后续演进的问题；本次前端推进未改动 `backend/` Python 代码。
>
> 参考基线：[docs/BACKEND_PLAN.md](BACKEND_PLAN.md)、[docs/V1_API_EXAMPLES.json](V1_API_EXAMPLES.json) 及 `backend/memory/` 现有实现。

---

## V2 合并候选（2026-12-11）

以下是合入前端 `7b7642c` 后的增量，覆盖下表的旧接入状态。详见[生产验收边界](BACKEND_PROGRESS.md#生产验收边界)。

- 第 1、2、5 项已接入客户端。云端事实加号支持同内容重试，航行轨迹按需查看跨设备历史与七日保底，挂断提交实测时长，原句删除冲突会保留他端新版。检查旧通话的未知时长、同秒分页、挂断后整理期间的按钮与输入状态。
- 第 3 项页面已按需渲染，个人服务未开不再阻塞导航。为了跨页判重和保留全部今日词，启动同步仍会在后台取全量。关键词、选中状态、自评状态筛选接口可用，前端独立筛选控件留待后续。第 4、6 项接口约定不变。
- 润色卡是否跨端、Android 数据备份范围仍需本人决定。真实语音与手机帧耗时仍待设备实测。未在主工作区覆盖 Antigravity 的文件。

## 后端处理与前端交接（2026-12-10）

基线 `69d5fef`，分支 `mint/backend-frontend-followups`。下表对应原反馈编号。各端点的请求参数、错误语义见[前端接入约定](BACKEND_PLAN.md#antigravity-联调交接)，可用[实际 HTTP 样例](V1_API_EXAMPLES.json)和[后端复测记录](BACKEND_PROGRESS.md)核验。

| 项 | 处理结果及剩余工作 |
| --- | --- |
| 1 | 已补 `POST /v1/facts`，含幂等重试、来源、ETag 和删除后重放保护。前端先开放八个既有义项；「月底去上海出差」这类自由笔记待第 8 项决策。 |
| 2 | 已补 `GET /v1/episodes`、`GET /v1/progress/daily`。前端在挂断请求附上 timing，登录同一个人服务后读取共享历史和保底；本机旧记录继续标来源。**待决定**：润色卡包含学习者原话。可继续仅本机保存，或经用户选择后同步收藏的单卡；若后者获准，再约定卡片字段、删除及设备间行为。 |
| 3 | 已支持 q、selected、self_status。基线实际采用 next → after，next_offset 用于词库和原句。详情页按需载入筛选结果，保留旧全量读取入口。 |
| 4 | 保留现有 V1 删除响应。删除词条仍为 200 加 removed，其余三类为 204。现有客户端两种成功码均能处理。 |
| 5 | 已支持原句删除携带 `If-Match: "revision"`（引号内替换为数字），旧版本返回 409 并保留新内容。前端应发送列表上显示的版本。 |
| 6 | 已加慢请求与错误诊断，输出固定路由模板；三路并发本机基线记入推进记录。当前单人场景保留按请求连接。现有建议部署使用 Tailscale Serve 私网接入；如果选择向公网提供服务，再按实际入口评估限流及告警。[Psycopg 连接池](https://www.psycopg.org/psycopg3/docs/advanced/pool.html) |
| 7 | 核实 Android 两份 XML 已排除凭据，目前 SQLite 和 SharedPreferences 回退文件未显式排除。**待决定**：本机记忆及卡片是否允许随系统云备份、是否单独保留手机到手机迁移。全量排除会影响丢机后的本地数据恢复。决定后由 Android 侧同时核对数据库附属文件和回退存储，在真机测试恢复。[Android Auto Backup](https://developer.android.com/identity/data/autobackup) |
| 8、9 | 留在 V1.1。开放域事实需要单独确定保留及纠错规则；场景自动归类需要样例验证。当前原句的 topic 可空，页面仍可按时间、来源显示。 |

## P1：直接影响双端一致体验与高频操作

### 1. 缺少手动新增个人事实接口（`POST /v1/facts`）
- **用户场景**：在离线 / 演示模式下，用户可以在记忆页点击 `Add Memory` 主动记录一条长期背景（例如「月底要去上海出差」或「偏好先聊完再集中纠错」）；接入个人记忆服务后，`/v1/facts` 仅支持 `GET`（列表/详情/历史）、`PATCH`（按 `If-Match` 修改或撤回）和 `DELETE`（永久删除），无法从记忆页主动新建云端事实，只能等通话后抽取。
- **涉及文件**：`backend/memory/api.py`、`backend/memory/facts.py`
- **前端现状**：个人服务模式下记忆页仅展示云端事实的查看、修订、撤回与永久删除，未将本地 `Add Memory` 误写到云端。
- **建议改动**：
  - 增加 `POST /v1/facts`（支持幂等键或与 `PATCH /v1/facts/{ref}` 一致的字段校验），返回新事实及其 `ETag`。
  - 若 V1 刻意只允许白名单 8 个结构化字段，可在接口中明确字段枚举与值校验（`422` 返回结构化原因），方便前端在记忆页开放「新增背景设定」。

### 2. 通话历史、每日保底打卡与地道表达卡片尚未跨设备同步
- **用户场景**：同一用户在 Windows 桌面和 Android 手机间切换使用 Vela 时，目前只有「个人事实」「个人词单」「原句与复习记录」「待收借词」走个人服务；而「7 日保底打卡（`DailyProgress`）」「地道表达卡片（`NativePolishCard`）」「历史通话时间线（`ConversationEpisode`）」仍仅存在各自设备的本地 SQLite/SharedPreferences 中。用户在手机打完保底，切回电脑会看到今天仍显示 `0/3 turns` 且看不到刚生成的地道表达。
- **涉及文件**：`backend/memory/episodes.py`、`backend/memory/api.py`
- **前端现状**：前端保留本地持久化，并在记忆页将本机旧记录显式标注为「本机旧记录（仅此设备）」，避免用户误以为已云端同步。
- **建议改动**：
  - 优先在个人服务补齐只读/聚合接口：`GET /v1/episodes`（会话摘要、时长、轮数、保存记忆数）与 `GET /v1/progress/daily`（按本地日期统计保底与连续天数），或直接在 `PUT /v1/sessions/{id}` 写入时汇总每日进度。
  - 若需要同步「地道表达卡片」，补齐 `/v1/polish` 的列表、收藏切换与删除接口。

### 3. `GET /v1/vocab/targets` 缺少服务端关键词过滤与状态筛选
- **用户场景**：当用户从考研 4800+ 词库批量加入较多词条后，前端每次刷新个人词单必须通过 `next_offset` 连续拉取全部分页（每页上限 100，4800 词约需 49 次串行 HTTP 往返），移动端在弱网或 Tailscale 远程访问时首屏刷新延迟明显。
- **涉及文件**：`backend/memory/vocab.py`、`backend/memory/api.py`
- **前端现状**：`MemoryBackend.vocabularyTargets()` 已严格按 `next_offset` 翻页拉全量，并做好了 100/页兼容。
- **建议改动**：
  - 为 `GET /v1/vocab/targets` 增加可选查询参数：`q`（前缀/子串搜索）、`selected`（true/false）、`self_status`（`queued`/`spokenInChat`/`naturalized`），保持不传参时的原有行为完全向后兼容。

---

## P2：接口契约一致性与生产运维可靠性

### 4. `DELETE` 接口返回状态码不统一
- **现象**：
  - `DELETE /v1/facts/{ref}`、`DELETE /v1/vocab/targets/{word}/examples/{id}`、`DELETE /v1/vocab/borrowed/{id}` 返回 **`204 No Content`**（空响应体）。
  - `DELETE /v1/vocab/targets/{word}` 返回 **`200 OK`** 且响应体为 `{"removed": true}`。
- **涉及文件**：`backend/memory/api.py`、`docs/V1_API_EXAMPLES.json`
- **前端现状**：前端已按现状适配（`deleteVocabulary` 兼容 `{200, 204}`，其余删除接口接收 `204`）。
- **建议改动**：若后续迭代升级契约版本，建议统一所有删除端点返回 `204 No Content`（或统一结构），减少客户端分支判断。

### 5. `DELETE /v1/vocab/targets/{word}/examples/{id}` 的 409 乐观锁校验
- **现象**：编辑原句 `PATCH .../examples/{id}` 要求携带 `revision` 并在多设备并发修改时返回 `409 Conflict`；删除原句 `DELETE .../examples/{id}` 当前无 `revision` / `If-Match` 校验。
- **影响**：若一台设备刚把某条 ASR 误识别原句修订正确，另一台旧页面误点删除会静默删掉修订后的版本。
- **建议改动**：支持可选 `If-Match: "<revision>"` 标头，若客户端传入则校验版本并在不匹配时返回 `409`。

### 6. 数据库连接管理与生产可观测性
- **现象（静态代码审阅观察）**：
  - `backend/memory/postgres.py` 及路由层当前为按请求新建 `psycopg.connect()`，未使用连接池（如 `psycopg_pool.ConnectionPool`）。多页面并发刷新（例如词汇详情页并行拉取 `/examples`、`/practice`、`/borrowed`）时会同时建立多条短连接。
  - 生产部署中存在访问日志关闭与 `llama.cpp` 静默日志配置，遇到远程 HTTPS 异常（如 502/503 或推理超时）时较难快速定位耗时瓶颈。
  - 当通过 Tailscale Funnel / 反代暴露公网 HTTPS 时，Bearer Token 鉴权失败（401/403）目前缺少服务端速率限制或失败告警。
- **建议改动**：
  - 引入轻量 `psycopg_pool`（单人使用设置 `min_size=1, max_size=6` 即可兼顾低内存与并发详情页请求）。
  - 保留脱敏结构化请求日志（仅记录 method、path、status、latency_ms，不记录 transcript/token/个人事实原文），并对连续 401 施加简单限流。

### 7. 客户端 / 运维侧补充备注（Android 自动备份）
- **现象**：`android/app/src/main/res/xml/backup_rules.xml` 已排除 `vela_personal.xml` 等凭据存储，但未显式排除本地数据库文件（如 `vela_memory.db`）。
- **建议**：若个人隐私要求「本地对话记录不随 Android Auto Backup 上传云端」，可在备份规则与 `data_extraction_rules.xml` 中补充排除本地 SQLite 文件。

---

## P3：V1.1 能力演进建议（非当前阻塞项）

### 8. 个人事实模型从固定 8 字段扩展为开放域记忆
- **现状**：`backend/memory/facts.py` 与 `profile.py` 当前围绕固定 8 个结构化字段设计（包含偏个人定制的 `database_exam`），非常适合当前单人考研/备考阶段的高精度防幻觉约束；但一旦用户聊到工作项目、兴趣爱好、旅行计划、亲友关系等开放主题，无法沉淀为云端事实。
- **建议方向**：保留当前核心结构化字段的高精度校验与 `ETag` 修订机制，在 V1.1 增加一个受控的「自由笔记 / 开放事实（`custom_note` 或 `category + key + value`）」表与接口，依然坚持「只从真实对话证据抽取 + 用户可编辑/撤回/删除」。

### 9. 词条场景主题归类（`TOPICS`）与语境归属泛化
- **现状**：`backend/memory/vocab_practice.py` 的 `topic` 归类目前仅覆盖少量预设主题（如「报名」「体检」），导致大量日常通话原句的 `topic` 为 `null`。
- **建议方向**：V1.1 可在会后离线 LLM 总结阶段顺带产出简洁的场景标签（2–4 字中文主题），并在词条详情页中按主题筛选原句，进一步提升复习时的情境回忆效果。
