# 01. System Architecture & Database Schema

## 1. Architectural Direction & Rationale

Vela is a **single-user (or small-user-base), always-on spoken English companion** using Gemini Live native audio (`BidiGenerateContent`). Its memory system obeys three real constraints:
1. **Personal Time-Evolving Scale**: ~5,000–50,000 atomic facts/edges over years of daily chat. Accuracy of **temporal state transitions** ("had an exam tomorrow" -> "finished the exam and felt clear") matters far more than massive horizontal sharding.
2. **Real-Time Voice Latency Budget**: Mid-call dynamic recall (`recall_memory` tool call from Gemini Live) must return in **< 150ms P95** with **ZERO LLM calls on the read path**.
3. **Google Cloud Pragmatism**: Clean deployment on a low-RAM GCP VM (`e2-small` 2GB Docker Compose) or Cloud Run + Managed Postgres (`pgvector`), avoiding heavy JVM operational tax (e.g., idle 1–2GB Neo4j RAM) and distributed dual-write consistency bugs.

### Adopted Design Paradigm
- **Borrowed from Graphiti (Zep)**: Bi-temporal knowledge graph (`t_valid / t_invalid`, `t_created / t_expired`), non-destructive contradiction invalidation (`superseded`), and zero-LLM hybrid retrieval (`BM25 + Dense Vector + Graph Expansion`).
- **Rejected from Cognee**: Heavy batch document ETL/ontology construction designed for static corporate corpora (PDFs/wikis).
- **Added specifically for Vela**:
  1. **Ebbinghaus Forgetting & Spacing-Effect Reinforcement** (`stability_days`, `last_accessed_at`, soft archiving to cold tier).
  2. **Sleep-Time Memory Consolidation** (clustering frequent scattered episodic fragments into higher-order `insight` nodes with `fact_lineage`).
  3. **L3 Procedural Fluency Layer** (FSRS spaced repetition tied to real spoken usage + recurring Chinglish error patterns).

---

## 2. Four-Tier Memory Stratification

| Tier | Name | Primary Tables | Role & Lifetime |
|---|---|---|---|
| **L0** | Working Memory | Managed by Gemini Live (`slidingWindow` + `sessionResumption`) | Live turn audio/context; persisted into L1 on session end or periodic checkpoint. |
| **L1** | Episodic Memory | `episodes` | Chronological dialogue transcripts, mood tags, concise summaries; serves as provenance for L2/L3. |
| **L2** | Bi-Temporal Semantic Graph | `entities`, `memory_facts`, `fact_lineage` | Pinned Core Identity (`tier='core'`), time-bounded atomic facts/edges (`tier='fact'`), and synthesized high-level insights (`tier='insight'`). |
| **L3** | Procedural Fluency Memory | `vocab_items`, `polish_cards`, `speaking_patterns`, `daily_progress` | Spoken vocabulary mastery (FSRS), post-chat native polish cards, recurring speaking error patterns, and guilt-free daily streak. |

---

## 3. PostgreSQL 16 + `pgvector` Canonical DDL Schema

> **Requirement**: Enable `vector` (`pgvector`) and `pg_trgm` (for CJK / fuzzy lexical fallback alongside `tsvector`).
> **Embedding Dimension**: `768` (aligned with Google `gemini-embedding-001` / `text-embedding-004` configured with `outputDimensionality = 768` for optimal HNSW speed & memory footprint).

