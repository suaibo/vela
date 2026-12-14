<p align="center">
  <img src="assets/brand/vela.png" alt="Vela icon" width="96" height="96" />
</p>

<h1 align="center">Vela</h1>

<p align="center">
  <strong>A personal AI companion for spoken English practice, featuring real-time voice conversations, persistent memory, and conversation-based vocabulary learning.</strong>
</p>

<p align="center">
  <a href="https://github.com/suaibo/vela/releases"><img src="https://img.shields.io/github/v/release/suaibo/vela?include_prereleases&label=Release&color=22c58b" alt="Latest Release" /></a>
  <a href="https://github.com/suaibo/vela/actions/workflows/ci.yml"><img src="https://github.com/suaibo/vela/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white" alt="Platform Android" />
  <img src="https://img.shields.io/badge/Flutter-3.38.7+-02569B?logo=flutter&logoColor=white" alt="Flutter 3.38.7+" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/suaibo/vela/releases/tag/v1.0.0-beta.2"><strong>Download Android APK (v1.0.0-beta.2)</strong></a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#optional-self-hosted-memory-service">Self-Hosting</a> ·
  <a href="#privacy--security">Privacy</a> ·
  <a href="#development--contributing">Contributing</a>
</p>

---

Vela is a Flutter app built for Chinese-speaking English learners who want to open the app, start talking naturally, switch to Chinese whenever they get stuck, and turn real conversations into durable vocabulary and memory—without rigid drills or bloated course menus. Android is the primary platform; it is designed for individual use with your own API key and an optional self-hosted personal memory backend.

## Real App Screenshots

Captured on Android 15 (API 35) using synthetic sample data:

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/images/talk-home.png" alt="Talk home screen with 3D sailboat harbor" width="240" /><br />
      <sub><strong>Home</strong> — Sailboat stage & unified dock</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/talk-chat.png" alt="Active conversation with live captions and word cue" width="240" /><br />
      <sub><strong>Conversation</strong> — Captions, Blind Listen &amp; How to say?</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/session-recap.png" alt="Post-chat reflection and native polish card" width="240" /><br />
      <sub><strong>Recap</strong> — Spoken duration, mentions &amp; Native Polish</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <img src="docs/images/vocab.png" alt="Vocabulary screen with daily words and mention counts" width="240" /><br />
      <sub><strong>Vocabulary</strong> — Daily target words &amp; attribution</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/memory.png" alt="Persistent memory cards with clearable sample entries" width="240" /><br />
      <sub><strong>Memory</strong> — Transparent, editable facts &amp; history</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/settings.png" alt="Settings screen for theme, voice, correction style, and API key" width="240" /><br />
      <sub><strong>Settings</strong> — Theme, voice, goals &amp; API setup</sub>
    </td>
  </tr>
</table>

## A Real Learning Scenario

> **Learner:** I knew I should book my checkup, but I kept… 拖着没去，怎么说？
>
> **Vela:** Putting it off.
>
> **Learner:** Right. I kept putting it off because I hate blood tests.

Two days later, when talking about a completely different topic, the learner says *"I put the dentist off again"* on their own.

The key design principle is **who supplied the phrase and when**:
- **Local mode** counts mentions honestly (at most once per word per session) and does not pretend a single mention equals mastery.
- **Optional personal memory service** distinguishes assistant modeling (`assistant_use` / `assistant_first`), immediate repetition (`user_followup`), later same-session reuse (`user_after_cue`), and independent production (`user_first`), while letting you explicitly adopt borrowed expressions from *"How to say?"*.

## Core Capabilities

- **Try Immediately Without an API Key:** Built-in Text Demo lets you experience the harbor stage, guided conversation starters, vocabulary tracking, and post-chat recap offline before configuring anything.
- **Real-Time Voice with Gemini Live:** Streams 16 kHz microphone audio and plays 24 kHz PCM via native Android `AudioTrack` with interruption flushing, sliding-window context compression, and `GoAway` session resumption.
- **Low-Friction Code-Switching & Polish:** Choose post-chat polish (default), gentle echo, or inline native coach. Ask *"How to say?"* mid-conversation without derailing the flow.
- **Transparent, Editable Memory:** Review, pin, edit, retract, or delete every stored memory. Ambiguous in-call corrections trigger a clarification prompt instead of silently overwriting facts.
- **Conversation-Based Vocabulary:** Maintain a daily practice word list (plus an optional offline 4,801-word Kaoyan catalog in the backend) and review real phrasing upgrades after each session.

## Quick Start

### Option A: Install the Android Pre-Release APK

