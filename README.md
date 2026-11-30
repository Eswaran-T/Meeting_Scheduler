# Meeting Scheduler

An open-source Flutter client and self-hosted local LAN Node.js server for scheduling conference rooms, synchronizing meetings with on-premises Microsoft Exchange / IMAP / SMTP servers, and delivering real-time updates to mobile and desktop devices.

---

## Architecture Overview

```
┌───────────────────────────┐        HTTPS / WSS (REST + Socket.IO)        ┌───────────────────────────────────────┐
│   Flutter Mobile Client   │ ◄──────────────────────────────────────────► │      Local LAN Backend (Node.js)      │
│ Android / iOS / Web / DT  │                                              │  Express + Socket.IO + sql.js SQLite  │
└─────────────▲─────────────┘                                              └───────┬───────────────────────┬───────┘
              │                                                                    │                       │
              │ Optional Push (FCM)                                    IMAP IDLE (993/143)       SMTP + ICS (25/587)
              │                                                                    │                       │
              └──────────────────────── Firebase Cloud Messaging ◄─────────────────┤                       ▼
                                                                                   └────────► On-Premises Exchange /
                                                                                              IMAP + SMTP Mail Server
```

### How It Works
- **Local LAN Backend (`local_backend/`):** Runs inside your internal network alongside an on-premises mail server (Microsoft Exchange, hMailServer, Postfix/Dovecot, etc.). It stores rooms, users, sessions, and meetings in SQLite (`sql.js`), exposes authenticated REST & Socket.IO endpoints, listens over IMAP for incoming RFC 5545 `.ics` invites/updates/cancellations, dispatches outbound `.ics` invitations over SMTP, and schedules reminder notifications.
- **Flutter Client (`lib/`):** Cross-platform Flutter app (Android, iOS, Web, Desktop) supporting room booking with conflict checks, interactive calendars, Exchange/email-synced meetings (`email` source, read-only where appropriate), offline meeting creation queuing, multi-device session revocation, and an Admin / SuperAdmin panel.

---

## Compatibility & Prerequisites

### Compatibility Matrix

| Component | Target / Requirement | Support Level & Notes |
|---|---|---|
| **Backend (`local_backend/`)** | **Node.js 18+** (tested on **Node 24.19**) | Windows, Linux, macOS (`sql.js` WebAssembly SQLite — no C++ build tools needed) |
| **Mail / Calendar Servers** | RFC 5545 `.ics` over **SMTP** (25/465/587) & **IMAP** (143/993) | Compatible with on-prem Exchange, hMailServer, Dovecot/Postfix; optional (`EXCHANGE_SYNC_ENABLED=false` works offline) |
| **Flutter SDK & Dart** | Flutter **3.x**, Dart **`^3.9.2`** | Verified with `flutter analyze --no-pub`, `dart format`, and `flutter test --no-pub` |
| **Android Client** | Android SDK, **Java 17+**, Gradle Kotlin DSL | Primary target. Firebase Google Services plugin applies **only** if `google-services.json` is present |
| **iOS Client** | **iOS 13.0+**, macOS with **Xcode 14+** & CocoaPods | Supported; simulator works with HTTP/localhost, APNs push requires physical device |
| **Desktop / Web** | Windows, macOS, Linux, Web | Useful for development/UI preview; local exact-alarm/FCM native permissions only apply on mobile |

### Prerequisites Summary

- **Backend Server (`local_backend/`):**
  - Node.js **18+** and npm
  - Access to an SMTP relay / mail server for outbound invites (optional for local-only API testing)
  - Dedicated IMAP service mailbox if using `EXCHANGE_SYNC_ENABLED=true`
- **Mobile / Desktop Client:**
  - Flutter SDK **3.x** (Dart SDK `^3.9.2`)
  - Android Studio / Android SDK (for Android) or Xcode + CocoaPods on macOS (for iOS)
- **Optional Integrations:**
  - Firebase project (for FCM push notifications when app is backgrounded)
  - Microsoft Entra ID / Azure AD app registration (for optional Microsoft Graph features)

---

## Quick Start

### 1. Start the Local LAN Backend

```bash
cd local_backend
npm install
cp .env.example .env
```

Generate a strong JWT signing secret and add it to `local_backend/.env`:

```bash
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

Configure `JWT_SECRET`, `SMTP_HOST`, and (optionally) `EXCHANGE_SYNC_ENABLED=true` + `EXCHANGE_IMAP_*` in `local_backend/.env`, then start the server:

```bash
npm start
```

For full server, IMAP/SMTP, PM2, and reverse-proxy setup instructions, see **[docs/server-setup.md](docs/server-setup.md)**.

### 2. Run the Flutter Client

Copy the client environment template (optional) and pass your server URL at run/build time via `--dart-define`:

```bash
flutter pub get
flutter run --dart-define=API_BASE_URL=http://localhost:3000
```

> **Android Emulator:** Use `--dart-define=API_BASE_URL=http://10.0.2.2:3000`.
> **Physical Mobile Device:** Connect via LAN VPN or a TLS reverse proxy (e.g., `https://meetings.example.com`) rather than exposing plain HTTP outside your LAN.

For detailed Flutter setup, optional Firebase configuration, and release builds, see **[docs/mobile-setup.md](docs/mobile-setup.md)**.

### 3. Bootstrap the First Admin Account

When the database has zero users, the app automatically opens the initial setup flow (`SetupScreen` -> `POST /api/auth/setup-admin`) to create the first `superAdmin` account. From the Admin Panel you can add conference rooms, allow email domains, create user accounts, and configure organization settings.

---

## Documentation

| Guide | Description |
|---|---|
| [Server Setup Guide](docs/server-setup.md) | LAN deployment, `.env` configuration, Exchange IMAP/SMTP setup, PM2, and TLS proxy |
| [Mobile Client Setup](docs/mobile-setup.md) | Flutter configuration (`--dart-define` / `.env`), Firebase, and release builds |
| [Security Guidelines](docs/setup/SECURITY.md) | Secret management, TLS/VPN exposure guidance, and credential rotation |
| [Documentation Hub](docs/README.md) | Full documentation directory (API reference, Azure AD setup, iOS notes) |
| [Backend Environment Reference](local_backend/.env.README.md) | Complete list of backend environment variables and defaults |
| [Contributing Guide](CONTRIBUTING.md) | Code style, branch workflow, and test requirements |

---

## Security & Network Considerations

- **Never expose plain HTTP (`http://`) directly to the public internet.** Keep the Node.js server bound inside your trusted LAN behind a TLS-terminating reverse proxy (Nginx, Caddy, Traefik) or require a corporate VPN / WireGuard tunnel for remote mobile access.
- **Secrets remain local:** `.env`, SQLite `*.db` files, `google-services.json`, `GoogleService-Info.plist`, and signing keystores are excluded in `.gitignore`. Startup validation (`local_backend/config/env.js`) refuses to boot if `JWT_SECRET` is missing or uses an example placeholder.
- **TLS verification:** Keep `SMTP_TLS_REJECT_UNAUTHORIZED=true` and `EXCHANGE_IMAP_TLS_REJECT_UNAUTHORIZED=true` when connecting to servers with CA-trusted certificates; only set them to `false` for self-signed internal LAN mail certificates.

---

## Automated Tests

### Backend Tests (Offline, Node built-in test runner)
```bash
cd local_backend
npm test
```

### Flutter Client Checks & Tests
```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```

---

## Troubleshooting

| Symptom | Cause / Fix |
|---|---|
| Server exits immediately citing `JWT_SECRET` | Generate a 64-char hex secret and set `JWT_SECRET=` in `local_backend/.env`. |
| `EXCHANGE_IMAP_HOST is required` on startup | Either set all `EXCHANGE_IMAP_*` fields or set `EXCHANGE_SYNC_ENABLED=false`. |
| Mobile device cannot reach local server | Ensure phone is on the same LAN/VPN, host firewall allows `PORT`, and use LAN/proxy HTTPS URL rather than `localhost`. |
| Exchange times shifted by several hours | Check `TZID` emitted by Exchange; configure `EXCHANGE_DEFAULT_UTC_OFFSET_MINUTES` or `EXCHANGE_FORCE_UTC_OFFSET_MINUTES` if using legacy Exchange 2003/non-standard labels. |
| Outbound emails fail with certificate error | On trusted LANs with self-signed certs, verify `SMTP_TLS_REJECT_UNAUTHORIZED=false` or install the internal root CA. |

---

## Contributing & License

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

This project is released under the [MIT License](LICENSE).
