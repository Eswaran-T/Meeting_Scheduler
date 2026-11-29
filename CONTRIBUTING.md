# Contributing to Meeting Scheduler

Thank you for helping improve Meeting Scheduler!

## Development Workflow

1. **Fork and branch** from `main` using a descriptive branch name (e.g., `fix/imap-reconnect` or `feat/room-capacity-filter`).
2. **Keep secrets and environment specifics out of commits:**
   - Use `.env.example` and `--dart-define` for configuration.
   - Never commit real company names, domain names, LAN IP addresses, mailboxes, `.env`, `*.db`, keystores, or Firebase credentials.
3. **Follow project conventions:**
   - **Backend (`local_backend/`):** Modular Express routes and services, validate configuration in `config/env.js`, avoid logging tokens/passwords/raw PII, and cover new logic with `node:test` tests under `local_backend/test/`.
   - **Flutter (`lib/`):** Keep UI widgets focused, avoid deprecated APIs (`.withValues(alpha: ...)` instead of `.withOpacity`), add Dartdoc (`///`) comments to public classes/methods, and write tests under `test/`.

## Required Checks Before Opening a Pull Request

### Backend
```bash
cd local_backend
npm test
```

### Flutter Client
```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```

Include a concise summary of changes and test coverage in your pull request description.