1. Download **`Vela-v1.0.0-beta.2.apk`** and **`SHA256SUMS.txt`** from [GitHub Releases](https://github.com/suaibo/vela/releases/tag/v1.0.0-beta.2).
2. Verify the SHA-256 checksum before installing (optional but recommended).
3. Install the APK on Android (enable *Install unknown apps* if prompted).
4. **Explore with zero setup:** Skip Step 3 of onboarding, tap the text input dock, try a starter sentence, and tap the red hang-up button to inspect the Session Recap.
5. **Enable real-time voice:** Open **Settings → Voice Service & API Key**, paste your own [Google AI Studio Gemini API Key](https://aistudio.google.com/apikey), test the text endpoint, and grant microphone permission when starting your first voice call.

> **API cost reminder:** Live voice calls use your own Gemini API key directly against Google's API (default models: `gemini-2.5-flash-native-audio-preview-12-2025` for Live voice and `gemini-2.5-flash` for text fallback/polish). Check your project's free-tier limits and [Gemini API pricing](https://ai.google.dev/gemini-api/docs/pricing) before long sessions.

### Option B: Build from Source

Prerequisites: Flutter **3.38.7+**, Dart **3.10.7+**, JDK **21**, Android SDK (**API 35/36**), and Node.js **22+**.

```sh
git clone https://github.com/suaibo/vela.git
cd vela
flutter pub get
flutter devices
flutter run -d <device-id>
```

To build an Android Debug APK directly (uses the bundled official Gradle 8.14 Wrapper):

```sh
flutter build apk --debug --no-pub
```

## Optional Self-Hosted Memory Service

Vela works completely standalone on Android. If you want cross-device memory synchronization, local model-assisted extraction (`Qwen2.5-1.5B-Instruct` via `llama.cpp`), semantic vector recall (`multilingual-e5-small` via ONNX Runtime), and sentence-level vocabulary evidence stored in your own PostgreSQL + pgvector database:

```sh
python backend/ops/models.py "${XDG_STATE_HOME:-$HOME/.local/state}/vela/models"
python backend/ops/personal.py start
```

The stack binds to `127.0.0.1:56441` by default, generates strong random credentials stored outside the repository, and includes checksummed backup/restore scripts. See [docs/self-hosting.md](docs/self-hosting.md) for the full guide.

## Architecture

```mermaid
flowchart LR
    APP["Flutter Client (Android / Web / Desktop)\n3D Sailboat · AudioTrack · SQLite · SecureStorage"]
    GEMINI["Gemini Live (WSS) & REST (HTTPS)\nUser's Own API Key"]
    MEM["Optional Self-Hosted Memory Service\nFastAPI · PostgreSQL + pgvector · Qwen 1.5B + E5"]

    APP <-->|"Real-time audio, captions, tools"| GEMINI
    APP <-->|"HTTPS / Loopback HTTP (optional)"| MEM
```

Read the full technical breakdown—including working-context byte budgets, idempotent hang-up receipts, temporal fact versioning, and HTTP API fixtures ([docs/V1_API_EXAMPLES.json](docs/V1_API_EXAMPLES.json))—in [docs/architecture.md](docs/architecture.md).

## Privacy & Security

- **No developer cloud or telemetry:** Vela includes zero analytics SDKs or developer-hosted servers.
- **Direct provider connection:** Audio and active conversation context go directly from your device to `generativelanguage.googleapis.com` (or a custom proxy you explicitly configure and trust).
- **On-device secret protection:** API keys and personal backend bearer tokens use platform secure storage (`flutter_secure_storage`) and are excluded from Android Auto Backup and device transfer.
- **No full-transcript hoarding:** In-call captions live in RAM; the optional memory service persists structured facts, session receipts, and at most 8 short vocabulary example sentences per session (max 240 chars each), never raw audio or complete verbatim transcripts.

Full details: [docs/privacy.md](docs/privacy.md) · Security & vulnerability reporting: [SECURITY.md](SECURITY.md)

## Development & Contributing

Run the keyless deterministic verification suite locally:

```sh
flutter analyze --no-pub
flutter test --no-pub
node test/stage_visibility_test.mjs
flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart
python tool/check_repo_links.py
```

- Testing matrix & backend integration suites: [docs/testing.md](docs/testing.md)
- Contribution workflow & commit conventions: [CONTRIBUTING.md](CONTRIBUTING.md)
- Bug reports & feature requests: [GitHub Issues](https://github.com/suaibo/vela/issues)

## Known Limitations (v1.0.0-beta.2)

- **Occasional missed clarification tool calls:** In live voice sessions, the model may recognize an ambiguous name correction without invoking the clarification tool (in prior 3-run Mandarin live tests, 1/3 invoked the follow-up; all 3 safely preserved existing facts).
- **Full 1-hour continuous human voice calls:** Simulated 1-hour protocol resumption and a 17-minute real Gemini Live session (with live `GoAway` reconnection) have been verified, while a continuous 60-minute real-human call on mobile networks remains unverified.
- **Single-learner scope:** Designed for one learner per installation/backend; multi-tenant auth and cloud hosting are out of scope.
- **Model deprecation:** Default Gemini preview model IDs are subject to Google's deprecation schedule; model names can be updated in Settings.

## License

Vela is released under the [MIT License](LICENSE) (`Copyright (c) 2026 suaibo`).

Third-party bundled assets and dependencies (Three.js, JetBrains Mono, Plus Jakarta Sans, ECDICT subset, GeoNames city spellings, Flutter/Dart packages) retain their respective licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) (also bundled inside the Android APK under **Settings → About Vela → Open Source Licenses**).
