# 03. REST API Contract & Gemini Live Tool Calling Spec

## 1. Conventions & Security

- **Base Prefix**: `/v1`
- **Authentication**: All `/v1/*` routes MUST require `Authorization: Bearer <VELA_API_TOKEN>` (constant-time compare via `hmac.compare_digest`). Only `GET /health` is public.
- **CORS**: Configurable `ALLOWED_ORIGINS` (must support `http://127.0.0.1:8765`, `http://localhost:*`, and custom Flutter Web origins).
- **JSON Field Naming**: Use **camelCase** in HTTP JSON responses/requests (via Pydantic v2 `alias_generator=to_camel, populate_by_name=True`) so payloads drop straight into Flutter's `MemoryItem.fromJson`, `VocabItem.fromJson`, `NativePolishCard.fromJson`, `ConversationEpisode.fromJson`, and `DailyProgress.fromJson` in `lib/models/vela_models.dart`!
- **Error Envelope**:
  ```json
  { "error": { "code": "INVALID_ARGUMENT", "message": "Human readable detail" } }
  ```

---

## 2. Core Real-Time Session & Memory Endpoints

### 2.1 `GET /health`
Returns service, PostgreSQL (`pgvector`), and version readiness:
```json
{ "status": "ok", "db": "connected", "pgvector": true, "version": "2.0.0" }
```

### 2.2 `POST /v1/sessions/boot-prompt`
Called by Flutter right before opening the Gemini Live WebSocket (`setup` frame). **Zero LLM calls; P95 < 100ms.**

**Request**:
```json
{
  "scenario": "postExamDebrief",
  "clientTime": "2026-12-08T17:30:00+08:00",
  "timezone": "Asia/Shanghai",
  "tokenBudget": 1600
}
```
**Response (`200 OK`)**:
```json
{
  "systemInstruction": "You are Vela, an always-on...",
  "tokenEstimate": 1142,
  "tokenBreakdown": {
    "persona": 220,
    "core": 210,
    "activeFacts": 340,
    "episodes": 190,
    "fluency": 182
  },
  "injectedFactIds": ["mem_1", "mem_2"],
  "activeVocab": [
    {
      "id": "voc_1",
      "word": "procrastinate",
      "phonetic": "/prəˈkræstɪneɪt/",
      "meaningZh": "拖延",
      "exampleEn": "...",
      "activeToday": true,
      "status": "queued",
      "spokenCount": 0,
      "createdAt": "2026-12-01T00:00:00Z"
    }
  ],
  "geminiLiveTools": [
    {
      "functionDeclarations": [
        {
          "name": "recall_memory",
          "description": "Search the user's long-term personal memory graph for past conversations, life events, preferences, people, or study progress not already in the current prompt.",
          "parameters": {
            "type": "OBJECT",
            "properties": {
              "query": {
                "type": "STRING",
                "description": "Concise search query describing what to remember (English or Chinese)."
              },
              "timeScope": {
                "type": "STRING",
                "enum": ["current", "past", "all"],
                "description": "Use 'current' for present facts, 'past' for historical/superseded states, 'all' for full timeline."
              },
              "includeArchived": {
                "type": "BOOLEAN",
                "description": "Set true when recalling older memories from weeks or months ago."
              }
            },
            "required": ["query"]
          }
        },
        {
          "name": "remember_this",
          "description": "Immediately save an explicit fact, preference, or milestone the user asks Vela to remember.",
          "parameters": {
            "type": "OBJECT",
            "properties": {
              "title": { "type": "STRING", "description": "Short Chinese title (<= 18 chars)." },
              "content": { "type": "STRING", "description": "Clear atomic fact statement." },
              "category": {
                "type": "STRING",
                "enum": ["lifeAndStudy", "preferences", "peopleAndStories", "goalsAndHabits", "englishStyle"]
              },
              "pinned": { "type": "BOOLEAN" }
            },
            "required": ["title", "content", "category"]
          }
        }
      ]
    }
  ]
}
```

### 2.3 `POST /v1/memory/recall`
Invoked mid-conversation when Gemini Live emits a `toolCall` for `recall_memory` (or by Flutter Memory semantic search). **Zero LLM calls; P95 < 150ms.**

