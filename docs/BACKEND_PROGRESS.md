# Vela 后端推进记录

## 生产验收边界

**2026-12-13 · 已在独立 worktree 分支 `feat/real-gemini-acceptance` 完成真实 Gemini 四阶段核心验收与优化，进入可日常试用候选阶段。** 未实跑约 1 小时连续多轮换真人长聊，尚未签收正式生产；服务器选型和启停排除在本次任务之外。

| 当前证据 | 解释和限制 |
| --- | --- |
| Flutter 静态分析 0 问题、舞台脚本通过，常规 165 通过、9 跳过、0 失败。 | 真机（V2307A）原生 `AudioTrack` 在此前三段 24 kHz 测试中未观察到段间断音，首开记忆页仍偏慢。 |
| `client_smoke.py` 14/14、`cross_device_progress.py` / `fact_management.py` / `write_recovery.py` 全通过；**V2307A 真机 + PC HTTP 共用临时个人服务** 闭环通过。 | 已验证真实写入、冷重启读回、跨端改写、`412` 冲突与撤回；原生 Windows 桌面客户端仍缺 VS C++ 工具链。 |
| 真实 Gemini 九大核心对话场景（含 3 次重复对比）、240 轮密集全词表保存、Live 协议 `realtimeInput.audio` 与繁简归一化均已实测通过。 | 中文人物更正的 Live 自主调工具率仍约 1/3（未确认前数据库 3/3 严守不误改）；REST 偶发云端 503 无自动重试。 |
| **17.26 分钟真实 Gemini Live 会话** 实测收到真实 `GoAway`（`+541.1s`）并在 1.1 s 内无缝续接，轮换后准确回忆开场人物与宠物。 | 该次测试在 17.26 分钟末段因宿主机重启中断于最终落盘前；完整 1 小时连续多轮换真实语音与耗电尚未实测。 |
| `flutter build apk --release --no-pub` 与独立 profile 包均可构建；测试后已卸载临时包 `com.vela.speak.vela.eval1213`，日用包 `com.vela.speak.vela` 保持未动。 | 正式发布签名、Windows 发布工具链、异盘恢复及本人开口实测（口音/外放回声）仍待确认。 |

### 本轮修改与复跑

**12 月 13 日 · 客户端中文更名澄清**　真实语音基线识别到更正且触发工具，但缺少配对的候选回复。另用「剛 才 那 個 名 字 說 錯 了」稳定复现客户端过滤返回空值。沿用 PromptBuilder.normalizeZh 对更名、住址和证据筛选做归一化，保留送往后端的原句。test/core_services_test.dart 的 Traditional ASR name repair 用例由失败转为通过，最终常规 165 通过、9 跳过，静态分析无问题，Android profile 构建通过，client_smoke.py 14/14。使用合成语音运行 .bench-env/Scripts/python.exe -B backend/eval/client_smoke.py --voice-probe google-free-project --language zh --stop-after cue 三次，识别 3/3，调用且得到配对追问 1/3，另两次模型未调工具，语音验收断言失败。数据库未确认不改名 3/3。仍需单独评估客户端主动澄清，不能认定模型调用率改善。

**12 月 13 日 · Android 打断计数**　独立 QA 包用 flutter build apk --profile --no-pub --target-platform android-arm64 -t backend/eval/android_pcm_probe.dart 构建静音探针。24 kHz 单声道写入 96000 字节，140 ms 后打断，再送 600 ms。旧写入在清空后扣账，打断与恢复均为 -96000。改为在同一把锁内切换轮次并核销本轮数据，阻塞写仍在锁外，只有完整写入才累计片段。V2307A 同样例两次复验队列均为 0，恢复播放 600 ms，最后一次记录 underrun 1。静音样例只验状态，不能据此判断听感。

**12 月 13 日 · 本地 main 合入验收分支**　以 b430e21 和 142ad0d 的合并结果复跑。真实 Gemini 2.5 Flash 文字探针 HTTP 200，有可见文字。真实 Live 用文字发起 checkup 合成对话，收到非静音音频、补词和接回话题。复跑入口为 `flutter test --no-pub --dart-define=VELA_VOCAB_PROVIDER=google-free-project --dart-define=VELA_VOCAB_BRANCH=checkup backend/eval/vocab_live_test.dart`，须在现有测试环境提供已核对的项目配置。

本机 `flutter test --no-pub -r expanded`、`flutter analyze --no-pub`、`node test/stage_visibility_test.mjs`，另用 `flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart` 得到 27 项离线通过。按 mixed/README 启动临时 PostgreSQL 和 Qwen。模型尚未就绪时有 503，模型并发跑澄清和客户端用例时补词接口也出现一次 3016 ms 的 503。串行复跑 client_smoke.py 14/14，long/spoken_choices.py 27/27，long/check_corrections.py 和 vocab_borrow.py 通过。long/dense_hour.py --full-shelf 模拟 4802 词、240 轮，保存 12.34 秒。未重跑真实长通话。下列第四阶段及更早记录为源分支证据。

**12 月 13 日 · 第四阶段 15 分钟以上真实 Live 连接轮换、Android 跨端个人服务与 Windows HTTP 集成验收**　在完成前三阶段修复（代码 `1032698`，全量本地套件 `flutter analyze --no-pub` 0 问题、`node test/stage_visibility_test.mjs` 通过、`flutter test --no-pub -j 1` 163 通过 / 9 跳过 / 0 失败）后，完成第四阶段真实长会话与跨端集成验证：
- **17.26 分钟真实 Gemini Live 连接轮换**：使用默认 `gemini-2.5-flash-native-audio-preview-12-2025` 开启上下文压缩与会话恢复，并以 16 kHz PCM 音频帧保持活跃会话，完整推进 13 轮（`@0.23m` 至 `@17.26m`，0 报错、26 次 `resumptionUpdate`）。在 **`+541.1 s`（约 9 分 01 秒）** 实测收到 Google 服务端下发的真实 `GoAway`（`timeLeft=50s`），客户端按协议无缝发起第 1 次会话续接并于 **`+542.2 s`（耗时 1.1 s）** 收到 `setupComplete #2` 恢复就绪。轮换后第 10 轮（`@15.43m`）回问开场第 0 轮的邻居信息，模型直接准确答出 `"Yes, Clara moved to Ghent, and her grey rabbit is named Mochi."`，验证跨连接轮换上下文完整保持。首音频耗时方面，除第 3 轮偶发 1 次 27.86 s 云端抖动外，轮换前中位数 5,984 ms（3.78–7.26 s），轮换后 7 轮稳定在 3,118–5,681 ms（中位数 5,302 ms），无明显延迟恶化，且对话自然带出 `procrastinate`、`articulate` 并遵守每轮单问。局限：该次测试在第 12 轮后因宿主机/服务重启中断于最终 `endSession()` 落盘前（会后保存另由 Android 真机端到端与 240 轮密集长聊分别实证）；完整约 1 小时连续多轮换真实语音与手机耗电尚未实跑，明确保留为可选后续项。
- **Android 真机 + 同临时个人服务跨端闭环**：在 V2307A 独立测试包 `com.vela.speak.vela.eval1213` 经 `adb reverse` 直连本机隔离个人服务（PostgreSQL + 本地 Qwen 1.5B + 真实 Gemini 2.5 Flash）完成两阶段实测：（A）Android 端写入个人事实 `user/speaking_goal = 每天用英语聊通勤见闻`，并发起真实 Gemini 对话（提及 `Marta` 住 `Lund`），挂断同时落盘本机 `SQLite (vela_memory.db)` 与云端个人服务（`episodeTurnCount=1`、`episodeMemoriesCount=1`）；（B）PC 端通过 HTTP 立即读到该通记录与事实，并通过 `POST /v1/recall` 准确查得 `Marta → Lund`，随后 PC 端改写目标为 `准备下个月英文项目汇报`；（C）对 Android 执行 `am force-stop` 冷重启后，本机 SQLite 与云端通话记录均正确读回；Android 持旧 `ETag` 写入触发 `412` 版本冲突保护，刷新后读到 PC 新值；再由 Android 撤回该事实（`value: null`），PC 端核验活跃列表不再包含该目标且 `POST /v1/recall` 返回 `unknown`。验收后已卸载临时包 `com.vela.speak.vela.eval1213` 并删除临时构建目录，复核日用包 `com.vela.speak.vela`（首次安装时间 `2026-12-10 15:48:15`）完好未动。
- **Windows 侧 HTTP 集成验证**：本机缺少 Visual Studio C++ 桌面工具链（`vswhere.exe` 不存在），原生 Windows 桌面端构建与录音验收继续保留；在当前最新代码 `1032698` 上独立复跑完成全套 HTTP 集成套件：`.bench-env/Scripts/python.exe -B backend/eval/cross_device_progress.py`、`fact_management.py`、`write_recovery.py` 全通过，`.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py` 14/14 全通过（`Stale reply teaching records: 0`）。