```sql
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "vector";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- ============================================================
-- 0. User & Companion Profile (Multi-user ready, default single user)
-- ============================================================
CREATE TABLE users (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    external_key    TEXT UNIQUE NOT NULL,          -- e.g., 'default' or auth subject
    display_name    TEXT NOT NULL DEFAULT 'Mint',
    timezone        TEXT NOT NULL DEFAULT 'Asia/Shanghai',
    companion_name  TEXT NOT NULL DEFAULT 'Vela',
    voice_name      TEXT NOT NULL DEFAULT 'Aoede',
    warmth_level    REAL NOT NULL DEFAULT 0.72,
    correction_style TEXT NOT NULL DEFAULT 'postChatSummary', -- postChatSummary | gentleInline | strictNative
    floor_minutes   INTEGER NOT NULL DEFAULT 3,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================
-- 1. L1 Episodic Memory (Conversation Sessions & Checkpoints)
-- ============================================================
CREATE TABLE episodes (
    id                      TEXT PRIMARY KEY,       -- matches Flutter 'ep_<uuid>'
    user_id                 UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title                   TEXT NOT NULL,
    summary                 TEXT NOT NULL,
    mood_tag                TEXT NOT NULL DEFAULT 'Calm',
    scenario                TEXT,
    started_at              TIMESTAMPTZ NOT NULL,
    ended_at                TIMESTAMPTZ,
    duration_seconds        INTEGER NOT NULL DEFAULT 0,
    turn_count              INTEGER NOT NULL DEFAULT 0,
    transcript_json         JSONB NOT NULL DEFAULT '[]'::jsonb,
    memories_extracted_count INTEGER NOT NULL DEFAULT 0,
    polish_cards_count      INTEGER NOT NULL DEFAULT 0,
    consolidated            BOOLEAN NOT NULL DEFAULT FALSE,
    embedding               vector(768),
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_episodes_user_started ON episodes (user_id, started_at DESC);
CREATE INDEX idx_episodes_embedding ON episodes USING hnsw (embedding vector_cosine_ops);

-- ============================================================
-- 2. L2 Semantic Graph — Entities (Graph Nodes)
-- ============================================================
CREATE TABLE entities (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    canonical_name  TEXT NOT NULL,                  -- e.g., 'Database Systems Exam', 'Kaoyan Prep', 'User'
    entity_type     TEXT NOT NULL,                  -- person | goal | course | habit | topic | place | media | emotion
    aliases         TEXT[] NOT NULL DEFAULT '{}',   -- e.g., ARRAY['数据库考试', 'DB exam']
    summary         TEXT NOT NULL DEFAULT '',
    mention_count   INTEGER NOT NULL DEFAULT 1,
    last_seen_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    embedding       vector(768),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_id, canonical_name)
);

CREATE INDEX idx_entities_user_type ON entities (user_id, entity_type);
CREATE INDEX idx_entities_embedding ON entities USING hnsw (embedding vector_cosine_ops);
CREATE INDEX idx_entities_name_trgm ON entities USING gin (canonical_name gin_trgm_ops);

-- ============================================================
-- 3. L2 Semantic Graph — Bi-Temporal Memory Facts (Edges + Atomic Facts)
-- ============================================================
-- category MUST strictly align with Flutter MemoryCategory enum names:
--   'lifeAndStudy' | 'preferences' | 'peopleAndStories' | 'goalsAndHabits' | 'englishStyle'
CREATE TABLE memory_facts (
    id                  TEXT PRIMARY KEY,           -- matches Flutter 'mem_<uuid>'
    user_id             UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    tier                TEXT NOT NULL DEFAULT 'fact', -- 'core' | 'fact' | 'insight'
    category            TEXT NOT NULL DEFAULT 'lifeAndStudy',
    title               TEXT NOT NULL,              -- <= 24 chars concise label for Flutter UI
    content             TEXT NOT NULL,              -- atomic fact statement

    -- Property Graph Edge fields (optional object_entity_id for unary/attribute facts)
    subject_entity_id   UUID REFERENCES entities(id) ON DELETE SET NULL,
    predicate           TEXT NOT NULL DEFAULT 'relates_to', -- e.g., 'preparing_for', 'completed', 'prefers', 'struggles_with'
    object_entity_id    UUID REFERENCES entities(id) ON DELETE SET NULL,

    -- Bi-Temporal Validity Windows (Graphiti-inspired)
    t_valid             TIMESTAMPTZ NOT NULL DEFAULT NOW(), -- real-world validity start
    t_invalid           TIMESTAMPTZ,                        -- NULL = still true in reality
    t_created           TIMESTAMPTZ NOT NULL DEFAULT NOW(), -- DB ingestion time
    t_expired           TIMESTAMPTZ,                        -- DB invalidation time (when superseded)

    -- Lifecycle & Ebbinghaus Retention State
    status              TEXT NOT NULL DEFAULT 'active',     -- 'active' | 'superseded' | 'archived' | 'compressed'
    pinned              BOOLEAN NOT NULL DEFAULT FALSE,     -- pinned => immune to decay, always in Core slot
    supersedes_fact_id  TEXT REFERENCES memory_facts(id) ON DELETE SET NULL,
    confidence          REAL NOT NULL DEFAULT 0.85,         -- 0.0..1.0
    salience            REAL NOT NULL DEFAULT 5.0,          -- 1.0..10.0 importance / emotional weight
    stability_days      REAL NOT NULL DEFAULT 14.0,         -- Ebbinghaus S (grows on spacing recall)
    access_count        INTEGER NOT NULL DEFAULT 0,
    last_accessed_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- Provenance & Search Indexes
    source_episode_id   TEXT REFERENCES episodes(id) ON DELETE SET NULL,
    embedding           vector(768),
    search_text         TEXT NOT NULL DEFAULT '',           -- title + ' ' + content + ' ' + predicate + entity aliases
    search_tsv          tsvector GENERATED ALWAYS AS (to_tsvector('simple', search_text)) STORED,

    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_facts_user_status ON memory_facts (user_id, status, pinned DESC);
CREATE INDEX idx_facts_subject ON memory_facts (user_id, subject_entity_id) WHERE status = 'active';
CREATE INDEX idx_facts_object ON memory_facts (user_id, object_entity_id) WHERE status = 'active';
CREATE INDEX idx_facts_embedding ON memory_facts USING hnsw (embedding vector_cosine_ops);
CREATE INDEX idx_facts_tsv ON memory_facts USING gin (search_tsv);
CREATE INDEX idx_facts_trgm ON memory_facts USING gin (search_text gin_trgm_ops);

-- ============================================================
-- 4. Fact Lineage (Consolidation / DERIVED_FROM Graph)
-- ============================================================
CREATE TABLE fact_lineage (
    parent_fact_id  TEXT NOT NULL REFERENCES memory_facts(id) ON DELETE CASCADE, -- higher-order 'insight'
    child_fact_id   TEXT NOT NULL REFERENCES memory_facts(id) ON DELETE CASCADE, -- source 'fact'
    relation        TEXT NOT NULL DEFAULT 'derived_from',
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (parent_fact_id, child_fact_id)
);

-- ============================================================
-- 5. L3 Procedural Fluency — Vocabulary (with FSRS Spaced Repetition)
-- ============================================================
-- status aligns with Flutter VocabStatus: 'queued' | 'spokenInChat' | 'naturalized'
CREATE TABLE vocab_items (
    id              TEXT PRIMARY KEY,               -- matches Flutter 'voc_<uuid>'
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    word            TEXT NOT NULL,
    phonetic        TEXT NOT NULL DEFAULT '',
    meaning_zh      TEXT NOT NULL DEFAULT '',
    example_en      TEXT NOT NULL DEFAULT '',
    active_today    BOOLEAN NOT NULL DEFAULT TRUE,
    status          TEXT NOT NULL DEFAULT 'queued',
    spoken_count    INTEGER NOT NULL DEFAULT 0,
    last_spoken_at  TIMESTAMPTZ,

    -- FSRS Spaced-Repetition Fields
    fsrs_difficulty REAL NOT NULL DEFAULT 5.0,
    fsrs_stability  REAL NOT NULL DEFAULT 1.0,
    fsrs_reps       INTEGER NOT NULL DEFAULT 0,
    fsrs_lapses     INTEGER NOT NULL DEFAULT 0,
    due_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_id, word)
);

CREATE INDEX idx_vocab_user_due ON vocab_items (user_id, active_today DESC, due_at ASC);

-- ============================================================
-- 6. L3 Procedural Fluency — Native Polish Cards & Speaking Error Patterns
-- ============================================================
CREATE TABLE polish_cards (
    id                  TEXT PRIMARY KEY,           -- matches Flutter 'pol_<uuid>'
    user_id             UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    source_episode_id   TEXT REFERENCES episodes(id) ON DELETE SET NULL,
    you_said            TEXT NOT NULL,
    native_way          TEXT NOT NULL,
    why_better          TEXT NOT NULL,
    error_tag           TEXT,                       -- e.g., 'tense_shift' | 'chinglish_literal' | 'preposition'
    saved               BOOLEAN NOT NULL DEFAULT FALSE,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE speaking_patterns (
    id                  UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id             UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    pattern_key         TEXT NOT NULL,              -- e.g., 'past_tense_drop', 'literal_very_empty'
    description         TEXT NOT NULL,              -- concise coaching note injected into L3 prompt slot
    occurrence_count    INTEGER NOT NULL DEFAULT 1,
    last_seen_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved            BOOLEAN NOT NULL DEFAULT FALSE,
    UNIQUE (user_id, pattern_key)
);

-- ============================================================
-- 7. Daily Guilt-Free Floor Progress & Async Ingestion Jobs
-- ============================================================
CREATE TABLE daily_progress (
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    date_key        TEXT NOT NULL,                  -- 'yyyy-MM-dd' in user's local timezone
    spoken_seconds  INTEGER NOT NULL DEFAULT 0,
    turns_count     INTEGER NOT NULL DEFAULT 0,
    floor_met       BOOLEAN NOT NULL DEFAULT FALSE,
    full_flow_met   BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, date_key)
);

CREATE TABLE ingestion_jobs (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    episode_id      TEXT NOT NULL REFERENCES episodes(id) ON DELETE CASCADE,
    idempotency_key TEXT UNIQUE NOT NULL,
    status          TEXT NOT NULL DEFAULT 'queued', -- queued | processing | succeeded | failed
    stage           TEXT NOT NULL DEFAULT 'init',
    result_summary  JSONB NOT NULL DEFAULT '{}'::jsonb,
    error_message   TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at    TIMESTAMPTZ
);
```

---

## 4. Optional Swappable Storage Note (Clean Repository Boundaries)

All database reads/writes MUST sit behind Python Protocol / ABC interfaces:
- `MemoryGraphStore` (default: `PostgresMemoryGraphStore` using `pgvector` + SQL CTEs; future swappable adapter: `QdrantNeo4jMemoryGraphStore` if the user ever wants dedicated Qdrant + Neo4j Browser visualization).
- `EmbeddingClient` (default: Google `gemini-embedding-001` at `768` dims, configurable proxy base URL!).
- `LlmExtractorClient` (default: Google `gemini-2.5-flash` with JSON schema output, configurable proxy base URL!).