**Request**:
```json
{
  "query": "database exam study feeling",
  "topK": 6,
  "timeScope": "all",
  "includeArchived": false
}
```
**Response (`200 OK`)**:
```json
{
  "latencyMs": 38,
  "results": [
    {
      "id": "mem_db_1",
      "tier": "fact",
      "status": "active",
      "title": "刚考完数据库课程考试",
      "content": "用户在 2026-12-08 考完数据库系统考试，考前冲刺非常清醒。",
      "category": "lifeAndStudy",
      "pinned": true,
      "tValid": "2026-12-08T08:00:00Z",
      "tInvalid": null,
      "salience": 8.0,
      "retrievability": 0.96,
      "score": 0.89,
      "matchedBy": ["vector", "graph"],
      "createdAt": "2026-12-08T08:28:00Z",
      "updatedAt": "2026-12-08T08:28:00Z"
    }
  ],
  "toolResponseText": "[CURRENT · since 2026-12-08] 刚考完数据库课程考试: 用户在 2026-12-08 考完数据库系统考试..."
}
```
*(Notice `toolResponseText`: ready to drop straight into Gemini Live's `toolResponse.functionResponses`!)*

### 2.4 `POST /v1/memory/remember`
Fast path for Gemini Live `remember_this` tool call or manual user creation. Embeds, resolves entity links, runs lightweight conflict check, and returns the saved `MemoryItem` (`201 Created`).

### 2.5 `POST /v1/episodes/ingest`
Asynchronous ingestion of a finished session or long-session checkpoint.

**Request**:
```json
{
  "idempotencyKey": "ep_12345_final",
  "episodeId": "ep_12345",
  "scenario": "postExamDebrief",
  "startedAt": "2026-12-08T17:00:00+08:00",
  "endedAt": "2026-12-08T17:12:00+08:00",
  "durationSeconds": 720,
  "timezone": "Asia/Shanghai",
  "transcript": [
    { "id": "t1", "isUser": false, "text": "How did the database exam go?", "timestamp": "2026-12-08T17:00:05+08:00" },
    { "id": "t2", "isUser": true, "text": "Honestly I felt super clear and kept my momentum.", "timestamp": "2026-12-08T17:00:22+08:00" }
  ]
}
```
**Response (`202 Accepted`)**:
```json
{ "jobId": "uuid", "episodeId": "ep_12345", "status": "queued" }
```

### 2.6 `GET /v1/jobs/{jobId}`
Poll ingestion completion. When `status == "succeeded"`, `result` returns:
- `episode` (`ConversationEpisode` JSON)
- `addedMemories`, `reinforcedMemories`, `supersededMemories`
- `generatedPolishCards` (`List<NativePolishCard>`)
- `vocabHits` (`List<String>`)

---

## 3. CRUD, Graph Inspection & Lifecycle Endpoints

| Method & Path | Purpose |
|---|---|
| `GET /v1/memories` | List memories with query params: `?status=active\|archived\|superseded\|all&category=...&pinned=true\|false&q=...` (includes `retrievability`, `stabilityDays`, `tValid`, `tInvalid`, `status`) |
| `PATCH /v1/memories/{id}` | Edit `title`, `content`, `category`, `pinned`; re-embeds automatically if content changed |
| `POST /v1/memories/{id}/restore` | Restore an `archived` or `superseded` memory back to `active` and refresh `last_accessed_at` |
| `DELETE /v1/memories/{id}` | Explicit user deletion (hard delete when requested by user) |
| `GET /v1/memories/graph` | Return `{ nodes: [...entities & facts], edges: [...bi-temporal edges & lineage] }` for Flutter's future interactive Memory Constellation visualization |
| `GET /v1/episodes` | List episodic conversation timeline (`?limit=20&offset=0`) |
| `GET /v1/vocab`, `POST /v1/vocab`, `POST /v1/vocab/batch`, `PATCH /v1/vocab/{id}`, `DELETE /v1/vocab/{id}` | Full vocabulary CRUD + FSRS due sorting |
| `POST /v1/vocab/{id}/review` | Submit spoken usage quality (`1..4`) and recalculate FSRS `dueAt` / `status` |
| `GET /v1/polish-cards`, `PATCH /v1/polish-cards/{id}`, `DELETE /v1/polish-cards/{id}` | Native Polish deck CRUD (`saved` toggle) |
| `GET /v1/daily-progress`, `PUT /v1/daily-progress/{dateKey}` | Sync 7-day / 30-day guilt-free floor streak across Phone + Windows |
| `POST /v1/assist/how-to-say` | `{ "phrase": "破窗效应" }` -> `{ "casualEnglish": "...", "polishedEnglish": "...", "nuanceNote": "..." }` |
| `POST /v1/lifecycle/run-decay` | Run Ebbinghaus decay + soft archiving job; returns `{ "evaluated": N, "archived": M }` |
| `POST /v1/lifecycle/run-consolidation` | Run Sleep-Time Consolidation clustering; returns `{ "clustersProcessed": N, "insightsCreated": M, "factsCompressed": K }` |

---

## 4. Gemini Live Function Calling Round-Trip (Client ↔ Gemini ↔ Backend)

```mermaid
sequenceDiagram
    participant U as User (Voice)
    participant F as Flutter Client
    participant G as Gemini Live WS
    participant B as Vela GCP Backend

    F->>B: POST /v1/sessions/boot-prompt
    B-->>F: systemInstruction + geminiLiveTools (recall_memory, remember_this)
    F->>G: setup { model, systemInstruction, tools, contextWindowCompression, sessionResumption }
    G-->>F: setupComplete
    U->>F: "Remember that sci-fi movie we talked about last month?"
    F->>G: realtimeInput (16kHz PCM)
    G-->>F: toolCall { id: "call_1", name: "recall_memory", args: { query: "sci-fi movie", includeArchived: true } }
    F->>B: POST /v1/memory/recall (<150ms)
    B-->>F: { results, toolResponseText }
    F->>G: toolResponse { functionResponses: [{ id: "call_1", name: "recall_memory", response: { memories: toolResponseText } }] }
    G-->>F: serverContent (24kHz Native Audio + outputTranscription)
    F->>U: Plays seamless spoken answer referencing the exact movie!
```
