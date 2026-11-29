# Documentation Hub

Central index for setting up, operating, and contributing to **Meeting Scheduler**.

---

## Getting Started

| Guide | Purpose |
|---|---|
| [Root README](../README.md) | Project architecture, compatibility matrix, quick start, troubleshooting, and tests |
| [Server Setup Guide](server-setup.md) | Local LAN Node.js backend, `.env`, Exchange IMAP/SMTP, PM2, and TLS proxy |
| [Mobile Client Setup](mobile-setup.md) | Flutter client configuration (`--dart-define` / `.env`), Firebase, and release builds |
| [Backend Environment Reference](../local_backend/.env.README.md) | Complete reference for `local_backend/.env` variables and validation rules |

---

## Setup & Security

| Document | Purpose |
|---|---|
| [Security Guidelines](setup/SECURITY.md) | Secret management, `.gitignore` protections, and credential rotation |
| [iOS Setup](setup/IOS_SETUP.md) | macOS / Xcode signing, CocoaPods, and optional APNs push setup |
| [Microsoft Azure AD Setup](setup/MICROSOFT_AZURE_SETUP.md) | Optional Azure AD / Entra ID configuration |

---

## Reference & Operations

| Document | Purpose |
|---|---|
| [Backend README](../local_backend/README.md) | Local backend overview, scripts, and endpoints |
| [API Documentation](deployment/API_DOCUMENTATION.md) | Backend REST endpoint reference |
| [WebSocket & Reminder Checklist](reference/WEBSOCKET_NOTIFICATION_REMINDER_TEST_CHECKLIST.md) | Manual QA checklist for real-time sync and reminders |
| [Contributing](../CONTRIBUTING.md) | Branch workflow, coding standards, and test requirements |
