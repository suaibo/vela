# 02. Memory Engineering Pipelines (Exact Algorithms)

Every stage below MUST be implemented deterministically and covered by automated unit & integration tests (`pytest`).

---

## Pipeline A — Asynchronous Ingestion (`Episode -> L1 / L2 / L3`)

Ingestion NEVER blocks live voice chat. When Flutter calls `POST /v1/episodes/ingest`, the server validates idempotency, saves the raw `episodes` row, enqueues a background task (`FastAPI BackgroundTasks` or lightweight async worker), and returns `202 Accepted` with `jobId`.

### Stage 1: Transcript Normalization & Temporal Grounding
- Input: `transcript` (`List[{isUser, text, timestamp}]`), `session_started_at` (ISO 8601), `user_timezone` (e.g. `Asia/Shanghai`).
- Build an explicit anchor header passed into the extractor:
  `Reference Current Local Time: 2026-12-08 (Tuesday) Asia/Shanghai.`
- Rule: Every relative time phrase in user speech (*"tomorrow's database exam"*, *"haven't studied for 3 weeks"*, *"next Friday"*) MUST be resolved to concrete ISO dates (`valid_from`, `valid_to`).

### Stage 2: Single-Pass Structured LLM Extraction (`gemini-2.5-flash`)
To keep cost and latency low, extract everything in **one** structured JSON call with strict Pydantic validation:

```json
{
  "episode_title": "Post-exam clarity & Kaoyan restart",
  "episode_summary": "1-2 concise sentences capturing emotional tone and key topic.",
  "mood_tag": "Lucid",
  "entities": [
    {
      "canonical_name": "Database Systems Exam",
      "entity_type": "course",
      "aliases": ["数据库考试", "DB exam"]
    }
  ],
  "candidate_facts": [
    {
      "title": "刚考完数据库考试且状态清醒",
      "content": "用户在 2026-12-08 完成数据库考试，发现明确截止时间能带来极高专注感。",
      "category": "lifeAndStudy",
      "subject_entity": "User",
      "predicate": "completed",
      "object_entity": "Database Systems Exam",
      "valid_from": "2026-12-08T11:30:00+08:00",
      "valid_to": null,
      "salience": 7.5,
      "suggest_pinned": false,
      "confidence": 0.92
    }
  ],
  "polish_cards": [
    {
      "you_said": "I feel very empty because time goes fast.",
      "native_way": "Time feels like it's slipping away, and it leaves me feeling hollow.",
      "why_better": "用 slipping away 和 leave me feeling hollow 比直译更自然有画面感。",
      "error_tag": "chinglish_literal"
    }
  ],
  "speaking_patterns": [
    {
      "pattern_key": "chinglish_literal_empty",
      "description": "Tends to translate abstract Chinese feelings literally ('very empty'); encourage idiomatic phrasing."
    }
  ],
  "vocab_evaluations": [
    {
      "word": "momentum",
      "used_naturally": true,
      "quality_rating": 3
    }
  ]
}
```
*(`quality_rating`: `1=Again/Misused`, `2=Hard/Awkward`, `3=Good/Natural`, `4=Easy/Effortless` — feeds directly into FSRS!)*

### Stage 3: Embedding Generation
- Batch-embed all `entities` (`canonical_name + aliases`) and `candidate_facts` (`title + content + predicate`) plus `episode_summary` in a single batch call to `gemini-embedding-001` (`outputDimensionality=768`).

### Stage 4: Entity Resolution (Deduplication)
For each extracted entity:
1. Exact case-insensitive match on `canonical_name` or `aliases` within `user_id`.
2. If no exact match, query `entities` by embedding cosine similarity (`1 - (embedding <=> $vec) >= 0.86`) within the same `entity_type`.
3. If matched: merge new aliases into `aliases`, increment `mention_count`, update `last_seen_at`.
4. Otherwise: insert a new `entities` row.

### Stage 5: Bi-Temporal Conflict Resolution (`ADD / REINFORCE / SUPERSEDE / NOOP`)
For each `candidate_fact`:
1. Retrieve up to **5 active existing facts** (`status = 'active'`) matching ANY of:
   - Vector cosine similarity >= `0.72`, OR
   - Same `(subject_entity_id, predicate)` OR same `object_entity_id`.
