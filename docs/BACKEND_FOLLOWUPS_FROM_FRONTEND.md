# V2 前后端联调清单

按 Antigravity 原反馈编号核对。分支 `mint/backend-frontend-followups` 合入前端 `7b7642c`，下表更新于 2026-12-11。当前接口以[接入约定](BACKEND_PLAN.md#antigravity-联调交接)和[实际 HTTP 样例](V1_API_EXAMPLES.json)为准。历史提案可用 `git show 811f498:docs/BACKEND_FOLLOWUPS_FROM_FRONTEND.md` 查阅。

| 编号与需求 | 当前实现 | 页面验收或下一步 |
| --- | --- | --- |
| 1 手动新增事实 | 个人模式加号已接入 `POST /v1/facts`，支持八类字段。同内容重试沿用 UUID。 | 在另一端读回来源，核对版本冲突、删除后重试和拒绝无效值。 |
| 2 通话历史与进度 | 挂断带 timing，「通话记录 → 跨设备通话与进度」按需读取 `GET /v1/episodes` 和 `GET /v1/progress/daily`。主页即时进度仍属本机。 | 两端统一目标与时区，查同秒分页、旧通话无时长、待确认及七日统计。润色卡含本人原话，暂留本机。 |
| 3 词单筛选 | `GET /v1/vocab/targets` 支持 q、selected、self_status。页面按需渲染，后台仍分页取全量以跨页判重并保留今日词。 | 个人词单用 next → after，目录和原句用 next_offset。独立筛选控件可后续做。 |
| 4 删除响应 | 保持 V1。删除词条返回 200 与 removed，删除个人事实、原句和待收表达返回 204。 | 客户端须兼容空响应。 |
| 5 原句并发删除 | 客户端带列表中的 revision 作为带引号的 If-Match。 | 手机编辑后电脑持旧版删除应收到 409，重读并保留手机新版。事实版本冲突使用 412。 |
| 6 连接与诊断 | 已验证三路本机并发及慢请求和错误的固定路由日志。单人使用保留按请求连接。 | 若实际并发或连接成本增加，再评估 [Psycopg 连接池](https://www.psycopg.org/psycopg3/docs/advanced/pool.html)。 |
| 7 Android 自动备份 | 两份 XML 已排除凭据。SQLite 和 SharedPreferences 回退文件尚未显式排除。 | 本人决定系统云备份与换机迁移范围后，按 [Android 备份规则](https://developer.android.com/identity/data/autobackup) 用真机核对附属文件与恢复。 |
| 8 开放生活记忆 | 保留现有字段。最初和当前口语目标已可分别查询。 | 工作和社交事件的范围、保存期限及撤回方式待决定。 |
| 9 原句场景 | 允许 topic 为空，保留时间和来源。 | 新话题归类需独立样例。未知先后不能显示为已掌握。 |

## 两端联调入口

以[生产验收边界](BACKEND_PROGRESS.md#生产验收边界)核对候选。固定同一账户，从一端新建事实，另一端编辑后让旧端尝试修改。再分别核对会后回执、原句先后和删除冲突。服务不可用时仍可浏览本机页面。通话整理期间禁止重复拨打和输入。设备签名、真机帧耗时及真实语音尚待签收。
