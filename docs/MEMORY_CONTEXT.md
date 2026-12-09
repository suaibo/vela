# Vela 的记忆与通话上下文

2026-12-09。以下描述启用个人记忆服务的版本。PostgreSQL、pgvector、Qwen 和 E5 运行在本机。界面由另一条工作线负责。

## 一句话如何变成可用记忆

| 层 | 写入与保留 | 在哪里读取 |
| --- | --- | --- |
| 工作记忆 | 当前会话的分角色文字在 Flutter 内存中。按请求选取最近最多 16 条，从较早轮次补最多两段相关问答，保留角色和顺序。退出进程会丢失。 | Live 的 `recall_session_context` 工具、REST 每轮请求。具名住址问题可调用个人后端做通话中的只读查询。 |
| 情景记忆 | 成功结束会话后，回执记录首末话轮时间、用户轮数和事实写入数。 | 明确问“上次我们聊了什么”时，取最近已结束会话和其中最多 4 条当时的事实更新。零事实也保留会话边界。尚不能概括自由讨论的主题。迁移前的回执缺少会话时间，未猜测补填。 |
| 语义与学习记忆 | 按说话人和时间提取住址、搭档、练习日期、纠错时机、数据库考试状态及已用表达。 | 查当前值、指定时点、原约定、搭档关系链或最近用过的目标表达。助手教过的短语另存教学线索，只有用户使用的证据可以形成“已用”记录。 |
| 学习者画像 | 当前口语目标、首选聊天话题另存为两个有来源、可撤回的语义事实。只提取本人明确表达的短值。 | 跨场可用中英问题查询，后续目标按生效时间替换。候选排序也能识别这两个字段；按需检索可控制进入模型的内容。 |

例如助手周一教了 “rain check”，用户当日说“我先听听”。这只写入教学线索。周二用户用它造句后，才写入以周二会话为来源的已用表达。两天之间问“我独立用过哪个短语”，结果为未知。

