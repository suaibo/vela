# Contributing to Vela

Thanks for your interest in contributing to Vela. Vela is a solo-maintained open-source project focused on calm, practical spoken-English practice with trustworthy memory and vocabulary feedback.

## Development Environment

| Tool | Required Version | Purpose |
| --- | --- | --- |
| Flutter SDK | 3.38.7+ (3.x stable) | Client app, widget tests, Android/Web builds |
| Dart SDK | 3.10.7+ (bundled with Flutter) | Static analysis and tests |
| JDK | 21 (Temurin or Android Studio JBR) | Android Gradle builds (`Gradle 8.14`) |
| Android SDK | API 35 / 36, Build-Tools 35+ | Android debug/release APK builds |
| Node.js | 22+ | Sailboat stage lifecycle tests (`test/stage_visibility_test.mjs`) |
| Python | 3.11+ (optional) | Self-hosted memory backend & repo checks |
| Docker Compose | v2+ (optional) | Self-hosted PostgreSQL + pgvector + llama.cpp stack |

Check your local toolchain before starting:

```sh
flutter doctor
node --version
java -version
```

## Getting Started

```sh
git clone https://github.com/suaibo/vela.git
cd vela
flutter pub get
```

Run the app in Text Demo mode (no API key or backend needed):

```sh
flutter run -d <device-id>
```

Build a debug Android APK using the bundled Gradle 8.14 Wrapper:

```sh
flutter build apk --debug --no-pub
```

## Running Tests

Run the deterministic test suite before opening a pull request. None of these commands require a Gemini API key or external credentials:

```sh
flutter analyze --no-pub
flutter test --no-pub
node test/stage_visibility_test.mjs
flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart
python tool/check_repo_links.py
```

If your changes touch `backend/`, also run:

```sh
python -m compileall -q backend/memory backend/ops backend/eval
python -B backend/eval/mixed/summarize.py
```

See [docs/testing.md](docs/testing.md) for PostgreSQL migration testing and the full local integration suite.

## Commit Conventions

Vela uses Conventional Commits:

```text
<type>(<scope>): <concise description of behavior change>
```

- Allowed `type` values: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.
- Keep one verified change per commit together with its regression tests and doc updates.
- Do not add a trailing period. Prefix breaking changes with `!` before `:` (e.g., `feat(api)!: ...`).

## Pull Request Workflow

1. Open an issue first for substantial behavior or architecture changes so we can align on scope and single-user maintenance trade-offs.
2. Keep PRs focused, small, and easy to review.
3. Add or update deterministic tests covering the scenario you fixed or added.
4. Update docs under `docs/` if user-facing behavior, API contracts, or setup steps change.
5. Complete the checklist in the PR template and ensure all GitHub Actions CI checks pass.

## Privacy & Hygiene Rules

- Never commit Gemini API keys, personal memory bearer tokens, `.env` files, Android keystores (`*.jks`, `*.keystore`, `android/key.properties`), SQLite databases, audio recordings, or generated test outputs.
- Use synthetic names, cities, and dialogues in tests, issues, and screenshots.
- Keep live-provider tests (real Gemini API calls) out of default CI.