2. If NO candidates retrieved: execute **`ADD`** directly (no extra LLM call!).
3. If candidates exist, run a compact **Reconciliation Judge** (batched across all candidate facts in the episode — **1 single LLM call per episode max!**) returning an action per candidate:
   - **`NOOP`**: Pure trivial filler or already fully captured with zero new signal -> discard.
   - **`REINFORCE(target_fact_id)`**: Same truth reaffirmed -> do NOT duplicate; update target fact:
     - `access_count += 1`
     - `last_accessed_at = now`
     - `stability_days = min(365.0, stability_days * 1.25)`
     - `salience = min(10.0, max(salience, new_salience) + 0.3)`
     - Append `source_episode_id` context if helpful.
   - **`SUPERSEDE(obsolete_fact_ids[])`**: New reality contradicts/replaces older active fact(s) (e.g., *"exam is tomorrow"* -> *"finished the exam"*, *"haven't studied in 3 weeks"* -> *"on a 7-day study streak"*):
     - For every obsolete fact (unless `pinned = true` and user locked it — if pinned, flag conflict or update carefully per policy):
       - Set `t_invalid = candidate.valid_from`
       - Set `t_expired = NOW()`
       - Set `status = 'superseded'`
     - Insert new `memory_facts` row with `status = 'active'`, `t_valid = candidate.valid_from`, `supersedes_fact_id = obsolete_fact_ids[0]`.
   - **`ADD`**: Distinct new fact -> insert with initial stability:
     - `stability_days = 7.0 + (salience * 2.5)` (ranges `9.5` to `32.0` days).

### Stage 6: L3 Pedagogical Updates (FSRS + Polish + Patterns)
- Insert generated `polish_cards` (`saved = false` by default).
- Upsert `speaking_patterns` (`occurrence_count += 1`, `last_seen_at = now`).
- For every word in `vocab_evaluations` (and regex/stem fallback hits from user transcript):
  - Increment `spoken_count`, set `last_spoken_at = now`.
  - Update FSRS parameters (`fsrs_stability`, `fsrs_difficulty`, `due_at`, `fsrs_reps`, `fsrs_lapses`).
  - Upgrade `status`: `queued -> spokenInChat` (first natural use), `spokenInChat -> naturalized` (`spoken_count >= 3` and `fsrs_stability >= 10.0`).

---

## Pipeline B — Lifecycle: Ebbinghaus Decay, Soft Archive & Sleep-Time Consolidation

Triggered by `POST /v1/lifecycle/run-decay` (daily) and `POST /v1/lifecycle/run-consolidation` (weekly or every >= 8 unconsolidated episodes) via GCP Cloud Scheduler or local cron.

### 1. Ebbinghaus Retrievability Formula
For any fact $m$ with elapsed time $\Delta t = \text{days since } \texttt{last\_accessed\_at}$ and stability $S = \texttt{stability\_days}$:

$$R(\Delta t) = \exp\left(-\frac{\Delta t}{S}\right)$$

### 2. Spacing-Effect Reinforcement (On Every Real Recall)
Whenever a fact $m$ is selected into a prompt or returned by `recall_memory`:
- Compute current $R = R(\Delta t)$ before updating timestamp.
- Update:
  - `last_accessed_at = NOW()`
  - `access_count = access_count + 1`
  - `stability_days = min(365.0, S * (1.0 + 0.35 * (1.0 - R)))`
  *(Notice: recalling a memory right after creation gives almost zero boost since $1 - R \approx 0$; recalling it weeks later when $R$ dropped to `0.3` strongly cements $S$!)*

### 3. Soft Archiving (Cold Tier — Never Hard Delete)
Daily decay job selects rows where:
- `pinned = FALSE`
- `tier = 'fact'`
- `status = 'active'`
- `age_days >= 14`
- `salience < 5.5`
- $R(\Delta t) < 0.15$

Action: Set `status = 'archived'`, `updated_at = NOW()`.
- Excluded from default retrieval (`status = 'active'`).
- Recoverable whenever `include_archived = true` (explicit historical recall), which automatically restores `status = 'active'` and refreshes `last_accessed_at`!

### 4. Sleep-Time Consolidation (Fragment -> High-Order Insight)
Consolidation job discovers clusters of repetitive low-level facts:
1. Group `status = 'active' AND tier = 'fact' AND pinned = FALSE` facts by `(subject_entity_id, category)` or greedy cosine clustering (`sim >= 0.78`).
2. For any cluster with **`>= 4` facts spanning `>= 2` distinct episodes**:
   - Call `gemini-2.5-flash` to synthesize **1 higher-order Insight** (`tier = 'insight'`, `salience = min(9.5, max_salience + 1.0)`, `stability_days = 45.0`).
   - Insert the new `insight` row into `memory_facts` with embedding.
   - Insert lineage edges into `fact_lineage (parent_fact_id = insight.id, child_fact_id = each_fragment.id)`.
   - Mark the underlying low-salience fragments (`salience < 7.5`) as `status = 'compressed'` so default retrieval surfaces the crisp insight instead of 6 noisy duplicates, while preserving full audit lineage!

---

## Pipeline C — Hybrid Retrieval Engine (Target `< 150ms`, ZERO LLM on Read Path)