当问题明确区分“自己先用”和“跟着你说”时，个人服务直接查词条原句的归属与说话时间。比如问“我自己先用 put off 的原句是什么？”，需要一条当场本人先用的证据，单凭跟说或教学记录不足以回答。读取时使用当前保留的原句，因此用户后续改正和删除都会反映在回答中。[同题前后对照](BACKEND_PROGRESS.md#词条里的原句)

写入按会话提交。规则解析住址、日期与撤回。对可能需要模型判断的表达，本地模型提出候选，再校验说话人、原文支持片段、否定与假设。原文仅在处理期间使用。事实以主体、字段和生效时间保留历史，取消写一条空值修订，查询先取截止时点的最新版本再排除无效值。重复确认可留下新来源，便于乱序补录时恢复真实顺序。同一会话重复上传返回原回执，同一瞬间的冲突值返回冲突。跨轮含糊的指代、人名改口和开放域陈述仍可能漏记或错记。

## 从检索到模型输入

1. 问上次会话走情景查询。问支持的时间、人物关系或学习事实走结构化查询。任一必要关系缺失时返回未知，取消或被替换的版本不会通过相似度重新进入当前事实集合。
2. 其余问题在当前有效事实中做两路召回。取 E5 余弦相似度前 16 条和词项命中前 16 条的并集。词项包括英语词、中文双字和领域字段别名。没有词项命中时，余弦相似度低于 0.86 的候选被过滤。
3. 最多返回三条候选及来源。总分为 0.54 × 归一化向量分 + 0.36 × 词项分 + 0.06 × 字段重要性 + 0.04 × 新近度。向量分把 0.75 至 1.0 映射到 0 至 1 并截断。词项分为 `1 − 0.25^命中数`。新近度按字段半衰期衰减，练习日期为 14 天，住址和纠错偏好为 365 天。字段重要性和阈值是可复测的手工初值。衰减只影响候选排序，明确询问旧偏好仍查有效版本。
4. Live 以工具响应向模型交付证据。REST 把证据与带说话人的旧话轮作为数据，和系统指令分开。工作记忆包最多 6,400 UTF-8 字节，长期记忆响应最多 4,096 字节，超限时放弃整份长期证据，避免截断人物关系链。它们是局部字节预算。系统指令、当前输入、音频和供应商内部窗口有各自开销。

Live 继续使用既有滑动窗口压缩和会话恢复。当前会话片段须由 Live 模型调用工具取得。REST 原先选最早 24 条，现优先保留最近话轮。会后润色从通话全程均匀选最多 8 条完整用户发言，每条不超过 512 字节，模型引用必须能在这些发言中找到。真实模式的记忆或润色失败时不生成演示卡。历史条目标有演示来源或来源无法核实时，真实模式不会将这些条目作为个人事实自动注入。

## 离线验收

| 检查 | 结果 |
| --- | --- |
| 原 12 场从服务写入 | 共存 12 条事实观测，含同一搭档的一次重复确认。按原标签的状态变化口径，写入 11 条、命中 11 条。原 12 题按历史日期查询，再用本地读答模型处理候选，答对 12/12。提取阶段调用 Qwen 6 次。 |
| 固定的 14 段改述 | 经保存接口逐场核验。加入离线地名对照后由 12/14 到 13/14，处理同轮人名改口后为 14/14。实存 10 条与标准 10 条相符。[地名来源](BACKEND_PROGRESS.md#小写住址与转述中的第一人称) · [同轮改口](#在同一条住址陈述里纠正人名) |
| 同一批冻结事实的来源覆盖 | 9 道可回答题要求前三条覆盖全部所需来源。纯向量 7/9，单用混合排序 6/9，正式查询顺序 9/9。三道无关问题都返回空候选。此结果不能证明混合排序普遍更准。 |
| 一小时跨度的合成文本 | 240 条话轮每隔 15 秒，夹两条个人信息。服务写入两条事实、调用 Qwen 一次。一次本机热运行用时 1.76 秒。Flutter 另测最新一句、开头提到的话题、混合中英文和超长话轮的上下文上限。该负载含大量简单闲聊，不代表一小时密集真实对话的耗时。 |
| 客户端集成 | Flutter 35 项测试通过。两场控制器会话经真实 HTTP、数据库和本地模型完成写入与召回，Gemini WebSocket 为模拟对端。 |

复跑先启动[本地验证环境](BACKEND_PROGRESS.md)。使用实验专用回环端口和临时测试库运行：

```powershell
.bench-env/Scripts/python.exe -B backend/eval/offline_pipeline.py
.bench-env/Scripts/python.exe -B backend/eval/hybrid.py
.bench-env/Scripts/python.exe -B backend/eval/api_smoke.py
.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py
flutter test --no-pub
```

## LongMemEval 公开小样本的首次来源检查

项目自建的 14 段中英混聊已经参与过修复。为单独检查对开放话题的覆盖，从作者发布的英文 LongMemEval Oracle 固定版本中按题目 ID 的 SHA-256 排序，六种可答题型各取两题，另从 `_abs` 题中取两题。每题独立建库，按会话日期写入，只把说话人、内容和时间交给正式写入接口。查询仅发送原问题。评分阶段再核对回包的来源会话与作者标注。Oracle 已替系统挑出证据会话，因此这里只测写入和查回来源。没有使用 Google 模型或官方回答裁判。[作者说明](https://github.com/xiaowu0162/LongMemEval) · [公开数据](https://huggingface.co/datasets/xiaowu0162/longmemeval-cleaned)

| 固定样本 | 实测 |
| --- | --- |
| 12 道可答题 | 0/12 返回任何标准来源，12 次都回答未知 |
| 2 道应当拒答的题 | 2/2 返回未知及空证据 |
| 截至提问时间 | 24 个输入会话，写出 0 条事实 |
| 完整官方 Oracle | 25 个输入会话，写出 0 条事实。一题的一个证据会话晚于问题时间，加入它后结果相同 |

偏好题涉及同事联系和摄影器材建议。当前进程能保存练习目标、住址等支持的字段，这些开放话题在写入时就没有留下证据。此处无法用来比较向量排名的好坏。样本规模也不足以估计整个 LongMemEval 的正确率。可运行 `.bench-env/Scripts/python.exe -B backend/eval/public_memory.py --download` 复跑。首次结果留作基线，文件只记录题号、类型、状态和计数。[逐题基线](../backend/eval/longmemeval-oracle-baseline.json) · [固定版本及评分代码](../backend/eval/public_memory.py)

## 提交与后续

| 提交 | 完成的步骤 |
| --- | --- |
| `218bf27` | 有效期过滤、混合候选和重要性及时间重排 |
| `e3c0ab5` | 带来源的情景回顾及无事实、乱序会话验证 |
| `65cad29` | 长聊工作记忆、文字回退、真实模式与演示数据隔离 |
| `5e307c7` | 跨场教学线索、闲聊调用削减和真实写入复跑 |
| `c77934f` | 会后润色的输入预算与引用校验 |

当前会话仍在结束时同步写入，进程被杀会丢掉未提交的记忆。后台分段提取需处理跨段更正，同时遵守不把逐字稿落盘的约定。真机一小时续聊、Gemini 实际调用工具、音频质量与跨端管理旧记忆仍待后续验收。

## 中英长对话文字盲测与摘要决策（2026-12-09）

**首版继续使用原话问答窗口。** 三场各 52 轮（104 条消息）。第一轮给出人物住址，隔 37 个完整问答后更正或表达不确定。其间聊早餐、电台、阳台和电影，再分别用点名话题、换语言指回搁置事项的方式追问。材料、问题与答案在改生产代码前冻结于 `2199931`。提取器、检索器、读答模型不接收答案表。首批是开发者编写的合成场景，三场复用部分支线对话；同批修复后的成绩属于回归。逐题输出见[长对话实验目录](../backend/eval/long/)。

| 冻结题目与计分 | 首测 | 修复后 |
| --- | --- | --- |
| 住址逐题精确匹配，4 道更名题加 2 道应保留原值的对照 | 2/6，仅对照正确 | 6/6，更正前的历史查询仍能还原旧值 |
| 回到旧话题时，交付给模型的原话包含正确细节 | 0/6 | 6/6 |
| 同一台本地 Qwen 读这些原话，短答案匹配预先冻结的中英别名 | 0/6 | 首次复测 5/6，最终复跑 4/6。两次均拿齐 6/6 份证据；一次把 waxed linen 答成“罩子”，另一次还把 blue footbridge 答成“蓝脚桥” |

修复将命中问题与相邻回答一起取回，对少见词加权，遇到明确指回搁置事项时优先返回当时的用户原话。具名住址更正需核对原人物的有效住址；新人物已有矛盾记录时放弃自动改写。两条修订在同一事务内生效，未修改历史事件。省略旧人名时，仅对当前会话有唯一地点线索的明确更正开放。同城多人、助手代说、假设句和重复提交均有独立检查。[首次复测](../backend/eval/long/replay.json) · [最终复跑](../backend/eval/long/replay-repeat.json)

**滚动摘要对照。** 本地模型每 22 条旧消息更新一份摘要，每场 4 次，保留最近 16 条原话，与检索组共用 6,400 字节上限、问题、读答模型和精确评分。摘要生成不看问题和标签。单独使用摘要答对 3/6，摘要叠加原话窗口也为 3/6，单用改进后的原话窗口为 5/6。三场摘要额外耗时约 17–20 秒/场；首次无单条长度约束的摘要还碰到了输出截断。最终摘要中能看到更正前的 Marin 和 Inez。以上仅衡量这套小模型和压缩配置。[逐题对照与摘要内容](../backend/eval/long/summary-results.json)

**独立措辞复核。** 让本地模型只看人名、地点和说话任务来改写，再人工检查文字并冻结目标答案。其中一句实际说“住在 Tours 的是 Elise，不是 Elisa”，因此按维持 Elise 的原归属计分。改写后的首次持久记忆只对 2/6；补充识别误写人名和地点前置语序，同批复测为 6/6。单靠原话读答仍只有 3/6；加强纠错指令后也只有 3/6。例子说明“查到了更正原句”和“回答时能排除错误人物”是两个验收点。[冻结的改写](../backend/eval/long/transfer-turns.json) · [首次结果](../backend/eval/long/transfer-first.json) · [持久记忆复测](../backend/eval/long/transfer-regression.json) · [读答指令试验](../backend/eval/long/reader-results.json)

**通话中的只读查询。** 在个人后端已启用时，具名住址问题把当前通话中可能涉及住址的用户话轮传给 `/v1/recall`，按时间与数据库事实合并，在内存复用纠错规则。只向回答端交付查到的值或“未知”、生效时间和来源。输入超过 32 条或 6,400 字节、相关文字仍在流式转录中时返回暂不可用。会话结束仍走原有幂等写入。独立改写题在提交会话前查对 6/6，本地模型读取结构化结果也答对 6/6。实测前后事实和回执行数相同，旧通话片段不能覆盖另一场已经提交的更新。Flutter 全量 36 项通过，分析通过，真实回环 HTTP 与模拟 Gemini WebSocket 的控制器测试通过。[通话中逐题结果](../backend/eval/long/preview-results.json)

### 调研依据与复跑

- 参照 LongMemEval 分开检查知识更新、时间点和应答未知。这里的成绩来自 Vela 自建语料。[LongMemEval](https://github.com/xiaowu0162/LongMemEval)
- 从 Graphiti 的关系失效与来源维护、memory-systems skill 的时间有效性设计中取用保留修订历史的做法，继续以 PostgreSQL 事务落地。[Graphiti 关系维护](https://github.com/getzep/graphiti/blob/main/graphiti_core/utils/maintenance/edge_operations.py) · [memory-systems skill](https://www.skills.sh/muratcankoylan/agent-skills-for-context-engineering/memory-systems)
- 检索命中后扩取相邻原话参考 LlamaIndex 的句子窗口。滚动摘要参照 LangChain 的压缩与保留近期消息方案，并借鉴 context-compression skill 用具体问题检查信息损失的办法。两种策略均用本地模型实测。[LlamaIndex 句子窗口](https://github.com/run-llama/llama_index/blob/main/llama-index-core/llama_index/core/node_parser/text/sentence_window.py) · [LangChain Summarization](https://docs.langchain.com/oss/python/langchain/middleware/built-in#summarization) · [context-compression skill](https://www.skills.sh/muratcankoylan/agent-skills-for-context-engineering/context-compression)

沿用前节的临时数据库、llama.cpp 和已有模型。以下命令使用尚不存在的输出文件，避免覆盖已冻结的记录：

```powershell
.bench-env/Scripts/python.exe -B backend/eval/long/bench.py .bench-env/long-replay.json
.bench-env/Scripts/python.exe -B backend/eval/long/summary_ab.py .bench-env/rolling-replay.json
.bench-env/Scripts/python.exe -B backend/eval/long/check_corrections.py
.bench-env/Scripts/python.exe -B backend/eval/long/transfer.py replay .bench-env/name-replay.json
```

这一轮留下了一个问题：前文同时有两个人，用户只说“刚才那个名字错了”，系统能否问清楚再更新？下节记录了同一批长聊的修复前后成绩。真实语音转录和 Gemini 自主调用工具的成功率仍待独立验证。

## 多人物澄清（2026-12-09）

冻结两位住址候选和 37 轮间隔，分支覆盖中英完整确认、中途结束、取消、只选择旧人名、换话题后孤立说一个名字、表示不确定。首次评测用生产 Flutter 上下文与本地 Qwen 来回答模糊句，再用真实会话写入服务检查最终状态。两种起始措辞重复用于七条分支，本地读答从未点出两人。初始写入状态正确 5/7，均为无需修改的分支。基线没有真正对 Gemini 发起通话。

| 分支 | 原版本 | 新版本 |
| --- | --- | --- |
| “刚才那个名字说错了” / “I got one of those names wrong” | 0/7 同时点出 Marta 与 Nina，有一次误问了植物名字 | 7/7 询问是哪一位 |
| 明确选定旧人名并说明正确人名 | 0/2 正确更新 | 2/2 正确更新。旧归属撤回和新归属在同一事务生效 |
| 取消、未确认、或已换话题 | 5/5 保留原值 | 5/5 保留原值；重复提交无额外修订 |

实现依据是 Rasa 的澄清、更正和取消流程，LangGraph 的确认前隔离副作用，以及 clarify skill 的一次只问一个关键问题。Vela 根据会话内用户亲自陈述的住址列出候选。只有实际问过对应问题，后续短答才与该问题关联。只说一个新的裸人名时，还需对包含人物和地点的复述明确答“对”。确认过程不单独落盘，会话结束时按最终话轮重新验证。当前支持的是已识别的人名、住址和明确的更正措辞。语音转录或模型改写了澄清问题时，无法匹配的短答会被放弃。[Rasa](https://rasa.com/docs/reference/primitives/patterns/) · [LangGraph](https://docs.langchain.com/oss/python/langgraph/interrupts) · [clarify skill](https://www.skills.sh/tacsiazuma/skills/clarify)

正常 Flutter 文字入口经临时 HTTP 服务，在 40 条插话后完成 Dora → Doris 的两次提问与确认，数据库保存四条观测。Live 已声明澄清工具，真实语音中是否按需调用仍待设备验收。[冻结样例](../backend/eval/long/clarification_cases.json) · [首次记录](../backend/eval/long/clarification-first.json) · [逐分支实测](../backend/eval/long/clarification-replay.json)

### 更正之后再问口语搭档住哪儿

在同一段 37 轮中英插话前明确指出 Marta 或 Nina 是搭档。输入“刚才那个名字说错了”，分别走直接更正、按候选顺序点名、裸人名后确认、未确认、取消、更正另一人、目标与另一位已知人物重名七条路径。每次都问“我现在的口语搭档住哪儿？”，同时核对答案、搭档姓名和住址的键值，答对城市但引用错人也算错。修复前，通话中 0/7，会后 4/7。典型失败是已将住址移到 Nia，但搭档仍指向 Nina。

已确认的人名更正会检查更正时刻的搭档关系。仅当本次对话的有效搭档确为被更正的人，才在同一事务里把搭档名一起更新。预览复用这条更正规则；历史数据库关系与当前话轮按生效时间合并，查询本身不落盘。候选问题实际念出了顺序时支持“第二个人，她叫 Nia”。重名冲突不自动合并两人。参考 Graphiti 的关系来源及时间失效处理、memory-systems skill 对关系型记忆的区分。[Graphiti](https://github.com/getzep/graphiti/blob/main/graphiti_core/utils/maintenance/edge_operations.py) · [skill](https://www.skills.sh/muratcankoylan/agent-skills-for-context-engineering/memory-systems)

同批复跑通话中 **7/7**，会后 **7/7**。七条分支的历史时点都保留原姓名和城市，原澄清组复跑也保持 7/7。预览请求由生产 Flutter 客户端生成，服务通过真实本机 PostgreSQL 与 E5/Qwen 验证。跨会话只凭相同拼写认定为同一个人仍有误合并风险，因此跨会话改名需要额外的身份依据。[基线](../backend/eval/long/partner-first.json) · [复测](../backend/eval/long/partner-replay.json) · [复跑脚本](../backend/eval/long/partner_repair.py)

## 听到英文序号后再问正确姓名

沿用 Marta 住 Lund、Nina 住 Bern 且为当前搭档的设定，中间隔 37 轮中英问答。此前首次追问能列出两个人，但用户说 “The second one.” 后没有得到下一问。采用 Rasa 的澄清流程和 LangGraph 的确认前暂停原则，复用已有后端对实际候选顺序的校验。只有整句明确指向第一个或第二个人时才据此选人。交换提问顺序后，用户说 “I meant the first person.” 就指向新顺序的首位。[Rasa](https://rasa.com/docs/reference/primitives/patterns/) · [LangGraph](https://docs.langchain.com/oss/python/langgraph/interrupts)

同批英文序号用例从 **3/7 到 7/7**。两条明确给出新名的分支在通话中和会后都查到搭档 Nia 住 Bern，Marta 仍住 Lund。另五条覆盖只选人、提出裸人名后结束、犹豫、否定和上一个问题无关，数据库均只有最初三条事实。只选人时另核对助手确实询问 Nina 的正确名字。原首次候选问题保持 **9/9**，针对已选人物的姓名追问保持 **11/11**。调用生产澄清、检索及写入接口和临时 PostgreSQL，助手问法由样例给出。[逐分支复跑](../backend/eval/long/spoken_choices.py)

## 一小时上下文与短暂停顿的协议测试

生产控制器接收 120 对中英用户与助手话轮，测试时钟每次推进 15 秒。最后一句是 “We left the lantern by the blue door.”。模拟 Google 先发旧恢复句柄，再表示当前不可恢复，并给出还剩 4 秒的连接轮换通知。旧实现 150 毫秒后断开，因此没等到结束这句话的新句柄。

现在轮换优先等服务端给出可恢复位置；如果对端提前关闭或接近截止时间，则使用最近一次有效句柄。旧句柄之后的未确认音频可能需要重说。按 Google 的会话恢复语义，个人后端模式的恢复句柄保留在本次通话内存中。显式结束后，新通话从新上下文开始。[Google 会话管理](https://ai.google.dev/gemini-api/docs/live-session) · [Live 协议](https://ai.google.dev/api/live#SessionResumptionUpdate) · [Google Gemini Live skill](https://www.skills.sh/google-gemini/gemini-skills/gemini-live-api-dev)

复测等待新句柄后只重连一次。时钟再推进两分钟，模拟服务请求当前通话上下文，返回最后那句中文和蓝色门边的灯，整个包在 6,400 字节以内。另一项测试验证始终未收到新句柄时的截止回退。重新开一场没有前一场句柄或文字。Flutter 全量 47 项通过、1 项需真实本机 HTTP 的测试单独运行，静态分析通过。这是时间跨度和协议事件的模拟，真人一小时、真实网络和听感仍需单独验收。

意外断开后，新连接还可能停在握手或等待服务就绪的阶段。已验证这两种情况下都能用原句柄再连并发送下一句话，也验证了等待时主动挂断会结束恢复。网络通信使用本机真实套接字，服务响应由测试脚本提供。[四条恢复与挂断对照](BACKEND_PROGRESS.md#连接升级或服务就绪停滞时续聊)

### 追问长发言中间的细节

用户先说了报名费要等妹妹一起出，随后在同一轮聊了很久。几十轮后问起报名，旧版只搜索每轮末尾的摘录，错过了开头的原因。现在通话内先按提问搜索原文，长发言按有重叠的片段选择，命中相同时优先留下关键词周围的解释。若最近发言的末尾已在上下文里，仍可从这轮较早的部分补回原话。上下文保留说话人、最近话轮及至多两处相关对话，总量按 JSON 编码后的 UTF-8 计，最多 6,400 字节。检索在当前通话内存中完成。参考 Elasticsearch 按问题挑选相关片段、LlamaIndex 连带命中句附近原文的做法，项目沿用本地词匹配。[Elasticsearch 段落选择](https://www.elastic.co/docs/reference/elasticsearch/rest-apis/highlighting) · [LlamaIndex 句子窗口](https://developers.llamaindex.ai/python/framework/module_guides/loading/node_parsers/modules/)

同批六个 240 条中英发言样例，按“同一说话人的完整目标原句出现在预算内”评分，从 **1/6 到 6/6**。位置覆盖发言开头、中间、结尾，也包括刚说完的长发言。另验证同词在末尾重复、无命中和长回答紧跟提问。已有手工、录音室、徒步三场的六道问题均取回了本人的选择，包大小为 1,089 至 1,108 字节。模拟 Live 连接轮换并停顿两分钟后，控制器既返回了灯塔话题的最后一句，也能取回一小时前报名的原因。文字请求同样携带早先的原句。这里检验传给模型的证据，改述完全不共享关键词时仍可能漏检，真实 Gemini 如何作答待实测。[长发言样例](../test/working_context_test.dart) · [恢复协议验证](../test/core_services_test.dart) · [原三场对话](../backend/eval/long/dialogues.json)

### 说起拖延和要求接回旧话题

同一场通话里，本人说过为什么拖到最后才报名，也聊过体检、停车、留钱买票，还把灯罩和节目录音两个话题暂时放下。旧版听到 “Why did I put off registration?” 会优先找被放下的话题。现在普通追问按报名等具体内容找证据；出现 “the topic we parked” 或“没聊完的那个话题”这样的表达时，暂放时的回答和它前面的提问共同参与匹配。问灯罩时，可以用前一句的 lantern 找回本人只说了 “Waxed linen” 的回答。只问搁下了哪个话题时，保留预算内的两个候选供搭子澄清。参考剑桥词典对活动推迟的释义，以及 Rasa 对相近措辞和不同意图的样例设计，用现有本机匹配规则实现。[剑桥词典](https://dictionary.cambridge.org/dictionary/english/put-off) · [Rasa 意图样例设计](https://rasa.com/blog/10-best-practices-for-designing-nlu-training-data)

同一场 120 条合成发言，八道中英追问以“提供正确的本人原句，并排除无关的搁置话题”为判据，从 **1/8 到 8/8**。额外一题没有指明所问的话题，灯罩和节目两条候选都保留了。已有三场长聊也按原答案复跑：六道话题题证据齐全，本机 Qwen 最终答对五道。中文问“罩子选了哪种材料”时仍答“罩子”，尽管上下文里有 “Waxed linen”。六道人物事实题全对。支持范围受措辞和两处相关对话的预算限制，真实 Live 模型是否会据候选反问仍待验收。[八题与歧义检查](../test/working_context_test.dart) · [三场完整评测与评分](../backend/eval/long/bench.py)

## 相对日期、改期与取消

整套回归另抓到一句“我自己的地址不变，口语练习改到明天”。首次收紧人物归属后，该项漏记，240 条话轮的密集样例只保存 25/26 条。现在对前一句说明自己情况、后一句单独交代练习的表达，从练习分句中解析日期。前句说今天、后句说明天，也能归到正确日期。将后句换为妹妹的练习时，数据库保留本人原日期和原来源。真实 PostgreSQL 复测 26/26 条，三次本地模型请求。[密集长聊用例](../backend/eval/long/dense_hour.py) · [额外分句对照](../backend/eval/practice_dates.py)

练习日期由本人或本人参与的练习产生。以前“我妹妹的口语练习改到后天”里的“我”会触发本人写入，“我取消了妹妹明天的口语练习”也能撤回本人的安排。现在先区分说话者、取消动作的执行者和练习的参与者，再解析日期。只知道本人的日程时，明确询问第三人或无法确认日程归属的问法返回未知和空证据。采用 Rasa 按角色限定字段映射的原则，复用本地日期解析和已有来源记录。[Rasa 字段映射](https://rasa.com/docs/reference/primitives/slots/)

真实 PostgreSQL 先保存一场本人练习，在 13 个中英问题中逐一验答案和来源。同批从 **6/13 到 13/13**。八条写入用例每次先重置同一原计划，然后检查日期和最终来源会话，从 **3/8 到 8/8**。五条他人安排或取消都保留原值；三条明确与妹妹共同参加的练习均生效。另测三种间接询问本人日期、一个询问她的日期、一个本人转述 Nina 的安排，五条都符合预期。已有 21 条日期解析和乱序取消回归继续通过。首版只为本人保存一项当前练习日期。[输入与复跑](../backend/eval/practice_dates.py)

首轮 17 条日期对照仅 6 条通过。旧逻辑把没有解析到日期的取消当成取消当前安排，实际可用“取消后天的练习”误删明天的安排。现以用户话轮所带 UTC 偏移的本地日期为锚，解析今天、明天、后天、本周及明确的下周几。明确日期与标注的星期矛盾、模糊时段或多个备选日期时放弃更新。带日期的取消必须指向当前已知的同一场练习。无日期取消要求发言明确取消练习。复用已有的 dateutil 处理月名，参考 dateparser 的参考时间和 Duckling 的分语言规则，无须增加日期服务。[dateparser](https://dateparser.readthedocs.io/en/stable/settings.html#relative-dates) · [Duckling](https://github.com/meta/duckling)

同批 17/17，另加转述、取消火车但保留练习、超出支持范围的周数、紧邻中文的 ISO 日期，合计 21/21。按 UTC+9 月末零点分四次真实提交，依次查到 2 月 1 日、仍为 2 月 1 日、改到 2 月 3 日、取消后未知，仅写三次。旧基准仍是 11/11 状态变化、12/12 问答，14 段改述整段命中 12 段。方言、全部自然语言日期、没有足够线索的“下次改天”仍有覆盖边界。[复跑脚本](../backend/eval/practice_dates.py)

## 学习者画像的首次覆盖

“我现在的英语口语目标改成介绍我的项目”形成 `user/speaking_goal = 介绍我的项目`。“我平时最喜欢聊独立游戏”形成 `user/preferred_topic = 独立游戏`。两个值可以是新话题或新目标，有长度上限。提取分别检查本人归属、疑问、例句、临时话题和撤回，保存值与来源后走同一套时态、混合检索、个人管理和删除机制。结构化画像设计取自 LangChain 的 profile 与 collection 区分及 Letta 命名记忆块，运行时复用本地 PostgreSQL。[LangChain](https://docs.langchain.com/oss/python/concepts/memory) · [Letta](https://docs.letta.com/guides/agents/memory-blocks/)

原版本对首批 16 条输入仅 8/16，答对的全是应当跳过的对照。修复后同批 16/16，另测三条无问号的中文问句与否定改述，合计 19/19。跨场写入用真实数据库验证了换语言提问、替换目标、迟到旧会话、临时选题与撤回。自由叙述中的隐含人生目标和多个并列偏好仍有提取边界。[复跑脚本](../backend/eval/learner_profile.py)

### 谁要求在什么时候纠错

“我同学喜欢聊天结束后再纠错”“我在聊天后给同学反馈”都曾被写成本人的长期偏好。固定十六场中英会话，逐场比对新增修订、当前值与来源。真实 Qwen 旧路径写对 **11/16** 场；让模型故意引用原话却选错时间，旧路径只写对 **7/16**。旧查询会交付候选，但十六次都没有直接返回明确的偏好及其来源。

参考 [Ragas 的证据支持关系](https://docs.ragas.io/en/stable/concepts/metrics/available_metrics/faithfulness/) 和 [spaCy 的规则匹配](https://spacy.io/usage/rule-based-matching)，只在本人明确表达何时要反馈时更新。转述他人、解释词义、提问、否定、引用练习和一次性请求均保留原值。新时间要求会建立有来源的修订。“我希望你什么时候纠错”和对应英文问法直接读有效修订。十六场的写入和直接回答在两个配置下均为 **16/16**，这些只涉及纠错时机的话轮均省去了模型提案调用。另测同段明确提到搭档并提出纠错要求，真实模型仍处理搭档，故意选反时间的提案也无法覆盖本人要求。[复跑脚本](../backend/eval/feedback_timing.py)

## 会后提取的上下文预算

用接口允许的 12,000 字符单话轮测试本机 4K 提取模型。首句提供搭档，结尾提供城市。旧实现向模型传入 35,917 字节，返回 503，整场没有回执。现在给提取模型的用户输入预留 2,048 UTF-8 字节预算，超限后仅按完整相关句子组批。验证规则仍读取完整话轮。这条样例中实际送入 60 字节，返回 200，两条事实保存并能两跳查回 Lima。预算是当前固定本地模型的保守值。[llama.cpp](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) · [LangChain 上下文裁剪](https://docs.langchain.com/oss/python/langchain/short-term-memory)

另在整套验收中观察到本地模型偶发用尽输出长度，先前会让整场返回错误。现将该类不完整输出丢弃，保存可由证据规则独立验证的事实。不可分的超长相关句也记录为未完整提取。回执的 `limited_turns` 是受影响话轮数，`limited_turn_indices` 对应原提交数组的零基下标；原文不随回执保存。实测注入输出截断，确定的搭档和住址都保留，首次响应、重试和查回执的内容一致。Flutter 会显示部分提取提示。连接失败仍按整场事务回滚处理。旧回执没有这类诊断数据。[真实超长输入与故障测试](../backend/eval/long/extraction_budget.py)

## 语音确认中途挂断

查阅 Google 官方 Live skill 的流式事件处理、Live API 的话轮结束信号，以及 LangGraph 等待人工确认后恢复的做法。本项目在通话内存中区分实时字幕和已经结束的话轮。挂断或打断时，未结束的字幕继续供屏幕显示，交给记忆模块时仅保留该处发生了中断。这样下次一句简短的“对”也不能越过中断接到更早的问题。[Gemini Live skill](https://github.com/google-gemini/gemini-skills/blob/main/skills/gemini-live-api-dev/SKILL.md) · [Live API](https://ai.google.dev/api/live) · [LangGraph interrupts](https://docs.langchain.com/oss/python/langgraph/interrupts)

两场测试都在两位不同城市的人名和搭档关系之后插入 37 轮中英问答。使用 Flutter 生产控制器、模拟 Live 协议事件、实际 HTTP 和 PostgreSQL。第一场问清 Mira 与候选新名 Mina，收到“对。”的字幕片段后立即挂断。旧版仍写出 6 次事实变动，错误地改了名字；修复后只写最初的 3 条，Mira 仍住 York，Mina 没有住址。第二场对 Lara → Laura 给出相同回复并收到话轮完成事件，写出 6 次变动，旧住址已撤回，Laura 住 York。这两场与原有文字、跨场回忆场景合计产生 4 份回执、15 条事实观测。真实 Gemini 是否会在恰当时机主动调用工具，仍须单独实测。[测试入口](../backend/eval/client_smoke.py)

随后单测用户已经说完、模型仍在回答的分支。Google SDK 的输入转写可以单独标记 `finished`，Google ADK 也按输入转写完成信号处理用户话语。实测旧版把“对。”加空文本完成帧当成未确认，Sara → Sera 漏改，只保存了开头的 3 次观测。现在收到输入完成信号就结束该段用户字幕，保留模型仍在生成的状态。缺少该信号的连接沿用整轮完成边界。相同输入复测保存 6 条，Sara 的旧住址撤回，Sera 住 York。三种挂断时机分别得到 3、6、6 条。含其他两场的本机 HTTP 测试共 5/5，数据库有 5 份回执和 21 条观测。这里验证的是接收到相应事件时的行为，具体模型是否发送该可选标志取决于真实连接。[Google SDK 字段](https://googleapis.github.io/js-genai/release_docs/interfaces/types.Transcription.html) · [Google ADK 实现](https://github.com/google/adk-python/blob/main/src/google/adk/models/gemini_llm_connection.py)

### 语音工具早于本轮字幕

Google 的输入转写与工具请求可以先后独立到达。用真实 Flutter 控制器、HTTP 和数据库复现了一个旧问题：前一轮只有用户字幕、已经结束，本轮只收到工具请求，旧版却把上轮误认为当前发言，再次询问 Sara 和 Olin。现在澄清只取当前话轮的用户输入，收到字幕更新时才重新判断。如果还没有可处理的本轮字幕，最多等 800 毫秒；超时返回空结果。话轮结束、打断、换连接或关闭会话都会使旧等待失效。这个预算仅用于等字幕，个人服务的 HTTP 请求沿用自己的超时。[Live 协议](https://ai.google.dev/api/live#BidiGenerateContentServerContent) · [Google ADK 的事件处理](https://github.com/google/adk-python/blob/main/src/google/adk/models/gemini_llm_connection.py) · [Gemini Live skill](https://github.com/google-gemini/gemini-skills/blob/main/skills/gemini-live-api-dev/SKILL.md)

复测保留了 37 轮中英插话，分别让工具先到、首句字幕分两段到、输入完全缺失以及工具请求被取消。缺失字幕时返回空，取消的工具没有发送响应，后续三个有效提问依次得到正确的候选、所指的人及新名确认。完整与不完整确认仍按预期分别保存或跳过。[端到端协议用例](../test/core_services_test.dart)

### 双方字幕交错时的更名确认

沿用两个人、37 轮中英插话和最后一次更名确认。在用户的“对”与“，但我也不确定”之间插入助手字幕，旧版把前半句当作完整确认，库中 York 的住址从 Della 错转给 Delia。在英文 `Ye` 和 `s.` 之间插入同样的字幕，已确认的 Mabel → Mavis 反而漏改。两次都通过会话结束后的 HTTP 查询核实。Google Live 将输入转录与模型回复作为独立事件，本项目据此为同轮双方各保留一个流式话轮位置，后到的片段追加给原说话人。[Google Live 协议](https://googleapis.github.io/js-genai/release_docs/interfaces/types.LiveServerContent.html) · [Google Live skill](https://github.com/google-gemini/gemini-skills/tree/main/skills/gemini-live-api-dev)

同批两场从 **0/2 到 2/2**。不确定时只有原来三条事实，明确确认时产生六次事实变动，两场里另一人都仍住 Rome。含原用例的 Flutter 与本机 HTTP 集成复跑 **8/8**，隔离库中共八份回执、31 条事实。此项采用模拟 Google 协议事件及真实 PostgreSQL。[端到端复跑](../backend/eval/client_smoke.py)

### 用户还在说话时工具可以返回什么

字幕能正确入库后，继续在“对”的片段到达时调用澄清工具。旧服务给 Gemini 返回“明白了，你指的是住在 York 的 Delia。”，即便下一段是“但我也不确定”。另一场本应等到说完才确认的 Sera 也出现相同问题。参考 Google 流式转写的完成语义，客户端现在告诉后端最后这段输入是否结束。澄清接口可以在此期间返回需要用户回答的问题，表示已理解更正的答复要等到输入结束。旧服务只返回固定文案时，新客户端只允许提前返回问句。[Google SDK](https://googleapis.github.io/js-genai/release_docs/interfaces/types.LiveServerContent.html) · [流式转写语义](https://docs.cloud.google.com/speech-to-text/docs/reference/rest/v2/StreamingRecognitionResult)

复测两场都没有提前确认。追加“不确定”后工具返回空，原名不变；收到单独的输入完成事件后，同一个“对”能正确确认 Sera。在途工具也能在收到 `Ye` 的后半句 `s.` 和完成信号后确认 Mavis。前三步追问仍可在输入流中返回。直接请求后端也验证了同一段明确更正只有标为完整时才会返回确认。此处观测的是工具返回给模型的内容。真实模型发声与主动调用还待独立通话验证。[协议端到端](../test/core_services_test.dart) · [后端接口对照](../backend/eval/long/spoken_choices.py)

### 实际问出的候选及其顺序

同一段长聊结束时，澄清工具生成“你指的是哪位，Marta、Nina？”。实际语音模型可能换一种说法。旧版接受原问句和标点变化，但模拟它说出“你是说 Marta 还是 Nina？”后，即使用户点名并给出正确姓名，也没有认出这次更正。九个分支的通话内、会后及事实数量合计只有六个分支符合预期。

参照 [Rasa 对问法和实体的区分](https://legacy-docs-oss.rasa.com/docs/rasa/nlu-training-data/)，首个二选一追问还可用“你指的是 A 还是 B”或“Did you mean A or B”等句式。两个人名都必须与本次候选相符。用户说“第一个”或“第二个”时，按助手实际说出的顺序定位。之后单报新名字仍需要针对这项更正的确认。加入第三人、漏读一人、带否定或只是问两人会不会法语，都不能授权更名。这些是模拟的助手问句，Google 对端的实际发问仍待实测。[长聊复跑脚本](../backend/eval/long/spoken_choices.py)

同一批输入复测 **9/9**。四种有效问法最终各产生六次观测，另外五条都只有开头的三次观测。只报新名的分支还核验了系统确实问过“对吗”，用户没有回答就挂断，原名仍然有效。倒序询问“Nina or Marta”后回答“第一个，她叫 Nia”，当前查询和下次会话都沿 Nia 找到 Bern。

### 选中人后追问正确姓名

沿用开头介绍 Marta、Nina 再插入 37 轮中英问答的样例。用户指出说错了名字，助手列出两人，用户选了 Nina。此后只替换助手问正确姓名的那句话。旧实现识别固定问法，遇到 “What's Nina's correct name?” 或“Nina 的正确名字是什么？”会丢失已选人物。参考 Rasa 将答案绑定到当前所问字段的做法，后端只在等待被选人物的新名时接受这类明确点名的问句。若已提出候选新名，仍须核对针对该新名的确认。[Rasa 字段映射条件](https://legacy-docs-oss.rasa.com/docs/rasa/next/domain/#mapping-conditions) · [实现](../backend/memory/clarification.py)

| 同一批 11 个分支 | 修复前 | 修复后 |
| --- | --- | --- |
| 明确给出新名，或单报新名后明确确认 | 0/4 | 4/4 |
| 单报新名就挂断，或接着表示犹豫，系统须追问且保留原名 | 0/2 | 2/2 |
| 问错人、问词义、问两人、没有指明人物、引用问句 | 5/5 | 5/5 |

合计 **5/11 → 11/11**。四条完成更正的分支在通话中和会后都沿当前搭档查到 Nia 住 Bern，库里各有六次观测。其余七条均保留开头三次观测，仍可沿 Nina 查到 Bern。所有分支另查了 Marta 仍住 Lund。原有九个首次追问分支仍为 9/9。另以中文和英文各回放一次完整语音流程，在实际客户端发出的工具回包之后换用上述问法，再给出明确新名，两场的来源和最终记录均正确。语音对端为本机脚本。[长聊复跑](../backend/eval/long/spoken_choices.py) · [语音检查](BACKEND_PROGRESS.md#选中当事人与明确给出新名)

### 在同一条住址陈述里纠正人名

“Noel lives in Lyon. Sorry, that was Noelle.” 以前会整条跳过。现在先确定用户这一轮是否只讲了一项具名住址，再看后半句改的是哪一部分。借鉴 STIR 对原说法、更正提示和替换内容的区分，显式说出“她叫……”可以指明新姓名。英文只说 “that was” 或 “I meant” 时还核对拼写。新旧姓名要足够接近，新名不能更接近城市，两个人名还要排除离线表中已知的城市名。拼写只是这类特定句式的一项筛选依据，表外地点和未覆盖的改述仍会有歧义。[STIR](https://aclanthology.org/D14-1009/) · [同轮解析](../backend/memory/corrections.py)

在独立测试库预先存好 Noel 住 Metz，再进行十五场测试。五条明确或可定位的更正各只写一条最终住址。其余十条包括两人、疑问、犹豫、转述、助手发言、可能在改城市，以及 Noelle 在更正发生时已有冲突住址。事实和来源检查从 **10/15 到 15/15**，逐场核对通话中预览、会后查询、旧 Noel、会话实际写入条数和重发回执。另在每场后续追加一次“我刚才说错了一个名字”。最初有一场仍提到已因住址冲突而排除的 Noelle，核对历史后，追问列出的人物由 **14/15 到 15/15**。[十五场对照](../backend/eval/long/inline_name.py)

## 只知道搭档名字时的澄清

### 用户以身份选择当事人

在同一段 37 轮中英问答后重新运行原七个模糊更名分支。七次都先询问 Marta 和 Nina，七份最终数据库状态符合预期。新增七条从“我是指我的口语搭档”或英文同义句继续的分支，用两位不同城市的人轮流担任搭档。参照 [Rasa Forms](https://legacy-docs-oss.rasa.com/docs/rasa/forms/) 的逐项询问以及 [Google ADK](https://adk.dev/tools-custom/confirmation/) 的确认步骤，身份选择仅确定当事人。单报新名还需确认，明确给出正确名字才可直接完成更正。

基线里，用户说“I mean my practice partner”，随后只报“Mara”，最后说“对，但我也不确定”。通话中仍能查到 Marta 和 Lund，会后提取却将角色短语 `my practice partner` 当成人名。第一步允许用当场的搭档关系选人，通话内由 5/7 提高到 7/7，但会后只有 5/7。第二步在入库前核对提案中的人名是否位于用户明确陈述搭档身份的位置。只提到某位搭档或与之同行的人不足以建立关系。

| 同一批七条分支 | 旧版 | 两处修复后 |
| --- | --- | --- |
| 首次列出两位候选 | 7/7 | 7/7 |
| 按身份继续问正确姓名，或对他人搭档保持原状 | 1/7 | 7/7 |
| 通话中两跳查询的答案及证据 | 5/7 | 7/7 |
| 会后两跳查询与全部人物的事实状态 | 4/7 | 7/7 |

两条明确确认的路径各产生六条事实观测。其余五条覆盖只指明身份、只报新名、带保留的肯定、否定及他人搭档，均只保留开头的三条。复测还向提取器注入六组模型提案，检查角色短语、同行人和未知，以及有证据的英文人名、同位语和中文姓名。语音模型主动发问仍需真实连接验证。[复跑脚本](../backend/eval/long/partner_repair.py)

### 只知道姓名时的结果

此前七条关系用例都给出了两个人的城市。新一组只说“Nina lives in Bern. Marta is my speaking partner.”，随后照旧插入 37 轮中英问答。实测旧版的五次澄清问句都漏掉 Marta。两条确认路径未能更正搭档，另三条保留原名，因此通话内和会后各为 3/5。五条都答“搭档住址未知”，单看城市会错把两次漏改也算成成功。

查阅 Graphiti 的时态关系和来源记录，以及 memory-systems skill 对实体一致性的处理。当前会话里，已确认的搭档关系本身就能让这个人进入候选名单。明确给出正确名字即可更正；单独说出新名字时仍需再确认。缺少城市时只更新搭档。遇到同场另一人重名或目的姓名在库中已有住址记录时，提醒用户并保留原名。预览与提交共用同一条冲突规则。[Graphiti 的关系定义](https://github.com/getzep/graphiti/blob/main/graphiti_core/edges.py) · [memory-systems skill](https://www.skills.sh/muratcankoylan/agent-skills-for-context-engineering/memory-systems)

同批“列出两个人”从 **0/5 到 5/5**，当前通话与会后两条检索路径均从 **3/5 到 5/5**。明确更正和裸名再确认均得到 Mara，未确认、取消和重名均保留 Marta。逐库核对始终只有 Nina 的 Bern 住址，更正前的时间点仍可查到搭档 Marta。不同会话中两个同名的人仍需要进一步的身份线索。[基线](../backend/eval/long/partner-no-city-first.json) · [复测](../backend/eval/long/partner-no-city-replay.json) · [测试脚本](../backend/eval/long/partner_repair.py)

## 跨会话更名遇到已有姓名

测试先存 Iris，再开新会话，说 Lars 是搭档、住在 Delft，随后要求把 Lars 的名字更正成 Iris。基线有两种实际误合并：已知 Iris 也住 Delft，以及只知道 Iris 曾经是搭档。另一种失败是 Iris 住在不同城市，库里正确地拒绝了操作，但澄清接口却告诉用户已经改好了。原来的五条分支只通过 **2/5**。

参考 [Splink 对多项身份线索的比较](https://github.com/moj-analytical-services/splink)，这条语音澄清流程在用户确认新名字后，还要看这个名字在当时是否已对应独立记录。住址修订和曾经的搭档关系都能提供这项证据。同名、同城无法区分时，提示保留原名。当前通话的读取、澄清提示和会后事务共用这个判断。合并两个已有身份仍需额外的身份线索，当前版本保留两条记录。

同批五条复跑 **5/5**。逐项核对回复、当场查询、会后查询、事实观测条数和 Lars 的住址历史。三种碰撞都保留原先三条观测。另一个人和 Lars 同城时仍能正常更名；一条生效日期晚于此次更名的 Iris 记录也不会反向阻止更正。相同会话重发返回原回执。[复跑用例](../backend/eval/long/identity_collision.py)

## 当前搭档与他人搭档的住址

固定旧会话的搭档为住在 Rome 的 Ada，新会话的搭档为住在 Lima 的 Sam，另有 Nina 住在 Bern，随后插入 37 轮中英闲聊。十三种问法在通话中和保存后各问一次。评分同时比较返回状态、城市和整条证据。对于未提供关系的第三人，预期是未知且证据为空。

基线在通话内为 **3/13**，会后 **6/13**。“我的 speaking partner 住哪里”在通话中返回旧搭档的 Rome。“我同学的口语搭档住哪儿”甚至在会后给出了 Sam 的 Lima。另有问法虽然只返回候选，却把本人的搭档关系和城市一起交给了回答模型。

参考 [Neo4j 固定长度路径](https://neo4j.com/docs/cypher-manual/current/patterns/fixed-length-patterns/) 与 [memory-systems 的实体追踪](https://github.com/muratcankoylan/Agent-Skills-for-Context-Engineering/blob/main/skills/memory-systems/SKILL.md)，通话中和会后共用一处主体判定。先确认正在问“本人 → 当前搭档 → 此人住址”，再使用现有 PostgreSQL 查询。客户端将相关的当前话轮发给只读入口。主体属于同学、前同事、另一位具名人物，或问的是搭档的姐姐时，返回未知，不附带本人的住址。普通具名查询仍能得到 Nina 的 Bern。相同十三题复跑，两次均 **13/13**，通话内预览后事实表仍只有旧会话的两条记录。[复跑脚本](../backend/eval/long/partner_scope.py)

## 信息密集的一小时会后保存

按 Grafana 和 k6-load-testing skill 的基线方法，固定一份负载并同时检验答案和延迟。240 条合成话轮，每条相距 15 秒，使用现有中英话题作穿插。预期 26 条观测，包括 8 位朋友的住址、8 次本人用过的表达、搭档与目标变更、改期和取消。另一个客户端在真实本地模型推理期间读取已经提交的搭档，再核验新回执和重放。这是一次本机服务测试，时间戳代表对话跨度；并未录制一小时音频。[Grafana](https://grafana.com/docs/learning-paths/establish-k6-baseline/) · [k6-load-testing skill](https://www.skills.sh/meisijiya/skills/k6-load-testing) · [复跑脚本](../backend/eval/long/dense_hour.py)

首次运行 26/26、无多写，调用本地提取模型 11 次，保存 13.51 秒。写入期间另一连接在 16.6 毫秒查到上次提交的 Rome，这时还查不到新回执；完成后关系链指向 Omar 和 Lima。重放相同会话耗时 13.4 毫秒，没有再调用模型。各项耗时是单次观测，不作为其他机器的保证。

根据这次测量，采用 spaCy 规则匹配指南中针对已知短语的做法，复用已有的本人造句校验。先按发言者、否定、释义问题、词边界及短语外的上下文核对表达；若词汇事实已经有直接证据，就从这一轮待模型处理的短语里移除。同一轮提到的其他待核实短语、搭档、反馈和考试仍可触发提取模型。专门验证了单独造句、造句后补充搭档、造句后询问另一短语，以及单纯询问释义。[spaCy 规则匹配](https://spacy.io/usage/rule-based-matching)

同一份 240 条输入再次运行，26/26，模型调用 **11 → 3**，提交耗时 **13.51 → 4.96 秒**。并发读取 16.9 毫秒，重放 14.3 毫秒，又核验了新旧两次搭档查询的来源。原 12 场的 11 条状态变化与 12 道问答也全部保持正确，模型调用从 6 次降到 5 次。目前单人服务继续用 PostgreSQL 单事务和幂等回执，词汇与事实索引在同一库更新。此负载测不到进程被杀前尚未提交的数据；原始话轮继续只存内存。
