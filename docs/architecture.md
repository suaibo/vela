# Vela Architecture

Vela is a Flutter client for spoken-English practice paired with Gemini Live / REST APIs and an optional self-hosted personal memory service.

## High-Level System Overview

```mermaid
flowchart LR
    subgraph Client["Flutter Client (Android / Web / Desktop)"]
        UI["Screens & Stage\nTalk · Memory · Vocab · Settings\n3D Sailboat (WebView + Three.js)"]
        CTRL["VelaController\nSession · Timing · Working Context"]
        AUDIO["Audio Pipeline\n16 kHz Mic PCM · Android AudioTrack 24 kHz"]
        LOCAL["Local Storage\nSQLite (vela_memory.db)\nSharedPreferences · SecureStorage"]
        UI <--> CTRL
        CTRL <--> AUDIO
        CTRL <--> LOCAL
    end

    subgraph Provider["AI Provider (User API Key)"]
        LIVE["Gemini Live WebSocket\nBi-directional Audio + Tool Calls"]
        REST["Gemini REST API\nText Fallback · Post-Chat Polish"]
    end

    subgraph Backend["Optional Self-Hosted Memory Service (Loopback / HTTPS)"]
        API["FastAPI (/v1/*)\nBearer Auth · Idempotent Receipts"]
        PG["PostgreSQL + pgvector\nTemporal Facts · Vocab Evidence"]
        INF["Local Inference\nllama.cpp (Qwen2.5-1.5B)\nONNX (multilingual-e5-small)"]
        API <--> PG
        API <--> INF
    end

    CTRL <-->|"WSS (audio, transcripts, tools)"| LIVE
    CTRL <-->|"HTTPS (JSON)"| REST
    CTRL <-->|"HTTPS / Loopback HTTP"| API
```

## 1. Client Architecture (`lib/`)

| Layer | Key Files | Responsibility |
| --- | --- | --- |
| Screens & Shell | [home_shell.dart](../lib/screens/home_shell.dart), [talk_screen.dart](../lib/screens/talk_screen.dart), [memory_screen.dart](../lib/screens/memory_screen.dart), [vocab_screen.dart](../lib/screens/vocab_screen.dart), [settings_screen.dart](../lib/screens/settings_screen.dart) | Adaptive mobile bottom bar / desktop sidebar, live talk dock, full-screen captions, memory review, vocabulary list, and settings. |
| Controller | [vela_controller.dart](../lib/state/vela_controller.dart) | Owns session lifecycle, turn timing, interruption handling, working-context packaging, local persistence, and personal backend synchronization. |
| Voice & Transport | [gemini_live_service.dart](../lib/services/gemini_live_service.dart), [gemini_rest_service.dart](../lib/services/gemini_rest_service.dart), [audio_engine.dart](../lib/services/audio_engine.dart) | WebSocket Live transport, REST fallback/polish, 16 kHz microphone streaming (`realtimeInput.audio`), and 24 kHz PCM playback. |
| Native Android Audio | [MainActivity.kt](../android/app/src/main/kotlin/com/vela/speak/vela/MainActivity.kt), [audio_player_io.dart](../lib/services/audio_player_io.dart) | Streaming `AudioTrack` playback (`com.vela.speak.vela/pcm_player`) with generation-guarded interruption flushing to prevent audio chunk stutter or stale queue subtraction. |
| 3D Sailboat Stage | [vela_sailboat_stage.dart](../lib/widgets/vela_sailboat_stage.dart), [vela_3d.js](../assets/stage/vela_3d.js), [vela_stage_asset_server_io.dart](../lib/widgets/vela_stage_asset_server_io.dart) | Local loopback asset server + WebView Three.js harbor scene, preceded by theme-matched static first-frame posters (`assets/stage/harbor-*.png`) for instant startup and reduced-motion fallback. |
| Storage | [vela_storage_io.dart](../lib/data/vela_storage_io.dart), [personal_service_credentials.dart](../lib/data/personal_service_credentials.dart) | On-device SQLite (`vela_memory.db`) for episodes, memories, vocabulary, and daily progress; secure storage for API keys and bearer tokens. |
| Demo Engine | [demo_companion_engine.dart](../lib/services/demo_companion_engine.dart) | Offline text-demo responses so new users can explore the full conversation, end-session, and recap loop without an API key. |

## 2. Voice Session & Continuity

- **Live voice pipeline:** Captures 16 kHz mono PCM from the microphone, streams chunks over Gemini Live WebSocket, receives 24 kHz mono PCM plus streaming input/output transcriptions, and plays audio directly through Android `AudioTrack`.
- **Context compression & resumption:** Enables Gemini Live sliding-window context compression and session resumption handles. When the server sends a `GoAway` notice, Vela waits for a fresh resumable handle (falling back to the latest valid handle near deadline) and reconnects cleanly within the active call.
- **Practice timing:** Timer starts on the first non-empty learner text turn or finalized learner speech transcription and stops on hang-up. Silent/empty calls do not count toward daily speaking goals.
- **Three operating modes:**
  1. **Text Demo (no key):** Local deterministic responses; isolated from personal memory backend.
  2. **Standalone Gemini (API key only):** Live voice + REST recap/extraction stored locally on device.
  3. **Gemini + Personal Memory Service:** Live voice with read-only recall/clarification/wording tools during calls, plus atomic transaction commit on hang-up.

