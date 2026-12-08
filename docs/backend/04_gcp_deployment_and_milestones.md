# 04. Backend Project Structure, GCP Deployment & Build Milestones

## 1. Target Directory Structure (`D:\english\backend\`)

```text
backend/
├── pyproject.toml                  # Python 3.12+, FastAPI, uvicorn, sqlalchemy[asyncio], asyncpg, pgvector, pydantic-settings, httpx, alembic, pytest, pytest-asyncio
├── Dockerfile                      # Multi-stage slim Python 3.12 image for GCP Cloud Run / GCE
├── docker-compose.yml              # Local & GCE single-VM stack: postgres (pgvector/pgvector:pg16) + api + optional caddy
├── .env.example                    # Documented env vars (NEVER commit real secrets)
├── alembic.ini
├── alembic/
│   └── versions/
│       └── 0001_initial_schema.py  # Exact DDL from 01_architecture_and_schema.md
├── app/
│   ├── main.py                     # FastAPI app factory, CORS, lifespan, error handlers
│   ├── config.py                   # Pydantic Settings (DB URL, Gemini key, Gemini base URL proxy, Bearer token, budgets)
│   ├── auth.py                     # Constant-time Bearer token dependency
│   ├── db/
│   │   ├── session.py              # Async SQLAlchemy engine & session dependency
│   │   └── models.py               # ORM models matching 01_architecture_and_schema.md
│   ├── schemas/
│   │   ├── common.py               # CamelCase BaseModel base class
│   │   ├── memory.py               # MemoryFact, GraphResponse, RecallRequest/Response
│   │   ├── episode.py              # EpisodeIngestRequest, JobStatusResponse
│   │   ├── vocab.py                # VocabItem, FsrsReviewRequest, PolishCard, DailyProgress
│   │   └── session.py              # BootPromptRequest/Response, HowToSayRequest/Response
│   ├── providers/
│   │   ├── interfaces.py           # Abstract EmbeddingClient & LlmExtractorClient
│   │   └── gemini_provider.py      # Real Gemini REST client (supports custom GEMINI_BASE_URL for proxy!)
│   ├── repositories/
│   │   ├── interfaces.py           # Abstract MemoryGraphStore
│   │   └── postgres_store.py       # Concrete pgvector + FTS + 1-hop SQL Graph implementation
│   ├── services/
│   │   ├── ebbinghaus.py           # Pure math: retrievability R(dt), spacing stability update, archive predicate
│   │   ├── fsrs.py                 # Pure math: FSRS v4/v5 scheduling for spoken vocabulary
│   │   ├── ingestion_service.py    # 7-stage async ingestion + entity resolution + bi-temporal conflict resolution
│   │   ├── retrieval_service.py    # 3-way hybrid search + RRF + composite re-ranker + async recall boost
│   │   ├── consolidation_service.py# Sleep-Time clustering + Insight synthesis + fact_lineage + compression
│   │   └── prompt_assembler.py     # Strict 6-slot 1,600-token budget assembler + Gemini Live tools payload
│   └── api/
│       ├── health.py
│       ├── sessions.py
│       ├── memory.py
│       ├── episodes.py
│       ├── vocab.py
│       └── lifecycle.py
└── tests/
    ├── conftest.py                 # Fake EmbeddingClient (deterministic vectors) & Fake LlmExtractorClient
    ├── test_ebbinghaus_and_fsrs.py # Pure math & boundary tests
    ├── test_ingestion_bitemporal.py# ADD / REINFORCE / SUPERSEDE / NOOP + entity dedup tests
    ├── test_retrieval_hybrid.py    # Vector + BM25/trigram + 1-hop graph + RRF + archived recovery tests
    ├── test_consolidation.py       # Fragment clustering -> Insight creation -> DERIVED_FROM lineage tests
    ├── test_prompt_assembler.py    # Hard token cap & slot ordering & temporal tag tests
    └── test_api_contracts.py       # End-to-end FastAPI TestClient auth, CRUD, boot-prompt, camelCase Flutter alignment
```

---

## 2. Environment Variables (`.env.example`)

```env
APP_ENV=development
VELA_API_TOKEN=change-me-to-a-long-random-secret
DATABASE_URL=postgresql+asyncpg://vela:vela_secret@localhost:5432/vela

# Gemini API (used server-side for embeddings, ingestion extraction, consolidation, how-to-say)
GEMINI_API_KEY=your-gemini-api-key
GEMINI_BASE_URL=https://generativelanguage.googleapis.com
GEMINI_EXTRACT_MODEL=gemini-2.5-flash
GEMINI_EMBED_MODEL=gemini-embedding-001
EMBEDDING_DIM=768

# CORS (comma-separated)
ALLOWED_ORIGINS=http://127.0.0.1:8765,http://localhost:8765,http://localhost:3000

# Prompt & Lifecycle Tuning
DEFAULT_PROMPT_TOKEN_BUDGET=1600
ARCHIVE_RETRIEVABILITY_THRESHOLD=0.15
CONSOLIDATION_MIN_CLUSTER_SIZE=4
```

---

## 3. Google Cloud Deployment Options

