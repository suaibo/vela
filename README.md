# Vela

**Practice spoken English, switch to Chinese when you get stuck, then pick up where you left off.**

Vela is a Flutter app for Chinese-speaking learners. It pairs a live conversation with a vocabulary list and an optional personal memory service. The first version is designed for one learner. Android is the primary test platform.

![Vela's twin sails in a quiet harbor](assets/stage/harbor-dark.png)

[Try it](#try-it) · [Architecture](#architecture) · [Tests](#tests) · [中文试用说明](#中文试用说明)

## A conversation worth testing

>
> **Learner** — I knew I should go, but I kept… 拖着没去，怎么说？
>
> **Vela** — Putting it off.
>
> **Learner** — Right. I kept putting it off because I hate blood tests.

This is an illustrative exchange. The important detail is who supplied the phrase. The optional vocabulary service distinguishes an expression offered by the assistant, an immediate repetition and a later independent use. Local mode reports mentions. Those counts do not establish mastery.

## Try it

Use Flutter 3.38.4 or newer with Dart 3.10.7 or newer in the 3.x line. For Android, install the Android SDK and check the toolchain with `flutter doctor`.

```sh
git clone https://github.com/suaibo/vela.git
cd vela
flutter pub get
flutter devices
flutter run -d <device-id>
```

Replace `<device-id>` with a device listed by Flutter. The Android Gradle wrapper scripts and JAR are absent from this checkout. If your toolchain does not provision them, generate a disposable Android project with the same Flutter SDK and copy only the wrapper scripts and JAR, keeping Vela's [Gradle distribution settings](android/gradle/wrapper/gradle-wrapper.properties).

| Mode | What you need | What to try |
| --- | --- | --- |
| Text demo | No API key or server | Skip setup, tap the text field, send a sample sentence and end the session to see the recap. |
| Live voice | Gemini API key, network and microphone permission | Configure voice in Settings. Ask for a phrase, interrupt a reply, then check the recap. Provider quotas and charges may apply. |
| Personal memory | Optional self-hosted service and access token | Use the same service on two clients. Change a fact, reopen the other client and verify the revision. |

The [personal service](backend/compose.yaml) uses FastAPI, PostgreSQL with pgvector and local inference. Its default host binding is loopback. Read the [deployment and verification notes](docs/BACKEND_PROGRESS.md) before enabling it. Model weights and credentials are not included.

## Architecture

| Area | Start reading here |
| --- | --- |
| Session state, interruptions and recovery | [Controller](lib/state/vela_controller.dart) · [Gemini Live transport](lib/services/gemini_live_service.dart) |
| Microphone and playback | [Audio engine](lib/services/audio_engine.dart) · [Android AudioTrack](android/app/src/main/kotlin/com/vela/speak/vela/MainActivity.kt) |
| Vocabulary and memory | [Client](lib/services/memory_backend.dart) · [HTTP API](backend/memory/api.py) · [Clarification rules](backend/memory/clarification.py) · [Migrations](backend/migrations) |
| Sailboat and static first frame | [Flutter stage](lib/widgets/vela_sailboat_stage.dart) · [Three.js scene](assets/stage/vela_3d.js) · [Poster exporter](tool/export_stage.mjs) |

## Privacy and trust boundaries

- Live mode sends audio and conversation context to the configured provider. Review the host before entering a key. A custom proxy must be trusted with the data it receives.
- The optional personal service processes conversation text to derive facts, session summaries and selected vocabulary examples. Long-term memory is designed to avoid retaining full transcripts. Short excerpts can still contain personal information.
- Model tools cover recall, phrase help and clarification. The app does not expose a general shell or filesystem tool to the model. A proposed name correction still needs confirmation before it changes a stored fact.
- Keep tokens, local databases, recordings and unredacted logs out of issues and pull requests. Use synthetic conversations in tests.

## Tests

From the repository root, after fetching dependencies, run the following checks. The stage test uses Node.js. Some integration cases require a disposable personal service and are skipped by default.

```sh
flutter analyze --no-pub
flutter test --no-pub
node test/stage_visibility_test.mjs
flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart
```

The last command defaults to local replay. [Backend evaluations](backend/eval) also cover corrections, interrupted writes and dense synthetic sessions. Keep live-provider checks separate from deterministic regression tests.

**Known limits.** A live model can miss a clarification tool call even when speech is recognized. In one three-run Mandarin check, only one run produced the expected follow-up. All three preserved the original facts. A full hour of uninterrupted human conversation on a phone remains unverified. See the [test record](docs/BACKEND_PROGRESS.md).

## 中文试用说明

首次使用可以跳过密钥设置，点首页输入框体验文字演示。要开口练习，在「设置 → 语音服务与密钥」配置 Gemini，首次通话时允许使用麦克风。如需使用个人记忆服务，请另外部署后端。

反馈问题时，请写明设备、触发步骤、预期和实际结果。语音问题请注明是真实通话还是文字演示。用虚构的人名和地点举例即可。

[试用反馈](docs/USER_FEEDBACK.md) · [项目评估](docs/VELA_REVIEW_2026-12-12.md) · [后端约定](docs/BACKEND_PLAN.md) · [记忆设计](docs/MEMORY_CONTEXT.md)

## Licensing

This public repository does not yet specify a project-wide license. Third-party components retain their own terms, including the [ECDICT data license](backend/memory/data/LICENSE-ECDICT) and the [Three.js header](assets/stage/vendor/three.module.min.js).