Given `(user_id, query, top_k=6, include_archived=false, time_scope=null)`:

1. **Query Embedding**: Embed `query` via `gemini-embedding-001` (`768` dims) — or reuse cached query embedding.
2. **Parallel 3-Way Candidate Retrieval (Single Postgres round-trip or `asyncio.gather`)**:
   - **Branch 1 — Dense Vector Search**: Top 20 `memory_facts` by `1 - (embedding <=> $q_vec)` filtered by `status = 'active'` (plus `'archived'` if `include_archived=true`, plus `'superseded'` if `time_scope == 'past'`).
   - **Branch 2 — Lexical / BM25 + CJK Trigram Search**: Top 20 `memory_facts` ranked by `ts_rank_cd(search_tsv, plainto_tsquery('simple', $q)) + similarity(search_text, $q)` (handles both English words and Chinese substrings like `数据库`!).
   - **Branch 3 — 1-Hop Entity Graph Expansion**:
     - Match Top 3 `entities` via entity vector similarity (`>= 0.75`) or `canonical_name` / `aliases` lexical match.
     - Pull active `memory_facts` linked via `subject_entity_id IN (...) OR object_entity_id IN (...)` ordered by `salience DESC, last_accessed_at DESC` (Top 15).
3. **Reciprocal Rank Fusion (RRF, $k = 60$)**:
   For each candidate fact $m$:
   $$\text{RRF}(m) = \sum_{b \in \{\text{vec}, \text{lex}, \text{graph}\}} \frac{w_b}{60 + \text{rank}_b(m)}$$
   with default weights $w_{\text{vec}} = 1.0$, $w_{\text{lex}} = 0.85$, $w_{\text{graph}} = 0.75$. Normalize $\text{Sim}_{\text{RRF}} \in [0, 1]$.
4. **Composite Re-Ranking**:
   $$\text{Score}(m) = 0.45 \cdot \text{Sim}_{\text{RRF}}(m) + 0.25 \cdot R(\Delta t_m) + 0.20 \cdot \frac{\text{salience}_m}{10} + 0.10 \cdot \text{Centrality}(m)$$
   where $\text{Centrality}(m) = \min(1.0, \log(1 + \text{access\_count}_m + \text{entity\_mentions}) / 4.0)$, plus a small `+0.08` tie-breaker boost for `tier == 'insight'`.
5. **Post-Recall Reinforcement (Fire-and-Forget Async)**:
   For returned Top-K facts, asynchronously trigger Spacing-Effect reinforcement (refresh `last_accessed_at`, `access_count++`, grow `stability_days`).

---

## Pipeline D — Prompt Budget Assembly (`POST /v1/sessions/boot-prompt`)

Strictly packs the Gemini Live `systemInstruction` within a **hard 1,600-token ceiling** (using fast character-heuristic or `tiktoken`/Gemini token estimation, truncating lower-priority items cleanly rather than overflowing):

| Slot | Max Tokens | Source & Sorting | Line Format |
|---|---|---|---|
| **1. Persona & Grounding** | `250` | Companion name, warmth cue, spoken turn rhythm, tool-use instructions (`recall_memory` / `remember_this`), temporal truth rule | System rules + `Today is YYYY-MM-DD (Weekday), HH:mm Asia/Shanghai.` |
| **2. Core Identity** | `300` | `memory_facts` where `pinned = true` AND `status = 'active'` (never decayed) | `- [CORE] {title}: {content}` |
| **3. Active Facts & Insights** | `450` | Top `insight` + high-score `active` `fact` rows (weighted by recency × salience, optionally biased by `scenario` hint) | `- [INSIGHT] {content}` / `- [CURRENT · since YYYY-MM-DD] {title}: {content}` |
| **4. Recent Episodes** | `250` | Latest 2–3 `episodes` sorted by `started_at DESC` | `- [YYYY-MM-DD · {mood_tag}] {title}: {summary}` |
| **5. L3 Fluency Mission** | `250` | Top 3–5 `vocab_items` (`active_today = true` OR `due_at <= NOW()`) + Top 2 unresolved `speaking_patterns` | `- [VOCAB] {word} ({phonetic}) — {meaning_zh}` / `- [PATTERN] {description}` |
| **6. Correction Policy** | `100` | `postChatSummary` / `gentleInline` / `strictNative` rule | Concise policy block |

**Mandatory Grounding Rule in Slot 1**:
- *"If a `[PAST]` fact conflicts with a `[CURRENT]` fact, treat `[CURRENT]` as today's reality and `[PAST]` only as historical context."*
- *"If the user asks about past events, people, preferences, or earlier conversations not shown above, call `recall_memory` silently before answering—never fabricate memories."*
