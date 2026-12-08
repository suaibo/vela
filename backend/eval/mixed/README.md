# 中英混聊记忆实验

本目录只使用虚构会话，结果按题保存。项目根目录运行 `python -B backend/eval/mixed/summarize.py` 即可重新计算汇总，无需模型或数据库。

## PostgreSQL 第二轮复测

沿用首轮 12 场对话、11 条标准更新、12 道题及相同的 Qwen、E5 模型。首轮输入、标签和结果文件的 SHA-256 与原记录一致。新版结合本地模型候选与中英文规则写入，处理说话人、明确住所陈述、同一发言中的搭档指代及日期撤回。词汇提示单独处理，助手示范只有在用户后来用该词明确造句时才作为这次使用的依据。提取的证据片段仅在内存中校验。

| 指标 | 首轮 pgvector | 只改提取，继续向量检索和模型回答 | 新提取 + 按时间查询关系和日期等结构化事实 |
| --- | ---: | ---: | ---: |
| 命中 / 写入 / 标准条数 | 5 / 17 / 11 | 11 / 11 / 11 | 11 / 11 / 11 |
| 最终回答 | 5/12 | 7/12 | 11/12 |
| 可回答题的必要证据齐全（最多 3 条） | 3/9 | 7/9 | 9/9 |
| 正确回答未知 | 1/3 | 1/3 | 3/3 |

查询搭档住址时，以同一时点先取得有效搭档，再按这个人的名字查住址。12 月 10 日查到 Mira（s01）及成都（s02），12 月 12 日查到 Leo（s11）及昆明（s12）。取消后的日期返回 unknown，证据指向 s09 的撤回事件。额外的边界回归覆盖新搭档缺住址、乱序补录、他人取消、否定取消及取消已过时的旧日期。唯一答错的 q10 已召回考试结束的事实，通用回答模型仍给出 unknown。

这是针对已知错误的同批回归。规则只覆盖已支持的句式与关系，尚未测量未见自然对话或含识别错误的音频。新的逐题证据在 [results-postgres-v2.json](results-postgres-v2.json)。在下方复跑环境中只需启动 PostgreSQL 和 llama.cpp，并使用空测试库执行：

```powershell
.bench-env/Scripts/python.exe -B backend/eval/mixed/replay_extract.py
.bench-env/Scripts/python.exe -B backend/eval/mixed/replay_postgres.py
python -B backend/eval/mixed/summarize.py
```

## 2026-12-08 首轮实测

使用本机 Qwen2.5-1.5B-Instruct Q4_K_M 提取和回答，向量模型为 multilingual-e5-small。人工标注 11 条更新，模型输出 17 条，严格匹配 5 条，精确率 29.4%，召回率 45.5%。严格评分也包含字段规范化的损失，例如 `over` 与标准值 `finished` 语义相近，仍计错。其余错误包括把助手示范算为用户已掌握、把课本里的北京当成用户住址、把取消练习写到纠错偏好字段。

| 入库事实 | 路径 | 事实证据齐全 @3 | 最终回答 | 未知题答对 | 检索中位耗时 |
| --- | --- | ---: | ---: | ---: | ---: |
| 模型提取 | PostgreSQL 17.12 + pgvector 1.0.0 | 3/9 | 5/12 | 1/3 | 1.8 ms |
| 模型提取 | Graphiti 0.32.1 结构化写入 | 3/9 | 5/12 | 1/3 | 11.8 ms |
| 模型提取 | Graphiti 原生 add_episode | 自由文本，未计 | 4/12 | 1/3 | 14.5 ms |
| 人工标注 | PostgreSQL + pgvector | 7/9 | 7/12 | 1/3 | 2.1 ms |
| 人工标注 | Graphiti 结构化写入 | 7/9 | 7/12 | 1/3 | 16.6 ms |

Graphiti 原生建图为 12 场会话额外发起 66 次本地模型请求，写入用时合计 387.61 秒。第一场输入包含正确的 Mira 和 12 月 5 日，但原生流程返回的四条边只表达了诸如“Mira has a memory”的关系，丢失约定日期。对照数据保存在 [results-native.json](results-native.json)。这个结果针对当前小模型、JSON episode 和默认边混合检索，没有评测更强模型或专门的图遍历策略。

有三处值得保留为回归：

- **写错人。** 用户说 Leo 住昆明，模型却写成用户住昆明。两个引擎均据此答错了用户自己的住址。按来源查预测文件可定位到 s12。
- **缺一段关系。** 使用正确事实时，q06 的前三条包含“Leo 住昆明”，却缺少“我当前的搭档是 Leo”。两个引擎都回答了旧搭档的城市。需要验证明确沿“用户 → 当前搭档 → 住址”的两步查询。
- **拿到了仍答错。** 使用正确事实时，q10 的首条已是“用户的数据库考试已结束”，回答模型仍返回 unknown。q03 在取消后只检索到无关事实，回答模型甚至返回城市名。后续要区分“明确取消”和“从未提及”，并校验答案类型与证据是否一致。