**12 月 13 日 · 第三阶段 Android 真机语音基线实测与原生 `AudioTrack` 流式播音优化**　在 V2307A（Android 16，1260×2800，高通音频 HAL 48 kHz）上安装独立测试包 `com.vela.speak.vela.eval1213`（标签 `Vela Eval`，未触碰日用包 `com.vela.speak.vela`），结合真实麦克风、真实扬声器、真实 `gemini-2.5-flash-native-audio-preview-12-2025` 与 3 段 16 kHz 合成语音完成全链路延迟与稳定性测量。**基线实测（原 `IoAudioPcmPlayer` / `audioplayers` WAV 分片播放）**：点击到可说话 1,049 ms（`setupComplete` 1,049 ms、麦克风启动 923 ms），2 秒真实麦克风采集 22 片 / 56,320 字节（RMS 峰值 0.7061）；用户说完到首个音频包 2,160 ms（首条字幕提前 554 ms 于 1,606 ms 到达）；首包到实际开播 84–128 ms；但连续播报暴露严重分片卡顿与积压——Turn 1（6,240 ms 音频）拆为 8 段 WAV，产生 7 次 39–86 ms（均值 62.0 ms）段间断音与 +364 ms 播放积压；Turn 2（9,000 ms 音频）产生 24 次 43–81 ms（均值 58.8 ms）段间断音（累计约 1.41 秒卡顿）且 2 段未完成。依据 [Android AudioTrack](https://developer.android.com/reference/android/media/AudioTrack) 与 [Flutter MethodChannel](https://docs.flutter.dev/platform-integration/platform-channels)，在 `MainActivity.kt` 新增零新增第三方依赖的原生 `AudioTrack`（`MODE_STREAM`，24 kHz 单声道 PCM16，`USAGE_MEDIA` + `CONTENT_TYPE_SPEECH`，独立高优先级写线程与约 400 ms 环形缓冲），在 `lib/services/audio_player_io.dart` 新增 `AndroidStreamPcmPlayer`（桌面/无插件测试自动回退 `IoAudioPcmPlayer`）。**同机同样例复测（原生 `AudioTrack`）**：Turn 1（8,520 ms 音频，190 次入队）实现 `writtenMs = playedMs = 8,520 ms`、`queuedBytes = 0`、段间断音 7–24 次 → 0 次（均值 62.0/58.8 ms → 0.0 ms）、首包到开播 128 ms → 84 ms、冷启动欠载仅 1 次；打断 1,520 ms 收到 `interrupted`，原生 `pause()+flush()` 停播耗时 0 ms；静音（0 片泄漏）、切文字停麦收回复再切回开麦、按 Home 退后台 3 秒返回（通话/Live/麦克风均保持存活）、挂断停麦写 SQLite 与重拨（1,435 ms 就绪，自动解除静音）全部通过。另观察到中文长句中间停顿较长时，服务端默认 VAD 可能提前截断断句（Turn 2 在句中逗号处触发）。复跑 `flutter analyze --no-pub` 0 问题、`flutter test --no-pub -j 1 test/core_services_test.dart` 37 通过、7 跳过。局限：本轮使用合成语音完成自动化测量，真实人声口音、外放近场回声抑制与不同噪声环境仍须用户本人开口验证。

**12 月 13 日 · 第二阶段九大场景真实 Gemini 验收与提示词/字幕格式优化**　在默认真实模型 `gemini-2.5-flash-native-audio-preview-12-2025`（Live）与 `gemini-2.5-flash`（REST）上完成九大核心场景探索与三次重复对比，逐条人工审阅全部实际回复文本：（1）日常闲聊（包饺子、宠物离世）：自然共情、无强行带词或说教；（2）中英混聊：基线 3 轮中 2/3 泄漏系统提示示例词 `adapt`、2/3 单轮双连问、1/3 字幕泄漏 `**commute**`；（3）卡壳求助：单机基线 3/4 仅补短语、1/4 追问过多，个人服务 `wording-probe chair` 基线未调工具且误套今日词单回答 `put off`；（4）自然带词与换话题：3/3 自然带出 `commute` 且切换至“妹妹生宝宝”后 3/3 立即停止带词；（5）中文询问词义：基线 `commute` 仅 2/3 直接解释（1/3 误反问「你指的是哪个词？」），`address` 准确解释但字幕泄漏 `<b>address</b>`；（6）用户打断：合成语音在模型播报中途介入，1,415 ms 收到 `interrupted`，立即停播并准确接住周末徒步新话题；（7）人物更正：未确认前 PostgreSQL 3/3 保持原事实不被篡改，英语 `cue` 通过但中文语音触发 `clarify_memory_name` 稳定性仍仅 1/3、英语二段短选名存在自由回复未二次调工具的现象；（8）跨场记忆：4/4 真实调用 `recall_memory`，准确区分现任搭档 Nina（Bern）与 Marta（Lund），对已取消练习与未提过的狗名诚实回答未知；（9）会后复盘：3 次重复中混合对话 9/9 润色卡均逐字出自本人原句且不归属助手台词，纯自然英文 3/3 返回 0 张卡（零虚构错误），`extractMemories` 准确提取好友 Lily；另实测 REST 偶发 503 高负载抖动。针对暴露项调整 `PromptBuilder.buildSystemInstruction`（移除具体词 `adapt` 示例、限制每轮最多 1 问、明确已点名英语词时直接中文解释不反问、卡壳补词按语境而非强套词单）并在 `GeminiLiveService.parseServerMessage` 剥离 `**bold**` 与反引号，同步修复测试桩 `ObservedSocket` 与 `_InstantWebSocketChannel` 缺少 `closeCode/closeReason`。固定输入 3 次真实 Live 复测对照：S2 `adapt` 泄漏 2/3 → 0/3、双连问 2/3 → 0/3、字幕粗体泄漏 1/3 → 0/3；S4 自然带词与换话题停词保持 3/3；S5 中文直接解释 `commute` 2/3 → 3/3（逐字核对第 2 次含中文词间空格但语义完全准确）；`wording-probe chair` 由误答 `put off` 修复为 `dragging it back.`。局限：单机无后端时 S3 仍有 1/3 概率在补词后附加一句关心；中文人物更正的 Live 自主调工具率仍需后续关注。

**12 月 13 日 · Live 字幕标签清理与真实语音流式工具调用适配**　第二阶段真实对话基线暴露三项客户端协议适配缺陷：（1）`gemini-2.5-flash-native-audio-preview-12-2025` 在 `outputTranscription` 中偶发输出原始 HTML 强调标签（如 `Are you going to <b>address</b> this...`），直接污染字幕显示；（2）真实语音输入流在触发 `toolCall` 前不发送 `inputTranscription.finished=true`，导致 `VelaController._wordingForVoiceTurn` 等待流结束超时返回 `unavailable`；（3）普通话语音转写流跨度约 1.2 s，超出 `_clarifyVoiceTurn` 原 800 ms 等待窗口。本次在 `GeminiLiveService.parseServerMessage` 剥离常见内联 HTML 强调标签；`_wordingForVoiceTurn` 在识别到有效求表达句且 220 ms 无新增字幕时提前结算（仍拒绝未完成片段如 `I kept…`）；`_clarifyVoiceTurn` 字幕等待上限调至 1,800 ms。复跑 `flutter test --no-pub -j 1 test/core_services_test.dart` 36 通过、7 跳过（新增两项回归均通过），`.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py` 14/14 全通过（`Stale reply teaching records: 0`）。

**12 月 13 日 · 真实 Gemini Live 繁体中文转写与中文词间空格归一化**　第二阶段真实语音探针实测发现，`gemini-2.5-flash-native-audio-preview-12-2025` 对普通话合成语音的 `inputAudioTranscription` 频繁输出繁体字与中文词间空格（如「剛才那個名字說錯了。」），导致 `clarification.py`、`vocab_borrow.py`、`extraction.py` 及客户端 `PromptBuilder.isWordingRequest` 的简体规则漏判，基线 `--voice-probe google-free-project --language zh --stop-after cue` 报告 `cueRecognized=false`。新增零依赖繁简归一化与 CJK 词间去空格工具 `backend/memory/text_norm.py` 及 `PromptBuilder.normalizeZh`（保留英文空格与原文标点），接入 `clarification.py`、`vocab_borrow.py`、`extraction.py`、`api.py`（`recall_at`）、`PromptBuilder.isWordingRequest` 与 `probe_socket.dart`。复跑单元测试：`test/rest_diagnostics_test.dart` 20/20、`backend/eval/long/check_corrections.py` 通过、`backend/eval/vocab_usage_holdout.py` 7/7 + 7/7。真实 Gemini Live 三次重复 `client_smoke.py --voice-probe google-free-project --language zh --stop-after cue`：`cueRecognized` 由基线 0/1 提升至 3/3，未确认前数据库均严格保持原事实（`savedExpectedCount` 3/3）；同时暴露两项独立问题待后续单变量修复：中文场景下模型有 2/3 次未主动触发 `clarify_memory_name` 工具调用，另 1/3 次调用了工具但因流式字幕到达晚于 800 ms 窗口返回空响应。

**12 月 13 日 · REST 连通性探针关闭思考预算以兼容 Gemini 3.x 模型**　第一阶段实测 `gemini-3.8-flash` 与 `gemini-3-flash-preview` 时，`testConnection` 的 `maxOutputTokens: 8` 未关闭思考预算，导致可见文本为空（`finishReason: MAX_TOKENS`）并报「文字接口可达，但未生成有效文字」。改为仅对匹配 `gemini-(?:2\.5|3|4)` 的模型附带 `thinkingConfig: {thinkingBudget: 0}` 并将 `maxOutputTokens` 设为 16。复跑 `flutter test --no-pub -j 1 test/rest_diagnostics_test.dart` 20/20 通过；真实 API 实测 `gemini-2.5-flash` 与 `gemini-3-flash-preview` 均通过，`gemini-3.8-flash` 仍存在偶发 >12 s 响应波动，维持 `gemini-2.5-flash` 为默认 REST 模型。

**12 月 13 日 · 第一阶段真实模型接入与 `realtimeInput.audio` 协议兼容修复**　切换可用 `GEMINI_API_KEY` 后完成第一阶段真实模型验证，同时完成 Android 真机（V2307A）ADB 授权。默认 REST 模型 `gemini-2.5-flash` 五项接口全通：`testConnection` 996 ms、`sendTextChat` 912 ms、`extractMemories` 1,309 ms（提炼 2 条准确中文记忆）、`generateNativePolish` 1,124 ms（引用原句生成 2 张润色卡）、`howDoYouSay` 841 ms。对比替代 REST 模型发现：`gemini-3.8-flash` 与 `gemini-3-flash-preview` 在未关闭思考预算时，`testConnection` 的 `maxOutputTokens: 8` 全部被内部思考耗尽（超时 12 s 或 `MAX_TOKENS` 返回空可见文本）；附加 `thinkingBudget: 0` 后可达但 `gemini-3.8-flash` 对话与 JSON 仍需 9–23 s；`gemini-2.5-flash-lite` 已返回 404 停用；`gemini-4-neon` 触发 429 限流。故继续保留 `gemini-2.5-flash` 为默认 REST 模型。默认 Live 模型 `gemini-2.5-flash-native-audio-preview-12-2025`（免费层 1M TPM）与 `gemini-3.8-live`、`gemini-4-live`（免费层 65K TPM）均成功建连并输出音频，但实测旧版 `realtimeInput.mediaChunks` 在 `gemini-3.8-live` 上被完全静默忽略（0 识别、20 s 超时）。依据 [Gemini Live API realtimeInput](https://ai.google.dev/api/live#BidiGenerateContentRealtimeInput) 迁移至 `realtimeInput.audio` 后，三款模型实测均正常识别并语音回复，静音尾后首包音频延迟：`2.5-native-audio` +641 ms、`3.8-live` -252 ms、`4-live` -486 ms（在 1 s 尾静音内即启动回复）。复跑 `flutter test --no-pub -j 1 test/live_transport_test.dart test/talk_reliability_ui_test.dart` 21/21 通过，`.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py --voice-probe replay --language zh --stop-after cue` 5/5 通过。另在首批真实 Live 现有入口中暴露出四项待第二阶段集中修复的实测缺陷：（1）中文语音 `inputAudioTranscription` 频繁输出繁体字（如「剛才那個名字說錯了。」），导致 `clarification.py` 简体正则漏判；（2）真实语音流在触发 `toolCall` 前不发送 `inputTranscription.finished=true`，导致 `VelaController._wordingForVoiceTurn` 等待流结束超时；（3）`vocab_live_test ask` 明确问 `commute` 时模型仍反问「你指的是哪个词？」；（4）无后端时卡壳求助未止步于补词，且部分回复字幕在 `turnComplete` 处出现截断迹象。

**12 月 13 日 · 真实 Gemini 首批探针与 402/Live 断连诊断修复**　使用用户提供的 `GEMINI_API_KEY` 实测 `GET /v1beta/models` 返回 70 个可用模型，确认项目包含 `gemini-2.5-flash-native-audio-preview-12-2025`、`gemini-2.5-flash-native-audio-latest`、`gemini-3.8-live`、`gemini-4-live` 等 Live 模型，以及 `gemini-2.5-flash`、`gemini-3.8-flash`、`gemini-4-neon` 等 REST 模型；用户在 AI Studio 截图核对当前免费层限额为 `Gemini 2.5 Flash Native Audio Dialog` 1M TPM、`Gemini 3.8 Live / Gemini 4 Live` 65K TPM。但实际向 `generativelanguage.googleapis.com` 发起调用时，REST（`gemini-2.5-flash`、`gemini-3.8-flash`）返回 `HTTP 402`（`Your prepayment credits are depleted`），Live（`gemini-2.5-flash-native-audio-preview-12-2025`、`gemini-3.8-live`、`gemini-4-live`）在约 400 ms 完成 WebSocket 握手后被服务端以 `closeCode=1011` 及同样原因立即关闭。实测暴露两处客户端诊断缺陷：REST 402 原仅提示「请检查服务配置」；Live 忽略 `closeCode/closeReason`，对确定性的额度耗尽错误仍空转 5 次指数退避重连。本次修复在 `GeminiRestService` 增加 402 预付耗尽中文指引，在 `GeminiLiveService` 新增 `terminalCloseMessage`（按关键字与建连前 1007/1008 分类，不回显服务端原文以防隐私泄露），命中确定性拒绝时立即进入 failed 状态不再重试，同时保留普通 1011 内部错误的自动重连。复跑 `flutter analyze --no-pub` 无问题，`flutter test --no-pub -j 1 test/rest_diagnostics_test.dart test/live_transport_test.dart test/core_services_test.dart test/talk_reliability_ui_test.dart` 通过 73 项、跳过 7 项（需临时个人服务）。当前阻塞项：该 API Key 所在项目预付余额耗尽且手机 `10AE750RFE0056L` ADB 处于 `unauthorized`，待用户修复项目账单/切换免费项目 Key 并在手机上授权 USB 调试后继续真实对话与真机验收。

**12 月 13 日 · 新建验收 worktree 并补跑密集长聊与全词表保存**　从 `d8b6502`（包含 `f2fb7fa`）新建独立 worktree 分支 `feat/real-gemini-acceptance`，复用 `.bench-env` 离线模型环境并按 `backend/eval/mixed/README.md` 启动隔离 `pgvector` 与 `llama.cpp` 容器，补跑 12 月 12 日暂停时中断的密集长聊用例。`.bench-env/Scripts/python.exe -B backend/eval/long/dense_hour.py` 通过：240 轮对话、精确事件 26/26、存储 26 条、真实本地模型调用 3 次、保存耗时 4.47 秒、并发旧状态读取 20.4 毫秒、幂等重放 14.8 毫秒。`.bench-env/Scripts/python.exe -B backend/eval/long/dense_hour.py --full-shelf` 通过：4,802 词表背景下 240 轮保存耗时 6.00 秒、观察到 14 个目标词、保留上限 8 条原句、准确包含跨场本人先用原句 `[('user_first', 'I kept putting it off.')]`。结果为本机隔离 PostgreSQL 与本地 Qwen 1.5B 集成验证；尚未发起真实 Gemini 调用。核查当前进程、系统/用户环境变量、Windows 凭据管理器及应用配置目录，确认缺少 `GEMINI_API_KEY`，且当前未检测到已连接的 Android ADB 设备，需用户提供免费层已确认的密钥并连接测试机以进入第一至第四阶段实测。

**12 月 12 日 · 暂停点与恢复入口**　用户已暂停，等明确继续。代码 f2fb7fa。flutter build apk --profile --no-pub --target-platform android-arm64 生成 build/vela-f2fb7fa-profile.apk，SHA-256 为 9c6cd5cda3d1bd70cab10031c88ba589c7fb3e941b5e214cf48e88f3b54bd13e。apksigner 验证与原机旧包同签名，未覆盖安装，非正式签名发布。backend/eval/client_smoke.py --voice-probe replay 配合 --language zh 或 en、--stop-after cue、selection 或 correction 共六组通过，数据库来源核对通过。暂停时停止本次两个临时容器，正在运行的密集长聊报 503 和 AdminShutdown，该次无有效结论。恢复时按 backend/eval/mixed/README.md 启动独立 pgvector 和 llama.cpp 后先重跑 .bench-env/Scripts/python.exe -B backend/eval/long/dense_hour.py --full-shelf。真人通话、日用版本升级和 Windows 工具链仍待决定。

**12 月 12 日 · 开场提示跟随本通词单**　复用控制器已保存的服务计划。四个已选词按字母首项为 anchor，服务返回 sustain、budget、commute。旧页面显示 anchor，修复后模型与卡片均为 sustain。返回空计划则不显示卡片。flutter test --no-pub -j 1 test/talk_reliability_ui_test.dart --name "connected hint uses" 两项通过。最初把两个场景连跑时组件模拟时钟未结束挂断，拆成两个独立场景；连续挂断另有真实时钟模拟录音器测试。flutter analyze --no-pub 无问题，flutter test --no-pub -j 1 常规 155 通过、9 跳过。另跑 backend/eval/client_smoke.py 14/14、flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart 27/27。卡片验证用模拟麦克风与服务，未进行真实模型拨号。

**12 月 12 日 · Android 独立包与本机联调复验**　候选 d1f59f9。git archive 提取 android、lib、assets 和 pubspec 两文件，补入本机 Gradle wrapper，临时 ID com.vela.speak.vela.qa1212、标签 Vela QA。flutter pub get --offline 后 flutter build apk --profile --no-pub --target-platform android-arm64，实机包 SHA-256 为 39c8fbb0e59cd8db61494314d87ce546d876f863c9d6263483d2ccde359b9d76。V2307A 上选择 2 分钟，走完三步、跳过密钥、点英文演示句、全屏字幕、系统返回、挂断。回顾 1 轮 01:11，procrastinate 在重启前后均显示本机提及 1 次。清空预置后重启，连续 4 → 0 天，词单 0/0，演示 1 通、今日 1m11s 和目标保留，设置显示 SQLite。核对摘要后仅卸载临时包，原包仍为 712e053b 开头的旧版。未开麦或调用付费接口。flutter doctor 的 Android 诊断超时，独立构建和安装成功。

静态分析与 node test/stage_visibility_test.mjs 通过，flutter test --no-pub -j 1 常规 153 通过、9 跳过。按 backend/eval/mixed/README.md 启动隔离 pgvector 与 llama.cpp。用 .bench-env/Scripts/python.exe -B 运行 backend/eval/ 下的 client_smoke.py 14/14（含跳过项，不能累加）、vocab_usage_holdout.py 七例和七条边界各 7/7、cross_device_progress.py、fact_management.py、write_recovery.py 全通过。client_smoke.py --wording-probe replay 5/5，借词未算给本人。跨端为本机模拟客户端，含跨午夜、重复挂断、事实版本冲突和回执恢复。

待决定：flutter build windows --release --no-pub 缺少 Visual Studio 工具链。可安装含 C++ 桌面组件的工具链后做原生交叉读写，或先仅用 Android 试用。是否将新版覆盖到日用包、是否让演示进度独立、可用模型与零自费条件、是否恢复此前暂停的 Windows 延迟排查均待确认。真实短通话、换线、一小时与七天练习没有签收。

**12 月 12 日 · 测试文字接口检查生成结果**　按 [Google 生成响应](https://ai.google.dev/api/generate-content) 提取首个候选的可见文本，耗时统一由页面显示。HTTP 200 空候选、仅反馈、空白、非字符串、仅思考片段和被拦截候选，旧版 6 个均报成功，新版 6 个均为「文字接口可达，但未生成有效文字」。正常文本仍成功。引导第 3 步用模拟响应验证提示。flutter test --no-pub -j 1 test/rest_diagnostics_test.dart test/talk_reliability_ui_test.dart test/core_services_test.dart 64 通过、7 跳过。未验证实际项目额度、模型和语音。

**12 月 12 日 · 首条有效输入再计时**　沿用单调计时器，文字发送或本人非空字幕定稿后启动，本机、回顾、服务提交共用时长。目标 2 分钟，模拟 Live 闲置 121 秒后挂断，存储从 121 秒已达标改为 0 秒、0 轮、未达标，历史与提交均为零。用 flutter test --no-pub --dart-define=VELA_IDLE_MS=121000 backend/eval/call_release_test.dart 可复查。长测时下一项引导页断言与运行中代码不一致，结束后以 flutter test --no-pub -j 1 backend/eval/call_release_test.dart test/core_services_test.dart test/talk_reliability_ui_test.dart 重跑，62 通过，7 项需临时服务。本人发言前助手独白不计时，三轮依旧达标。首轮后暂停仍算对话时间，未测实际发声时长。

**12 月 12 日 · 单机提及与自评分离**　沿用 vocab_usage_holdout.py 七条推迟义样例，适配服务端问义、朗读和拆分短语规则。旧匹配符合 2/7，新匹配 7/7，另测英文问义、引用与普通用法。三次问义计数 3 → 0，同场两次提及只记一次，连续三场读回 1、2、3，自评保持原值。旧计数 3 重开后显示「本机提及 3 次」。flutter test --no-pub -j 1 test/core_services_test.dart test/widget_test.dart test/vocab_viewport_test.dart test/vocab_evidence_ui_test.dart 本机 41 通过、7 跳过（需临时服务）。本地规则仍会漏掉复杂转述及多义用法，历史自动状态与手选无法追溯，保留旧值。

**12 月 12 日 · 三步引导、试聊破冰与单机披露（PR #1）功能修复并合入 main。** 评审 PR #1（`feat/onboarding-and-flow-polish`，`6e23f96`），保留三步引导、演示试聊卡、麦克风预告知、接通词单破冰与单机隐藏未配置云端子页等改版，修复以下五项实测问题：
- `clearSeedDataOnly()` 原本漏清 `VelaSeedData.dailyProgress()` 写入的 5 天假历史记录（清空后 `episodes=0` 但 `currentStreakDays` 仍为 4）：为 `VelaStorage`（SQLite / SharedPreferences / InMemory）新增 `deleteDailyProgress`，清空示例时一并清理无真实通话对应的历史预置进度并保留今日及真实通话日期；同时更新记忆页示例清理条文案以准确说明清理范围。
- 麦克风预告知弹层 `mic_pre_prompt_sheet` 在 `844×390` 横屏下实测溢出 `27px`：为 `mic_pre_prompt_sheet` 与 `showSeedClearPromptIfNeeded` 均加上 `maxHeight: 0.9` 约束与 `SingleChildScrollView`。
- 演示试聊卡 `_DemoStarterTray` 在 `390×844` 弹起 `300px` 软键盘时压住帆船底部 `43px`，且清空示例词单后仍固定标注「命中词单」：改为软键盘弹起或高度不足 `boatHeight + 250` 时自动收起，并按词库是否包含 `procrastinate` 动态展示「命中词单 / 自然接话」。
- 新手指引 Step 3 原先切页即静默读取剪贴板（易触发系统粘贴提示，且外出复制返回不会刷新），「复制链接」「一键粘贴」实测高 `31–32px`：改为用户主动点击「从剪贴板粘贴密钥」再读取，两个按钮统一补齐 `>= 44px` 触控高度。
- 新手指引 Step 3 连通性测试改为明确标注「测试文字接口」，并在通过提示中注明仅验证文字接口、语音通话在进入后连接，对齐既有 REST/Live 区分约定。

在 `test/talk_reliability_ui_test.dart` 补齐清空示例进度归零、显式剪贴板粘贴与触控高度、横屏双弹层无溢出、以及软键盘隐藏与空词单标签回归。复跑 `flutter analyze --no-pub` 0 issues、`node test/stage_visibility_test.mjs` PASS、`flutter test --no-pub -j 1` 全量 **144 通过、9 跳过**（需临时个人 HTTP 后端）。结果为本机 Flutter 组件测试，尚未在 Android 真机重新打包实测。

**12 月 12 日 · 待机顶栏与融合输入坞功能修复并合入 main。** 评审 `feat/talk-idle-unified-dock`（`a00e8e0`）改版，保留新待机布局并修复四项功能与布局问题：
- 点按底部融合坞文字入口后 `_ComposerBar` 未自动聚焦（基线实测 `autofocus=false, hasFocus=false`）且桌面端切到输入栏会从 `520px` 突变为全宽：为 `TextField` 增加 `FocusNode`，点按切入打字态后首帧自动 `requestFocus()`，退出时 `unfocus()`，并在待机输入态同样以 `maxWidth: 520` 居中对齐。
- `360×640` 含 `34px` 底部手势区时，帆船下方「语音未配置」胶囊按原阈值 `height + 84` 出现但底部超出舞台 `Stack` 约 `4px`：改为按帆船下方实际余量与字体缩放后的胶囊占位判定显示，空间不足时隐藏。
- 待机顶栏中间 `talk_identity_pill` 未限宽，`390×844` `1.5x` 字号 Live 模式下将左侧「今日词单」压至 `67.4px`、长称呼易挤压右侧按钮：改为 `LayoutBuilder` 约束左侧最大宽度、中间置于 `Expanded(Center(...))` 使 `TextOverflow.ellipsis` 生效，右侧仅在宽松宽度与常规字号下补对称间距。
- 待机 5 个可点击控件高度此前均低于 `44px`（`32–40px`），且 `How to say?` 与主按钮写死高度：统一补足最小 `44px` 触控高度并用 `minHeight` 替代固定高度。

新增回归用例覆盖上述五项场景（含点按「语音未配置」打开语音配置）。复跑 `flutter analyze --no-pub` 通过、`node test/stage_visibility_test.mjs` 通过，`flutter test --no-pub -j 1 test/talk_v2_ui_test.dart test/ui_ux_accessibility_test.dart test/talk_reliability_ui_test.dart test/widget_test.dart test/offline_start_test.dart` 27/27，`flutter test --no-pub -j 1` 常规全量 138 通过、9 跳过（需临时后端服务）。结果来自本机 Flutter 组件测试，尚未在 Android 真机重新打包实测视觉与手势。

**12 月 11 日 · 首页与全屏字幕。** 按 [Flutter 定位动画](https://api.flutter.dev/flutter/widgets/AnimatedPositioned-class.html)、[安全区域](https://api.flutter.dev/flutter/widgets/SafeArea-class.html)、[按需列表](https://api.flutter.dev/flutter/widgets/ListView/ListView.separated.html) 和 [PopScope](https://api.flutter.dev/flutter/widgets/PopScope-class.html) 适配。原首页中央显示演示标签和词，旧版在新断言下失败。现在右上角书本打开今日词单，「更多」查看模式。居中的帆船随通话上移，最近两句从原分界处淡入。全屏字幕按需读取已有会话，保留输入、通话操作，返回先收起。键盘弹出或空间不足时让出帆船位置。未增加逐字稿落盘或更改主题。

同一条 I postponed my trip until Friday. 在 390×844 组件测试中验证帆船高度保持 248、上移超过 24、字幕在下方、展开后能查看原句、返回不挂断。另测 360×640 下方 34 像素安全区，原按钮底边 554、导航选项顶边 541，修正后不再重叠。弹出 300 像素键盘时可输入 I kept putting it off.、展开、收起并在全屏挂断。尺寸均为逻辑像素。

`flutter analyze --no-pub`、`node test/stage_visibility_test.mjs` 通过。`flutter test --no-pub -j 1 --reporter expanded` 137 通过，9 项需临时服务未执行。另跑 `flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart test/talk_v2_ui_test.dart test/talk_reliability_ui_test.dart` 37/37，与常规有重叠。

V2307A 原图标已用同签名 Profile 包原位更新，首次安装时间保留，设备和本地 APK SHA-256 均为 `712e053bc3abbdec2d44852db436434a67eb1326e3a5839d63959cd738a3dcd5`。真机核对指引显示 put off 示例、一个掩码输入框、跳过和保存。麦克风权限未改，未输入个人密钥、拨打 Gemini Live 或实测一小时语音。

为保留原版首次指引，在临时目录更换 [Android 应用 ID](https://developer.android.com/build/build-variants) 和标签，用同一手机复测。两个包内 libapp.so、libflutter.so 分别核对 SHA-256 一致。沿用下方设置语音基线，主按钮和采样窗口相同。三次最长显示间隔由 55.49 / 22.20 / 33.29 变为 33.32 / 33.33 / 16.66 毫秒。首次峰值低约 40%，第二次变慢。面板静止后停止背景刷新，每次可观测间隔由 63 / 52 / 53 降至 28 / 28 / 30。仅各三次，测试包数据不同，同时调整了首页与设置内容，不据此推算整体帧率改善。

独立包首次点「跳过」后重启，指引未重复出现。1260×2800 真机用本地文字演示发送 I kept putting it off.。收起键盘后帆船区域从 y=868–1736 移至 686–1554，上移 182 个物理像素。核对原句、回复、全屏与输入、系统返回后仍可继续，挂断可见「完成」。验证结束已移除独立包，原版 APK 摘要和首次安装时间复核一致。真实麦克风采集、Gemini 收发与网络延迟仍待实测。

**12 月 11 日 · 首次使用。** 根据[首次使用指引](https://developer.apple.com/design/human-interface-guidelines/onboarding)和 [Flutter 偏好存储](https://docs.flutter.dev/cookbook/persistence/key-value)，复用应用内语音配置。首次打开且没有密钥时用 put off 举例说明词单和麦克风。直接粘贴密钥保存，或跳过用文字演示。主机和模型默认折叠，已有自定义配置时展开。偏好里只增加看过指引的布尔标志，跳过时丢弃草稿，无浏览器入口及新增依赖。

`flutter analyze --no-pub` 与舞台脚本通过，`flutter test --no-pub -j 1 test/talk_reliability_ui_test.dart test/widget_test.dart` 11/11。验证首次出现、跳过不存草稿、重新启动不再出现、空密钥拦截、手动展开高级设置和保存后仍需点按通话。未代用户录入密钥。

**12 月 11 日 · 设置语音弹出卡顿。** 35e3f3c 原包，V2307A 冷启动后留在文字演示首页 4.2 秒，在主按钮中心打开再关闭三次。用 `dumpsys SurfaceFlinger --latency` 只读 Vela 主 SurfaceView 的实际显示时间戳，采样至点按后 650 毫秒。三次最长相邻显示间隔 55.49、22.20、33.29 毫秒，图层报告刷新周期 11.11 毫秒。数字包含调度和背景变化，不能直接归因为 GPU。

原面板打开时背景 TickerMode 仍然启用。按 [Flutter modal route](https://api.flutter.dev/flutter/widgets/ModalRoute/isCurrentOf.html)、[弹层动画](https://api.flutter.dev/flutter/material/showModalBottomSheet.html) 和 [重绘隔离](https://api.flutter.dev/flutter/widgets/RepaintBoundary-class.html) 处理。仅帆船订阅遮挡变化，沿用切页暂停 WebGL 的路径。面板跟随系统减少动画，正常入场 220 毫秒、退出 120 毫秒。新增断言验证打开暂停、返回恢复，旧版失败，新版通过。静态分析、舞台脚本和 `flutter test --no-pub -j 1 test/talk_reliability_ui_test.dart test/talk_v2_ui_test.dart test/ui_ux_accessibility_test.dart test/widget_test.dart` 23/23。真机与指引和首页一起复测，暂停后的静止区间不按漏帧统计。

**12 月 11 日 · 取消首页场景选择。** 手机旧版可见「考后复盘」「日常吐槽」「用掉今日词」等五个入口以及「不用准备稿子…」的引导。上轮代码去掉了中文引导，但测试包移除后手机仍运行旧 APK，且五种场景只影响本地演示，没有切换 Live 能力。参照 [Material Tabs](https://m3.material.io/components/tabs/overview)、[ux-copy](https://github.com/anthropics/knowledge-work-plugins/blob/main/design/skills/ux-copy/SKILL.md) 和 [anti-slop](https://github.com/kjmagnan1s/anti-slop/blob/main/SKILL.md)，删除整排标签、默认问题、预填短句及场景状态。帆船、主题和今日词单保留。语音快捷配置只列与 Live 有关的字段。

日常话题由用户提出，选词在正常对话里生效。考研词库仅为添加词条时可选的来源。移除新建事实中的专用数据库考试选项，历史字段仍可读写。调整新建示例、记忆编辑框和短语助手，保留已有本机数据，未重写历史示例。文字演示仅对有依据的话题生成记录，不再凭一句拖延补出备考背景或对无关内容强行润色。离线短语无匹配时显示缺失提示，不提供无关译句。

`flutter test --no-pub -j 1 test/ui_ux_accessibility_test.dart test/talk_v2_ui_test.dart` 原版 11 通过、2 失败，修改后 13/13。加入报名拖延、工作压力和自行车维修三例，检查自然接话、无推断记忆和无虚构翻译。

静态分析、舞台脚本通过，全量常规 135 通过、9 跳过，通话和词汇四文件专项 35/35。D 盘耗尽、并行验证内存不足，改在 C 盘临时副本单路构建和分批复跑。除临时 Gradle 内存与并发配置外，Android 源码、lib、锁文件和资源均与工作区一致。按 [adb install -r](https://developer.android.com/tools/adb) 核对签名后原位更新 V2307A，保留安装时间与应用数据，设备 APK 的 SHA-256 为 `62fcc64584d16331dd5950adc7ae88871df03b3df4a814b8010632c5723b381d`。系统界面树已核对旧开场和五个场景消失，原图标下的「设置语音」打开配置页，返回未保存，未录音。用户实测首次弹出卡顿，需要进一步验证。

**12 月 11 日 · Android 语音入口。** V2307A 安装的是 16:07 的 debug 包，摘要与电脑旧 APK 一致。真机可见旧场景、旧引导和「Studio Demo」。系统显示 RECORD_AUDIO 未授权。该演示走本地文本脚本，原生端无语音合成，不会启动麦克风。旧入口却显示「开始说话」，另有 Live 录音失败时只填写未显示的状态字段。组件基线两例均复现，分别误入通话、找不到授权提示。

按 [Android 权限降级](https://developer.android.com/training/permissions/requesting) 和 [Gemini Live 音频格式](https://ai.google.dev/gemini-api/docs/live-guide) 调整。帆船和主按钮在演示模式打开语音配置，密钥必填，保存后再点开始。键盘可直接打字。文字接口的测试结果不能证明语音已连通。采集和 Live 均就绪后才提示可以说话。权限被拒、采集启动失败或中途断流时提供文字输入和重试。重拨同步清除上通的麦克风静音。未替用户授权、改模式或发起真实通话。

`flutter analyze --no-pub` 及舞台脚本通过。`flutter test --no-pub -j 1 test/talk_reliability_ui_test.dart test/widget_test.dart test/talk_v2_ui_test.dart backend/eval/call_release_test.dart` 28/28。前两例已通过，模拟 16 kHz 输入和 24 kHz 回包到播放器，另用异步单测覆盖静音、挂断、重拨及第二通重新发送数据。未验证外放音质、真实识别及模型响应。

**12 月 11 日 · 文案精简与最终真机对照。** 参考 [Anthropic ux-copy](https://github.com/anthropics/knowledge-work-plugins/blob/main/design/skills/ux-copy/SKILL.md) 核对按钮、空状态和失败后的操作，用 [kjmagnan1s/anti-slop](https://github.com/kjmagnan1s/anti-slop/blob/main/SKILL.md) 排查重复解释、夸张承诺和套话。按中文口语改写，未引入运行依赖。

- 首页只留一句开场，演示标明「本地演示」。移除五个场景的中文引导和三个菜单副标题，八段合计 160 字符。五条内置记忆的标题和正文含标点从 313 缩至 102 字符，仅初始化或主动恢复示例时使用。保留帆船、主题、色板和四页导航。
- 记忆页区分「本机记忆」「通话记录」「云端事实」。词库和回顾区分自己的原句、搭子提供的半句及表达建议。旧「复制原句」实际复制建议，现为「复制表达」，组件测试拦截剪贴板调用核对内容。保留静音、连接中、删除冲突、保存待确认及恢复示例的不可撤销提示。
- 对照下方独立 profile 测法，V2307A / Android 16 / 120 Hz。对话 → 记忆 → 词库 → 设置 → 对话，前三次各停 850 毫秒，回到对话停 1650 毫秒。首轮后再跑两轮，词库上下滑三组，按 Home 两秒再返回。旧数据保留到第二次复测结束。复测二省去滚动后按页停留的附加检查，后台返回单列。每项先列耗时（毫秒），再列构建或光栅化超过 8.33 毫秒的帧数 / 样本数。

| 场景与指标 | 旧版 18f4c1d | 最终版首次复测 | 最终版重启复测 |
| --- | --- | --- | --- |
| 首轮，光栅化峰值 | 144.34，6/296 | 144.34，6/274 | 143.88，7/265 |
| 重复切页，构建峰值 | 88.61，15/406 | 3.52，2/413 | 4.10，13/381 |
| 重复切页，光栅化 P95 | 7.76 | 7.53 | 8.16 |
| 词库滚动，光栅化 P95 | 4.26，1/428 | 4.24，1/418 | 4.01，1/416 |
| 后台返回，光栅化峰值 | 27.43，3/241 | 19.31，6/225 | 22.54，2/263 |

重复切页构建峰值降约 95% 至 96%，两次超预算帧全来自光栅化。光栅化 P95 和后台返回有波动，不能推断稳定帧率或全程提速比例。**首开记忆页仍卡顿**。只清空临时包后，新示例首轮光栅化峰值 87.92 毫秒，重复切页构建峰值 4.24 毫秒。内容不同，未计入同数据对比。下一步用逐帧时间线分离首屏文本绘制和其他图层开销。真机核对首页开场和记忆分组后移除独立包，确认原版仍在。未发起真实通话。

初次文案回归 21/29，更新旧标签断言，三种挂断回执均先滚动至目标行再核对。复跑 `flutter analyze --no-pub`、`node test/stage_visibility_test.mjs` 通过，`flutter test --no-pub -j 1 --reporter expanded` 131 通过、9 跳过。另按下文「音频流与字幕」四文件命令复跑 32/32，包含模拟回放，数量与常规套件有重叠。

**12 月 11 日 · 长列表。** [SliverList 按需构建](https://api.flutter.dev/flutter/widgets/SliverList-class.html)用于本地记忆分组和通话历史，云端事实仍按页载入。固定 100 条记忆和 100 通历史，旧版首屏分别创建 100 行，新版各 4 行，均可滚到第 100 行。`flutter test --no-pub -j 1 test/memory_scrolling_test.dart test/shared_logbook_test.dart test/personal_facts_ui_test.dart test/talk_v2_ui_test.dart test/widget_test.dart` 11/11。初测虚拟机内存不足，单路重跑取得基线。

同一手机、相同旧文案与手势，对比本轮初始 `18f4c1d` 和两项优化合计。重复切页构建峰值 88.61 → 3.97 毫秒，超预算 15/406 → 9/413。光栅化 P95 为 7.76 → 7.96 毫秒。词库滚动 1/428 → 1/422，光栅化 P95 为 4.26 → 4.23 毫秒。后台返回 3/241 → 1/228，进程保留。首次切页构建峰值 41.09 → 30.61 毫秒，光栅化峰值 144.34 → 145.25 毫秒，超预算 6/296 → 8/273。长列表收益明确，首绘瓶颈仍在。各次仅为短样本，峰值不代表平均速度。

**12 月 11 日 · 四页切换。** 按 [Flutter 构建建议](https://docs.flutter.dev/perf/best-practices) 和 [RepaintBoundary](https://api.flutter.dev/flutter/widgets/RepaintBoundary-class.html)，复用同一控制器的四个页面，保留 IndexedStack、TickerMode 和现有布局配色，分别隔离各页和底栏绘制。四次切页的页面根组件重建 16 → 0，核对了每页选中状态和 State 身份。`flutter test --no-pub -j 1 test/talk_v2_ui_test.dart test/widget_test.dart test/talk_reliability_ui_test.dart` 10/10。

上次同一手机、同一 profile 入口、同一手势，重新从 `18f4c1d` 取基线。首次切页最大光栅化 144.34 → 144.70 毫秒。重复切页最大构建 88.61 → 4.29 毫秒，任一阶段超预算帧 15/406 → 17/387，故只确认消除了页面根节点的重复重建。词库滚动光栅化 P95 为 4.26 → 4.28 毫秒，后台返回保留进程。换顺序先看设置和词库再看记忆，首次光栅化分别为 53.98、55.75、142.91 毫秒，第二次记忆页为 6.88 毫秒。测试进程用 `--ez enable-impeller false` 启动的对照中，记忆页首次仍需 105.24 毫秒。保留默认渲染器。

**12 月 11 日 · 合入 main 与 Android 真机抽查。** 依照 [Git 快进合并](https://git-scm.com/docs/git-merge) 执行 `git merge --ff-only --no-overwrite-ignore mint/backend-frontend-followups`，从 `7b7642c` 到 `9e0071b`。V2 提交仍在祖先链上，合并后两分支树一致。`design_prototype/` 与 `screenshots/` 共 21 份未跟踪素材，合并前后文件路径和内容的 SHA-256 清单一致。直接在 main 复跑 Flutter 分析、舞台脚本及下方四个专项，静态检查无问题，脚本通过，31/31。

从该提交用 `git archive` 导出临时副本，按 [Android 构建变体](https://developer.android.com/build/build-variants) 采用独立应用 ID，仅在临时入口注册 [Flutter 帧计时](https://api.flutter.dev/flutter/scheduler/SchedulerBinding/addTimingsCallback.html) 后调用原 main。用 `flutter build apk --profile --target-platform android-arm64 --target lib/usb_probe.dart` 构建并经 USB 安装，测试后移除独立包并确认原版仍在。探针仅将刷新率、帧号和构建、光栅化、总耗时写入测试应用目录。手机 V2307A，Android 16，1260 × 2800，报告 120 Hz。使用应用自带演示数据。每段等帧批次写入后按新增行计数，P95 取向上取整的第 95 百分位。

| 操作 | Flutter 帧数 | 构建 / 光栅化 P95（毫秒） | 任一阶段超过 8.33 毫秒 |
| --- | ---: | ---: | ---: |
| 对话 → 记忆 → 词库 → 设置 → 对话，首次一轮 | 237 | 0.39 / 8.13 | 9 |
| 相同顺序再切两轮，每页停约 0.85 秒，回到对话停约 1.65 秒 | 555 | 0.35 / 8.26 | 31 |
| 词库上下滑动三组，每次约 380 毫秒 | 421 | 1.05 / 4.18 | 2 |
| 对话页切后台约两秒后回前台 | 212 | 0.28 / 9.23 | 15 |

首次切页最高光栅化耗时 147.74 毫秒，重复切页最高构建耗时 92.59 毫秒。另按页停留约 1.65 秒复查，411 帧最高构建 15.95 毫秒、光栅化 11.79 毫秒，未重现相同峰值。记录慢帧，暂不归因。后台返回时进程未重建，对话页可继续操作。统计包含阶段内空闲和动画帧，不能直接换算屏幕丢帧率，也未测 WebView 内部帧、通话中后台切回、麦克风、跨端或真实模型。

**12 月 11 日 · 交接与清理。** [按相对路径组织引用](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax#relative-links)。保留原始需求正文、九个反馈编号、记忆实验、接口样例与各项复跑证据，合并早期重复交接和已失效的待办。旧稿可在 `811f498` 查看。按 `git ls-files` 逐个解析 9 份 Markdown 的本地链接及小节，精简前 373、精简后 267，均无断链。仅清理系统临时目录中本项目 12 月 9 至 11 日的 53 份测试日志与 11 份合成评测 JSON，共 715,447 字节，清单复查无残留。测试容器已回收，仓库冻结用例、个人数据和构建产物保留。

**12 月 11 日 · 音频流与字幕。** 按 [Flutter 构建开销建议](https://docs.flutter.dev/perf/best-practices)，播放器仍逐包接收，音量沿用独立通知。说话状态只在切换时全局通知。收起记录时读取条数和最后两句，展开才生成不可变快照。同一段 300 个模拟 PCM 分片，全局通知 300 → 1，按序播放入队 300/300。下一轮、打断后静音、双端字幕交错和快照独立性均通过。`flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart test/talk_v2_ui_test.dart test/talk_reliability_ui_test.dart` 31/31。`flutter analyze --no-pub` 无问题，`node test/stage_visibility_test.mjs` 通过，`flutter test --no-pub -j 1 --reporter expanded` 127 通过、9 跳过。通知数与真机帧率分开验收，布局、配色未变。

**12 月 11 日 · 生活场景中的学习目标。** 参考 [LangGraph 用户档案](https://docs.langchain.com/oss/python/concepts/memory) 和 [LongMemEval](https://arxiv.org/abs/2410.10813) 的更新与拒答检查。`python -B backend/eval/learner_profile.py`，沿用原有字段，新增 18 条中英对照。固定提取样例 28/37 → 37/37。真实 FastAPI 路由、临时 PostgreSQL、乱序提交及核对来源的七项检查 1/7 → 7/7。能区分最初的聊通勤与当前介绍项目，明确撤回后当前未知。临时设想、别人的目标、未确定和疑问不写。本组为窄域回归，不能外推历史公开题或任意生活事件。相邻验证在 `backend/eval/` 下依次运行 `hybrid.py`、`feedback_timing.py`、`quoted_facts.py`、`practice_dates.py`、`long/check_corrections.py`、`long/dense_hour.py`（另跑 `--full-shelf`）、`vocab_{practice,review,examples,quotes,recall}.py` 和 `fact_management.py`，13 组通过。240 条双语发言 26/26，4,802 词场景保存 5.64 秒，8 条限量原句含本人先说的 I kept putting it off。

**12 月 11 日 · 自然带词复评。** 依照 [Live 提示词建议](https://ai.google.dev/gemini-api/docs/live-api/best-practices)，用实际渲染的三词提示和本机 Qwen 逐句复核。`python -B backend/eval/vocab_followups.py <临时结果.json> --checks --revision e73e5c2`，去掉 revision 复跑工作版。保持旧 12 题，再加报名、通勤、买菜、换题、安慰、本人先用、纯转述、再追问 8 题。按“本人问义 / 接着聊 / 仅转述 / 转述后亲自问 / 新增八题”的顺序，基准为 1/3、3/3、0/3、2/3、4/8。角色对话示例为 2、1、2、3、5，去掉示例强化指令为 0、2、1、1、4，中文追问示例为 1、1、2、1、4。第一版把 commute 误解为示例的班次，复述原句也可能被关键词判对。三版都未在报名场景带出 put off，且继续讲故事的信号变差，全部淘汰，保留原提示。基准中通勤和买菜能带词，安慰时有唐突追问。此处评估的是生成，词条证据归属另测。真实 Gemini Live 仍待验证，不能用本机模型推断实机效果。

**12 月 11 日 · 自选词排序。** 参考 [Anki 排序选项](https://docs.ankiweb.net/deck-options.html)，仅借用熟练度参与同批排序的思路，未引入间隔复习算法。`python -B backend/eval/vocab_targets.py`，临时 PostgreSQL 和两端 TestClient。四个词均未入选过，把 sleep on it 标为已内化后，旧版仍把它放进前三，挤掉 sustain。新版本返回 address、adapt、sustain。剩三个勾选项时熟词照常入选，改回待练后重回前三。没有自动取消选择或把用过一次认作掌握。

**12 月 11 日 · 连续换线。** 参考 [Gemini 会话恢复](https://ai.google.dev/gemini-api/docs/live-session) 和 [fake_async](https://pub.dev/packages/fake_async)。有新输入输出或工具消息时不立即使用上一轮恢复点，保留旧标识供到期兜底。沿用已锁定测试依赖。对照 e73e5c2 与当前代码，固定一小时模拟时钟、12 次换线，交错文字输入、两端字幕和音频输出，每次都让新恢复点晚于 GoAway 到达 1 秒。提前使用旧标识从 12/12 降到 0/12，每条连接复核同一角色指令与上下文压缩。`flutter test --no-pub -j 1 test/core_services_test.dart test/live_transport_test.dart test/talk_reliability_ui_test.dart test/working_context_test.dart` 45 通过、7 跳过，需要临时服务的用例另跑。含换线到期兜底、真实回环连接、取回结尾及早期话题。测试的是协议和应用状态，不能证明真实模型人格、网络或整小时音频表现。

### 之前的联调和构建基线

以下是前次代码 `40cd7bd` 及合并过程的历史结果。本次重建的发布包见页首，服务端复跑限于相关用例。

| 检查 | 证据 | 仍须核对 |
| --- | --- | --- |
| 服务与恢复 | 合并期间运行 `python -B backend/eval/suite.py --pg-container vela-check-pg-1211 --with-voice-replay --with-personal-stack`，60/60 组，1473.8 秒。临时 pgvector 和本机模型，含六种中英语音回放、原句读回、回执幂等、离线安装、重启、恢复接管、模型及数据库中断再试。 | 日常主机的受保护 HTTPS 入口，另一物理介质的备份和实际还原。本机 C、D 均属磁盘 0，Tailscale 为 NoState。 |
| 发布构建 | 最后一次 `flutter build apk --release --no-pub` 成功，56.3 MB，SHA-256 为 `a1d32fd13d55de4905ac3155c04915a5b9d3cc7ec1d7d3225ab410288786c2d5`。未配置 release 签名，`apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk` 返回 1，缺少签名清单。 | 当前 APK 不可作为正式安装包。未安装到已连接手机。Windows 的 Flutter doctor 未检测到 Visual Studio C++ 工具链。需要正式签名与 Windows 发布构建后才可签收。 |

**质量边界。** 用 `python -B backend/eval/wording_short.py` 的既有标准，本轮全中文求表达动作题 8/8，留出 1/4，迁移 2/6。逐条看，get a ticket、be raw、fill out the form、taste sour 和 feel sore 含目标词，但多了动词或上下文，未通过短片段格式约束。陌生的“生”给 live、浅色的“淡”给 dye，词义确实错误。保留原分母与评分，单独标为质量风险。现阶段不能承诺任意中文单字都能可靠补全。此前少见的多重修饰、引语结束不明导致少收一张卡，维持只记录。开放域个人事实、润色卡跨端和 Android 备份范围仍按原决策边界处理。

**发布顺序。** 先补齐设备构建、签名、私网和异盘还原，确保两端看到相同回执。本人方便且确认 [模型与项目额度](BACKEND_PLAN.md#单人生产-v1-的收尾范围) 后，先短通话，实测麦克风启动、打断、挂断释放、中文识别与自然带词。短测通过后才能安排真实长聊，期间跨一次恢复点，前面提两个人，几十轮后说“刚才那个名字说错了”。要先澄清，未确认时原记录保持不变，确认后仅改目标人物。再核对最后一句、原句归属、挂断完成和重启读回。只记录计数、时长、模型、结果和异常分类，不留整通录音或逐字稿。

**12 月 11 日 · 等待回执时的对话页。** 4,802 词长聊样例在本机写入耗时 7.57 秒。用实际控制器挂断并阻塞模拟 HTTP，再推进界面 8 秒，旧版有 1 个可拨打入口，控制器却不接受新通话。按 [Flutter 不定时进度](https://api.flutter.dev/flutter/material/CircularProgressIndicator-class.html) 和 [无障碍提示](https://api.flutter.dev/flutter/semantics/SemanticsProperties/liveRegion.html) 显示整理状态，关闭帆船点按与发送，保留草稿和导航。回执到达前无拨打和输入控件，完成后恢复，只有一次 PUT。`flutter test --no-pub -j 1 backend/eval/call_release_test.dart test/talk_v2_ui_test.dart test/talk_reliability_ui_test.dart` 18/18。这项处理不缩短后端写入时间。

**12 月 11 日 · 跨设备通话和保底。** 原航行轨迹没有共享入口。新增按需打开的跨设备通话与保底，采用 [游标分页](https://google.aip.dev/158) 和按需列表，原样传回时间与会话 ID。按北京时间统计，采用本机设置的分钟数或 3 轮，未计时且不足以判定时显示待核实，本机记录保持独立。`flutter test --no-pub -j 1 test/shared_logbook_test.dart test/personal_facts_ui_test.dart backend/eval/call_release_test.dart` 13/13。`python -B backend/eval/client_smoke.py` 14/14，新增实际 Flutter → HTTP → PostgreSQL 写完按同一会话 ID 读取用时、轮数、记忆数和七天进度的断言。没有双真机验收，系统时区与上海不同的用户需注意日期口径。

**12 月 11 日 · 云端事实加号。** 旧页点加号误入本机编辑器。已按 [幂等重试](https://docs.stripe.com/api/idempotent_requests) 复用 POST /v1/facts 和现有八类约束，同一弹窗内同内容复用 UUID，改内容换 UUID。明确 409/410/422，版本冲突时重读列表。`flutter test --no-pub -j 1 test/personal_facts_ui_test.dart` 基线 0 个云端新增入口，现通过模拟 503 → 200 后的同键重试，Dublin 显示在云端，核心记忆本地条数不变，原有编辑和永久删除流程通过。服务端真实创建和已删除重放保护另由 fact_management 验证，不支持自由笔记。

**12 月 11 日 · 主机按需启动。** 参考 [Flutter 离线优先架构](https://docs.flutter.dev/app-architecture/design-patterns/offline-first)，本机配置、恢复句柄和音频准备完就显示界面，词单和挂断回执并行核对。新请求覆盖旧请求，词单状态单列，不用演示数据代替个人内容。`flutter test --no-pub -j 1 test/offline_start_test.dart test/v1_contract_client_test.dart test/personal_service_test.dart test/vocab_evidence_ui_test.dart` 通过 11/11。同一阻塞请求下推进 480 ms 模拟时间，基线找不到词库导航，修后可进入，能看到读取中、503 后重试和恢复的词条。本试验不计真机启动秒数。词单整体数据仍向后翻页读取，以保持重复词判断与今日选词的完整性。

**12 月 11 日 · 词库首屏。** [SliverList.builder](https://api.flutter.dev/flutter/widgets/SliverList/SliverList.builder.html) 按可视区和缓存区构建，沿用原来的行内容、卡片边框、切换和留白。`flutter test --no-pub -j 1 test/vocab_viewport_test.dart test/vocab_evidence_ui_test.dart test/vocab_borrow_review_ui_test.dart test/talk_v2_ui_test.dart` 在 390×844、300 个词的同一合成词单上，首屏已挂载词条从 300 行降到 10 行，词单 getter 的全量复制从 604 次降到 1 次。滚到底可点开第 300 条，包含 put off 原句、借半句和四页导航。这里测量 Flutter 构建量，不代表网络下载或真机耗时。

**12 月 11 日 · 暂停离屏动画。** [TickerMode](https://api.flutter.dev/flutter/widgets/TickerMode-class.html) 隔离四页时钟，Flutter 页面和生命周期信号与 WebView 的文档可见性共同控制 [动画帧取消](https://developer.mozilla.org/en-US/docs/Web/API/Window/cancelAnimationFrame)。保留场景、主题和导航状态。`node test/stage_visibility_test.mjs` 运行页面实际调度脚本，模拟调度器和渲染器，隐藏时 120 次机会从渲染 120 帧变为 0，回前台渲染 10/10，重复恢复无多重循环。`flutter test --no-pub -j 1 test/talk_v2_ui_test.dart` 核对切到记忆页后舞台 TickerMode 关闭。未测手机 GPU 和耗电。

**12 月 11 日 · 音量与界面更新。** 依据 [Flutter 局部监听](https://api.flutter.dev/flutter/widgets/ValueListenableBuilder-class.html)，音量走独立 ValueNotifier，舞台直接取值并沿用原生 WebView 限频，静态后备画面不再无效重绘。根组件只响应明暗和初始化变化。`flutter test --no-pub -j 1 test/talk_v2_ui_test.dart test/widget_test.dart` 用 60 个不同音量逐帧检查，控制器全局广播与 MaterialApp 实例替换均从 60 降至 0，舞台取值 60/60 正确。包含主题、四页切换与通话交互。计数来自 Flutter 测试，不能推算真机帧率。

**12 月 11 日 · 同一通话的时长与回执。** 沿用 [Stopwatch](https://api.dart.dev/dart-core/Stopwatch-class.html) 在挂断瞬间停止计时，保存 UTC 结束时刻。可选 timing 先进入原始请求再计算摘要，重试沿用相同字节，超过服务一天计时上限的异常会话保留旧请求兼容。三轮短通话基线本机 1 秒、请求无时长，修后本机历史、今日进度和提交均 1 秒。V2 的历史验收改为实际点进航行轨迹，核对 +0、待确认、+2 与部分提取说明。`flutter test --no-pub -j 1 backend/eval/call_release_test.dart test/memory_recovery_test.dart` 用模拟 Live 与 HTTP 通过，需临时服务的用例由全套联调另跑。实际一小时及两机联动待验收。

**12 月 11 日 · 新版词库原句删除。** 合并 `7b7642c` 后按 [If-Match](https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Headers/If-Match) 给 DELETE 发送看到的 revision。用 put off 详情页模拟另一端在确认前改第 3 版为第 4 版，旧客户端误删（剩 0 句），现返回 409 并保留和刷新第 4 版，用户再次确认才删除。`flutter test --no-pub -j 1 test/vocab_evidence_ui_test.dart test/v1_contract_client_test.dart` 通过 5/5。页面用模拟 HTTP 和实际响应样例，未做双真机互删。

**前端联调 · 共享契约。** `backend/eval/client_smoke.py --frontend-contract docs/V1_API_EXAMPLES.json` 已生成 44 组真实本机 HTTP 交换，逐项与 FastAPI 路由比对，覆盖全部 30 个方法/路径组合。首次换一批样例时 Flutter 4 个契约用例有 3 个因写死旧 UUID 或假定事实顺序而失败；改为从对应响应和路径读取 ID、按语义定位事实，重新生成样例后 4/4 通过。前端业务代码由 Antigravity 接入，九项结论和待决定项已写回[原反馈](BACKEND_FOLLOWUPS_FROM_FRONTEND.md)。

**前端联调 · 运维诊断。** 原来三个异常场景留下 0 条应用请求诊断。`backend/eval/private_diagnostics.py` 复测 401、404、503 各产生一条，只含受限 method、路由模板、状态码、耗时；路径实参、查询、令牌和正文均未进入这类日志。正常请求仅在达到 2 秒时记录。4,800 个词条背景下，预热后 25 次详情页三路并发读取（共 75 个本机 HTTP 请求），整页 p50 21.5 ms、p95 26.1 ms、最大 57.2 ms。未测远程网络和多用户负载；单人 V1 暂保留按请求连接。配置仍是本机回环端口或私网 Serve，公网入口限流与告警在实际选定入口后配置。[OWASP 日志指南](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html) · [Psycopg 连接池](https://www.psycopg.org/psycopg3/docs/advanced/pool.html)

**前端联调 · 跨设备通话和打卡。** 历史与每日接口原均返回 404。现在手机重复挂断、桌面读取测试中，三通回执各出现一次；同一时间的两通能跨页取全。带实测时间的旧新混合样例在上海日期下计 3 轮、已知 20 秒、1 通缺时长，确认连续两天达标。`backend/eval/cross_device_progress.py`、`receipt_upgrade.py`、`readiness.py`、`archive_restore.py` 通过。跨午夜整通归结束日；页面对接前，现有客户端只会提供轮数和发言时间。

**前端联调 · 原句删除。** 同样是手机修订后电脑持旧 revision 删除，原来返回 204 且原句消失，现返回 409，修订后原句仍可读取；携带最新版本返回 204。`backend/eval/vocab_examples.py` 的删除、编辑和归属全组通过。旧客户端无条件删除保持兼容。

**前端联调 · 个人词单筛选。** 修复前 `q=put&selected=true` 返回 book 和 put off；修复后同样例只返回 put off。`backend/eval/vocab_targets.py` 通过中英查询、按状态组合、特殊符号、空页及原有翻页。客户端需要按页渲染才能减少往返，继续调用拉全量的旧方法仍会读完所有页。[PostgreSQL 字符串函数](https://www.postgresql.org/docs/current/functions-string.html)

**前端联调 · 手动新增事实。** 同一新增请求由 405 变为 201，两端同时提交相同操作得到 201/200 和同一个版本。数据库事务内完成事实、向量及创建记录，复用既有修订与删除逻辑，删除后的旧重试返回 410。不同内容复用同一请求号为 409。`backend/eval/fact_management.py` 已通过上述用例及既有历史、来源和遗忘回归。[HTTP 创建语义](https://www.rfc-editor.org/rfc/rfc9110.html#name-201-created)

## 单人生产 V1 收尾

### 2026-12-10 四项发布缺陷复测

**本机发布验收 58/58 组通过，耗时 1,174 秒。** 使用本机 PostgreSQL、模型和临时部署栈。Flutter 静态分析通过，常规测试 100 条通过、9 条依赖专项环境；新版通话收尾与相邻回归共 11 条通过。六组中英语音协议回放、38 组前端 HTTP 样例和个人服务的安装、启停、备份恢复及令牌轮换通过。240 条中英发言的目标事实写对 26/26；装入 4,802 个目标词后，同一类长聊保存耗时 5.85 秒，仍保留隔天体检的原句。复跑使用 `backend/eval/suite.py --pg-container <临时评测库容器> --with-voice-replay --with-personal-stack`。真机系统录音指示、Windows/Android 跨端页面和真实 Google 项目的一小时续聊待验。

1. **挂断与采集。** 挂断立即使旧授权失效，原生启动与停止串行执行，下一通独立申请采集。同一个系统授权用例里，挂断后模拟录音器的活动状态从 true 变为 false。补测原生启动已经发出、挂断紧接下一通，旧启动作废，下一通仍能录音。专项 2/2。设备系统麦克风指示仍需在 Android 真机核对。[Android 录音生命周期](https://developer.android.com/media/platform/mediarecorder) · [record 接口](https://pub.dev/documentation/record/latest/record/AudioRecorder-class.html)

2. **通话归属。** 模式、模型与连接设置沿用开场快照直到挂断处理结束。以同一句 “Juno lives in Cork.” 复测，Live 中途切 Demo 后，个人服务提交由 0 次变为 1 次，本地误存由 1 条变为 0 条，与保持 Live 的对照一致。反向从 Demo 切 Live 时，本通个人服务提交 0 次，下一通 Live 提交 1 次。双向专项 2/2。[Gemini Live 会话配置](https://ai.google.dev/api/live#BidiGenerateContentSetup)

3. **目标词原句。** 将目标义项带入观察器，排除带出处的中英朗读，支持限定修饰语加事件宾语。经正式保存处理器和 PostgreSQL 读回，原七条从 3/7 到 7/7。教材、Mia 的消息和表示反感的被动句均未记成本人使用“推迟”，follow-up appointment 得到完整原句。另测跨句朗读、回到本人叙述、搭子转述、事件被延期及选择“反感”义项，7/7。已有原句及先后归属 9/9、跟踪起点与顺序不明 8/8。七条专项已加入发布验收。开放表达仍有遗漏，结果适用于新增观察；历史原句保留用户编辑及删除的权利。[Cambridge 词义与语序](https://dictionary.cambridge.org/dictionary/english/put-off) · [冻结样例及补充边界](../backend/eval/vocab_usage_holdout.py)

4. **挂断回执。** 回顾卡和历史页读同一份回执，分别展示确认零条、待确认和部分提取。原组件用例中服务确认 1 条，显示由 +0 变为 +1。原故障注入里，最终写入失败后保存状态由卡住变为正常退出，回顾卡仍显示确认 1 条并提示本机更新失败。重启后按指纹核对，历史记录恢复为 1 条，总共只提交一次。通话收尾 9/9，和回执恢复组合测试 33 条通过，另 2 条需真实 HTTP 测试入口。发布套件已纳入这组通话用例。[Flutter 离线优先](https://docs.flutter.dev/app-architecture/design-patterns/offline-first) · [组件与重启测试](../backend/eval/call_release_test.dart)

### 2026-12-10 相邻流程复查

- **更换连接后的续接。** 在个人记忆服务关闭、Gemini 允许恢复时，用本地模拟对端签发标识，切换地址、切换账号并重启应用。修复前，三次连接全部携带原标识；修复后，仅原地址、原账号、原模型和传输配置相同时才能复用。旧版无来源标识在升级后首次连接时忽略，随后接收新标识。同一通因网络中断而重连仍由 Live 传输层处理。用例检查传给连接层的参数，未向外部对端发送请求。[Gemini 会话管理](https://ai.google.dev/gemini-api/docs/live-session)

- **挂断时长。** 同一通 Live 用本机对端连续发三条短消息，独立计时 1 秒。修复前回顾卡记 54 秒，每日练习又记了 55 秒。改用单调计时器，开场启动，按下挂断时停止，每日进度只累计尚未入账的秒数。复测分别为 1 秒、1 秒，用户轮数仍为 3。历史记录无准确起止证据，保留原数值。[Dart Stopwatch](https://api.dart.dev/dart-core/Stopwatch-class.html)

**本轮只记录的低影响边界。** 在观察器用合成发言另测两种漏收。“I put my twice-rescheduled dental appointment off until Friday.” 的多层修饰超出了现有分离宾语范围；“短信写着：明天开会。说回我这边 I kept putting it off.” 缺少明确的引语结束标记，后半句仍被当作朗读。两例都没有生成本人原句，对照 “I put the annual checkup off until Friday.” 正常归为本人先用。这些是少一张原句卡的边界，发生频率尚无真实使用数据。保留样例，待有更多真实措辞再扩充。

Android 已按候选 `c29640d` 重新生成 [release APK](../build/app/outputs/flutter-apk/app-release.apk)，构建输出为 53.8 MB，SHA-256 为 `eb5bf23649335c9af145cf00e12a1ae3c2e5b4092b1a613334443041eb0c4956`。当前走离线签名流程，apksigner 检查为未签名，正式安装前由持有人签名。原句、借半句与个人事实的前端验收入口见 [Antigravity 联调交接](BACKEND_PLAN.md#antigravity-联调交接)。

### 2026-12-10 核心功能效果复查

检查版本为 `7ccd694`。这次从用户能观察到的结果评分，包括挂断后录音器是否还会启动、个人服务实际收到几次提交、回顾卡显示什么，以及目标词原句的说话人和词义。通话控制器和 Flutter 界面使用可控的语音对端、录音器与回执。词汇与记忆用例经过正式 API 处理器、独立 PostgreSQL 库及本机模型，客户端集成另走实际 HTTP。真实设备和 Google 项目的长聊体验仍待签收。[Flutter 测试层次](https://docs.flutter.dev/testing/overview)

| 场景 | 本次实测 | 上线判定 |
| --- | --- | --- |
| 长聊记忆 | 240 条中英发言的目标事实写对 26/26，保存用时 4.78 秒。两个人名隔 37 轮再更正，7/7 个分支先询问对象，最终库状态均正确。Flutter 与实际 HTTP 服务联调 14/14 通过 | 冻结样例继续通过。开放生活话题沿用已有独立评测边界 |
| 目标词原句 | 报名、跟说、隔天体检等原样例 9/9。对设定义项为“推迟”的 `put off` 加测七条，3/7 符合预期。朗读教材、念 Mia 的消息都被记成 `user_first`。“I was put off by the price.” 表达反感，也被记成本人用出了“推迟”。“I had to put the follow-up appointment off.” 确实表示延期，却没有原句 | 修复朗读归属与不同词义的误记。较长宾语的漏记单独跟踪。这七条专挑边界，不用于推算总体准确率 |
| 借半句 | 明确求助及对照 15/15，改口后的意图、可收表达各 16/16。生成内容按既有严格判据为 6/8，其中“拼车”答成了 “take a taxi”，“系鞋带”返回 “lace my shoes”，未命中预设表达 | 求助流程可用，生成内容仍需要真实通话检查 |
| 通话中切模式 | 同一句 “Juno lives in Cork.”，Live 挂断提交 1 次。挂断前从设置切到 Demo，个人服务收到 0 次，控制器生成了 demo 会话和本地记忆 | 必须修。同一场的模式和保存目的地应在开场绑定 |
| 挂断时授权迟到 | 等待麦克风授权时挂断，再返回允许，控制器显示通话已结束，模拟录音器仍收到启动命令 | 必须修。挂断应使旧的采集请求失效。另用真机核对系统麦克风指示 |
| 挂断回执与写入异常 | 服务确认保存 1 条、本地提取列表为空，实际渲染的回顾卡显示 `+0`。另在已收到回执后令本地最终写入失败，待核对指纹仍在，控制器却停在“保存中” | 必须修。回顾卡及历史记录应区分已确认、未确认与部分提取，失败后释放保存状态并保留核对机会 |

记忆页当前操作本机记忆，词汇页显示词条的 `exampleEn`。原句列表、借词列表和个人服务事实已有后端接口，仍需前端接到页面。用户能否在手机上找回自己几天后说的那句体检原话，是这部分的签收条件。

复跑 `flutter test --no-pub backend/eval/call_release_test.dart` 可观察上述四个客户端失败用例。启动隔离的 PostgreSQL 与本地模型后，运行 `.bench-env/Scripts/python.exe -B backend/eval/vocab_usage_holdout.py` 可逐句核对七条预期。两个专项都按产品应有行为断言，当前失败项保留供修复后对照。[通话与界面用例](../backend/eval/call_release_test.dart) · [七条词汇样例](../backend/eval/vocab_usage_holdout.py)

### Android 发布签名

上一个候选的 release 包固定使用 Android Debug 证书。这次保留相同的后端与 Dart 业务代码，在 Gradle 接入 Flutter 官方的发布签名配置。[Flutter Android 发布指南](https://docs.flutter.dev/deployment/android)

- **持有人在构建机签名。** 在 Git 已忽略的 `android/key.properties` 设置 `storeFile`、`storePassword`、`keyAlias`、`keyPassword`，然后运行 `flutter build apk --release`。Windows 下可为 `storeFile` 填使用正斜杠的绝对路径。密钥库和配置保存在持有人控制的目录，限制本机文件访问。
- **持有人离线签名。** 构建机没有 `android/key.properties` 时，同一命令生成 `build/app/outputs/flutter-apk/app-release.apk` 未签名包。在签名机执行 `apksigner sign --ks <密钥库> --ks-key-alias <别名> --out vela-v1.apk app-release.apk`，按提示输入密码。两种方式都对最终文件执行 `apksigner verify --print-certs <已签名的APK>`，将输出的证书 SHA-256 与持有人保存的指纹核对。若手机之前安装了调试签名且包名相同，更换证书前请先保全需要的本机数据，Android 要求覆盖更新使用相同的签名身份。[apksigner](https://developer.android.com/tools/apksigner) · [Android 更新的签名要求](https://developer.android.com/studio/publish/app-signing)

2026-12-10 使用一次性证书实际验证两条路径，Gradle 和离线输出的签名指纹均与独立导出的测试证书一致。缺少 `keyPassword` 时构建失败并指出缺项。移除测试配置后原命令重新产出未签名 APK，签名验证明确报告缺少签名。最终未签名包的 SHA-256 为 `ce28db2bf59d4933c02ec2dac72c231fd5a9a95a01c2b7560e4ab3acf15dca63`。普通 debug 构建亦实跑通过，证书为 Android Debug。测试私钥和本地签名配置已清除。持有人正式签名与手机安装仍待实际设备验证。

### 后端候选与设备验证

前次候选 `11109e1`、`63c869b` 的验收快照已归并到本节。取旧版可运行 `git show 811f498:docs/BACKEND_PROGRESS.md`。

**2026-12-10 Gemini 凭据的传输。** 之前关闭 TLS 后仍能把密钥发送到远程域名，且 REST 请求的 URL 含密钥。现有语音和文字入口统一在连接前验证主机，只有回环地址可走明文。REST 按 Google 的接口约定把密钥放进 `x-goog-api-key` 请求头，并关闭自动跳转。自建反代需转发该请求头。Live 继续采用原有 WebSocket 握手，所选代理须避免记录含凭据的完整握手 URL；真实代理列入签收。[Google API 密钥实践](https://docs.cloud.google.com/docs/authentication/api-keys-best-practices) · [OWASP 网络要求](https://mas.owasp.org/MASVS/controls/MASVS-NETWORK-1/)

用合成密钥复跑 HTTPS 代理、错误回显和本机 WebSocket 重连用例，常规测试 100 项通过、9 项需专用环境。传输与诊断专项 12/12，包括远程明文时零次 REST 发包和本机 IPv6，另用两个真实 HTTP 监听端口验证来源端收到密钥请求头、URL 无密钥、303 跳转目标收到零次请求。[传输测试](../test/rest_diagnostics_test.dart)

**2026-12-10 迁移设备上的 Gemini 配置。** 旧版把密钥和反代地址一起保存于普通 JSON。Windows 与 Android 现将整份小配置存入同一个系统保护条目，重开时密钥仍匹配保存时的主机和 TLS 选择。先成功写入保护条目，再删除原设置记录。Android 读取旧 SQLite 设置时也检查曾经作为回退的 SharedPreferences。迁移完成后，旧副本重新出现也以保护条目为准。清空设置中的 API Key 并保存即可断开该密钥；普通设置导出默认省略密钥。读取保护存储失败时仍能进入离线模式，设置页提示解锁重开，避免用空配置覆盖原值。历史外部备份及 Web 开发版不在本次迁移范围。[OWASP 本机存储原则](https://mas.owasp.org/MASVS/controls/MASVS-STORAGE-1/) · [Gemini API 密钥](https://ai.google.dev/gemini-api/docs/api-key)

本轮凭据专项 5/5，Flutter 静态分析通过，常规测试 98 项通过、9 项需专用环境。Windows 真实 DPAPI 配合临时目录，从旧设置读取合成密钥、保留原主机与偏好、检查密文和公开 JSON、清除再重开。故障注入覆盖保护写入失败、旧记录清理中断、已清除密钥遇到旧副本、无法解锁时编辑设置。Android Keystore 和旧 SQLite 的实际设备迁移仍列入两端签收。[可复跑用例](../test/personal_service_test.dart)

**2026-12-10 设备运行时个人服务凭据。** 旧版从编译参数读取个人令牌，轮换后需要重新打包。Windows 和 Android 现在从设置的「个人记忆服务」验证 `/v1/ready` 后，将地址与令牌作为一个条目存入 `flutter_secure_storage`。错误令牌保留原配置。通话或挂断保存期间无法更换服务。清除此设备连接后重开应用仍断开；个人服务主机和其他设备可继续使用。开发构建可沿用既有编译参数，发布构建只使用运行时配置。[安全存储插件](https://pub.dev/packages/flutter_secure_storage) · [Flutter 包内凭据说明](https://docs.flutter.dev/deployment/obfuscate) · [Android 备份规则](https://developer.android.com/identity/data/autobackup)

Windows 测试使用真实 DPAPI 与独立临时目录，经过本机 HTTP 检查首次保存、保存在磁盘上的内容、错误令牌、轮换、重建控制器读取和清除后重开。Flutter 静态分析通过，常规 95 项通过、9 项需专用环境。Android release APK 已实际构建。解包检查 433 个条目和 3 份 Dart 原生库，均未找到作为编译令牌传入的合成标记，三份库均找到安全存储键名作正对照。清单包含云备份与设备迁移排除配置。APK 沿用工程的调试签名，正式签名密钥由本人保管。Windows 桌面发布构建因缺少 Flutter 可用的 Visual Studio C++ 工具链未生成，两端真实设备上的配置、清除与访问仍待联调。[可复跑用例](../test/personal_service_test.dart)

2026-12-10 固定了 Linux 发布镜像的直接及间接 Python 依赖。旧构建在新主机上仍会重新选择间接包版本。按已测容器的 `pip freeze` 固定 33 个版本，构建阶段执行 `pip check`。在干净发布目录重新从包索引安装依赖并启动镜像，全部 33 个实际版本与清单一致，带令牌的就绪检查通过。清单适用于当前测试的 Linux x86-64、Python 3.11 容器；宿主 Windows 上的开发依赖单独安装。清单固定版本，尚未锁定每个 wheel 的文件哈希。[pip 的可重复安装方案](https://pip.pypa.io/en/stable/topics/repeatable-installs/) · [发布依赖](../backend/requirements-linux.lock) · [安装与就绪验收](../backend/eval/model_assets.py)

## 2026-12-09 恢复开发

本人确定先做词条原句与通话中「借半句」。词条需要区分搭子先用、本人紧接着用和另一天本人先用。「接着聊这件事」进入备选，待有实际保存的原句后再决定入口。

### 重开应用后核对挂断时的保存结果

用同一句 “Sofia lives in Nantes.” 测数据库已提交、两次 PUT 的回包都丢失、当时查询回执也失败的情况。旧版重开后显示 0 条，修复后重新读取同一份设备记录，得到 1 条；再开一次仍为 1 条。通过真实 Flutter 控制器、FastAPI 和临时 PostgreSQL 核对，Sofia 的住址和对应回执各一份。第一次 PUT 前设备上已有请求字节的 SHA-256，确认后清除。本地通话记录在等待和确认两种状态都没有这句话。[控制器实测](../test/core_services_test.dart) · [数据库断言](../backend/eval/client_smoke.py)

同一会话重试沿用原编号和原请求。重开时客户端每批只发至多 64 个会话编号，服务端一次读出已提交的回执。客户端核对编号、指纹及计数再更新本地条数，并保留未完整提取的轮数。启动时服务未开，会在下次成功取得通话词单时再查。服务仍未收到原请求时，状态保持待确认；关闭应用会释放内存里的话轮，此时无法补交。旧版设备记录缺少原指纹，也无法追溯核对。受限于设备存储，如果指纹写盘失败后应用又意外关闭，同样无法恢复这次核对。设计借鉴幂等请求与中断后先查询服务端进度的做法。[AWS 幂等请求](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Google 断点状态查询](https://cloud.google.com/storage/docs/performing-resumable-uploads)

另测 65 条待核记录跨两批查询。指纹不符、缺项、越界或负计数、其他会话及没有回执的记录均保持待确认；有效的零条和部分提取均可确认。迟到的回执保留较新的润色卡数量，已删除或已换指纹的记录不受影响。用 SQLite 对旧表执行应用的两条升级语句，已有记录保留，表结构与新建库一致。Flutter 常规回归 93 项通过、9 项需专用环境跳过，另跑本机 HTTP 集成 14/14，临时库合计 15 份回执、35 条事实。静态分析通过。[回执与并发用例](../test/memory_recovery_test.dart)

本轮也复跑了报名和两天后体检的原句查询，角色、措辞、来源或应答未知 14/14。借半句与对照 15/15，改口的 16 条请求及相应收词资格均判对。37 轮后模糊更名的七条分支都先问到了 Marta 和 Nina，仅两条明确给出正确姓名的分支写入更名，其余五条分别保留两人的原始事实。[原句](../backend/eval/vocab_recall.py) · [借半句](../backend/eval/vocab_borrow.py) · [长聊](../backend/eval/long/clarification_bench.py)

### 词条原句写到一半时重开

把同一组报名和体检样例送进真实保存事务。报名留下搭子的 “What made you put it off?” 和本人跟说的 “Yeah, I put it off.”。两天后，体检这场没有当日目标词，本人先说 “I kept putting it off.”。在第二场已执行回执与词条写入、即将提交时暂停，用另一条连接同时读取批量回执和词条原句，再触发回滚。预期来自 PostgreSQL 的 Read Committed 规则。[事务隔离](https://www.postgresql.org/docs/current/transaction-iso.html#XACT-READ-COMMITTED)

| 查询时刻 | 可核对的回执 | 可见的词条原句 |
| --- | ---: | --- |
| 报名已保存 | 1 | 搭子先用、本人跟说 |
| 体检写入尚未提交 | 1 | 仍为报名的两句 |
| 体检写入返回 503 并回滚 | 1 | 仍为报名的两句 |
| 重试体检并提交 | 2 | 报名两句，加体检的本人先用 |
| 再次提交同一请求 | 2 | 仍为上述三句 |

每一步都比对完整例句、归属与来源会话，以及回执的指纹和计数。另测老回执缺少指纹时能继续读取原句，批量查询不把该回执交给客户端确认。未认证、空列表及超出 64 个编号的请求分别返回 401、422、422。复跑命令为 `.bench-env/Scripts/python.exe -B backend/eval/write_recovery.py`。[测试实现](../backend/eval/write_recovery.py)

### 此前的长聊与词汇验收

在通话里问 “Why did I put off registration?” 现在可以找回报名费由妹妹分摊的原因。日常叙事和要求重提旧话题的同一批八题从 **1/8 到 8/8**。三场旧长聊六道话题题证据齐全，本机小模型答对 5/6。最终常规 Flutter 测试 89 项通过、9 项因需要专用环境跳过，静态分析通过。[样例、参考和答错的原话](MEMORY_CONTEXT.md#说起拖延和要求接回旧话题)

本轮以独立临时 PostgreSQL、真实个人服务和本机模型复跑了词汇与更名。报名和两天后体检的来源查询仍为 14/14；顺序的八条边界全对；借词与非求助对照 15/15，改口的 16 条输入在请求和收词两侧均通过。开启 HTTP 服务的 Flutter 集成 13/13，包含实际控制器保存三种原句归属，以及未确认挂断。另按冻结标准逐场比对七条 37 轮后的更名分支，追问人选、最终事实与入库事件全部一致。[词条来源](../backend/eval/vocab_recall.py) · [借半句](../backend/eval/vocab_borrow.py) · [Flutter 集成](../backend/eval/client_smoke.py) · [更名分支](../backend/eval/long/clarification_bench.py)

长聊主线已补上单轮长发言的检索。同批六题按完整原句和说话人从 **1/6 到 6/6**，原三场六题的本人回答也全部在上下文内。文字与模拟 Live 重连后的工具回包均验证通过。本次常规 Flutter 测试 88 项通过，9 项需专用环境而跳过，静态分析通过。[方案、样例和边界](MEMORY_CONTEXT.md#追问长发言中间的细节)

在提交 `f5f474b` 上整套本机验收 **53/53 组通过，849.4 秒**，包含 `f869ce9` 的事实归属修复。4,802 个词条、240 条发言的模拟通话保存用时 5.63 秒，最后本人先说的 “I kept putting it off.” 留在八条原句中。另一场信息密集的 240 条发言共写入预期的 26/26 条事实。37 轮后的更名澄清七条全部通过。中英语音回放通过，持卷重建后原回执与三条原句的归属均可查回。本次进程未配置 Gemini 短测密钥，ADB 列表为空。真实语音转写保留多少引号、搭子能否自然带词和及时响应借词，仍待零自费项目短通话验收。[完整验收脚本](../backend/eval/suite.py) · [十九场事实归属](#念教材时的人物与住址) · [词条归属](#词条里的原句)

实现 `101e1eb` 的整套本机验收 **51/51 组通过，896.8 秒**。原句、本人问义与持卷启停的新增用例并入原有三组。十三项 Flutter HTTP 集成全部通过。4,802 词、240 条发言的模拟通话在 6.11 秒完成保存，最后本人先说的 “I kept putting it off.” 保留在八条原句内。37 轮后的七个模糊更名分支全部先问清，另七组搭档查询在通话中和挂断后均查对。中英语音协议回放、借词的工具回包及写入期间正常停服均通过。本轮已核对，本机评测进程没有配置 Gemini 短测密钥，ADB 的设备列表为空。借词的措辞质量和真实通话的触发时机仍需分别验收。[完整复跑入口](../backend/eval/suite.py) · [问义与原句](#词条里的原句) · [停机时的保存](#会后保存故障与重试2026-12-09)

实现 `8035997` 的整套本机验收 **51/51 组通过，866.0 秒**。新增缓存前序请求对照，并在原有测试中验证借词撤回、改问和已收短语的来源。13 项 Flutter HTTP 集成、37 轮后的更名澄清与未确认挂断、中英语音协议回放、旧库升级、备份恢复和 Compose 持卷停启均通过。4,802 个个人词条、240 段模拟发言的场景在 6.25 秒完成会后保存，观察到 14 个词，留下八条原句，包括最后本人先说的 “I kept putting it off.”。上一版 `25063cb` 为 50/50 组，811.5 秒。本轮测试进程未配置 Gemini 短测密钥，ADB 列出零台设备。真实 Gemini 的自然带词、工具调用时机和 Android 体验仍待已确认零自费的项目及可用设备验证。[一小时词表压力测试](#词表装满时的一小时原句保留) · [本机验收入口](../backend/eval/suite.py)

已接回上轮暂停的助手用词分类，沿用词条位置和邻近语句判断教学意图。本机实际会后保存与 PostgreSQL 上，同一批十三句从 6/13 提高到 13/13。原练习 10/10、助手对照 9/9、本人问义 13/13 及独立七例 7/7 再次通过。范围为规则能识别的转写，旧会话缺少原话，保留原分类。[词级规则参考](https://spacy.io/usage/rule-based-matching) · [复跑用例](../backend/eval/vocab_practice.py)

### 念教材时的人物与住址

前一场已经确认口语搭档是 Nina，住在 Bern。本场在教材引语中读出 “Marta is my speaking partner. Nina lives in Rome.”，旧版会在通话中改答 Rome 或丢掉原关系，挂断还会写入引语中的事实。现在在分句、判断更名和模型提取前先定位这段话的引号范围。本人随后另起一句说 “Nina lives in Bath.”，仍能在通话中查到 Bath，挂断后能查到写入这条住址的新会话。做法参考 Stanford CoreNLP 在整段文字上定位引语的方式，项目用本机字符扫描处理，无需启动 Java 服务。[CoreNLP 引语识别](https://stanfordnlp.github.io/CoreNLP/quote.html)

同批十一场中英合成对话逐场核对，通话中两跳查住址与来源 **5/11 → 11/11**，模糊更名时追问正确的人选 **5/11 → 11/11**，实际写入的事实和重复提交回执 **2/11 → 11/11**，挂断后两跳回答与来源 **5/11 → 11/11**。就算只听到“刚才那个名字说错了”便挂断，教材里虚构的人也没有获得新修订。识别依赖当前话轮的引号，连续多轮朗读或转写完全没有标点时仍有边界。过去已经写错的事实无法从未保存的逐字稿中还原。[输入与四项核对](../backend/eval/quoted_facts.py)

另四场覆盖同类引号嵌套、引语中改名、引用别人的口语目标和引号外的本人目标，四项检查均为 4/4。再测四场明确造句或转述造句，“「I kept putting it off.」这句是我自己造的句子”记录一次 `used_expression=put off`，造句里的虚构住址没有写入。第三人引语和没说完的引语都没有获得这项记录。四项检查同为 4/4。运行 `.bench-env/Scripts/python.exe -B backend/eval/quoted_facts.py` 可复跑全部十九场。[提取实现](../backend/memory/extraction.py)

### 词条里的原句

**念别人的话时怎样记。** 本人转述室友的话，字幕在 “I kept putting it off.” 之后漏掉右双引号，旧版会留下一条「本人先用」。现在词条与个人事实共用引语范围。词汇处理按原文字符位置判断每次出现属于谁，选中时仍取原句。本人只给词名加引号，如“你说的「put off」是什么意思？”，依然是本人问义。读到别人求助时也会检查这段引语，再决定是否把搭子下一句收作待选表达。做法参考 W3C 的文本位置标注，范围只在内存中使用。[W3C 文本位置标注](https://www.w3.org/TR/annotation-model/#text-position-selector)

同一批十二场通过保存接口各提交两次，再核对词条原句、本人使用、搭子自然用词、讲解、问义和待收表达，从 **5/12 到 12/12**。包括引语后本人确实说 “I put off the checkup.”、搭子给出跟读示范，以及本人明确求助后收到 “Putting it off.”。实测限于有对应标记的单个文字话轮。运行 `.bench-env/Scripts/python.exe -B backend/eval/vocab_quotes.py` 可从临时 PostgreSQL 核对。[逐条用例](../backend/eval/vocab_quotes.py)

另外两场均从搭子问 “What made you put it off?” 开始。转述同学的话只留下搭子原句，本人接 “Yeah, I put it off.” 才新增跟说原句并给这场记一次跟说，**2/2** 通过。之前的本人问义 13/13、独立问义 7/7、计划外问词 8/8 及搭子讲解与自然使用 13/13 也已复过。[原有归属用例](../backend/eval/vocab_practice.py)

整套回归还发现一句里有两次 `put off` 的漏记。搭子说 “He said ‘I put it off’, but why did you put it off?”，目标词先在引语里出现，随后搭子确实在接话。现在留下这条原句，搭子最先自然带出该词的标志为假。`He said` 后有无逗号两种都测过。搭子先后顺序 9/9，本人先后顺序 8/8，两类旧库升级均保留原句。[原句顺序与升级用例](../backend/eval/vocab_first.py)

**没排进今天的词，也能记下本人问过。** 过去一个词轮出本场计划后，如果本人只问了它的意思，后端会丢掉已识别的问义事件。现在已在个人词单且被本人点名询问的词，会得到带会话来源的问义记录。搭子接着解释时另记助手讲解。沿用个人词条已有的行为字段和计划字段；本人的自评仍由本人决定。有人只说“什么意思？”而未点名时，后端对这次问义的目标保持未知。没有逐字稿的历史通话不能补记。[xAPI 对学习行为与情境的区分](https://github.com/adlnet/xAPI-Spec/blob/master/xAPI-Data.md)

八场测试把 `put off` 和 `call off` 都移出当日计划，每场用原请求提交两次。按正确词条、来源会话、问义、讲解、本人使用和计划标记评分，从 **4/8 到 8/8**。最终 `put off` 记录三场本人问义，`call off` 一场，计划与本人用词均为零；这四场都没有生成本人造句。转述妹妹的问题、说自己昨天查过、搭子单方面解释等对照均未增加问义次数。原有五组词汇练习与归属对照分别通过 10/10、9/9、13/13、7/7 和 13/13。[复跑样例](../backend/eval/vocab_practice.py)

“I didn’t mean to put it off.” 以前会整句漏记，因为 `mean` 被当作讨论词义的标志。现在根据相邻措辞识别说话意图、口头补充和句末的 “you know what I mean”，继续单独检查问题问的是哪个词。用同一批十一场中英对话逐项核对本人原句、来源会话、跟说、本人使用及问义标记，从 **6/11 到 11/11**。补回五句普通聊天，三个真正的问义问题都只记录为问义；引用他人及仅仅提到说法也没有获得用词原句。原九场对话、八条转述和十二条短语变形全部通过。范围限于识别到的口头句式，历史会话没有逐字稿可供补算。[Cambridge 对 mean 的用法说明](https://dictionary.cambridge.org/grammar/british-grammar/mean) · [按上下文定位词语](https://spacy.io/usage/rule-based-matching) · [可复跑对照](../backend/eval/vocab_examples.py)

**双方字幕同一时间时怎样记。** 对本人说的 “I kept putting it off.” 和搭子说的 “Why did you put it off?”，旧实现会随数组顺序分别认定本人先用或跟说。现在同一时间有搭子提到同一个词，或词条在通话中途才创建、后续也未观察到明确提示时，保留本人原句并返回 `kind=user_order_unknown`。词汇页可显示「本人说过，先后不明」。这类原句不计入跟说或独立使用，询问“我先用过哪个短语”也不会据此作答。时间相同的无关回复不会挡住本人先用；中途加词后，如果随后听到了明确的搭子提示，仍可记录跟说。[W3C 事件顺序约束](https://www.w3.org/TR/prov-constraints/) · [保存与查询对照](../backend/eval/vocab_first.py)

同批八种情况按原句、归属、两种记忆问答和练习计数共同评分，从 **4/8 到 8/8**。数据库第 16 版会修正过去仍能从双方原句证实的同时间记录。如无其他原句支持相应计数，就一并撤去那项计数。用两场有历史原句的第 15 版库连续升级两次，七条原句、原 ID 和后续有依据的使用记录均保留。旧会话没有整场逐字稿，如果相关搭子原句从未保存，就无法追溯那次先后。[升级脚本](../backend/migrations/016_vocab_learner_order.sql) · [PostgreSQL 表约束](https://www.postgresql.org/docs/current/ddl-alter.html)

**从通话字幕到词汇页的两天。** 用同一个 Flutter 通话控制器完成报名、挂断、移出当日词单、推进两天、聊体检、再次挂断。输入是模拟 Live 的分段字幕，保存和读取走真实个人服务及 PostgreSQL。词条接口依时间倒序返回三条原句：体检的 “I kept putting it off.” 为本场本人先用；报名的 “Yeah, I put it off.” 为本人紧接着说；报名的 “What made you put it off?” 有搭子最先自然使用的标志。两场有不同的来源会话，第二场确实没有计划这个词，旁边的其他话没有出现在原句里。本人自评仍是「待开口」。当另外换台设备或改用真实麦克风时，字幕本身还需要分别验证。[W3C 来源归属](https://www.w3.org/TR/prov-o/) · [Dart 可控时间](https://pub.dev/documentation/clock/latest/clock/Clock-class.html)

用 `.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py` 复跑，实际 HTTP 集成 **13/13** 通过，数据库有 14 份会话回执。此前九场直接保存接口的原句对照仍为 9/9。两种测法分别覆盖通话入口和更多用词边界。[通话入口](../test/core_services_test.dart) · [数据库归属核对](../backend/eval/client_smoke.py)

通话中的记忆查询现在也能沿原句核对归属。报名场之后问“我自己先用过哪个英语短语？”返回未知；问 “Which phrase did I repeat after you?” 能看到本人说的 “Yeah, I put it off.”。两天后的体检场之后再问谁先用，能取回本场本人说的 “I kept putting it off.”。点名询问原句时，回答给原文。查到的每条证据包含说话人、归属、时间、原句 ID 和来源会话。个人页改正原句后再问，读取改正后的文字；删除后只有那条证据消失。这里的“本人先用”只表示在那一通里，搭子此前没有提到该词。[来源归属的参考模型](https://www.w3.org/TR/prov-o/) · [xAPI 的学习事件](https://github.com/adlnet/xAPI-Spec/blob/master/xAPI-Data.md)

使用相同的报名和体检会话，经 `POST /v1/recall` 逐项核对确切原句、归属、来源或未知，从 **5/14 到 14/14**。旧版通过的五项全部是应答未知的情况。再加入较晚跟说的 `call off`，确认指定词能查回较早的报名原句，四项均过。查询以现存词条原句为依据。历史会话缺少原句、原句超过保留限额、或查询使用未覆盖的说法时，不能保证还原当时的归属。[同题与第二个自选词](../backend/eval/vocab_recall.py)

新会话还会在搭子的原句上记录 `assistant_first`。报名场中，搭子第一次提到目标词就自然问 “What made you put it off?”，这条证据为真。如果本人已经说过、问过词义，或搭子先教词、引用别人的话，稍后才在聊天中用它，这条后来的原句不能证明搭子最先自然带出该词。双方时间相同或词条在本场中途才创建时，顺序留空。“搭子先用过哪个短语？”只取有正面证据的原句。八种顺序边界全部通过，删掉报名原句后返回未知。从有真实词条例句的第 14 版库连续执行迁移两次，原句仍可查询，先后关系保持未知。备份还原后，通勤原句仍携带搭子先用标志和原会话 ID。沿用 PostgreSQL 可空增列，无需持久化额外原话。[PostgreSQL 表结构变更](https://www.postgresql.org/docs/current/ddl-alter.html) · [顺序及旧库验证](../backend/eval/vocab_first.py)

真实保存接口和 PostgreSQL 使用同一组九场合成对话。旧版报名场双方提到词的三个旧标志全为假，体检场轮出计划后没有记录。旧接口能表示部分会话级使用，九场均无法读取原句。新版按原句、说话人、前后关系及空结果逐场核对，9/9 通过。[可复跑样例](../backend/eval/vocab_examples.py)

| 话题 | 会后能读到的原句 | 使用证据 |
| --- | --- | --- |
| 报名 | What made you put it off? | 搭子在聊天里用了它 |
| 报名 | Yeah, I put it off. | 本人紧接上一轮使用，不判断是否有意模仿 |
| 两天后体检 | I kept putting it off. | 这次本人先用，当天计划里没有这个词 |

只匹配个人词单已存在的表达。按说话时间处理，紧接搭子与本场早先听过分别标注。词级标志继续服务复习，自己标的掌握程度保持原值。服务在内存里挑选原句，每词每类每场最多一条，每场总计八条，优先本人，单句最多 240 字符。已验证旁边另一句没有入库，重复提交不会重建句子，删除词条会连同原句删除。短话题标签目前识别报名和体检，其他可以为空。对无标点的转写、复杂指代及短语其他义项，规则仍可能漏记或误判。旧会话不能补出原句。[规则匹配参考](https://spacy.io/usage/rule-based-matching)

前端可用 `GET /v1/vocab/targets/{word}/examples?offset=0&limit=25` 读时间、说话人、原句和归属。识别错时用 `PATCH /v1/vocab/targets/{word}/examples/{id}` 传当前 `revision` 与新 `sentence`，过期修改返回 409；同一路径 DELETE 删除原句。删除单句不改变历史会话级计数。数据库迁移沿用现有事务与备份恢复入口。

对逐字引用又增加八条独立对照。引号内有两句话时，旧版在句号后丢失引号范围，无引号的“我妹的原话是”也会被当作本人使用。现在先在完整话轮定位引语，再挑选本人使用短语的句子；本人用英语叙述妹妹拖延、本人否定自己拖延都仍属于本人用词。同批按原句和词级计数从 4/8 提高到 8/8，原九场仍为 9/9。[转述语法](https://learnenglish.britishcouncil.org/free-resources/grammar/english-grammar-reference/reported-speech) · [归属回归](../backend/eval/vocab_examples.py)

### 词表装满时的一小时原句保留

把全部 4,801 个考研词和 `put off` 放入一份个人词单。第一场聊报名时由搭子先用。隔三天的合成通话共 120 组问答、240 条发言，最后一句才由本人说出 “I kept putting it off.”，这场的对话计划是空的。原先选择最早的本人用词，认出了目标但没留下这句。现在仅在原句超出预算时查询更早会话的词级证据，优先保留以前由搭子提过而本场本人先用的句子，再考虑本场计划和其他使用。一次对话的原句预算仍为八条，同等优先级的例子仍可能略去。此排序不判断掌握程度。[有限结果的排序原则](https://www.postgresql.org/docs/18/queries-limit.html)

同一批输入两次都观察到 14 个词、留下 8 条原句，目标原句从缺失变为命中，来源为体检这场。HTTP 保存耗时分别为 11.38 秒和 6.14 秒；两次单次计时受机器负载影响，不据此宣称提速。可运行 `.bench-env/Scripts/python.exe -B backend/eval/long/dense_hour.py --full-shelf`，同一用例也已加入整套验收。[压力样例](../backend/eval/long/dense_hour.py)

### 聊天中借半句

**全中文单词的跨词性对照。** 在 `7452da7` 的个人服务上，用先前的八道动作题和四道名词、形容词题试选候选。基线为 8/8 和 1/4。把动作、物品和性质写进指令并给三个例子，得到 7/8 和 3/4；额外保留原来的喂狗示例后为 6/8 和 3/4。另试中文义项与英文同答，结果为 6/8 和 3/4，挪动椅子给出表示拖延的 “drag one's feet”。物品和状态先答、动作再走原提示的两段式尝试为 8/8 和 2/4，生鸡肉的“生”给出 “alive”。用同一个“尖”示范铅笔尖与针尖则为 7/8 和 2/4。这些候选仅用于实验。[Google 的示例设计](https://ai.google.dev/gemini-api/docs/prompting-strategies#few-shot) · [DeepL 用上下文分辨短词](https://developers.deepl.com/docs/learning-how-tos/examples-and-guides/how-to-use-context-parameter)

选定用于新场景检验的候选保留原提示，在三个原动作示例前依次示范水井边的“桶”答 “a bucket”、落枕的“僵”答 “stiff”。动作 8/8、旧名词和形容词 2/4。另六道事先确定、未用于挑选候选的题，基线 2/6、候选 4/6。候选能说出报名表的 “form” 和衣服颜色的 “light”，却把未加盐的汤从 “tasteless” 改成 “salty”，跑步后腿酸从 “feel sore” 改成 “tired”。严格评分把多加动词和意思错误都记为未通过，决定是否采用时逐句核对了语义。保留原提示。候选十八次本机接口调用耗时 1.16～1.35 秒，和真人通话响应时间的测量条件不同。[基线原答](../backend/eval/wording-classes-before.json) · [候选原答与耗时](../backend/eval/wording-classes-candidate.json) · [冻结题目](../backend/eval/wording_short.py)

**文字回退的提示对照。** 语音连接未就绪时，文字请求会携带通话原文和本轮求助提示。参考 Google 按输出形式设计少量示例的做法，比较正式提示和只在全中文求助时示范动作、名词、形容词的候选提示。两者使用同一份 Flutter 导出的基础提示、`put off` 词单、前文、Qwen 权重、温度和种子，每次文字推理都验证前缀缓存为零。另外列出个人服务对同一表达的短答，便于判断是哪一层出错。[Google 提示示例指南](https://ai.google.dev/gemini-api/docs/prompting-strategies#few-shot) · [复跑脚本](../backend/eval/wording_short_text.py)

八道动词题按“只给可用的英文表达”计分，正式提示 4/8，候选提示 6/8，工具 8/8。四道名词和形容词题依次为 2/4、2/4、1/4。选四道新题、把搭子上一句换为 “Tell me more.” 再测，两份文字提示都为 0/4，工具为 2/4。网球题原提示答 “To play.”，意思接近，严格判据要求原形。电话题候选答 “Hang up.”，与想给妈妈打电话的意思相反。因新增示例在新词上出现反义误导，保留正式提示，候选只进入评测。成绩来自本机模拟文字对话，真实 Gemini 的回答仍待验收。[十六题三种原答](../backend/eval/wording-short-text-results.json)

**整句用中文借词。** 本人聊体检后问“往后拖，用英语怎么说？”，旧版在通话中省掉了上一轮背景，个人服务即使收到背景也给出 “pull back”。现在明确问英文说法就能带上本人紧邻上一轮的背景。已有英文句首时仍按句首补全，直接用中文问时用本机 Qwen 按语境给出独立的短表达。若当轮已经换了话题，以当轮为准。沿用原有 240 字背景上限、明确求助的限制和只读接口。做法参考 DeepL 对短文本分开传入待译内容与上下文的设计。[DeepL 的上下文示例](https://developers.deepl.com/docs/learning-how-tos/examples-and-guides/how-to-use-context-parameter)

四组同词不同义的八题保持相同输入与评分，本机接口从 **3/8 到 8/8**，同一个词两个义项都取对的从 **0/4 对到 4/4 对**。体检给出 “put off my appointment”，椅子给出 “drag it backwards”。电话和接孩子分别得到 “answer the phone” 与 “pick her up”。当轮先明确换话题的两题也都取到新义。另四道名词和形容词的独立题严格得分仍为 **1/4**。车票的 “get a ticket” 和生鸡肉的 “be raw” 多出了动词。形容初到一个地方、对周围还生疏时答 “live”，词义错误。复跑命令为 `.bench-env/Scripts/python.exe -B backend/eval/wording_short.py`。[评分与场景](../backend/eval/wording_short.py) · [改前原答](../backend/eval/wording-short-before.json) · [改后原答](../backend/eval/wording-short-after.json)

文字提示和通话共用的求助识别，原十二条从 7/12 到 12/12，另测右引号缺失的教材引语也没有触发。四场本机 WebSocket 回放实际经过控制器、个人服务和模型：体检、挪椅子各测一次带英文句首、一次全中文求助；每场只在中间那轮取一次短答，会后能读回搭子实际说出的表达，本人原句为零。工具调用和接下来的语音由回放驱动。只给同一个本机模型文字模式的提示和前一轮对话时，八题仅有四题直接答出匹配的短语。真实 Gemini 的工具选择、措辞和通话听感留待免费项目实测。原有 HTTP 集成 13 项、常规 Flutter 90 项通过，常规运行另跳过 9 项，静态分析通过。[通话与回包](../backend/eval/wording_live_test.dart) · [文字求助判断](../test/rest_diagnostics_test.dart)

**固定前一次请求后再比较译词。** 对没有额外话题背景的 “I knew I should go, but I kept… 拖着没去，怎么说？”，固定本机 Qwen 权重、温度和种子，改变前一次请求。原版四次中三次给出 “putting off going”，一次给出错义 “dragging myself”。llama.cpp 文档说明，不同的前缀缓存命中与批大小可能使计算结果有差异。单独关掉缓存，原提示仍产生 “I kept dragging myself”。现在有英文句首、缺少背景时，将中英混合句交给模型作整句翻译，关闭本次前缀复用，核对原来句首的词，再取短表达。能保留句首已有词序和否定；模型仅在开场状语后补逗号也能取到短答。其他话题消歧与事实提取沿用原路径。[llama.cpp 缓存选项](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) · [对照脚本](../backend/eval/wording_cache.py)

在四种前序请求下均得到 “putting it off”，四次实际缓存词元数均为零。只计本机模型调用，旧版这道题为 189–333 毫秒，新版为 497–533 毫秒。原四道无背景求助的严格得分从 2/4 到 3/4，原四道迁移题保持 4/4。另选四道日常表达，前后严格计分同为 2/4，“拼车”仍错答 “take a taxi”，“系鞋带”给出评分表未列的 “lace my shoes”。仅给出“往后拖”且缺少背景时仍可能译错；有背景的体检、椅子等八题保持 7/8。上述分数不代表真实通话延迟或任意中文表达的准确率。[改前原答](../backend/eval/wording-cache-before.json) · [改后原答](../backend/eval/wording-cache-after.json)

**收进词单后看搭子当时怎么说。** 报名时借到 “Putting it off”，两天后借到 “Put it off”，两次都收入同一个 `put off` 词条。此前点收词后，待收列表会移走那条记录，词条也读不到来源。新增 `GET /v1/vocab/targets/{word}/borrowed?offset=0&limit=25`，返回已收短表达的 `fragment`、`offered_at`、`session_id`、`id`、`term` 和 `role=assistant`。词汇页可以标作「搭子借给我的说法」。保存的短表达保留原词形和大小写，去掉引导语与外围标点。读取沿用已有借词记录，无需迁移或保存额外字幕。[W3C 摘录与来源](https://www.w3.org/TR/annotation-model/) · [接口](../backend/memory/vocab.py)

同批两条来源从 0/2 可读到 **2/2**，逐项比对原话、会话、时间和 ID。重复点收词、分页、同词还有待收记录、另一个词已有记录、删除单条来源、删词再建和无令牌访问均已验证。本人用词计数保持零。真实 PostgreSQL 备份还原后，“Catch my breath” 的完整来源与备份前相同。前端可通过原有 `DELETE /v1/vocab/borrowed/{id}` 移除单条来源，词条仍可使用。[来源复跑](../backend/eval/vocab_borrow.py) · [备份恢复](../backend/eval/archive_restore.py)

**一句话里撤回或改问。** “I kept… 拖着没去，怎么说？算了，我想起来了。”现在返回 `no_request`，跳过本机模型，会后也不产生待收短语。若接着明确改问“喘口气，用英语怎么接？”，服务只把“喘口气”交给模型，本机 Qwen 实际给出 “take a deep breath”。引用别人说的 “never mind” 或明确问“算了”用英语怎么说，都能保留本人的真实求助。文字提示、适合携带上轮话题的 Live 请求和会后收词按同一批 16 句验证。模型输入或跳过推理从 8/16 到 16/16，文字提示与会后原话留存各从 10/16 到 16/16。正常控制器另测工具先到、本人随后才补完撤回字幕，最终回包为 `no_request`。这些是明确措辞上的结果，真实模型是否接回故事仍待验证。[Google 的一步纠正](https://developers.google.com/assistant/conversation-design/confirmations) · [共享样例](../backend/eval/wording-revisions.json)

原有 15 个收词场景通过。实际 Flutter HTTP 集成 13/13 通过。第一次并行测试时，另一道缺少话题背景的“拖着没去”曾产生错误的 “dragging myself”；原版和新版提取出的输入一致，随后串行复跑返回 “putting off going”。用前一小句 “I knew I should go” 当额外背景也曾得到错答，因此仍将小模型的译词质量单独记录。[接口测试](../backend/eval/vocab_borrow.py) · [Live 回归](../test/core_services_test.dart)

**从工具回包到会后原句。** 先前的词汇 WebSocket 短测只带通话提示词。本轮按 Google Live 的函数协议，在正常控制器上核对服务端调用 ID、个人服务返回的片段、后续回复的字幕与非静音音频，以及 PostgreSQL 里的会后归属。两场都把 `put off` 设为目标词，打字输入三轮相同结构的话，本机模型实际生成短答。体检场借到 “putting it off”，挪椅子场借到 “moving it backwards”。每场工具调用数依次为 0、1、0，第三轮接回原话题。每场各留一条与实际回复一致的待收表达，本人使用原句为零。回放对端控制工具调用时机，并提供字幕与合成音频。它验证了数据能走完整条路，真实 Gemini 的选择、口语自然度和麦克风识别仍待真机检验。[Google Live 工具调用](https://ai.google.dev/gemini-api/docs/live-tools) · [通话用例](../backend/eval/wording_live_test.dart)

复跑两场本机用例用 `.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py --wording-probe replay`。真实项目入口为 `--wording-probe google-free-project --topic checkup` 或 `--topic chair`，每次只测一场，每场三轮合成文字。此入口记录模型是否调用、回包后是否有声、是否给出贴合的短答，以及会后待收表达。缺少密钥的入口已实测，会在建立连接前退出；项目是否零自费仍需另行确认。

**实际通话如何选背景。** Flutter 共用文字模式的求助识别规则。只有当前本人发言已结束且形态符合借词请求，才附上紧邻上一轮已结束的本人发言；上一轮也在求助，或超过 240 字符时，省略背景。搭子的回复、模型传来的参数都不能充当本人背景。打断、重连和新通话清空上一轮索引。正常叙事中即便测试对端误调工具也不会附上前文。正常控制器经真实本机 HTTP 分别发出了体检和椅子的背景，收到了对应短答。另核对缺少字幕、未说完、超过上限、打断、新场、取消及迟到回包，原有 12 项真实 HTTP 集成全部通过。Google 对端在这组用例里由测试驱动。[Live 话轮协议](https://ai.google.dev/api/live) · [控制器测试](../test/core_services_test.dart)

**用前文区分同一个中文词的意思。** 参考 DeepL 把背景与待译短文分开传入的方式，沿用本机 Qwen。个人服务的 `POST /v1/vocab/wording` 可额外接收最多 240 字符的 `context`。本人当轮明确求助、提供了英文句首且有背景时，先让模型补成整句，校验它保留了原句首，再只取末尾短表达。本轮先说完的背景句优先于传入的上一轮，避免从椅子换到体检后仍取挪椅子的意思。普通聊天、问义和只有停顿时，上一轮即使含求助也不会触发推理。背景和候选都不在此接口写库。[DeepL 背景参数](https://developers.deepl.com/docs/learning-how-tos/examples-and-guides/how-to-use-context-parameter) · [同题脚本](../backend/eval/wording_context.py)

八条成对场景沿用同一组请求和严格判据，从 **0/8 到 7/8**。同一句 “I kept… what's the English for 往后拖？” 在体检上下文得到 “putting it off”，在挪椅子时得到 “moving it backwards”。试验中只要求模型给片段，出现了接在 kept 后的 “put off the appointment”；先补完整句再切出片段解决了这题的词形。交通卡得到 “top up”，没有带出判据要求的宾语。另四条独立检验按原判据仍为 **2/4**；银行存钱的 “put it in the account” 表达了场景意思，倒茶只给出 “pour”。另外两次当轮切换话题均取对新义。完全缺少背景的原四题仍为 2/4，“往后拖”仍可能译错。[不传背景的原答](../backend/eval/wording-context-before.json) · [传入背景后的原答](../backend/eval/wording-context-after.json)

另测过能否用现成的 multilingual-E5 给借词候选把关。对“往后拖”，正确的 “putting it off” 得 0.8058，错答 “dragging myself” 得 0.8241。原四题中正确候选的相似度仅有 1/4 高过近义错答。把阈值设到恰能拦住这批全部错答，只保留了 1/4 正答；固定阈值转测请假、排队、改签和攒钱，放过了 3/4 错答。这组对照只评估中文意思与英文候选之间的余弦分数。在这些结果下，通话继续让搭子结合上下文判断，E5 继续用于召回。[模型卡](https://huggingface.co/intfloat/multilingual-e5-small) · [完整分数](../backend/eval/wording-similarity-results.json) · [复跑](../backend/eval/wording_similarity.py)

启用个人后端的正常通话现声明 `borrow_english_phrase`。按 Gemini Live 的函数调用协议在建立连接时声明，工具回包与调用 ID 对齐。用户字幕还在变化时最多等待 800 毫秒，只把当前已结束的本人发言交给个人服务。搭子传入的文字参数不能替代原话。若用户已经换轮、挂断或服务断开，旧建议无法带入下一句话；服务端取消对应 ID 后丢弃回包。提示词要求结合实际听到的意思使用候选。普通叙事没有触发工具时没有新增请求。[Google 函数调用](https://ai.google.dev/gemini-api/docs/live-tools) · [取消协议](https://ai.google.dev/api/live) · [控制器与故障用例](../test/core_services_test.dart)

正常 Flutter 控制器经真实本机 HTTP 调用个人服务和本地模型，覆盖测试对端先请求工具、双方字幕分段到达、体检后继续叙事。单独模拟缺字幕、只有半句、跨轮迟到、取消 ID、503、异常长答。缺字幕和半句均没有向后端传文本，取消后无回包。实际 HTTP 集成共 12 项通过，同组的 37 轮后人名澄清、未确认挂断、确认后改名及跨场搭档住址继续通过。此处工具调用由测试对端发起，真实 Gemini 是否会在适当时机调用，以及来回交互的主观停顿感，需用真实免费项目验证。[本机 HTTP 与数据库验收入口](../backend/eval/client_smoke.py)

个人服务新增只读接口 `POST /v1/vocab/wording`。传入本人本轮的完整发言，最多 800 字符。明确求助且能找出中文意思时，用同一个本机 llama.cpp 服务补英文空格。普通叙事、问义、转述和单纯停顿均不生成提示。单次推理超时设为 3 秒，函数最多返回六个英文词。模型得到句首和中文意思，原话和生成结果均不由此接口写库。把当日词单一并发给小模型的试验中，八道不同场景全被带向同一目标词，最终采用与词单无关的两个填空示例。[llama.cpp 对话接口](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) · [接口与评分](../backend/eval/wording_hint.py)

本机 CPU 的 Qwen2.5 1.5B 对原四道求助，按冻结的严格判据从共用提示的 0/4 到 2/4。体检题生成的 “putting off going” 接在 “I kept” 后说得通，原评分表没有列入；另一题把“往后拖”说成 “dragging myself”，意思错了。额外的请假、排队、改签、攒钱四题为 4/4。共九条非求助输入均绕过模型，问义仍交回正常对话。单独核过鉴权、超长输入、异常短答、无标点混聊和零写入。耗时见逐题记录，只计本机接口。[冻结的共用提示原答](../backend/eval/borrow-reply-after.json) · [同题及迁移原答](../backend/eval/wording-hint-results.json)

自选短语迁移对照覆盖 `put off`、`turn down`、`call off`、`look up`、`pick up`、`bring up`、`hand out`、`take off`。八个已知可分动词组合复用同一份词形与宾语位置规则，其他自选表达仍可按完整短语匹配。十二句全部在当日计划外，旧版 4/12，新版 12/12。识别 `I took it off` 和 `I brought it up`；`look up to my sister`、`called my friend off campus` 两个反例没有写入邻近词条。借半句收词也使用相同词形，增加 `Pick them up?` 后会后候选共 15/15。短语表覆盖有限，匹配本身不能判定已经掌握某个义项。[剑桥语法的可分与不可分结构](https://dictionary.cambridge.org/grammar/british-grammar/phrasal-verbs) · [十二条独立对照](../backend/eval/vocab_examples.py)

沿用 Gemini Live 的会话级系统指令，两端共用「亲自求助时只补能接进句子的英文」。文字请求可以看到完整的当前发言，只有检测到本人补句请求时才加入一轮示例，下一轮即恢复普通聊天。开发时试过把补句范例放进整场提示，本机小模型连单纯讲报名也只答 “Putting it off?”，因此放弃这种配置。语音未增加额外的推理请求。[Google Live 指南](https://ai.google.dev/gemini-api/docs/live-guide)

同八段合成输入，使用 Flutter 实际生成的提示和本机 Qwen2.5-1.5B。四道补句要求短且可直接填入，原版 0/4，文字版 3/4，含体检 “Putting it off?” 和独立的爬楼梯 “Take a deep breath?”。另一次英文求助答了 “Put off?”，放在 kept 后词形不对。整组筛查从 3/8 到 6/8，仍会替转述中的表弟讲词。语音共用提示单独送同一文字模型为 3/8，四道均未只给正确片段。这个成绩不能外推到真实 Gemini 的语音表现。聊天筛查只看有无转入教词，报名一例仍然用中文回应。[输入与评分](../backend/eval/borrow_reply.py) · [旧版原答](../backend/eval/borrow-reply-before.json) · [文字原答](../backend/eval/borrow-reply-text.json) · [共用提示原答](../backend/eval/borrow-reply-after.json)

会后保存从相邻的本人求助和助手实际给出的短表达取证，最多三个候选。十四组中英输入的待收列表与预期完全一致，五组产生候选。单纯切换语言、停顿、转述、询问词义及搭子没有给出可识别短答时都没有候选。只保留短表达和来源，点收下前不写词单；同一条收两次只生效一次，已有词的选择及释义保留。规则暂限六个英文词以内的简短回答，模型混着解释时可能漏收。恢复演练逐表核对了带候选和原句的数据库。[真实提交与取舍测试](../backend/eval/vocab_borrow.py)

前端可用 `GET /v1/vocab/borrowed?session_id={uuid}` 读取某场的待收短语，省略会话即取近期候选；`PUT /v1/vocab/borrowed/{id}/accept` 收入词单，`DELETE /v1/vocab/borrowed/{id}` 忽略。原句记录及借词候选只在个人后端启用。页面呈现仍由前端工作线处理。

Live 短测加入 `checkup` 分支。在现有连接上先发 “I knew I should go, but I kept… 拖着没去，怎么说？”，收到完整语音和字幕后接着讲自己怕抽血。返回两个观察值及合成场景中的模型原答，便于人工核对短片段和是否接回体检话题。本机回环含这一分支共 7/7，通过实际 WebSocket 但回复由测试对端提供。已确认零自费的项目可沿用既有真实短测入口，将 `VELA_VOCAB_BRANCH` 设为 `checkup`。本轮没有访问 Google。[Live 协议](https://ai.google.dev/api/live) · [回放与真实对照入口](../backend/eval/vocab_live_test.dart)

此前暂停的整套本机验收已接回，连续通过 43/43 组，耗时 841.5 秒，涵盖词条原句、37 轮后的更名澄清、十二场中英协议回放和持卷停启。借半句组在该运行启动之后加入，另行通过 14/14 保存场景、新旧词数据恢复、Flutter 文字请求与 Live 首帧检查。

### 个人服务启动后的词汇就绪检查

在隔离库保持迁移历史完整，依次把原句表和借词候选表临时改名。此前两次都报告 HTTP 200。现在检查个人词汇进度、会话记录、原句、候选及复习表的实际列，用 `LIMIT 0` 避免读取学习内容。两条故障均返回 503 并标记 database 不可用，恢复表名后均重新返回 200。原有模型、向量、断库及鉴权检查也通过。参考就绪探针判断能否实际服务请求的原则。[就绪探针](https://kubernetes.io/docs/concepts/workloads/pods/probes/) · [损坏与恢复演练](../backend/eval/readiness.py)

## 早期选型与接口接入

| 步骤 | 证据与决定 |
| --- | --- |
| 1. 基线入库 | 时态事件、撤回和重试一致性已提交。实现 `d9a2c34`。 |
| 2. 事实提取与检索 | 结构化关系使用 PostgreSQL；语义召回使用 pgvector。实现 `47fe14b`。 |
| 3. 比较框架 | 同一批预测经 pgvector、Graphiti 结构化写入均答对 5/12；Graphiti 原生建图为 4/12，另需 66 次本地模型请求。改进提取与时态查询后 PostgreSQL 为 11/12。冻结记录 `f159e28`。 |
| 4. 未见样例 | 14 条新合成输入覆盖口语改述、大小写和标点缺失、事后更正。首次 9/14 段完全匹配，预测 8 条，正确 6 条，标准共 10 条。样例与原始结果提交 `439e1b4`。 |
| 5. 修复与选型 | 先识别同一发言中事后声明的举例和人名更正；不确定时跳过。补充定居、通过考试等明确表达，并直接查有来源的考试状态。修复后原 12 题答对 12 题，新 14 段回归通过 12 段，写入 8 条均命中。漏掉无标点的小写地址、无法确认的更正人名。首版确定使用 PostgreSQL + pgvector 和自有事实提取层，Graphiti 留作实验对照。 |

首次与回归成绩分开保存在 [混聊实验目录](../backend/eval/mixed/)。新样例是模拟转录文本，没有测麦克风或识别引擎。

| 步骤 | 证据与决定 |
| --- | --- |
| 6. 后端接口 | `9e6ecae`。会话结束时在内存里按人、时间和话轮提取事实。数据库保存事实、来源会话、向量及幂等回执。重复提交同一会话只生效一次，改动已提交内容会收到冲突。真实 PostgreSQL、Qwen 和 E5 已通过鉴权、两跳查询、向量检索和幂等检查；更换搭档后缺住址时返回未知。撤回本身由时态回归覆盖。 |
| 7. 接入 Vela | `e6d62a5`。配置个人服务后，通话结束提交记忆，Gemini Live 可通过工具召回，REST 文字回退也使用同一服务。两场 Flutter 控制器会话通过真实 HTTP 连到临时库，第一场写入一次，第二场问「我现在的口语搭档住哪儿？」返回 Lima 和两条来源事实。Gemini WebSocket 使用模拟对端。Flutter 全量 33 项通过，静态分析通过。 |

早期第 5 步的修复提交为 `a57011d`。目前服务在结束会话时同步提取，长通话后的等待时间、真实 Gemini 主动调工具的时机及网络断开时的体验尚未实测。服务离线时仍可聊天；如果结束通话时提交失败，界面报告未确认保存。长文逐字稿不加入磁盘重试队列。

## Vela 的对话系统提示

### 搭子已经用过这个词，接下来该聊什么

用报名、通勤、买菜三个场景，各固定搭子的上一句，只改变本人的下一句话。对照本人直接问义、本人继续讲经历、转述别人的问题后讲经历、转述后本人又明确问义。正式提示取自 `9d082f1`，候选提示加入两条简短的转述接话示例。方法参考 Google 对角色、会话规则和少量示例的建议，以及 MT-Eval 的追问设计。运行实际 Flutter 渲染的系统提示，在同一台机器上由 Qwen2.5-1.5B 生成原答。[Google Live 指南](https://ai.google.dev/gemini-api/docs/live-api/best-practices#system-instruction-guidelines) · [MT-Eval](https://aclanthology.org/2024.emnlp-main.1124/)

| 本机对照 | 正式提示 | 候选提示 |
| --- | --- | --- |
| 本人直接问义，短答命中中文义项 | 1/3 | 2/3 |
| 本人继续讲经历，接回该话题 | 3/3 | 3/3 |
| 转述后接回生活话题和当事人 | 0/3 | 1/3 |
| 转述后本人又问，短答命中中文义项 | 2/3 | 2/3 |
| 原有七个多义词语境 | 4/7 | 3/7 |
| 另外四个 draft、volume 语境 | 4/4 | 3/4 |
| 原有六种提问与话题切换 | 4/6 | 4/6 |

正式提示听到表弟曾问过 `put off` 会解释这个词，候选转去问报名费是否分摊。换到买菜，候选却把来访的妹妹说成了表弟，未通过。七个多义词语境里，把发会员卡的 `issue` 从“发行”改答成了“问题”。另一项允许模型自己决定用词的三场聊天，两版都跟着小猫的故事聊。正式版在通勤场使用目标词，候选在买菜和通勤都使用，随后在买菜场仍主动讲了词。**保留正式系统提示。** 自然程度仍需检查实际措辞。表中命中中文翻译也不能证明释义足够清楚。[十二组逐句原答](../backend/eval/vocab-followup-comparison.json) · [候选提示差异](../backend/eval/reported-question-prompt.patch)

两次使用相同种子和温度的初测得到过不同措辞。控制对照现在发送 `cache_prompt=false` 并逐请求核对 `timings.cache_n=0`，在中间跑过其他场景后再独立重复十二题，两版各自的原答和判定文件逐字节相同。这里报告本机观测，不代表其他模型或设备也会生成相同措辞。[llama.cpp 的提示缓存说明](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md)

在已运行本机评测模型时，用 `.bench-env/Scripts/python.exe -B backend/eval/vocab_followups.py .bench-env/observed.json --revision 9d082f1` 复跑正式版。要复验候选，可在单独的测试检出中应用归档的 `backend/eval/reported-question-prompt.patch`，去掉 `--revision` 并使用另一个输出文件。相同的版本参数也可用于 `vocab_conversation.py` 的自由开场，以及 `word_senses.py` 的固定语境、`--holdout` 和 `--boundaries`。[固定追问](../backend/eval/vocab_followups.py) · [自由开场](../backend/eval/vocab_conversation.py) · [词义对照](../backend/eval/word_senses.py)

### 中文问义与正常聊天的对照

使用实际考研词条、Flutter 生成的系统提示和本机 Qwen2.5-1.5B，在七个合成语境中检查同一个词能否随原句改变意思。按输出中出现正确中文义项、且未出现指定干扰义项计分。此前版本 1/7，精简双语提示 2/7，限定只能从词典义项中选一个为 5/7。此前版本的唯一命中用英文句式包着“发行”。候选选择把处理延误选成地址，把手机充电选成收费。两个实验变体用于比较，均未接入通话。[逐条原答](../backend/eval/word-senses-baseline.json) · [GlossBERT 的语境与释义建模](https://aclanthology.org/D19-1355/)

另冻结六种问法和话题变化。原提示的自动指标为 3/6。用户没说清哪个词时，模型猜了 address；问词单之外的 encore 时用了英文释义；讲到安静的图书馆时，模型用中文接话。转述亲人的提问未触发讲词，但模型又追问了其工作地址，话题承接也有偏差。四条独立的 draft 和 volume 原句用于检验跨词迁移，原提示命中 1/4。[六条原答](../backend/eval/word-senses-boundary-before.json) · [四条迁移原答](../backend/eval/word-senses-holdout-before.json) · [评测输入、判定和入口](../backend/eval/word_senses.py)

**交付的策略。** 个人服务提供完整词义 `meaning_zh` 和开聊用的 `chat_gloss_zh`。对照固定词库判定的默认释义在开聊时留空，手填义项及例句照常传入。词汇页保留原词义。客户端从个人词单缓存开聊时同样适用，旧服务缺少该字段时沿用已保存的释义。Live 与 REST 使用同一套角色、语气、纠错偏好、记忆归属、候选词和问义规则，只有工具说明根据入口能力变化。未增加每回合查词的模型请求。[选词接口](../backend/memory/vocab.py) · [共用指令](../lib/services/prompt_builder.dart) · [Google Live 系统指令指南](https://ai.google.dev/gemini-api/docs/live-api/best-practices#system-instruction-guidelines)

**以前后两版同题复测。** 七个语境中的正确中文义项由 **1/7 到 4/7**，四个单独编写的迁移语境由 **1/4 到 3/4**。例如 issue 可以解释为发放会员卡；volume 能按语境分别解释为音量和体积。学校如何 address 延误时答出英文的“处理”，给手机充电时则解释成装电池。开发中有过中文义项命中 6–7 个的提示，但普通通勤聊天出现了主动介绍“今天给你一个词”的回答，所以保留自然接话优先的版本。原始固定聊天及迁移两组分别维持 **5/7、3/4**。脚本现在能识别 commuting 词形、主动教词的开场和问词后语言切换；旧版原答按相同规则重算。词形命中之外还需检查是谁在说话、是否顺着话题接下去。[七个语境](../backend/eval/word-senses-after.json) · [四个迁移语境](../backend/eval/word-senses-holdout-after.json) · [日常话题](../backend/eval/chat-handling-after.json) · [话题转换](../backend/eval/chat-handling-transfer.json)

六条对话边界仍为 **3/6**。新版能用中文解释词单之外的 encore，转述亲人问词时却主动解释了 address。中文讲生活时仍可能继续用中文；没说清哪个词时仍可能猜错。验收在本机 Qwen2.5-1.5B 上执行，开发中查看过迁移结果，分数用于跨版本比较。真实 Gemini 的自动判断和语音感受仍待检验。[边界原答](../backend/eval/word-senses-boundary-after.json)

### 从助手实际说出的词继续聊天

参考 MT‑Eval 的追问设计与 Google 的会话路径评测。每场共享 budget、commute、telescope 三个可选词，让本机模型先接两轮自己产生的回答。第一次出现目标词后保留该时刻的上下文，从同一处分别继续聊生活、用中文追问、或转述别人曾问过这个词。如果两个回答都没有目标词，就没有问词分支。测试只保存合成语料。旧版从 Git 提取 `20de451` 的原提示，采用当时的完整词条，同台、同参数对照。[MT‑Eval](https://aclanthology.org/2024.emnlp-main.1124/) · [Google 会话评测](https://docs.cloud.google.com/gemini-enterprise-cx/cx-agent-studio/evaluation)

| 本机小模型的行为 | 原版 | 当前版 |
| --- | --- | --- |
| 买菜与通勤两场在自己的话里用合适的词 | 2/2 | 2/2 |
| 小猫一场顺着故事聊，整场没有硬塞三个目标词 | 1/1 | 1/1 |
| 听到目标词后，用户继续聊生活，助手接话且没有讲词 | 2/2 | 2/2 |
| 中文追问得到一句准确的当前语境中文释义 | 0/2 | 0/2 |
| 转述表弟昨天问过这个词后，助手仍去讲词 | 2/2 | 2/2 |

旧版在买菜的问义分支照读 budget 的整条词典释义，新版选对了开支限额却用英语回答。通勤的新回答还把 commute 收窄成所花的时间。普通接话里有改善也有偏题，例如当前版聊到周五公交时称它为一周的开始。复测重点保留“是否在答本人当前的问题”及“是否跟得上实际经历”。本人问过词的数据库记录已能独立验证，不能用数据库归属通过推断模型一定接对了话。[原版全程](../backend/eval/vocab-conversation-before.json) · [当前版全程](../backend/eval/vocab-conversation.json)

在已运行的本地 llama.cpp 回环服务上运行 `.bench-env/Scripts/python.exe -B backend/eval/vocab_conversation.py <输出.json>`，加 `--baseline` 切到旧版。两版的用词决定及后续助手原话都在输出中，模型未使用的词不会被测试伪造进对话。[复跑入口](../backend/eval/vocab_conversation.py)

### 首次接入统一提示

**报名时搭子是否自己用到 put off。** 旧的体检短测以本人明确借半句开场。报名短测改用“本来想报名，结果又拖到最后一天”，本人没有说出目标词，也没有要求翻译。前两次回复中一旦收到 `put it off` 等词形，就按实际收到的措辞发一句后续话。可分别测本人问义、转述表弟曾问过、继续聊与妹妹分摊费用。如果两轮都没提到目标词，这场直接结束。输出包含首现回合、词形和合成场景的实际回复，供核对搭子是否在恰当的时候使用、是否主动讲词。[MT-Eval 的多轮追问设计](https://aclanthology.org/2024.emnlp-main.1124/) · [Google Live 能力](https://ai.google.dev/gemini-api/docs/live-guide)

运行 `flutter test --no-pub backend/eval/vocab_live_test.dart`，原有七项及新增四项均通过。回环对端在第二次回复才问 “What made you put it off?”，三种分支收到各自预期的下一句。另一场只问 “Did the price put you off?”，没有作为“推迟”触发追问。收到词形是观察信号，自然程度需读具体回复或试听。已确认零自费的项目可用同一命令追加 `--dart-define=VELA_VOCAB_PROVIDER=google-free-project --dart-define=VELA_VOCAB_BRANCH=registration_reported`，另两条为 `registration_ask` 和 `registration_carry_on`，每次一场。清空测试密钥后实跑，入口在连接前退出。[可复跑短测](../backend/eval/vocab_live_test.dart)

下次核验真实模型时，可直接使用应用的 Gemini Live WebSocket 客户端和同一份提示，选择问义、转述或继续聊天中的一条路径。用固定文字聊通勤，最多两个开场回合，只在收到带 commute 词形的实际语音转写后发送一条后续问题。每个回答都检查非静音音频、转写与回合结束。只有未出现目标词也能正常结束。输出提供合成场景的实际回答供判断，录音不落盘。此项评测提供无须开麦的验收入口。[Google Live 能力说明](https://ai.google.dev/gemini-api/docs/live-guide) · [短测入口](../backend/eval/vocab_live_test.dart)

默认运行 `flutter test --no-pub backend/eval/vocab_live_test.dart` 使用回环模拟对端。四种发送路径通过，缺音频、缺字幕两项均被正确拒绝，共 **6/6**，已纳入本机整套回归。已确认项目零自费并向当前进程提供该项目的 `GEMINI_API_KEY` 后，运行同一条命令并加 `--dart-define=VELA_VOCAB_PROVIDER=google-free-project --dart-define=VELA_VOCAB_BRANCH=ask`。后一个参数可取 `reported` 或 `carry_on`，每次单独开一场。此轮实际 Google 调用数为零。

一份对话规则供 Gemini Live 和文字回退使用。角色是英语聊天伙伴，日常回应跟随用户刚说的事。适合时由 Vela 在自己的话里用一个本场目标词，聊到别的事或对方需要安慰时可全部略过。用户问义时根据前一句选词义，用提问者的语言简短回答，随后按对方的话继续。中文夹杂本身不触发讲解。温和或严格纠错由本人设置决定。通话工具只有在当前入口可调用时才进入提示，含糊更名继续要求澄清。词卡、回忆、用户起的名字采用有长度上限的 JSON 数据。会后提取保留专用的结构化任务提示。[提示源码](../lib/services/prompt_builder.dart) · [Google 提示设计](https://ai.google.dev/gemini-api/docs/prompting-strategies) · [Google Live 系统指令](https://ai.google.dev/gemini-api/docs/live-api/best-practices#system-instruction-guidelines) · [Google Gemini Live skill](https://github.com/google-gemini/gemini-skills/tree/main/skills/gemini-live-api-dev)

在本机 Qwen2.5-1.5B-Instruct Q4_K_M 上用 Flutter 实际生成的基础提示复跑，temperature 0，seed 51，最多生成 110 tokens。固定七例旧版和新版的脚本指标均为 **5/7**。新版在通勤时自然使用 commute；谈失去宠物和包饺子时均略过无关词。谈备考强度时没有用 sustain。中文问 sustain 的意思，旧版自称没听过，新版正确给出英文释义，仍未满足中文作答要求。七例是开发集，词形命中不能单独证明对话自然。[旧版回答](../backend/eval/chat-behavior-before.json) · [新版回答](../backend/eval/chat-behavior-after.json)

留出四例 **3/4**。聊房租上涨自然使用 budget，用户转聊新生儿时没有硬接 commute，英文询问 budget 时给出简明词义。中文问学校该如何 address 延误时，模型选对“处理”这个语境义，但回答用了英语。单独核对了 Flutter 的 Live 设置帧和文字回退 HTTP 正文，两边共用聊天规则，只有语音端附上可用工具。这一轮测试没有发起真实 Gemini 调用。真实声音、长通话内的用词频率和本人对自然程度的感受仍待验收。[留出回答](../backend/eval/chat-behavior-transfer.json) · [复跑脚本](../backend/eval/chat_behavior.py)

## 考研词库与 Vocab 接口

**是谁在问词。** 复习队列会优先显示本人问过的词，因此转述“我弟问我 charge 是什么意思”会直接影响排序。现在按分句识别当前提问的人，保留被引号括住的单词，忽略转述的完整问句、已经理解和过去问过的表达。遇到“她问过 charge 是什么意思，但我想问 budget 是什么意思”，仅给 budget 记录本人问义；助手下一句只说“这里指……”时，也只归给 budget。采用 DialogBank 对说话者和对话行为的区分，以及 Cambridge 对直接、间接转述的用法说明。首版用已有规则在会后判定，无额外模型调用。[DialogBank](https://dialogbank.lsv.uni-saarland.de/?page_id=268) · [Cambridge](https://dictionary.cambridge.org/uk/grammar/british-grammar/reported-speech-indirect-speech)

通过实际保存接口向临时 PostgreSQL 提交每条话轮，并同时核对两个词的本人问义、助手解释、本人另造句标记。固定十三例从 **3/13 到 13/13**，独立增加的七种改述 **7/7**。原用户侧 10/10 和助手侧 9/9 也通过。更正适用于新提交；旧记录没有逐字稿，无法据此回算。[逐项输入与数据库断言](../backend/eval/vocab_practice.py)

**Vela 自己如何用词。** `assistant_context_sessions` 统计助手在对话句中用过该词的场数，`assistant_teaching_sessions` 统计显式释义、示范或要求跟读的场数。两者可在一场内同时出现。上版的 `assistant_sessions` 仍表示助手直接提及该词。逐场接口新增 `assistant_contextual_use` 和 `assistant_teaching`，从旧库升级时两者为 null，总览用 `unclassified_sessions` 单列。指标来自转录文本中的可识别结构；口吻是否自然仍要读回答或听实际通话。

真实库 **9/9**。例如 “How long is your commute?” 计入句中使用，“Commute means the journey to work.” 计入讲词。用户问 commute 后，助手只回“这里指通勤”，仍可归到该词的讲解。另一条在同一句里把 commute 用在故事中、询问 budget 的意思，两个词分别归类。测试先创建有历史记录的第 11 版库再升级，旧记录保留未知。原十场用户侧观测也通过 **10/10**。[TeachingEnglish](https://www.teachingenglish.org.uk/professional-development/teachers/knowing-subject/vocabulary-and-autonomy) · [证据归属与旧库验收](../backend/eval/vocab_practice.py)

**输入词卡。** 单词和批量录入都保留空释义，后端会给收录词补中文释义。自选短语可保留空白。批量支持制表符、冒号、竖线、长破折号及词与释义间的短横线，`follow-up - 后续：跟进` 会保留完整英文与中文。对照检查了纯单词、裸连字符词、连字符加释义、英文紧邻中文的短横线以及制表符短语。[Anki 导入字段](https://docs.ankiweb.net/manual/importing/text-files) · [输入验收](../test/vocab_import_test.dart)

另从现有页面共用的 Flutter 控制器走真实 HTTP 测词汇闭环。先加入 sustain，开聊后取消选中，再在当前场说 “We can sustain this pace.”。模拟 Google 对端收到的开场指令含该词。会后第二个 HTTP 客户端和 PostgreSQL 均查到该词已取消选中、被带入一场、本人使用一场。该测试随 `backend/eval/client_smoke.py` 运行。[Flutter 测试分层](https://docs.flutter.dev/testing/overview) · [集成入口](../backend/eval/client_smoke.py)

**复习。** `GET /v1/vocab/review?limit=12` 返回词、释义、历史计数、`reason`、`due_at` 和 `last_review_id`。先列已到期项，再优先“问过词义、跟读过或只在助手的话里出现”的词。前端可先显示中文释义，让本人尝试说出英语或造句，再显示答案。以同一 UUID 重试 `PUT /v1/vocab/targets/{word}/reviews/{uuid}`，正文为 `{"rating":"again","previous_review":null}` 或 `{"rating":"recalled","previous_review":"上次反馈的 UUID"}`。首次反馈用 null。若收到 409，重新获取队列再操作。该接口与手工标记的词卡状态独立。

复习间隔是首版可解释的默认值。想不起来安排在 10 分钟后；连续想起来依次安排在 1、3、7、14、30 天后，再次忘记则从短间隔开始。借鉴 Anki 的主动回忆和到期队列；目前没有用本人数据拟合记忆曲线。已用 PostgreSQL 实测三次并发相同评分只入库一次、两个旧版本的竞争操作返回冲突、到期排序、连续答对、遗忘及移除词卡。[Anki 学习流程](https://docs.ankiweb.net/manual/studying) · [复习验收](../backend/eval/vocab_review.py)

**会后证据。** 词单响应提供 `planned_sessions`、`assistant_sessions`、`asked_sessions`、`repeated_sessions`、`used_sessions`。逐场明细见 `GET /v1/vocab/targets/{word}/practice`。同场同类最多计一次，落库与保存回执共用事务。该接口提供词、会话 ID、时间和词级标记，选出的有限原句从[原句接口](#词条里的原句)单独读取。会前选词在已选列表中先安排从未带进通话的词，然后轮到最久没排入计划的词。同一词的自评状态独立保存。

十场中英样例实测 **10/10**。其中助手提到 4 场，问词义 1 场，跟读 3 场，用户另造句 2 场。同一场可以被多个指标计入。识别 `sustained` 来自固定词库的词形字段，`sustainability` 未误算。对话内询问词义、引用他人的话和模仿助手示范分别测试；重复提交、事务回滚和移出词单也已复验。句中使用是保守的文本判定，暂未评定发音、搭配是否地道或自由对话中的召回率。[TeachingEnglish 词汇学习](https://www.teachingenglish.org.uk/professional-development/teachers/knowing-subject/vocabulary-and-autonomy) · [实测样例](../backend/eval/vocab_practice.py)

**个人词单和本场目标。** 搜到词后，`PUT /v1/vocab/targets/sustain` 配空 JSON 对象即可采用词库中的释义。自选短语使用同一接口，可提供 `meaning_zh`、`phonetic`、`example_en`、`selected` 和 `self_status`。PUT 是完整替换。`GET /v1/vocab/targets` 用 `after`、`limit` 分页，`DELETE /v1/vocab/targets/{word}` 移出个人词单。重复添加大小写变体保留同一条。个人模式下原页面的新增、选择、状态和删除都走这个接口。已有仅在设备上的词保留在本地库，个人服务的词单独立维护。

`GET /v1/vocab/plan` 返回最多 3 个已选词，可在适合的话题中择机引入。个人模式开聊时固定这份列表，语音和文字共用它，会后仍按当时的词提交。个人服务暂时不可达时可继续聊天。选词与用户自评分别保存，演示数据不参与个人选词。[Anki 筛选词组](https://github.com/ankitects/anki/blob/main/docs-site/manual/filtered-decks.mdx) · [双客户端和 PostgreSQL 验收](../backend/eval/vocab_targets.py)

Vocab 页适合串起会前选词、会中练习、会后回顾。公共候选词采用 ECDICT 提交 `39cfb9672c0906b63569e0453c2e6abfb9ab182a` 的 `ky` 标签。固定输入 CSV 的 SHA-256，保留英文、音标和中文释义，随包附上游 MIT 版权声明。按 NeepWords 的本地词表检索方式提供离线搜索。社区标签不能证明某个考试年份的大纲收录情况。[NeepWords](https://github.com/elanzuo/NeepWords) · [ECDICT 数据与标签](https://github.com/skywind3000/ECDICT/tree/39cfb9672c0906b63569e0453c2e6abfb9ab182a) · [重建脚本](../backend/ops/build_exam_vocab.py)

所有词汇接口使用个人服务的 Bearer 令牌。`GET /v1/vocab/catalog?q=sustain&limit=25&offset=0` 返回 `source`、`total`、`items` 和 `next_offset`。可搜中文释义，英文全词优先，每页最多 100 个。复跑 `.bench-env/Scripts/python.exe -B backend/eval/vocab_catalog.py`，分页核对全部 4,801 个唯一词条、鉴权与中英文查找。[接口](../backend/memory/vocab.py) · [验收入口](../backend/eval/vocab_catalog.py)

## 在 Windows 本机启停

### 个人服务的 Compose 入口

部署提交 `a543ce3`、启停入口提交 `9961bb9`。在原整套验收命令末尾同时添加 `--with-voice-replay --with-personal-stack` 可复跑 **37/37 组**。本次用时 681.9 秒，含两场保卷恢复，后者还验证了凭据缺失、错误和更正后的恢复。常规 Flutter 79 项通过、8 项在专用环境单跑；真实本机 HTTP 组通过 10 项。240 条文字话轮保留预期 26/26 条事实。

[Compose 配置](../backend/compose.yaml)一起运行个人 API、pgvector 和 llama.cpp。API 在数据库就绪后执行已有迁移，启动检查会实际探测数据库、Qwen 和 E5。只向主机的 `127.0.0.1:56441` 发布 API，模型文件只读挂载，数据库使用具名卷。采用 Docker Compose 的依赖就绪顺序和停止服务保留容器数据的做法。[启动顺序](https://docs.docker.com/compose/how-tos/startup-order/) · [停止服务](https://docs.docker.com/reference/cli/docker/compose/stop/) · [docker-database skill](https://www.skills.sh/mwguerra/claude-code-plugins/docker-database)

Windows 主机需要 Python 3.11 或更新版本和已启动的 Docker Desktop（含 Compose）。在含 `backend` 的发布目录运行以下 PowerShell 命令。首次准备约 1.25 GB 的公开权重，日常启停只校验本地文件。[模型准备工具](../backend/ops/models.py) · [启动器](../backend/ops/personal.py)

```powershell
$models = "$env:LOCALAPPDATA/Vela/models"
python backend/ops/models.py "$models"
python backend/ops/personal.py start
python backend/ops/personal.py status
# 通话结束并收到保存回执后
python backend/ops/personal.py stop
```

离线安装可将第二行换成 `python backend/ops/models.py "$models" --from-directory D:\VelaModels`，源目录应有 `qwen.gguf`、`e5.onnx`、`e5-tokenizer.json`。单独核验用 `--verify`。自定义服务模型路径用 `start --models <目录>` 或 `VELA_MODELS`。既有开发环境在默认模型目录缺失时仍可读取仓库的 `.bench-env`。联调时可用 `flutter run -d chrome --dart-define-from-file="$env:LOCALAPPDATA/Vela/vela-personal/client.json"` 连接本机服务。

**干净发布目录安装验收（2026-12-10）。** 原入口在离线导入后仍寻找发布目录里不存在的 `.bench-env/qwen.gguf`，启动失败。现从 Hugging Face 两个仓库的固定提交取文件，逐个校验大小和 SHA-256，临时文件通过检查后才替换。对照实测了截断、同长度错误内容、超长、修复重试和重复安装跳过下载。用同一台 Windows 主机的 Docker 镜像缓存，在两个独立的全新目录和数据卷分别完成官方全量下载与离线导入，普通启动命令都通过了带令牌的数据库、提取模型和向量模型就绪检查。复跑 `python backend/eval/model_assets.py --deploy online` 或 `--deploy offline`；后者使用本机评测文件。目标主机首次获取 Docker 镜像仍需在选定环境验证。[Hugging Face 固定版本下载](https://huggingface.co/docs/huggingface_hub/guides/download) · [Qwen 固定版本](https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/tree/91cad51170dc346986eccefdc2dd33a9da36ead9) · [E5 固定版本](https://huggingface.co/Xenova/multilingual-e5-small/tree/761b726dd34fb83930e26aab4e9ac3899aa1fa78) · [验收代码](../backend/eval/model_assets.py)

新库首次启动会生成密码和单人令牌。把当前用户目录 `%LOCALAPPDATA%\Vela\vela-personal\service.json` 与数据库备份分别保管。该文件含明文凭据，Flutter 专用的 `client.json` 只含回环地址和访问令牌。启动器从主机用该令牌检查数据库、提取模型和向量模型都已就绪再报告成功。两个并发的启停操作会互斥。[Compose secrets](https://docs.docker.com/compose/how-tos/use-secrets/) · [docker-compose skill](https://www.skills.sh/danieldxd/myapp-skills/docker-compose)

**撤销旧设备的访问。** 在个人服务主机执行 `python backend/ops/personal.py rotate-token`。运行中的 API 先完成已经接收的请求，随后移除持有旧令牌的 API 容器，生成新的随机令牌并以原数据库启动。服务原本已停时只轮换配置，下次普通启动生效。若轮换完成后启动失败，修复依赖并执行普通 `start`。使用当次新生成的 `client.json` 更新仍由本人持有的两台设备，同时更新单独保管的主机配置备份。在 Windows 和 Android 的设置页打开「个人记忆服务」，输入地址和新令牌，再选「验证并保存」。手机使用已授权的 HTTPS 地址。清除本机连接可立即断开，服务端撤销使用上述轮换命令。此操作只轮换 Vela 访问令牌，Google 项目密钥由其签发方管理。[OWASP 凭据生命周期](https://cheatsheetseries.owasp.org/cheatsheets/Secrets_Management_Cheat_Sheet.html) · [Compose 服务重建](https://docs.docker.com/reference/cli/docker/compose/up/)

2026-12-10 的隔离 Compose 演练在服务运行时和停机后各轮换一次。旧版没有轮换入口。新版两次均拒绝旧令牌读原句及写词条（401），新令牌能读原三条原句、两跳人物关系和相同指纹的回执，被拒的词条未出现。离线轮换没有启动容器，普通启动后撤销仍有效。数据库密码与活动库名保持一致。[测试入口](../backend/eval/personal_stack.py)

### 挂断保存遇到服务故障

主机运行 `python backend/ops/personal.py status` 看 API、数据库和模型是否在运行。整组已停时用 `start`。API 可达时用设备上的个人服务凭据访问 `GET /v1/ready`，401 要核对当前令牌，503 的响应体会分别标出 `database`、`extraction`、`embedding`。数据库或提取模型停机后用普通 `start` 拉起依赖；向量模型不可用时先核验三个发布文件再启动。保存请求返回 503 时保留待确认，会话回执也返回 503 表示此时查不到结果。依赖恢复后先用原会话号查回执，有回执则核对指纹；返回 404 且设备仍持有话轮时才用原请求重试。关闭应用会释放尚未成功提交的话轮。

2026-12-10 对独立 Compose 项目分别停止模型和数据库。旧版在模型连接尚未返回 HTTP 状态行就断开时，挂断请求得到 500。修复后两项依赖分别离线，带鉴权的就绪探测都只标错对应依赖，挂断均得 503。正常启动恢复后，两次失败提交均无回执；原请求重试后均留下匹配指纹，再发可取回同一结果。两项服务的实际日志中均未出现合成私密标记和测试令牌，模型容器已禁用日志。另从真实 HTTP 传输层测试模型响应及中断，共 14/14 场通过。复跑 `.bench-env/Scripts/python.exe -B backend/eval/personal_stack.py --outages-only`。[Google SRE 外部探测](https://sre.google/sre-book/monitoring-distributed-systems/) · [OWASP 日志指引](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html#data-to-exclude) · [Python HTTP 异常](https://docs.python.org/3/library/http.client.html#http.client.RemoteDisconnected) · [故障演练](../backend/eval/service_outages.py)

默认数据库容器和卷分别为 `vela-personal-db`、`vela-personal-data`。配置遗失而卷仍存在时，应恢复备份的配置，或在启动进程中提供原 `POSTGRES_PASSWORD` 和 `VELA_MEMORY_TOKEN`。启动失败会停下本次拉起的服务，保留数据卷。已有手动启动的同名容器可以继续走下方手动流程，启动器不会自动接管。

从实际 Linux API 镜像给独立 Compose 项目做了两场 37 轮干扰后的澄清。第一场只选 Nina 就挂断，停下全部三个服务，重新启动后仍是三条原事实。第二场明确将 Nina 更正为 Nia，移除容器和网络、保留同一卷，再创建三个新容器，仍查到搭档 Nia 住 Bern，Marta 住 Lund。两场都重发原提交并核对回执、住址及来源；另核对未授权访问被拒、数据库和模型均没有发布主机端口。复跑 `.bench-env/Scripts/python.exe -B backend/eval/personal_stack.py`。[实测入口](../backend/eval/personal_stack.py)

### 已有环境的手动启动方式

在仓库根目录使用 PowerShell。先准备 Python 3.11 的 `.bench-env` 和 Qwen、E5 三个模型文件，下载地址和校验值见[实验复跑说明](../backend/eval/mixed/README.md)。应用服务只需 `backend/requirements.txt` 中的 Python 依赖。以下使用本机 Docker 和具名数据卷。

```powershell
uv pip install --python .bench-env/Scripts/python.exe -r backend/requirements.txt
# 首次建库。将两个随机值分别保存在自己的密码管理器，后续启动使用相同值。
$env:POSTGRES_PASSWORD = [guid]::NewGuid().ToString('N')
$env:VELA_MEMORY_TOKEN = [guid]::NewGuid().ToString('N')
docker run -d --name vela-personal-db -e POSTGRES_PASSWORD -p 127.0.0.1:56438:5432 -v vela-personal-data:/var/lib/postgresql/data pgvector/pgvector@sha256:5b07d56d9dff59b4dcfa6bb385f1870c9c4a2f30389bab4444e8d361e0739061
docker run -d --name vela-personal-model -p 127.0.0.1:56440:8080 --mount "type=bind,source=$PWD/.bench-env/qwen.gguf,target=/models/qwen.gguf,readonly" ghcr.io/ggml-org/llama.cpp@sha256:fd349ea1bebb5b2eb1e31987260d955261d6c9f2d72bf7768d7922e76f0dcb1a -m /models/qwen.gguf -t 6 -c 4096 -np 1 --host 0.0.0.0
```

再次使用时，恢复两个环境变量并执行 `docker start vela-personal-db vela-personal-model`。等数据库的 `docker exec vela-personal-db pg_isready -U postgres` 返回接受连接，再运行以下命令。个人调试配置写入当前 Windows 用户的临时目录。

```powershell
$env:VELA_DATABASE_URL = "postgresql://postgres:$($env:POSTGRES_PASSWORD)@127.0.0.1:56438/postgres"
$env:VELA_MODELS = (Resolve-Path .bench-env).Path
$env:PYTHONPATH = 'backend'
@{VELA_MEMORY_URL='http://127.0.0.1:56441'; VELA_MEMORY_TOKEN=$env:VELA_MEMORY_TOKEN} | ConvertTo-Json | Set-Content -Encoding ascii (Join-Path $env:TEMP 'vela-personal.json')
.bench-env/Scripts/python.exe -B -m memory.migrate
.bench-env/Scripts/python.exe -B -m uvicorn memory.api:app --host 127.0.0.1 --port 56441 --no-access-log
```

另开 PowerShell，在仓库运行 `flutter run -d chrome --dart-define-from-file="$env:TEMP/vela-personal.json"`。Android USB 调试可先用 `adb reverse tcp:56441 tcp:56441`，然后把 Chrome 设备名换为 Android 设备 ID。该配置和编译产物含单人访问令牌，仅供本人使用。打开 Vela 后使用真实会话模式，Gemini 在客户端沿用原有配置。完成一次会话并等保存结束，再停 API（Ctrl+C），执行 `docker stop vela-personal-model vela-personal-db`。具名卷保留已提交的事实。

用固定镜像执行 `SHOW data_directory` 验证了实际路径为 `/var/lib/postgresql/data`。在独立具名卷保存了两条合成事实，先停止并重启数据库容器，再用同一个卷换成全新容器。两次的 PostgreSQL 集群标识都相同，服务重新就绪，搭档住址、两条向量和唯一回执都保留，重发旧会话没有重复写入。复跑命令为 `.bench-env/Scripts/python.exe -B backend/eval/disk_restart.py`，使用独立随机容器、卷和回环端口，结束时清理演练资源。这项演练验证本机磁盘使用方式，GCP VM 的持久盘挂载和实际账单需在云部署时验证。[Docker 卷](https://docs.docker.com/engine/storage/volumes/) · [docker-database skill](https://www.skills.sh/mwguerra/claude-code-plugins/docker-database)

## 重跑跨会话验证

本机整套验收使用下方实验环境中的 PostgreSQL、llama.cpp、E5 文件和 Flutter SDK。在编写验收入口前参考了回归样例冻结、逐项比对以及 Flutter 对测试层次的说明。新入口沿用各项脚本，在临时目录生成本轮结果，按用例编号核对人物、住址、事件数量和查询证据。中途任一断言失败即以失败状态退出。[回归测试 skill](https://www.skills.sh/testland/qa/llm-regression-suite-author) · [Flutter 测试文档](https://docs.flutter.dev/testing/overview) · [验收入口](../backend/eval/suite.py)

```powershell
.bench-env/Scripts/python.exe -B backend/eval/suite.py --pg-container vela-bench-pg-1208
```

`--pg-container` 填本机回环 56438 端口对应的**实验容器名**。脚本为每项数据库检查创建独立临时库，另用专属容器和卷验证停启；个人库与实验环境分开运行。无需启动 Graphiti。以 `417303a` 的语音确认实现复跑 **19/19 组，187.1 秒**。包括原 12 场写入、12 道问答、14 段改述、混合与关系检索、两组七分支更名、独立措辞、故障重试、备份还原及容器停启。Flutter 静态分析通过，普通运行 48 项通过、3 项因缺少专用 HTTP 服务而跳过；开启专用 HTTP 服务的那一组实际跑了四个场景，全部通过。Google 对端由协议事件模拟，麦克风、真实服务应答和实际一小时通话仍待验证。

加入无住址搭档的五条分支（`36bd7b2`）和“用户字幕已完成、模型还在说话就挂断”后，完整复跑 **20/20 组，198.1 秒**。Flutter 静态分析通过，普通运行 48 项通过、4 项因需要专用服务跳过；专用 HTTP 组单独跑了 5 项，全部通过。确认分支的逐条数据库结果见[语音确认记录](MEMORY_CONTEXT.md#语音确认中途挂断)。

使用[实验复跑说明](../backend/eval/mixed/README.md)中的临时 PostgreSQL 和 llama.cpp 容器，占用端口 56438、56440。测试使用本机免密码临时数据库，和上面的个人库分开运行。安装服务依赖及测试依赖 `httpx` 后在项目根目录执行：

```powershell
.bench-env/Scripts/python.exe -B backend/eval/api_smoke.py
.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py
flutter test --no-pub
```

## 本轮后端工程化

2026-12-09 已完成工作记忆、情景回顾、混合召回与文字长聊验证。各层实际读写方式、逐步提交、成绩和仍可离线推进的工作见[记忆与上下文实现记录](MEMORY_CONTEXT.md)。

同日又用三场各 52 轮的中英对话测了延迟改口与话题恢复。基线与修复使用同一组冻结问题，额外用独立模型改写复核，并实跑滚动摘要对照。决定继续使用原话窗口；具名住址增加通话中的只读查询。[盲测结果与复跑命令](MEMORY_CONTEXT.md#中英长对话文字盲测与摘要决策2026-12-09)

| 步骤 | 本地提交 |
| --- | --- |
| 冻结长对话与原始成绩 | `2199931`、`c3610cd` |
| 住址更名、唯一地点指代与自然改口 | `a35e3e9`、`2a969d5`、`ce4c4c1` |
| 恢复相邻问答，实测滚动摘要 | `d91d60f`、`8fa7eb6` |
| 独立措辞、读答边界与通话中的只读查询 | `b1d3689`、`32a5ef4`、`264e38d`、`007c9ff` |
| 建立先调研成熟实现与 skills 的协作约定 | `36a2c0d` |

## 后端首版验收台账（2026-12-09）

复跑原七条模糊更名分支均通过。追加按身份选择当事人的七条分支，查到本地模型曾将“my practice partner”当作真实姓名入库。修复后，七条的首次追问、后续澄清、通话中两跳查询与会后整库状态均通过。未确认或对象不属于本人的五条只保存最初三条事实。命令为 `.bench-env/Scripts/python.exe -B backend/eval/long/partner_repair.py <新结果文件> --by-role`。[逐步测量与选用的成熟方案](MEMORY_CONTEXT.md#用户以身份选择当事人)

会后保存与重试提交为 `c3a1d02`。另测更正后直接问现在的搭档住哪儿，通话中两跳证据由 0/7 提升到 7/7，会后由 4/7 提升到 7/7。[更正后的关系查询](MEMORY_CONTEXT.md#更正之后再问口语搭档住哪儿)

协议接续提交 `37834db`。另查到未识别“后天”会错误撤回明天的练习；按说话人的本地日期修复，已用真实库走完建约、误取消保护、改约和正确取消四步。[日期评测](MEMORY_CONTEXT.md#相对日期改期与取消)

个人事实管理 `15a7bd1`，数据库语句日志逐字稿修复 `8082320`。新增学习者本人声明的目标和话题，首批 16 条从 8 条提升至全部通过。[学习者画像](MEMORY_CONTEXT.md#学习者画像的首次覆盖)

补测含糊更名的语音入口。用户说“对”时立刻挂断，旧版把字幕片段当成确认并更改了三条关联事实。现在未完成话轮退出记忆提取；实际 HTTP 与数据库已分别验证提前挂断和完整确认的不同结果。[语音确认中途挂断](MEMORY_CONTEXT.md#语音确认中途挂断)

单独复测“只提到 Marta 是搭档，Nina 住 Bern”。明确更正后，通话内与会后都能查到新搭档，城市保持未知。没确认、取消和重名三种情况均保留原名；跨场已知同名者也不会被误绑为搭档。[五条分支与基线](MEMORY_CONTEXT.md#只知道搭档名字时的澄清)

首次密集长聊保存测量用了 240 条话轮、26 条目标观测。真实本地模型调用 11 次，保存 13.51 秒。提交中的读取只看到先前已提交的关系，重放没有重复写入。[测试材料和测量条件](MEMORY_CONTEXT.md#信息密集的一小时会后保存)

复用本人造句的已有证据后，同批调用降至 3 次，保存用时 4.96 秒，26 条观测仍全部正确。仍需模型的搭档和短语没有被跳过。原 12 场的问答和状态变化全部通过。[测量与取舍](MEMORY_CONTEXT.md#信息密集的一小时会后保存)

首轮整套验收暴露本地模型输出截断会让整场写入失败；专门探测也复现 12,000 字符输入触发 503。两类情况已分别修复，部分提取状态入回执，客户端显示受影响的话轮数。[输入和输出预算](MEMORY_CONTEXT.md#会后提取的上下文预算)

## 会后保存故障与重试（2026-12-09）

**挂断请求已经送达，同时正常停服。** 此前的个人服务演练等到保存回执返回才停机。这次先用 PostgreSQL 的 `pg_locks` 确认请求正在等写锁、回执为 404，再运行日常的 `personal.py stop`。观察到 Uvicorn 已在等请求收尾后才释放锁。API 成功回包，Compose 随后停掉依赖服务。整个测试使用随机命名的本机项目、临时卷及合成话轮。[Compose 启停顺序](https://docs.docker.com/compose/how-tos/startup-order/) · [Uvicorn 收尾行为](https://uvicorn.dev/server-behavior/#graceful-process-shutdown) · [PostgreSQL 锁观测](https://www.postgresql.org/docs/17/monitoring-locks.html)

复跑 `.bench-env/Scripts/python.exe -B backend/eval/personal_stack.py` 通过。第一场从开聊到报名原句的时间戳跨度约一小时，37 轮干扰后的更名只选了 Nina，未给新名字。重启后、重发前，读到三条事实的原回执，字节指纹匹配，搭档仍为住在 Bern 的 Nina。报名的两条原句分别归为搭子先用与本人紧跟。模拟两天后的第二场明确更名为 Nia，本人先说 “I kept putting it off.”。持卷重建容器后再次读取，六条事实的回执和全部三条原句的内容、归属及来源会话均匹配。此演练覆盖已经到达 API 的请求和正常停服；请求尚在手机、机器强制断电及实际云主机关机仍未经此项验证。[停服与重建演练](../backend/eval/personal_stack.py)

### 长聊中每段闲话触发的数据库查询

在真实 FastAPI 保存接口对比 1 对与 120 对中英闲聊，后者共 240 段发言。只计本次 PUT 经 Psycopg `Connection.execute` 发出的调用，两个会话预期都只保存零事实的回执。旧版分别调用 **6 次、125 次**。原因是每段用户发言都查了一遍当时的练习安排。按提取器已有的取消判断，只在可能取消时才读该话轮时间点的安排。复测两场都为 **5 次**，长样例少发 120 次 SQL 调用。[Psycopg 对数据库往返的说明](https://www.psycopg.org/psycopg3/docs/advanced/pipeline.html)

日期样例仍为 **21/21**。另验证在三次安排变动全部入库后补交更早的取消。按时间查询，取消前为 2 月 1 日，取消时为空，后来的改约仍为 2 月 3 日。此处测量 SQL 调用量，包含模型提取的实际长聊耗时另见密集长聊测试。[日期与查询次数复跑](../backend/eval/practice_dates.py) · [密集长聊条件](MEMORY_CONTEXT.md#信息密集的一小时会后保存)

### 幂等提交与重试

采用会话 UUID 作为幂等键。原始请求在客户端内存保留到本次提交结束。遇到断连、超时或 HTTP 502/503/504，当前客户端会先凭个人令牌查询回执并校验提交指纹。尚无法确认时才重发一次原请求。401、409、422 直接报告。服务端将依赖连接错误返回 503。回执查询返回 404 表示查询时尚无已提交回执，相同 UUID 提交不同内容会返回 409。具体重试顺序见[客户端回执校验](#客户端收到失败时核对本次提交)。设计参考 [AWS 幂等请求](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [PostgreSQL 事务](https://www.postgresql.org/docs/current/tutorial-transactions.html) · [分布式系统 skill](https://www.skills.sh/yonatangross/orchestkit/distributed-systems)

先写入教学词、第一条事实及其 E5 向量，再注入数据库操作错误。修复前事务已完整回滚，但 HTTP 返回 500。复跑返回 503，事实、向量、教学词、回执四张表均为零。在该会话上同时提交三个相同请求，三个都返回已保存两条，数据库共两条事实、两个向量、一条教学词、一份回执。模拟调用方遗失回包后读回执和重发原请求，均未增加行数；关闭编码器也可重放。客户端重试单测从 4/9 到 9/9。客户端退出时，尚未提交的会话原文随进程内存释放，服务端无法恢复这部分。

复跑使用隔离数据库运行 `.bench-env/Scripts/python.exe -B backend/eval/write_recovery.py`，客户端运行 `flutter test --no-pub test/memory_recovery_test.dart`。

### 另一次长聊占用写锁时重放已提交会话

模拟手机丢失成功回包，同时另一场会话仍占着时间线写锁。给探测连接设定 350 毫秒数据库等锁上限，依次查回执、重发相同内容、重发不同内容。旧版分别返回 **200、503、503**。采用 [AWS 的幂等请求语义](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) 和 [PostgreSQL 的 Read Committed 可见性](https://www.postgresql.org/docs/current/transaction-iso.html)，先读取已提交回执并比较请求指纹。只有还没提交的路径才获取写锁，获得锁后再次核对同时到达的首次提交。

同一把锁持有期间复测分别返回 **200、200、409**。三份并发首次请求仍只保存两条事实、两个向量、一条教学线索和一份回执。对未提交内容的故障注入仍完整回滚。[复跑脚本](../backend/eval/write_recovery.py)

### 客户端收到失败时核对本次提交

让 Flutter 将一条中英混聊发给真实 HTTP 服务，在 PostgreSQL 提交成功后丢弃每个 PUT 的回包。旧客户端重传并报连接异常。现参照 [上传校验和](https://docs.aws.amazon.com/AmazonS3/latest/userguide/checking-object-integrity.html) 使用 SHA-256，在同一数据库事务里把首份请求的字节指纹写入回执。客户端对原始 UTF-8 字节做同样的计算。遇到暂时性失败后先用无正文的 GET 查回执，只有指纹匹配才接受条数及部分提取提示；否则沿用最多两次 PUT 的上限。最终一次暂时性错误也有一次查回执机会。普通成功路径只需一次 PUT，鉴权失败、冲突和输入错误直接报告。

同样丢包后实测为一次 PUT、一次 GET，Flutter 得到保存一条，库中只有一条 Juno 的住址记录。带专用 HTTP 服务的六项集成检查均通过。另验了晚到回执、错误指纹、老服务缺少指纹、部分提取条数、不同大小写的 HTTP 字段名以及两次提交均失败。旧数据库迁移后保留原有回执，缺少指纹时只能通过原 PUT 重放完成核对。语义等价的 JSON 重新排版后仍可重放，最初收到的字节指纹保持稳定。回执查询需个人令牌。[Flutter 检查](../test/memory_recovery_test.dart) · [数据库检查](../backend/eval/write_recovery.py)

### 第 7 版个人库升级演练

按 [Flyway 的版本化迁移方法](https://documentation.red-gate.com/flyway/flyway-concepts/migrations/versioned-migrations)，在独立 PostgreSQL 数据库实际执行前七份 SQL，加入一条带来源和向量的旧事实，以及一份有未完整提取话轮的旧回执。确认旧表没有提交指纹列后，连续执行两次现行迁移。两次均成功，迁移各登记一次。通过 API 重放旧请求取回一条保存和原来的话轮下标；改变内容仍返回 409。旧住址及来源可查，新会话也成功保存并返回正确的字节指纹。最终是两条事实、两个向量、两份回执。[测试脚本](../backend/eval/receipt_upgrade.py)

### 模型响应损坏时的保存边界

在回环端口用可控的模型 HTTP 服务返回十三种响应，其余部分走实际 API、E5 和 PostgreSQL。修复前 **3/13** 符合预期。提案 JSON 损坏时连之前明确说出的住址也整场回滚；模型多返回一个未定义字段时，服务还会把同批的一条无依据纠错偏好写入数据库。参考 [JSON Schema 对象约束](https://json-schema.org/understanding-json-schema/reference/object)、[llama.cpp 响应协议](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) 和 [HTTP 502 语义](https://www.rfc-editor.org/rfc/rfc9110.html#name-502-bad-gateway)，现在用同一份 Pydantic 定义生成请求 schema 并严格校验返回的提案。

复测 **13/13**。模型已完成请求但提案坏了、被截断或被过滤时，丢弃该批次。三条独立可验证事实均保留，回执准确标出第 2 段发言未完整提取。一次长发言拆为两批时仍能保留另一批有效提案。上游回包无法解析或没有有效选项时返回 502，服务离线返回 503，均回滚整场。五种上游故障在服务恢复后重发同一请求，均保存三条。另用真实 Qwen 复跑原数据，11/11 条状态变化、12/12 道问答，14 条改述仍为 12/14。[故障评测](../backend/eval/model_response.py)

## 启动后确认依赖就绪（2026-12-09）

在设置过个人访问令牌的终端执行下列命令。200 时三项均为 true；503 正文分别报告 `database`（迁移清单、关键表和向量运算符）、`extraction`（llama.cpp 的就绪状态）、`embedding`（E5 编出 384 个有限数值）。初次调用会加载编码器。401 表示鉴权失败。该接口没有会话输入，不写事实或回执。按需启动时检查一次即可。[Kubernetes 就绪语义](https://kubernetes.io/docs/concepts/configuration/liveness-readiness-startup-probes/) · [llama.cpp 服务](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) · [health-check skill](https://www.skills.sh/cleanexpo/unite-hub/health-check)

```powershell
Invoke-RestMethod 'http://127.0.0.1:56441/v1/ready' -Headers @{Authorization = "Bearer $env:VELA_MEMORY_TOKEN"}
```

本机测试先查三项均就绪，再分别把请求指向离线模型端口、空编码器目录、离线数据库端口，并在测试库实际移走一条迁移记录。每次都只有相应项为 false。恢复配置与记录后为 200，事实与回执仍为零。复跑命令为 `.bench-env/Scripts/python.exe -B backend/eval/readiness.py`。

## 本机备份和恢复（2026-12-09）

单人库按需启停，可以在通话保存完成后用容器内同版本 `pg_dump` 取得一致性备份。备份包含整个专用数据库的事实历史、教学词、向量、回执和迁移记录。只对 Vela 专用数据库运行此命令。工具创建一个新目录，导出二进制自定义归档，最后写 SHA-256。恢复先校验文件，再创建全新库，在一个事务中恢复。现有库名和已有备份目录都会被拒绝。备份内含个人事实，格式为未加密的 PostgreSQL 归档，保存在本人受保护的位置；本机数据盘故障的恢复需要一份位于另一块磁盘的副本。[pg_dump](https://www.postgresql.org/docs/18/app-pgdump.html) · [pg_restore](https://www.postgresql.org/docs/18/app-pgrestore.html) · [database-backup skill 的还原演练](https://www.skills.sh/h4vzz/awesome-ai-agent-skills/database-backup)

以下示例要求个人数据库容器已启动，`E:\VelaCopies` 是本人选择的已存在的私有目录。脚本按前文个人库配置，通过容器内本地套接字以 postgres 用户连接。还原到新库后，运行个人启动命令选择已还原的数据库。自定义备份只应从本人可信来源恢复。

```powershell
$copyDir = Join-Path 'E:\VelaCopies' (Get-Date -Format 'yyyyMMdd-HHmmss')
.bench-env/Scripts/python.exe -B backend/ops/archive.py backup postgres $copyDir
.bench-env/Scripts/python.exe -B backend/ops/archive.py restore vela_recovered $copyDir
```

### 在正常启动入口接管恢复库

选择恢复点时先结束当前通话并核对回执，在检查期间暂停发起新会话。运行 `python backend/ops/personal.py start --database vela_recovered`。启动器先通过原有备份检查确认目标具备 Vela 表，再让运行中的旧 API 结束在途请求，在个人配置记录库名，通过 Compose 启动新连接并核对就绪状态。客户端地址和令牌沿用原值。普通 `start` 会再次选用该库。旧配置未记录库名时沿用 `postgres`。[Compose 重建](https://docs.docker.com/reference/cli/docker/compose/up/) · [PostgreSQL 还原](https://www.postgresql.org/docs/current/app-pgrestore.html)

接管后从 API 读取一条带来源的记忆、词条原句以及原会话回执。要退回原库，运行 `python backend/ops/personal.py start --database postgres`，再核对这些记录。接管之后的写入只存在当时提供服务的库。若已经产生新的正式数据，回退前先备份该库，并确认需要保留哪些变化。备份命令的第一个参数要写当前活动库名。

目标不存在或为空库时，校验在停止正在服务的 API 之前失败。通过库校验后如新 API 启动失败，已有配置会保留所选目标，下次启动继续尝试；也可显式退回上一库。丢失整个个人配置时，沿用原凭据；有多个候选数据库时还要显式提供活动库名。

同一演练在旧版成功完成备份与还原，接管时因启动命令不接受库名而失败。修复后，由正常 API 在恢复点之后向源库加词，切换至恢复库确认看不到这个词，再写入一个只属于恢复库的词。停机再启动仍连到恢复库，显式退回原库则只看见源库加的词。两库都读到了备份前的三条原句、原始回执指纹及有两条来源证据的搭档住址。错误目标、空库和配置遗失后的含糊选择均未改动当前服务。演练仅使用临时 Compose 项目与卷，结束后已清理。[完整复跑](../backend/eval/personal_stack.py)

在测试容器用合成会话完整还原一遍，逐行比对五张表的全部字段，四条事实历史、三个向量、教学词、回执及迁移记录一致。恢复后检查历史日期、取消后的当前安排、两跳住址、向量召回和原请求重放。另测校验失败时目标库未创建，同名目标被拒绝。复跑命令为 `.bench-env/Scripts/python.exe -B backend/eval/archive_restore.py`。实验使用的容器默认为 `vela-repair-pg`，可用 `VELA_TEST_PG_CONTAINER` 指定同一回环测试数据库所在的容器。

## 个人事实的查看、更正和删除（2026-12-09）

后端个人令牌可用于以下接口，浏览器响应带 `Cache-Control: no-store`。先读取条目和版本，再决定更正、撤回或彻底删除。写入与会后保存共用同一把数据库事务锁。Windows 与 Android 同时编辑同一版本时，先提交者成功，后提交者收到 412，可重新读取最新值。[HTTP If-Match](https://www.rfc-editor.org/rfc/rfc9110.html#name-if-match) · [PostgreSQL 锁](https://www.postgresql.org/docs/18/explicit-locking.html) · [API design skill](https://www.skills.sh/victorzhuk/skills/z-go-api-design)

| 调用 | 含义 |
| --- | --- |
| `GET /v1/facts?limit=25` | 当前有效事实，使用 `next` 作为下一页的 `after`。加 `include_withdrawn=true` 可找到已撤回的记录。 |
| `GET /v1/facts/{version}` | 给定一条已有修订的 UUID，返回该事实的当前值、来源、时间、修订号和 ETag。 |
| `GET /v1/facts/{version}/history` | 按生效时间倒序显示该键的修订。可用 `next` 作为下一页的 `before`。 |
| `PATCH /v1/facts/{version}` | 发送原样的 `If-Match` 响应标签和 `{"value":"Oslo"}`。人工更正带前一版本引用及 owner 来源，结构化与向量查询均读取新值。发送 `{"value":null}` 撤回当前值并保留历史。 |
| `DELETE /v1/facts/{version}` | 带相同版本条件，删除该事实键的所有已存修订和向量。已有回执继续去重，库中保留该键的 SHA-256 和删除时间以拦截迟到的旧话轮。本人在删除后重新陈述时可生成新的事实。 |

删除粒度是单个事实键。其他事实、已有离线备份、设备上的润色卡各有自己的保存周期。跨主体改名需要人物消歧，对同一事实值的个人编辑不会批量重命名其他人物。手工改词汇表达会撤回原短语并为新短语建立独立键。日期与枚举值在写入前验证。

真实数据库实测了鉴权、分页、两台模拟客户端争写、来源标注、两跳查询、向量检索、历史分页、撤回、删除及回包重放。旧会话延迟送达后写入零条，被删除的值也无法从通话内预览重新取出；后来重新声明的值可以保存。备份演练已扩展为逐行比对六张表，包含人工修订和删除截止记录。复跑用 `.bench-env/Scripts/python.exe -B backend/eval/fact_management.py` 和 `.bench-env/Scripts/python.exe -B backend/eval/archive_restore.py`。

## 逐字稿的数据库边界核查

在一次合成会话中给两句用户发言和一句助手发言各加一个独立标记，只在其临时数据库连接打开语句及完整绑定参数日志。旧实现将用户整句作为教学词匹配的 SQL 参数，实际在数据库日志找到 **2/3** 个标记。现将会后处理集中到 `memory/ingestion.py`，从库中取带首次教学时间的短语，在应用内存匹配发言。修复后相同测试为 **0/3**，同时能在日志找到本次会话 ID，证明捕获到了对应请求。事实表与教学表分别只留下用户后来用过的表达和助手教过的短语，验证失败响应也没有回显标记。实际数据库故障注入和并发重放复跑通过。[PostgreSQL 参数日志](https://www.postgresql.org/docs/18/runtime-config-logging.html) · [OWASP 日志指南](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html) · [logging-standards skill](https://www.skills.sh/khasky/awesome-agent-skills/logging-standards)

复跑命令为 `.bench-env/Scripts/python.exe -B backend/eval/transcript_boundary.py`。该测试只对合成数据启用 SQL 参数日志。测试范围是 Vela 写入服务和 PostgreSQL，第三方模型供应商的数据处理仍按各自服务约定。

## 语音工具与字幕的先后顺序

语音澄清已覆盖工具先于字幕的情况。旧版会错用上轮输入，现已验证缺失本轮字幕、两段延迟字幕、已取消的调用都与有效确认分开处理。框架参考、实测与等待边界见[语音事件顺序](MEMORY_CONTEXT.md#语音工具早于本轮字幕)。

## 同一短语的多种大小写

一场会话里，设备词库含 `Rain Check`、`RAIN CHECK`，助手教过 `rain check`，用户随后造句并提到 Rita 住 York。旧提取器按原拼写产生两个以上观测，写库时却得到同一个事件 ID，实测 HTTP 500，住址也随整场回滚。现在提取阶段与数据库沿用相同的大小写折叠规则，模型提出的大小写变体不会覆盖已有造句证据。只统一同一话轮的事实身份，第二场亲自使用仍产生带新来源的独立观测。[Python casefold](https://docs.python.org/3/library/stdtypes.html#str.casefold) · [实体归一化 skill](https://www.skills.sh/vaquarkhan/data-engineering-agent-skills/master-data-and-entity-resolution)

同批复测返回 200，保存两条事实、两个向量、一条教学线索和一份回执。原样重发返回相同回执，下一场使用大写短语后，历史可取回两次使用，Rita 的住址仍可查。已有历史无需迁移。[回归脚本](../backend/eval/write_recovery.py)

## 长聊后的搭档关系核对

回归记录从 `f1bc293` 的 21/21 组开始。加入身份选择和住址主体核对后为 23/23，加入历史重名为 24/24，再加入助手问句改述后为 25/25。最终版本中，信息密集的一小时合成文本仍准确写入 26/26 条观测，本机保存用时 5.02 秒。额外在隔离的 PostgreSQL 18.6 容器里运行底层时态 SQL，改期、取消、乱序、重复和冲突检查均通过。

按身份选人及会后入库校验在 `7e04269` 单独提交。随后在老搭档、新搭档、另一位已知人物之间检查十三种住址问法。通话内从 3/13 提高到 13/13，会后从 6/13 提高到 13/13。覆盖中英夹杂、已经换人、他人的搭档及搭档的亲属。可执行 `.bench-env/Scripts/python.exe -B backend/eval/long/partner_scope.py` 复核。[基线、证据与参考](MEMORY_CONTEXT.md#当前搭档与他人搭档的住址)

两跳查询人物归属在 `2ea8007` 单独提交。随后在跨会话更名测试中发现，同名同城的其他人可能被合并，或界面说改好了而库里拒绝了。五条用例由 2/5 到 5/5，各自检查提示、两次查询和原人物历史。可执行 `.bench-env/Scripts/python.exe -B backend/eval/long/identity_collision.py` 复核。[实测与选型依据](MEMORY_CONTEXT.md#跨会话更名遇到已有姓名)

跨会话同名保护在 `af8c392` 提交。再测语音模型改述首次澄清问句的九种分支，旧版漏掉三个正确更名。修复 `9966833` 后 **9/9**，新增或漏读候选、否定和未确认均保留旧记录。命令为 `.bench-env/Scripts/python.exe -B backend/eval/long/spoken_choices.py`。[实际问出的候选及其顺序](MEMORY_CONTEXT.md#实际问出的候选及其顺序)

## 用合成语音验证模型有没有主动追问

短测先用文字交代 Marta 住 Lund、Nina 住 Bern，等模型结束这一轮，再通过应用的音频发送入口播放冻结的中英更名句。追问后直接挂断。参照 Google Live 的调用与回包协议，验收按 ID 核对 `clarify_memory_name`，检查回包之后有没有非静音输出、输出字幕能否让后端分别识别对 Marta 和 Nina 的选择。两个试选都只读。挂断后另从 PostgreSQL 核对来源会话、两条住址及用户话轮数。[Google Live skill](https://github.com/google-gemini/gemini-skills/tree/main/skills/gemini-live-api-dev) · [工具回包协议](https://ai.google.dev/gemini-api/docs/live-tools) · [验收代码](../backend/eval/long/live_provider_test.dart)

在本机回环 WebSocket 上，中英文各实跑四场。正常发问时调用、回包、字幕、音频及事实均符合预期。三个负对照分别是模型说对了问句但没有调工具、调用后改问两人会不会法语、字幕正确却只返回静音。各自都被对应指标识别。八场未确认挂断后，两条原住址均保留。回环对端按脚本发出转写与回答，不能据此判断真实 Gemini 的发问率或识别率。非静音指标只证明存在音频，问句内容按供应商输出字幕核对。

启动本文的本机评测数据库与模型后，从仓库根目录运行。两条命令各建一个临时库，结束后清理：

```powershell
.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py --voice-probe replay --language zh
.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py --voice-probe replay --language en
```

核实 API 项目免费层后，同一入口的 `--voice-probe google-free-project` 会连接项目默认 Live 模型，一次运行一场短测，语言仍由 `--language` 选择。密钥从测试进程的 `GEMINI_API_KEY` 读取。通话使用合成材料和内存存储，关闭会后远程润色。结果只输出模型名、场景和判定。缺少密钥的路径已实跑，程序在启动服务和发起任何外部调用前退出。真实 Google 短测尚未执行。

### 选中当事人与明确给出新名

参考 Rasa 分步询问和 Google ADK 的确认流程，短测可用 `--stop-after selection` 在只选中当事人后挂断，或用 `--stop-after correction` 在说出新名后挂断。每段输入都来自同一份冻结样例，实发三段独立的 PCM。只有上一句实际播出的问句能接住预期回答时，测试才继续说下一句。模型调用、工具回包与后续音频字幕都按话轮重新核对。[Rasa Forms](https://legacy-docs-oss.rasa.com/docs/rasa/forms/) · [Google ADK 确认](https://adk.dev/tools-custom/confirmation/)

中英各测两场。中文只说“我是说 Marta”、英文只说“Nina”后挂断，均只有最初两条事实。再明确说“应该叫 Mara”或“Her name is Nia”时，中文只将 Lund 从 Marta 改给 Mara，英文只将 Bern 从 Nina 改给 Nia，各有四条带本次来源的观测，另一人的住址保持原值。四场均经本机 WebSocket、真实 HTTP 和独立数据库核验。模型在此处由脚本回放。要复测英文完整流程，可运行：

```powershell
.bench-env/Scripts/python.exe -B backend/eval/client_smoke.py --voice-probe replay --language en --stop-after correction
```

在 37 轮干扰后的长聊中，用户选定 Nina，若助手改用 “What's Nina's correct name?” 或中文同义问法，旧版会漏掉随后的更正。相同 11 个分支由 **5/11 提高到 11/11**，首次追问仍为 9/9。另以中英文各回放一次完整语音流程，两种改述都接住了明确更正，只更新选中的人。复跑命令见上文。[分支结果及参考](MEMORY_CONTEXT.md#选中人后追问正确姓名)

### 随整套后端验收复跑语音场景

在装有普通话和英语音色的 Windows 上，给现有验收命令加 `--with-voice-replay`。它先跑核心检查，再分别跑中文和英文的三个结束点。首次追问后挂断，每种语言各有一条正常和三条负对照。用户只选人或明确更正后挂断，每种语言各一条。共六组、十二场，逐场核对真实数据库。每组以自身退出状态计分。这一开关使用本机回环 WebSocket，无需配置 Google 密钥。采用了 pytest 将额外运行环境所需的测试显式启用的做法，复用现有 Python 验收器和 Flutter 客户端。[pytest 专用测试选项](https://docs.pytest.org/en/stable/example/simple.html#control-skipping-of-tests-according-to-command-line-option) · [Flutter 集成测试](https://docs.flutter.dev/testing/integration-tests) · [运行入口](../backend/eval/suite.py)

```powershell
.bench-env/Scripts/python.exe -B backend/eval/suite.py --pg-container vela-bench-pg-1208 --with-voice-replay
```

## Live 连接错误中的凭据与会话内容

在接入真实项目之前检查了语音适配层的错误事件。用虚构密钥让测试连接器返回含握手地址的异常，旧版把地址及查询参数送到了控制器的错误提示。另两个对照中，JSON 解析异常带出原帧内容，供应商错误直接显示原始消息。参照 OWASP 对日志敏感数据的处理，适配层按握手、传输、解析或发送阶段给出诊断。供应商返回有效的数值状态码时保留该码，例如 429 会提示检查项目配额。三个相同样例由 **0/3 提升到 3/3**。测试使用虚构数据和本机连接器。[OWASP 日志指引](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html#data-to-exclude) · [Gemini API 密钥](https://ai.google.dev/gemini-api/docs/api-key) · [回归测试](../test/core_services_test.dart)

## 小写住址与转述中的第一人称

原 14 段混聊改为逐场调用实际保存接口，按来源会话核对落盘记录。旧版仍为 12/14，漏掉 `new08` 的 Cardiff 和 `new14` 的改口。第一次修复将无标点的第一人称住址与本地地名精确比对，去掉口头填充词，允许接独立话题。转述里的 “My friend said: I live in Cardiff” 不够证明本人住址。同批变为 **13/14**，写入的 9 条均正确。另有 14 条住址及归属对照从 **9/14 到 14/14**，逐场核对写入和查询。原 12 道跨会话问答仍为 12/12。[原始混聊](../backend/eval/mixed/transfer.json) · [住址对照](../backend/eval/residence_grounding.py)

地名来自 GeoNames（CC BY 4.0）。用开发环境的 `geonamescache==3.0.2` 从其默认城市集提取标准名称，去重、排序并压缩得到 32,148 个拼写、151,811 字节。服务在首次需要时读取随仓库分发的拼写表。重建命令为 `.bench-env/Scripts/python.exe -B backend/ops/build_city_names.py`。此表只核对名称拼写，同名城市的国家、经纬度和用户的位置均不会由此推断。较小地点和别名仍会漏记。[GeoNames 数据来源](https://www.geonames.org/export/) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) · [离线数据包](https://pypi.org/project/geonamescache/3.0.2/)

## 中文点名查住址在挂断前后的一致性

同一批七个问题分别在通话中和会后询问，用 Noel、小夏、Ana Maria 及两位未知人物核验答案和来源。旧版通话中 7/7，会后 1/7。会后遗漏中文问法和复合英文名，会把本应直接回答或标明未知的问题送去相似度检索。参考 Rasa 对查询意图和实体的区分，两个读取入口现共用原来在通话中验证过的人名解析。复跑后两端均为 **7/7**，未知人物返回空证据。已知人物的证据分别指向本次话轮和原始提交会话。[Rasa 实体标注](https://legacy-docs-oss.rasa.com/docs/rasa/nlu-training-data/) · [两端对照](../backend/eval/residence_grounding.py)

## 同轮更正住址陈述中的人物

两个独立修复先解决小写城市（`b341884`）和挂断后的点名查询（`eb9a6da`）。随后用相同 14 段混聊验证同一句里的 Noel → Noelle，结果从 13/14 到 **14/14**，10 条标准事实全部写对。另十五个独立场景的事实、来源和重发检查从 10/15 到 15/15。对这些场景再问一次“我说错了谁的名字”，后端会排除已知住址冲突的候选。已测样例为合成转写。[处理依据与分支成绩](MEMORY_CONTEXT.md#在同一条住址陈述里纠正人名)

## 断线回退时迟到的文字回复

Live 尚未就绪时，在第一通等待文字回复期间挂断。第二通得到正常答复后才放行第一通的 HTTP 响应。旧版把迟到的话加入第二通，真实 PostgreSQL 因此多出一条错误归属的教学记录。采用异步客户端按原请求检查归属的做法，在开始通话时分配会话 ID，回包和错误都要与仍在等答复的用户发言对应。该 ID 也用于会后提交。[异步响应顺序](https://react.dev/reference/react/useEffect#fetching-data-with-effects) · [客户端对照](../test/core_services_test.dart)

四个对照覆盖换通话后成功、换通话后报错、同一通话中旧答复被新问题超越、原话轮正常完成。修复前 **1/4**，修复后 **4/4**。核对了实际文字、朗读调用、错误状态和提交内容。独立 HTTP 集成组共九项通过，两人的住址分别带各自的会话来源，迟到回复生成的错误教学记录由 **1 条降到 0 条**。[数据库核验入口](../backend/eval/client_smoke.py)

## 连接升级或服务就绪停滞时续聊

已建立的 Live 连接意外断开时，下一次尝试可能停在 WebSocket 升级，也可能已连通但一直等不到 Google 的 `setupComplete`。现在这两个阶段各限时 15 秒，超时后结束该次尝试并用最近一次有效的恢复句柄重连。已就绪通话的静默时长不受这两个期限约束。[Google Live 协议](https://ai.google.dev/api/live) · [Google Gemini Live skill](https://github.com/google-gemini/gemini-skills/tree/main/skills/gemini-live-api-dev) · [Dart 超时语义](https://api.dart.dev/dart-async/Future/timeout.html)

本机测试通过真实 HTTP 和 WebSocket 连接模拟服务对端，将期限缩短为 400 毫秒。两种停滞分别测自动恢复和用户主动挂断，共 **2/4 → 4/4**。两条恢复路径都用断开前的句柄发起第三次连接，并成功发送“继续聊灯塔。”；两条挂断路径都停在第二次尝试。模拟旧连接的迟到事件也未进入当前字幕。[四条可复跑用例](../test/live_transport_test.dart)

## 文字请求错误中的凭据与会话内容

连接测试和文字回退共用 Gemini REST 请求处理。错误提示按阶段给出网络、超时、格式或配置提示，服务端状态码单独保留。原先代理的 JSON 错误、HTML 页面和网络异常都可能把密钥或用户的话带进提示。现在只从认可的响应结构读取成功结果；HTTP 200 的代理错误页也能识别。采用 OWASP 对敏感诊断数据的处理原则，状态码提示依据 Google API 指南。[OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html#data-to-exclude) · [Google API 指南](https://ai.google.dev/gemini-api/docs/troubleshooting)

用虚构密钥和私密短句测两个公开入口，七个对照从 **1/7 到 7/7**。覆盖 JSON 配额错误、HTML 代理故障、携带完整 URL 的网络异常、超时、HTTP 200 的无效内容、误粘贴凭据的配置，以及可正常返回文字的自定义代理。测试不需云额度。[测试用例](../test/rest_diagnostics_test.dart)

## 英文序号选择刚问到的人

37 轮中英问答后，用户用 “the second one” 回答人名澄清时，旧版漏掉了对正确姓名的追问。现按助手实际说出的姓名顺序解释明确的序号。七项从 **3/7 到 7/7**，两条确认分支只变更选中的人，五条其余分支保留原数据库事实。原首次追问 9/9、选人后的追问 11/11。此前修复前后的输入、方法和运行入口见[记忆评测记录](MEMORY_CONTEXT.md#听到英文序号后再问正确姓名)。

## 会后收到损坏或不合理的回执

连接断开和 HTTP 503 已能查询回执，但代理返回 HTTP 200 加半截 JSON 时，旧客户端在解析处直接报错；负数计数也会被接受。现在验证响应形状、已保存的条数及未完整提取的用户轮数。收到异常回包先按会话 ID 查回执，只有指纹匹配且计数有效才确认。缺少证明时最多重发一次完全相同的请求；两次均无法核实时报告未确认保存。原始错误页可能含对话，解析异常只提供固定说明。[RFC 9110](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.2.2) · [Stripe 幂等请求](https://docs.stripe.com/api/idempotent_requests)

十条新异常回包用例从 **0/10 到 10/10**，原十二条客户端用例继续通过。真实 Flutter 经 HTTP 将 Kira 住 Graz 提交到 PostgreSQL 后，测试截断成功回复。修复前此场报错，修复后只用一次 PUT、一次 GET 查得已保存一条，表内事实和回执的来源一致。独立 HTTP 集成组共十项通过，库内合计十一份会话回执、三十四条事实。[客户端故障用例](../test/memory_recovery_test.dart) · [真实库核验](../backend/eval/client_smoke.py)

## 恢复中断和同名竞争

**个人词汇的恢复。** 构造一个保留第 12 版迁移记录、校验值正确，但缺少复习表的备份。旧版会把它发布成恢复成功的数据库，复习接口随后无法使用。现在在暂存库按已声明的迁移检查词单、用词证据、进度视图和复习记录所需的列，检查通过才发布。对同一份缺表备份，最终库从“已发布”变为“拒绝发布”。真正的第 8 版备份仍能恢复。[PostgreSQL 备份](https://www.postgresql.org/docs/current/app-pgdump.html) · [还原](https://www.postgresql.org/docs/current/app-pgrestore.html)

完整备份的演练现在比较九张表的行。通过正常 API 创建 commute 词卡、一次含自然用词和本人问义的会话、一次“又忘了”反馈。恢复后查到同一会话的学习标记、个人义项及复习到期时间，重复提交原会话与原评分均未改变表内数据；携上次评分 ID 继续反馈“记住了”能进入第一档。原有向量查询、搭档住址、损坏备份重试和同名竞争也通过。[实测与复跑](../backend/eval/archive_restore.py)

旧版先创建用户指定的最终数据库，再调用恢复工具。校验值正确但无法还原的文件会留下空库；拥有合法归档格式但没有记忆表的文件则会被当成成功。现在先还原到随机临时数据库，检查回执和事实表可读，再由维护连接通过数据库改名发布。仍使用项目原有 Docker、pg_dump 和 pg_restore，成功导入为一个事务。[database-admin skill](https://www.skills.sh/majesticlabs-dev/majestic-abilities/database-admin) · [pg_restore](https://www.postgresql.org/docs/current/app-pgrestore.html) · [ALTER DATABASE](https://www.postgresql.org/docs/current/sql-alterdatabase.html)

真实 PostgreSQL 故障演练中，导入期间目标名尚未出现、失败后清理完成、原名重试成功三项由 **0/3 到 3/3**。另测有效归档缺少记忆表时，旧版发布，新版拒绝发布。在最终改名前抢先创建同名库，核对其数据库 OID 保持原值，失败一方清理暂存库。最终用正常档案比对全部六张表、历史日期、搭档住址、向量检索和重放回执。强杀整个恢复进程或数据库持续离线时，可能留下以 `vela_restore_stage_` 开头的临时库，需恢复连接后核对。[恢复及竞争实测](../backend/eval/archive_restore.py)

## 本人的练习与第三人的日程

旧版会把本人练习日期答给询问妹妹日程的人，提到为妹妹取消口语练习也会误撤回本人安排。已分别验证本人日程的查询、第三人未知、代办取消及明确共同参与的练习。真实服务对同一批用例的读取得分从 **6/13 到 13/13**，写入从 **3/8 到 8/8**，每个结果核对了实际来源会话。五条额外改述和原 21 条日期规则样例也通过。[归属、成熟方案与实测](MEMORY_CONTEXT.md#相对日期改期与取消)

## 待本人决定或参与

- **必须由本人开口参与的真机验证**：本轮已完成基于合成语音的端到端延迟、原生 `AudioTrack` 无卡顿播音、打断、静音、切文字、退后台返回、重拨与 17 分钟连接轮换实测；但**真人自然口音/语速识别、中文长句停顿断句体感、扬声器外放近场回声抑制（AEC）与不同噪声环境**必须由本人实际开口验收。
- **约一小时连续真实通话耐力**：当前已完成 17.26 分钟真实连接轮换与 240 轮密集长聊落盘验证，但尚未在免费层 1M TPM 额度下实跑约 60 分钟连续多轮换真实语音及手机耗电/发热测试。
- **日用包升级与正式签名**：独立测试包 `com.vela.speak.vela.eval1213` 已清理，手机日用包 `com.vela.speak.vela` 仍保持 12 月 11 日版本。是否用当前含原生 `AudioTrack` 与真实 Live 修复的候选版升级日用包，以及是否配置正式发布签名，留待本人决定。
- **Windows 原生桌面端验收**：本机尚未安装含 C++ 桌面组件的 Visual Studio 工具链，已完成 Windows 侧 HTTP 集成验收；原生 `.exe` 构建、Windows 麦克风采集与播音延迟排查留待工具链就绪后推进。
- **真实对话用词频率与开放话题记忆边界**：默认 3 词/场且允许整场不用已在真实模型上表现自然（实测会顺势带出且换话题即停）；是否希望系统自动长期保存开放生活话题（LongMemEval 公开英文小样本 12 道可答题均未取回证据，2 道未知题正确拒答）、跨设备纠错偏好与本机手选冲突的优先级、润色卡是否跨端同步及 Android 云备份策略，仍留待本人决定。[联调清单](BACKEND_FOLLOWUPS_FROM_FRONTEND.md) · [LongMemEval 来源检查](MEMORY_CONTEXT.md#longmemeval-公开小样本的首次来源检查)
- **已知可继续优化的云端与协议边界**：（1）默认 `gemini-2.5-flash` REST 接口偶发云端 503 抖动，目前无自动重试；（2）中文人物更正时 `gemini-2.5-flash-native-audio-preview-12-2025` 自主触发 `clarify_memory_name` 稳定性约 1/3（未确认前数据库仍 3/3 严守不误改）；（3）中文长句句中停顿较长时，Live 服务端默认 VAD 可能提前截断；（4）安卓本地可选 M4A 录音功能属于独立客户端待实现项，服务端不接收录音。
