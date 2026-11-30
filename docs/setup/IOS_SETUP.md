# iOS Setup Guide

> **Host Requirement:** Building and signing iOS targets requires macOS with **Xcode 14+** and **CocoaPods** (`ios/Podfile` sets `platform :ios, '13.0'`).

---

## 1. Prerequisites

1. Run Flutter setup on macOS:
   ```bash
   flutter doctor
   flutter pub get
   ```
2. Install CocoaPods dependencies:
   ```bash
   cd ios
   pod install
   cd ..
   ```

---

## 2. Optional Firebase Push Notifications (`FIREBASE_ENABLED=true`)

Firebase is disabled by default so the app runs without Firebase credentials. To enable iOS push notifications (FCM + APNs):

1. Add an iOS app in [Firebase Console](https://console.firebase.google.com/) matching your Bundle ID (`com.example.meeting_scheduler` by default in `ios/Runner.xcodeproj/project.pbxproj`).
2. Download `GoogleService-Info.plist` (see `ios/Runner/GoogleService-Info.plist.example`) and place it at `ios/Runner/GoogleService-Info.plist`.
3. Open `ios/Runner.xcworkspace` in Xcode and ensure `GoogleService-Info.plist` is added to the `Runner` target.
4. Upload an Apple Push Notifications service (APNs) `.p8` key to **Firebase Console → Project Settings → Cloud Messaging**.
5. Build/run with `--dart-define=FIREBASE_ENABLED=true`.

---

## 3. Running & Building

- **iOS Simulator (backend running on same macOS host):**
  ```bash
  flutter run -d ios --dart-define=API_BASE_URL=http://localhost:3000
  ```
- **Physical iOS Device (backend on LAN / VPN / TLS proxy):**
  ```bash
  flutter run -d <device-id> --dart-define=API_BASE_URL=https://meetings.example.com
  ```
- **Release IPA:**
  ```bash
  flutter build ipa --release --dart-define=API_BASE_URL=https://meetings.example.com
  ```

---

## Troubleshooting

- **`FirebaseCore` module not found:**
  ```bash
  cd ios && pod deintegrate && pod install && cd ..
  flutter clean && flutter pub get
  ```
- **Code Signing:** Open `ios/Runner.xcworkspace` in Xcode → `Runner` target → **Signing & Capabilities** → select your Apple Developer Team.
- **Push notifications not arriving on Simulator:** APNs push delivery requires a physical iOS device with notification permissions granted.
