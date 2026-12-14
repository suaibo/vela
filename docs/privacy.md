# Privacy & Data Handling

Vela is built for individual spoken-English practice with clear boundaries on what stays on your device, what is sent to AI providers, and how you can inspect or delete your data.

## 1. No Telemetry or Developer Cloud

- Vela has **no analytics SDKs, ad trackers, crash-reporting beacons, or developer-operated backend servers**.
- The repository maintainers never receive your conversations, API keys, vocabulary lists, or memory records.

## 2. What Data Leaves Your Device

What leaves your device depends strictly on the mode you choose:

| Mode | Network Traffic | Data Sent |
| --- | --- | --- |
| **Text Demo** (default before setup) | None | Nothing leaves your device. Replies are generated locally. |
| **Gemini Live / REST** (your own API key) | Direct HTTPS / WSS to `generativelanguage.googleapis.com` (or your custom host) | Microphone audio (16 kHz PCM during active voice calls), text messages, active working-context snippets, and selected target words/pinned memories needed for conversation or post-chat polish. |
| **Optional Self-Hosted Memory Service** | Direct HTTP (loopback only) or HTTPS to **your own server** | Session turn text submitted at hang-up, in-call recall/clarification/wording queries, vocabulary targets, and manual fact edits. |

### Third-Party Provider Notice

- When you enter a Gemini API key, your audio and conversation context are processed by Google under the [Gemini API Terms of Service](https://ai.google.dev/gemini-api/terms) and your Google AI Studio / Google Cloud project's billing and data-use tier. Review free-tier vs. paid-tier data logging policies and rate limits before using real personal information.
- If you configure a **custom proxy host**, that proxy receives your API key, audio, and conversation text. Only configure endpoints you run or explicitly trust.

## 3. What Is Stored Locally on Your Device

- **Credentials (`flutter_secure_storage`):** Your Gemini API key and optional personal memory bearer token are stored in platform secure storage (Android Keystore-backed encrypted storage).
- **App data (SQLite `vela_memory.db` & `SharedPreferences`):** Local conversation summaries/episodes, local memories, vocabulary items, daily practice progress, and UI preferences (theme, voice, daily goal).
- **Audio:** Vela does **not** record or save audio files of your conversations. Microphone audio is streamed in memory only while a voice call is active and stops immediately on mute or hang-up.
- **In-call captions:** Live transcripts exist only in session RAM for display and working-context lookup; full verbatim transcripts are not persisted to disk.
- **Android Backup Rules:** `android/app/src/main/res/xml/backup_rules.xml` and `data_extraction_rules.xml` explicitly exclude secure credential preference files from Android Auto Backup and device-to-device transfer. Note that non-credential local SQLite/preference files follow standard Android OS backup settings unless you disable device backup or clear app data.

## 4. What Is Stored by the Optional Personal Memory Service

If you self-host `backend/`:

- Full conversation turns are processed **in memory** during hang-up ingestion and are **not** saved as full transcripts.
- PostgreSQL persists only:
  - Structured versioned facts (e.g., speaking goal, preferred topic, practice partner, feedback timing) with timestamps and revision history.
  - Session receipts (session UUID, start/end timestamps, turn count, duration, saved count, payload SHA-256 digest).
  - Limited vocabulary evidence: up to **8 short example sentences per session** (max 240 characters each) and explicit borrowed phrases saved by you.
- Note that short example sentences and structured facts can still contain personal details you mentioned. Protect your PostgreSQL volume and backups accordingly.

## 5. How to Inspect, Edit, and Delete Your Data

- **Clear sample data:** In the Memory screen (or when first configuring a real API key), use **Clear Sample Data** to remove pre-loaded demo entries while keeping your own real records.
- **Edit or delete memories & vocabulary:** View, edit, retract, or delete individual local memories, cloud facts (with revision history), vocabulary items, example sentences, and borrowed expressions directly in the app.
- **Remove API keys / disconnect backend:** Clear your API key or disconnect the personal memory service anytime in **Settings**.
- **Erase all local data:** Uninstall Vela or clear app storage in Android system settings.
- **Erase self-hosted backend data:** Follow the removal steps in [docs/self-hosting.md](self-hosting.md#6-removing-data-completely).
