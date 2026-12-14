# Testing & Verification

Vela separates **deterministic keyless tests** (run automatically on every PR in GitHub Actions) from **local backend integration suites** and **maintainer-triggered live-provider checks** (which require API keys and may incur provider quota usage).

---

## 1. Deterministic CI Checks (No API Key Required)

Run these commands from the repository root after `flutter pub get`:

| Check | Command | What It Verifies |
| --- | --- | --- |
| Static analysis | `flutter analyze --no-pub` | Dart/Flutter lints and type checks (zero warnings/errors). |
| Client unit & widget tests | `flutter test --no-pub` | Controller logic, Gemini Live/REST protocol parsing, working-context budgets, UI/accessibility, offline startup, and V1 HTTP contract tests against [V1_API_EXAMPLES.json](V1_API_EXAMPLES.json). |
| 3D Sailboat lifecycle | `node test/stage_visibility_test.mjs` | First-frame poster handoff, hidden-tab throttling (`hidden frames: 0`), background/resume recovery, and WebGL context loss. |
| Keyless AI replay evals | `flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart` | Deterministic WebSocket replay of call hang-up receipts, timing boundaries, interruption draining, and vocabulary mention/follow-up behavior. |
| Backend Python checks | `python -m compileall -q backend/memory backend/ops backend/eval` and `python -B backend/eval/mixed/summarize.py` | Python syntax validity, bundled Kaoyan lexicon (4,801 entries) & GeoNames city spellings, and reproducible mixed-eval baseline metrics. |
| Repository & wrapper checks | `python tool/check_repo_links.py` | Local documentation links, image references, `android/gradlew` LF endings, and official Gradle 8.14 Wrapper JAR SHA-256. |
| Android Debug build | `flutter build apk --debug --no-pub` | Reproducible Android Debug APK compilation from a clean checkout. |
| Android unsigned Release audit | `flutter build apk --release --no-pub` and `python tool/check_apk_release.py build/app/outputs/flutter-apk/app-release.apk` | Keyless Release APK buildability, universal ABIs, non-debuggable flag, restricted permission allowlist, bundled `LICENSE` / `THIRD_PARTY_NOTICES.md` / `NOTICES.Z`, and tag/version parity. |

### About Skipped Tests in `flutter test`

Running `flutter test --no-pub` reports **174 passed, 9 skipped**. The 9 skipped tests in `test/core_services_test.dart` and `test/personal_service_test.dart` are live HTTP integration tests that require a running disposable personal memory service (`VELA_TEST_MEMORY_URL` and `VELA_TEST_MEMORY_TOKEN`) and are intentionally skipped when those environment variables are not provided.

---

## 2. Isolated PostgreSQL Migration & Temporal SQL Tests

To test the PostgreSQL schema and temporal fact logic locally without models or API keys:

```sh
docker run --rm --network none --user postgres \
  --mount "type=bind,source=$PWD/backend,target=/vela,readonly" \
  --entrypoint bash postgres:18.6 /vela/eval/run.sh
```

In GitHub Actions CI, the `backend` job runs against the pinned `pgvector/pgvector` container, applies all 18 migrations (`001_memory.sql` through `018_call_timing.sql`) twice to verify idempotency, and executes `backend/eval/temporal.sql` (out-of-order fact recording, retries, cancellations, conflict rejection, and as-of recall).

---

## 3. Full Local Backend Acceptance Suite

When developing backend extraction, retrieval, clarification, or vocabulary logic, you can run the full local integration suite (`backend/eval/suite.py`) using disposable local containers for PostgreSQL + pgvector and `llama.cpp` with the verified local models:

```sh
python -B backend/eval/suite.py --pg-container vela-bench-pg
```

This runs 40+ Python integration checks, golden regression comparisons (`clarification-replay.json`, `partner-replay.json`, `partner-no-city-replay.json`), the 9 previously skipped Flutter-to-HTTP tests, and optional Windows voice replay (`--with-voice-replay`) or isolated Docker Compose stack tests (`--with-personal-stack`).

---

## 4. Live-Provider Verification (Maintainer Only)

Tests that call real Gemini endpoints (`backend/eval/long/live_provider_test.dart`, `backend/eval/wording_live_test.dart` with `VELA_WORDING_PROBE=google-free-project`) are **never** run in automated PR CI so external PRs cannot access secrets or consume quota. Maintainers run them manually before major releases using synthetic personas and disposable test databases.

---

## 5. Known Testing Limitations

- **Real-speech clarification tool calls:** Live audio models can occasionally recognize a user's ambiguous name correction (*"I got one of those names wrong"*) without triggering the clarification tool call. In prior 3-run Mandarin live checks, 1 of 3 runs triggered the follow-up while all 3 safely preserved the original stored facts without corruption.
- **Long uninterrupted human calls:** Protocol-level session resumption (`GoAway` + handle handoff) has been verified in simulated 1-hour tests and a 17-minute real Gemini Live session (1 `GoAway` with ~1.1 s reconnect and post-rotation recall). A full 60-minute continuous human voice call on a mobile network remains unverified.
- **Open-domain memory scope:** The optional memory service stores verified learner fields (city, practice partner, schedule, exam status, feedback timing, speaking goal, preferred topic, vocabulary evidence). On an independent 14-question LongMemEval Oracle sample covering arbitrary open-domain life events, 0/12 open-domain answerable questions wrote facts and 2/2 abstention questions returned `unknown` by design.
- **Model lifecycle:** Default Gemini model IDs (`gemini-2.5-flash-native-audio-preview-12-2025`, `gemini-2.5-flash`) are subject to provider deprecation schedules; re-run live checks when updating default models.
- **Windows native builds:** Compiling the native Windows desktop binary requires Visual Studio with the *Desktop development with C++* workload. Web preview (`tool/start_vela_desktop.bat`) works without Visual Studio.
