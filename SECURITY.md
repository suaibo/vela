# Security Policy

## Supported Versions

Vela is currently in public pre-release. Security fixes are applied to the `main` branch and included in subsequent releases.

| Version | Supported |
| --- | --- |
| `v1.0.0-beta.x` / `main` | Yes |
| Earlier development commits | No |

## Reporting a Vulnerability

Please **do not** report security vulnerabilities, exposed credentials, or exploit details in public GitHub Issues.

Use GitHub's Private Vulnerability Reporting instead:

- Open a private advisory at: https://github.com/suaibo/vela/security/advisories/new

Include as much of the following as you can (using redacted examples):

- Affected component (Android client, Web/Desktop build, Gemini transport, or optional memory backend)
- App version or commit SHA
- Minimal reproduction steps and impact assessment
- Any suggested mitigation

Because Vela is maintained by a single developer, initial acknowledgment typically takes up to 7 days. Once confirmed, we will coordinate a fix and disclosure timeline with you.

## Sensitive Information & Trust Boundaries

- **Credentials on device:** Your Gemini API key and optional personal memory bearer token are stored locally using platform secure storage (`flutter_secure_storage`) and are excluded from Android Auto Backup and device transfer rules (`android/app/src/main/res/xml/backup_rules.xml`, `data_extraction_rules.xml`).
- **Transport security:** By default, Gemini traffic connects over TLS (`wss://` / `https://`) to `generativelanguage.googleapis.com`. The personal memory client rejects plaintext `http://` for any non-loopback host (`127.0.0.1`, `localhost`, `::1`).
- **Custom proxy hosts:** If you configure a custom Gemini host or reverse proxy, that host receives your audio, conversation text, and API key. Only use endpoints you operate or explicitly trust.
- **Self-hosted backend exposure:** `backend/compose.yaml` binds port `56441` to `127.0.0.1` by default. If you expose it across a network, terminate TLS with a trusted reverse proxy and keep the bearer token secret. Rotate tokens with `python backend/ops/personal.py rotate-token`.
- **Release signing:** Official Android Release APKs are signed with a dedicated release certificate kept outside this repository. Verify APK integrity against `SHA256SUMS.txt` and the published signing certificate fingerprint in each GitHub Release.
