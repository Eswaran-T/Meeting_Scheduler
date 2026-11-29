# Mobile & Desktop Client Setup Guide

This guide explains how to configure, test, and build the Flutter client (`lib/`).

---

## 1. Prerequisites & Platform Compatibility

- **Flutter SDK 3.x** (Dart SDK `^3.9.2`)
- **Android:** Android SDK + **Java 11+** (Gradle Kotlin DSL with core library desugaring enabled; `com.google.gms.google-services` only activates when `android/app/google-services.json` exists, so Android builds out of the box without Firebase)
- **iOS:** macOS with **Xcode 14+** and **CocoaPods** targeting **iOS 13.0+**
- **Desktop / Web:** Supported for UI & REST testing with `--dart-define=FIREBASE_ENABLED=false` (exact alarms and FCM push APIs are mobile-only)
- Running instance of the `local_backend` API server (see [server-setup.md](server-setup.md))

Verify your local toolchain:

```bash
flutter doctor
flutter pub get
```

---

## 2. Configuring Server Endpoints & App Settings

The client reads configuration via compile-time `--dart-define` flags (highest priority) or the bundled `.env.example` / `.env` defaults loaded in `lib/config/app_config.dart`. **Never commit private LAN IPs or organization secrets into source files.**

### Supported `--dart-define` / `.env` Keys

| Key | Default | Description |
|---|---|---|
| `API_BASE_URL` | `http://localhost:3000` | Base URL of the backend **without** `/api` |
| `API_TIMEOUT_SECONDS` | `30` | HTTP request timeout in seconds |
| `APP_NAME` | `Meeting Scheduler` | Display title in app & About dialog |
| `ORGANIZATION_NAME` | `Your Organization` | Default organization label |
| `FIREBASE_ENABLED` | `false` | Set `true` only after configuring Firebase |
| `ENABLE_DEBUG_LOGS` | `false` | Enables verbose client diagnostic logs |
| `MICROSOFT_CLIENT_ID` | *(empty)* | Optional Azure AD client ID |
| `MICROSOFT_TENANT` | `common` | Optional Azure AD tenant ID |
| `MICROSOFT_REDIRECT_URI` | `msauth.com.example.meeting_scheduler://auth` | Redirect URI matching native manifest |

### Running Locally

- **Desktop / Web / iOS Simulator (same machine as backend):**
  ```bash
  flutter run --dart-define=API_BASE_URL=http://localhost:3000
  ```
- **Android Emulator:**
  ```bash
  flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000
  ```
- **Physical Device on LAN / VPN / TLS Reverse Proxy:**
  ```bash
  flutter run --dart-define=API_BASE_URL=https://meetings.example.com
  ```

---

## 3. Optional Integrations

### Push Notifications (Firebase Cloud Messaging)
Push notifications are **disabled by default** (`FIREBASE_ENABLED=false`) so the app builds and runs out of the box without Firebase.

To enable background push notifications:
1. Place your real `android/app/google-services.json` (see `android/app/google-services.json.example`) and/or `ios/Runner/GoogleService-Info.plist` locally (both are gitignored).
2. Configure `firebase.json` if regenerating `lib/firebase_options.dart` (see `firebase.json.example`).
3. Build with `--dart-define=FIREBASE_ENABLED=true`.

### Optional Microsoft Azure AD
See [setup/MICROSOFT_AZURE_SETUP.md](setup/MICROSOFT_AZURE_SETUP.md) for configuring optional Azure AD parameters.

---

## 4. Verification & Release Builds

Run formatting, static analysis, and tests before building:

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```

### Android Release APK
```bash
flutter build apk --release --dart-define=API_BASE_URL=https://meetings.example.com
```

### iOS Release Archive (macOS)
See [setup/IOS_SETUP.md](setup/IOS_SETUP.md) for iOS signing and provisioning notes, then run:

```bash
flutter build ipa --release --dart-define=API_BASE_URL=https://meetings.example.com
```