### Option 1 — Single GCE VM (`e2-small`, 2 vCPU / 2GB RAM) + Docker Compose (Lowest Complexity)
- Runs `pgvector/pgvector:pg16` + `vela-api` + `caddy` (automatic Let's Encrypt HTTPS for your custom domain) in one `docker-compose.yml`.
- Add two system cron jobs calling `POST /v1/lifecycle/run-decay` (03:00 daily) and `POST /v1/lifecycle/run-consolidation` (04:00 Sunday) with `Authorization: Bearer $VELA_API_TOKEN`.
- Optional bonus: Caddy on the same GCP VM can ALSO reverse-proxy `/gemini-proxy/*` → `generativelanguage.googleapis.com` (authenticated by your token) so your Flutter client in China reaches Gemini Live reliably over HTTPS/WSS!

### Option 2 — GCP Cloud Run (Serverless) + Managed Postgres (`pgvector`) + Cloud Scheduler
- Containerize `backend/Dockerfile` (`uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8080}`) and deploy to Cloud Run (`min-instances=0` for near-\$0 cost or `1` for zero cold-start latency during voice calls).
- Connect to Cloud SQL for PostgreSQL (or Neon / Supabase Postgres with `pgvector` enabled).
- Configure two **Google Cloud Scheduler** HTTP jobs to trigger `/v1/lifecycle/run-decay` and `/v1/lifecycle/run-consolidation`.

---

## 4. Incremental Build Milestones for GPT (Execute Strictly in Order)

### Milestone M1 — Project Skeleton, Config, Auth & Database Schema
- Initialize `backend/` (`pyproject.toml`, `Dockerfile`, `docker-compose.yml`, `.env.example`, `app/config.py`, `app/auth.py`).
- Implement SQLAlchemy ORM models + Alembic migration `0001_initial_schema.py` matching `01_architecture_and_schema.md` verbatim.
- Implement `GET /health` and Bearer auth middleware.
- **Verify**: `pytest` passes config/auth/health tests; `docker compose up -d postgres && alembic upgrade head` succeeds cleanly.

### Milestone M2 — Pure Domain Math (`ebbinghaus.py`, `fsrs.py`, `prompt_assembler.py`)
- Implement exact Ebbinghaus retrievability $R(\Delta t)$, spacing-effect stability reinforcement, archive predicate, FSRS scheduler, and 6-slot Token-Budget Prompt Assembler.
- **Verify**: `pytest tests/test_ebbinghaus_and_fsrs.py tests/test_prompt_assembler.py` 100% green, asserting hard token cap enforcement and temporal tags (`[CORE]`, `[CURRENT]`, `[PAST]`, `[INSIGHT]`).

### Milestone M3 — Gemini Provider & 7-Stage Async Ingestion with Bi-Temporal Conflict Resolution
- Implement `providers/gemini_provider.py` (embedding batch + structured JSON extraction + reconciliation judge, honoring `GEMINI_BASE_URL`).
- Implement `services/ingestion_service.py` (`ADD / REINFORCE / SUPERSEDE / NOOP`, entity deduplication, L3 polish/pattern/FSRS updates, idempotent `ingestion_jobs`).
- Implement `POST /v1/episodes/ingest`, `GET /v1/jobs/{jobId}`, and `POST /v1/memory/remember`.
- **Verify**: `pytest tests/test_ingestion_bitemporal.py` proves:
  1. Contradicting fact closes `t_invalid` & sets `status='superseded'` on old fact while inserting new `active` fact with `supersedes_fact_id`.
  2. Reaffirmed fact reinforces stability without creating duplicates.
  3. Duplicate `idempotencyKey` does not double-ingest.

### Milestone M4 — Zero-LLM Hybrid Retrieval Engine & Session Boot Endpoint
- Implement `repositories/postgres_store.py` & `services/retrieval_service.py` (Dense `pgvector` + FTS/trigram + 1-hop Entity Graph CTE → RRF → Composite Re-Ranker + async recall stability boost).
- Implement `POST /v1/memory/recall` and `POST /v1/sessions/boot-prompt` (returning `geminiLiveTools`).
- **Verify**: `pytest tests/test_retrieval_hybrid.py` proves 3-way fusion, archived fact recovery when `includeArchived=true`, and zero LLM calls on read path.

### Milestone M5 — Lifecycle Jobs (Decay / Soft Archive / Sleep-Time Consolidation) & Full CRUD APIs
- Implement `services/consolidation_service.py` (clustering >= 4 related facts -> `insight` node + `fact_lineage` + `compressed` source fragments).
- Implement all remaining CRUD & Graph routes from `03_api_contract_and_live_tools.md` (`/v1/memories`, `/v1/memories/graph`, `/v1/vocab`, `/v1/polish-cards`, `/v1/episodes`, `/v1/daily-progress`, `/v1/assist/how-to-say`, `/v1/lifecycle/*`).
- **Verify**: `pytest tests/test_consolidation.py tests/test_api_contracts.py` 100% green; every JSON response verified in camelCase compatible with Flutter `lib/models/vela_models.dart`.

### Milestone M6 — Seed Script, Smoke Test & Deployment Verification
- Provide `scripts/seed_user.py` and `scripts/smoke_e2e.py` exercising the full loop (`boot-prompt -> ingest -> recall -> decay -> consolidation`).
- Update `backend/README.md` with exact local Docker & Google Cloud deployment commands.
- **Verify**: Full `pytest` suite passes with 0 failures and clean `ruff check`.