## 3. Working Context & Persistent Memory

Vela separates short-term call context from long-term structured memory so conversations stay focused without hoarding full transcripts:

| Layer | Where It Lives | Budget / Retention | Purpose |
| --- | --- | --- | --- |
| Working Context | Client RAM ([working_context.dart](../lib/services/working_context.dart)) | Max 6,400 UTF-8 bytes per packet (recent 16 turns + up to 2 relevant earlier exchanges) | Returned to Gemini via `recall_session_context` or attached to REST turns. Discarded when process exits. |
| Episodic Receipts | PostgreSQL `vela.session_receipt` (or local SQLite) | Session UUID, first/last turn timestamps, turn count, duration, saved fact count, SHA-256 submission digest | Supports idempotent hang-up retries, cross-device history (`GET /v1/episodes`), and 7-day progress (`GET /v1/progress/daily`). |
| Structured Temporal Facts | PostgreSQL `vela.fact_event` + pgvector | Subject, field, value (or `NULL` retraction), `effective_at`, `source_session_id`, `ETag` version | Tracks verifiable learner facts (`home_city`, `practice_partner`, `practice_date`, `database_exam`, `feedback_timing`, `speaking_goal`, `preferred_topic`, `used_expression`) with full revision history and as-of queries. |
| Vocabulary Evidence | PostgreSQL `vela.vocab_*` | Up to 8 example sentences/session (max 240 chars each) + explicit borrowed expressions | Distinguishes assistant modeling, immediate repetition, and later independent use. |

### Retrieval & Clarification Pipeline (`backend/memory/`)

1. **Deterministic structured queries first:** Questions about the last session, supported temporal/partner relationships, or vocabulary attribution resolve directly against SQL history (`api.py`, `retrieval.py`). Missing links or retracted facts return `unknown` rather than guessing.
2. **Hybrid fallback recall:** Other queries run two-way recall over active facts (top-16 `multilingual-e5-small` cosine similarity union top-16 lexical matches), scored by vector similarity, lexical hit count, field importance, and recency decay, returning at most 3 sourced candidates within a 4,096-byte budget.
3. **Human-in-the-loop clarification ([clarification.py](../backend/memory/clarification.py)):** Ambiguous in-call name corrections (e.g., *"I got one of those names wrong"*) never silently overwrite stored facts. Vela asks one targeted disambiguation question, binds the answer to the exact spoken order, and only commits updates on explicit confirmation at hang-up.
4. **Atomic idempotent commit ([ingestion.py](../backend/memory/ingestion.py)):** At hang-up, the client sends a deterministic UUID and payload digest (`PUT /v1/sessions/{uuid}`). Facts, vectors, vocabulary evidence, and the receipt commit in one PostgreSQL transaction. Retries or reopen checks (`GET /v1/sessions/{uuid}/receipt`) reconcile safely without duplicating data.

## 4. Vocabulary Attribution Model

Vela avoids conflating "mentioned once" with "mastered":

- **Local standalone mode:** Counts mentions (at most once per word per session) and displays them as mentions without auto-promoting self-assessed mastery status.
- **Personal memory service:** Records sentence-level evidence with speaker and timing attribution:
  - `assistant_use` (with `assistant_first` flag when the companion introduced the phrase)
  - `user_followup` (learner repeated right after the companion's cue)
  - `user_after_cue` (learner reused the phrase later in the same session)
  - `user_first` (learner produced the phrase independently first in the session)
  - `user_order_unknown` (ordering cannot be established)
- **Borrowed phrases ("How to say?"):** When the learner explicitly asks how to express an idea in English, Vela offers a short natural phrase (`POST /v1/vocab/wording`). The learner chooses during review whether to save it to their vocabulary list (`PUT /v1/vocab/borrowed/{id}/accept`), preserving its origin.
- **Optional Exam Catalog:** Ships an offline subset of 4,801 Kaoyan words derived from ECDICT (`backend/memory/data/kaoyan.csv`) searchable via `GET /v1/vocab/catalog`.

## 5. HTTP API Contract

Complete sanitized request/response fixtures for the personal memory backend (44 endpoints/scenarios including `ETag`/`If-Match` `409`/`412` concurrency checks, pagination, and error codes) are maintained in [docs/V1_API_EXAMPLES.json](V1_API_EXAMPLES.json) and verified continuously by [test/v1_contract_client_test.dart](../test/v1_contract_client_test.dart).
