# Vela Backend Specification — GPT Handoff Guide

This folder contains the complete, unambiguous engineering specification for **Vela v2.0 Backend** — a production-grade personal AI memory & English-fluency service built to pair with the existing Flutter client (`lib/`) in this repository (`D:\english`).

## What Already Exists in This Repo
- **Flutter Client (`lib/`)**: Cross-platform Android / Web / Windows UI (`Talk`, `Memory`, `Vocab`, `Studio`), 7 custom 60fps Lottie animations (`assets/animations/`), Gemini Live `BidiGenerateContent` WebSocket client (`lib/services/gemini_live_service.dart`), and local models (`lib/models/vela_models.dart`).
- **What Is Missing (Your Job)**: A real cloud backend under `backend/` (Python 3.12 + FastAPI + PostgreSQL 16 with `pgvector` + FTS + Bi-Temporal Property Graph) that replaces the v0.1 flat local storage & naive prompt dumping with a true 4-tier memory system deployable on Google Cloud.

## Read the Specs in Exact Order
1. [01_architecture_and_schema.md](01_architecture_and_schema.md) — Core architectural philosophy (Graphiti-inspired Bi-Temporal Graph + Ebbinghaus Decay + Sleep-Time Consolidation + FSRS English Layer) and complete PostgreSQL 16 + `pgvector` DDL schema.
2. [02_memory_pipelines.md](02_memory_pipelines.md) — Exact algorithms for Async Ingestion (7 stages including Conflict Resolution), Ebbinghaus Forgetting & Consolidation, Zero-LLM Hybrid Retrieval (`<150ms`), and Token-Budgeted Prompt Assembly.
3. [03_api_contract_and_live_tools.md](03_api_contract_and_live_tools.md) — Exact REST API endpoints, JSON payloads aligned with Flutter `lib/models/vela_models.dart`, Authentication, and Gemini Live Function Calling (`recall_memory` / `remember_this`) schemas.
4. [04_gcp_deployment_and_milestones.md](04_gcp_deployment_and_milestones.md) — Target `backend/` directory layout, Docker / Google Cloud deployment configs, security requirements, and step-by-step Milestones (`M1`–`M6`) with verification criteria.

---

## Copy-Paste Starter Prompt for GPT

> You are building the production backend (`backend/`) for **Vela**, an always-on spoken English voice companion app whose Flutter client lives in this repository (`lib/`).
>
> **Step 0 (Mandatory):** Read all four specification files under `docs/backend/` completely (`01_architecture_and_schema.md`, `02_memory_pipelines.md`, `03_api_contract_and_live_tools.md`, `04_gcp_deployment_and_milestones.md`), and also inspect `lib/models/vela_models.dart` to verify 100% JSON compatibility.
>
> **Core Engineering Red Lines:**
> 1. Never cut corners on the memory lifecycle: implement true bi-temporal edge invalidation (`t_valid` / `t_invalid`, `supersedes_fact_id`), Ebbinghaus retrievability decay & recall reinforcement, soft archiving (`active -> archived`, never destructive hard delete), and sleep-time consolidation (`DERIVED_FROM` insight lineage).
> 2. **Zero LLM calls on the retrieval/read path** (`/v1/memory/recall`, `/v1/sessions/boot-prompt`) — target `<150ms` P95 via PostgreSQL `pgvector` + FTS + 1-hop SQL graph expansion + RRF + composite re-ranking.
> 3. **All ingestion is async & idempotent** — never block the user's live voice experience.
> 4. Keep storage behind clean repository interfaces (`MemoryRepository`, `EmbeddingProvider`, `LlmExtractor`) so unit/integration tests run cleanly with mocked Gemini providers and optional future swap to Qdrant/Neo4j remains trivial.
> 5. Execute **strictly milestone by milestone (`M1` through `M6` in `04_gcp_deployment_and_milestones.md`)**. After each milestone, run `pytest` and verify every test passes before proceeding to the next milestone.
