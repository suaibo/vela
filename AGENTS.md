# Repository Guidelines

## Before Making Changes

- Ground every feature or bug fix in a concrete learner scenario: who uses it, what they should see, and what defines completion. Keep scope focused on Vela's core spoken-English practice and memory experience.
- Check existing implementations, official platform documentation, and tests before introducing new dependencies or abstractions. Keep single-user self-hosting cost and privacy boundaries in mind.
- When fixing existing behavior, reproduce the issue with a deterministic test or synthetic scenario first and record the baseline before changing code.

## Implementation and Verification

- Keep each change focused and independently verifiable. Test through the actual user-facing path where possible, verify persistence round-trips when changing storage, and verify visible UI state when changing widgets.
- Re-run deterministic tests before committing:
  - `flutter analyze --no-pub`
  - `flutter test --no-pub`
  - `node test/stage_visibility_test.mjs`
  - `flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart`
- Keep live-provider tests (real Gemini API calls) separate from deterministic CI checks. Never commit API keys, tokens, signing keystores, local databases, audio recordings, or unredacted personal transcripts.
- Update relevant documentation under `docs/` (`architecture.md`, `self-hosting.md`, `testing.md`, `privacy.md`) when behavior, API contracts, or setup requirements change.

## Git Commits

- Keep each verified feature or fix in its own commit together with its regression tests and documentation updates. Review staged diffs before committing.
- Use Conventional Commits: `<type>(<scope>): <subject>` (Chinese or English subject matching repository history, no trailing period; append `!` before `:` for breaking changes).
- Allowed types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.