这批数据适合工程诊断。它未覆盖真实语音转录、大规模图遍历或在线通话延迟；本地小模型结果也不能外推到 Gemini。所有数字均来自下方脚本和逐题文件。

## 数据与评分

- `sessions.json` 每行是会话编号、本地日历日和文本。一天一场，没有跨午夜边界。会话和评测问题均由项目自拟。
- `labels.json` 每行是来源会话、主体、字段和值。撤回用 null。字段字典预先给定。提取器逐场读取对话和自己之前提取的状态；脚本不读取标签和评测问题。
- `questions.json` 每行是题号、查询日、自然语言问题、标准答案和所需证据在标签文件中的零基下标。查询日由评测提供。12 题包括 9 道可回答题、3 道应回答 unknown 的题，其中 2 道可回答题需要两条证据。
- 提取按四列同时匹配计分，忽略大小写与两端空白，重复输出占用预测条数。问答同样采用忽略大小写的精确匹配。证据指标要求前三条同时覆盖全部必要事实及其来源，仅在可回答题上计算。
- `predicted.json` 是本地模型实际输出经重复状态过滤后的结果。两个引擎共享该文件。另用标签作为引擎输入复跑一次，诊断提取正确时仍会发生的错误。

## 三条检索路径

| 路径 | 写入与读取 |
| --- | --- |
| PostgreSQL + pgvector | 把提炼事实编成生效区间，按查询日过滤，使用 384 维 E5 向量和真实 pgvector 余弦距离取前三条。小数据集采用精确扫描。 |
| Graphiti 结构化写入 | 共用同样的区间、向量和事实文本。用 Graphiti 的实体、关系 API 写入 FalkorDB，通过原生 `search_` 的边混合检索和 RRF 排序取前三条。这里的有效期来自公共转换逻辑。 |
| Graphiti 原生建图 | 把同一份预测按会话分组作为 JSON episode，逐场执行 `add_episode`。实体、关系与失效时间由 Graphiti 和本地模型生成。在相应日期完成写入后立即提问，以免检索到未来事件。 |

所有路径使用同一提问、同一回答模型、同一提示词和最多三条证据。检索耗时从查询向量生成之后开始，包含本机数据库通信，不含答案生成。原生建图额外记录每场写入用时、推理请求数和返回的关系文本。原生结果中的证据是自由文本，未按精确四元组统计召回。脚本在测试专用的 PostgreSQL 数据库上安装扩展并使用临时表，每次运行在测试专用 FalkorDB 中创建独立图，停掉临时容器后数据随之删除。

## 复跑

以下命令在 Windows PowerShell 的仓库根目录执行。三个端口仅绑定本机。模型文件和虚拟环境不入库，下载模型及镜像需要网络。结果文件在对应步骤结束时更新。

```powershell
uv venv --python 3.11 .bench-env
uv pip install --python .bench-env/Scripts/python.exe -r backend/eval/mixed/requirements.txt
curl.exe -fL -o .bench-env/qwen.gguf https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf
curl.exe -fL -o .bench-env/e5.onnx https://huggingface.co/Xenova/multilingual-e5-small/resolve/main/onnx/model_quantized.onnx
curl.exe -fL -o .bench-env/e5-tokenizer.json https://huggingface.co/Xenova/multilingual-e5-small/resolve/main/tokenizer.json
docker run -d --rm --name vela-bench-pg-1208 -p 127.0.0.1:56438:5432 -e POSTGRES_HOST_AUTH_METHOD=trust pgvector/pgvector@sha256:5b07d56d9dff59b4dcfa6bb385f1870c9c4a2f30389bab4444e8d361e0739061
docker run -d --rm --name vela-bench-falkor-1208 -p 127.0.0.1:56439:6379 falkordb/falkordb@sha256:56160275dcd432daf441e761873c0747016ae222d9be4218433f5d009bf02079
docker run -d --rm --name vela-bench-llm-1208 -p 127.0.0.1:56440:8080 --mount "type=bind,source=$PWD/.bench-env/qwen.gguf,target=/models/qwen.gguf,readonly" ghcr.io/ggml-org/llama.cpp@sha256:fd349ea1bebb5b2eb1e31987260d955261d6c9f2d72bf7768d7922e76f0dcb1a -m /models/qwen.gguf -t 6 -c 4096 -np 1 --host 0.0.0.0
.bench-env/Scripts/python.exe -B backend/eval/mixed/extract.py
.bench-env/Scripts/python.exe -B backend/eval/mixed/compare.py --source predicted
.bench-env/Scripts/python.exe -B backend/eval/mixed/compare.py --source labels
.bench-env/Scripts/python.exe -B backend/eval/mixed/native.py
python -B backend/eval/mixed/summarize.py
docker stop vela-bench-llm-1208 vela-bench-pg-1208 vela-bench-falkor-1208
```

本次下载文件的 SHA-256 为：

| 文件 | SHA-256 |
| --- | --- |
| qwen.gguf | `6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e` |
| e5.onnx | `f80102d3f2a1229f387d3c81909990d8945513e347b0eab049f7de3c6f98c193` |
| e5-tokenizer.json | `0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39` |
