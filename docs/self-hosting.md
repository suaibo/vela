# Self-Hosting the Optional Personal Memory Service

The personal memory service (`backend/`) is **completely optional**. You can use Vela in Text Demo mode or standalone Gemini Live mode on Android without running any server.

Run the personal service if you want:
- Cross-device synchronization (e.g., Android + Desktop/Web) of structured facts, vocabulary targets, call history, and 7-day progress.
- Local model-assisted fact extraction (`Qwen2.5-1.5B-Instruct`), semantic embeddings (`multilingual-e5-small`), and sentence-level vocabulary attribution.
- Full ownership of your PostgreSQL + pgvector database with versioned history and verified backups.

This stack is designed for **single-learner self-hosting** on a personal PC or private server.

---

## Prerequisites

- Docker Desktop / Docker Engine with Docker Compose v2
- Python 3.11+ (used by helper scripts under `backend/ops/`)
- ~1.5 GB free disk space for verified quantized local models (`qwen.gguf`, `e5.onnx`, `e5-tokenizer.json`) plus Docker images
- 4+ CPU cores and 4+ GB available RAM recommended for local inference

---

## 1. Download and Verify Model Weights

Model weights are not committed to this repository. Use `backend/ops/models.py` to download the pinned files and verify every file's exact size and SHA-256 digest:

```sh
# Windows PowerShell (default state directory: %LOCALAPPDATA%\Vela\models)
python backend/ops/models.py "$env:LOCALAPPDATA\Vela\models"

# Linux / macOS (default state directory: ~/.local/state/vela/models)
python3 backend/ops/models.py "${XDG_STATE_HOME:-$HOME/.local/state}/vela/models"
```

Expected verified assets:

| File | Upstream Source | SHA-256 |
| --- | --- | --- |
| `qwen.gguf` | `Qwen/Qwen2.5-1.5B-Instruct-GGUF` (`qwen2.5-1.5b-instruct-q4_k_m.gguf`) | `6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e` |
| `e5.onnx` | `Xenova/multilingual-e5-small` (`onnx/model_quantized.onnx`) | `f80102d3f2a1229f387d3c81909990d8945513e347b0eab049f7de3c6f98c193` |
| `e5-tokenizer.json` | `Xenova/multilingual-e5-small` (`tokenizer.json`) | `0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39` |

You can re-verify an existing directory offline with `--verify`.

---

## 2. Start the Stack (Recommended)

Use `backend/ops/personal.py`, which automatically generates a strong random PostgreSQL password and API bearer token, stores them outside the repository (in `%LOCALAPPDATA%\Vela\vela-personal\` on Windows or `~/.local/state/vela/vela-personal/` on Linux/macOS), starts the containers, runs database migrations, and verifies readiness:

```sh
python backend/ops/personal.py start
```

When ready, it prints the loopback endpoint (`http://127.0.0.1:56441`) and the path to `client.json` containing your `VELA_MEMORY_URL` and `VELA_MEMORY_TOKEN`.

Lifecycle commands:

```sh
python backend/ops/personal.py status
python backend/ops/personal.py stop
python backend/ops/personal.py rotate-token
```

### Manual Docker Compose Startup (Alternative)

If you prefer invoking Docker Compose directly, see [backend/.env.example](../backend/.env.example) and [backend/compose.yaml](../backend/compose.yaml):

```sh
export POSTGRES_PASSWORD="<strong-random-password>"
export VELA_MEMORY_TOKEN="<strong-random-token>"
export VELA_MODELS="/path/to/verified/models"
docker compose -p vela-personal -f backend/compose.yaml up -d --build --wait
```

Keep credentials in your password manager or secret store—never commit `.env` files.

---

## 3. Verify the Running Service

Confirm that PostgreSQL, the local LLM (`llama.cpp`), and the E5 embedding model are all ready:

```sh
curl -H "Authorization: Bearer <VELA_MEMORY_TOKEN>" http://127.0.0.1:56441/v1/ready
```

Expected response:

```json
{"database": true, "extraction": true, "embedding": true}
```

---

## 4. Connect the Vela Client

Open **Settings → Personal Memory Service** in Vela and enter the service URL and bearer token.

- **Security rule:** Vela only permits plaintext `http://` for loopback addresses (`127.0.0.1`, `localhost`, `::1`). Any remote host **must** use `https://`.
- **Android over USB (local PC development):** Forward the loopback port safely over ADB without opening firewall ports:
  ```sh
  adb reverse tcp:56441 tcp:56441
  ```
  Then enter `http://127.0.0.1:56441` in the Android app.
- **Remote / multi-device access:** Put the loopback service behind a private TLS reverse proxy (such as Caddy, Nginx, or Tailscale Serve with HTTPS) and connect using `https://your-private-host`. Never expose port `56441` directly to the public internet without TLS.

---

## 5. Data Persistence, Backups & Recovery

Database state is stored in the named Docker volume `vela-personal-data`.

### Create a Checksummed Backup

```sh
python backend/ops/archive.py backup postgres /path/to/private-backups/vela-2026-12-14 --container vela-personal-db
```

This creates a custom-format PostgreSQL dump (`vela.dump`) and writes its SHA-256 digest (`sha256`) last so interrupted backups are visibly incomplete. Copy backups to an independent physical drive or encrypted cloud storage.

### Restore and Cut Over Safely

Restore into a **new** database name first (never overwriting the active database in place), then switch the service to it:

```sh
python backend/ops/archive.py restore postgres_restored /path/to/private-backups/vela-2026-12-14 --container vela-personal-db
python backend/ops/personal.py start --database postgres_restored
```

`personal.py` validates the restored schema before starting the API and refuses to silently initialize an empty database.

---

## 6. Removing Data Completely

To permanently delete all self-hosted memory data:

```sh
python backend/ops/personal.py stop
docker compose -p vela-personal -f backend/compose.yaml down -v
```

Also remove your local state folder (`%LOCALAPPDATA%\Vela\vela-personal` or `~/.local/state/vela/vela-personal`) if you no longer need the saved configuration.
