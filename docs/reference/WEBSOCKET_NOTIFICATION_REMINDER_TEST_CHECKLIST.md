# WebSocket, Notification, and Reminder QA Checklist

## Purpose
Use this checklist to validate reliability for:
- In-app meeting sync (local meetings)
- IMAP/Exchange meeting sync
- WebSocket replay/ack behavior
- Push notifications and reminders
- Offline/online recovery

---

## Scope
This checklist covers:
- Meeting lifecycle sync events: `meeting:created`, `meeting:updated`, `meeting:deleted`
- Notification events: `notification:event` and user-targeted notification channels
- Reminder scheduler queue and delivery pipeline
- Receipt tracking (`delivered`, `opened`)

Out of scope:
- UI layout/visual regressions unrelated to sync/notifications
- Calendar provider business logic not tied to sync transport

---

## Test Environment Prerequisites

### Backend
- [ ] Backend is running with latest code and migrations applied
- [ ] `EXCHANGE_SYNC_ENABLED=true` for IMAP scenarios
- [ ] Firebase Admin credentials are valid (push enabled)
- [ ] Test users exist: at least 3 users (`Organizer`, `ParticipantA`, `ParticipantB`)
- [ ] At least 2 physical devices available (Android + iOS preferred)
- [ ] WebSocket reachable from all test devices

### Mobile App
- [ ] Test build installed on all devices
- [ ] Notification permissions granted
- [ ] Android exact alarms permission granted (if required by OS)
- [ ] iOS notification permissions granted (`alert`, `sound`, `badge`)
- [ ] Users logged in and WebSocket connected

### Data Setup
- [ ] One active meeting room exists
- [ ] IMAP mailbox has ability to receive ICS invite/update/cancel emails
- [ ] Exchange test sender account configured

---

## Evidence to Capture For Each Case
- [ ] Timestamp (local + server)
- [ ] User account
- [ ] Device OS and version
- [ ] Network state (Wi-Fi/cellular/offline)
- [ ] App state (foreground/background/killed)
- [ ] Screenshot/video of app result
- [ ] Relevant backend log lines
- [ ] API response (if endpoint verification involved)

---

## Section A: In-App Meeting Sync (Local Source)

### A1 - Create Meeting Sync
- [ ] Organizer creates a meeting with ParticipantA and ParticipantB
- [ ] Participant devices receive `meeting:created` update without manual refresh
- [ ] Exactly one meeting appears on each participant device (no duplicate rows)
- [ ] In-app notification appears once per participant
- [ ] Push notification appears once per participant (if app not foreground)

Expected:
- Meeting data is consistent on all devices
- Notification record exists in backend notifications table

### A2 - Update Meeting Sync
- [ ] Organizer updates title/time/room
- [ ] Participants receive `meeting:updated` change in real-time
- [ ] Existing meeting entry updates in place (no duplicate new entry)
- [ ] Notification appears once

Expected:
- Old values replaced by new values on all clients

### A3 - Cancel Meeting Sync
- [ ] Organizer cancels meeting
- [ ] Participants see status updated to `cancelled` in real-time
- [ ] Reminder queue entries for the meeting are cancelled
- [ ] Notification appears once

Expected:
- No reminder is sent after cancellation

### A4 - Delete Meeting Sync
- [ ] Organizer deletes meeting
- [ ] Participants receive `meeting:deleted`
- [ ] Meeting removed from participant list without full refresh

Expected:
- Deleted meeting no longer shown on all devices

---

## Section B: IMAP/Exchange Meeting Sync (Email Source)

### B1 - New ICS Invite
- [ ] Send ICS invite email to monitored mailbox
- [ ] Meeting is created with source mapped to email/exchange in client model
- [ ] Audience users receive real-time meeting create
- [ ] Participants receive one notification

Expected:
- Meeting appears as read-only/email-origin (if UI exposes this)

### B2 - ICS Update (Sequence Increase)
- [ ] Send ICS update with higher sequence/new timestamp
- [ ] Existing meeting is updated
- [ ] No duplicate meeting row created

Expected:
- Exactly one meeting instance remains with updated data

### B3 - Stale ICS Update (Old Sequence)
- [ ] Send ICS update with older sequence/timestamp
- [ ] System ignores stale update

Expected:
- Meeting data remains unchanged

### B4 - ICS Cancel
- [ ] Send ICS cancel for existing meeting
- [ ] Meeting status becomes cancelled
- [ ] Reminder queue for that meeting is cancelled

Expected:
- No future reminder send for that meeting

### B5 - App-Generated ICS Ignore
- [ ] Trigger app-generated calendar mail pattern
- [ ] Verify listener ignores app-generated ICS

Expected:
- No duplicate loop-created meetings

---

## Section C: WebSocket Replay, Ordering, and Recovery

### C1 - Replay After Temporary Disconnect
- [ ] Disconnect network for 2-5 minutes
- [ ] Create/update meetings while device is offline
- [ ] Reconnect network
- [ ] Verify missed events are replayed and applied

Expected:
- State catches up without manual refresh
- No duplicate meeting entries

### C2 - Long Offline Replay Window
- [ ] Keep device offline while generating >500 sync events (script or load test)
- [ ] Reconnect device
- [ ] Verify replay pagination catches up completely

Expected:
- Final state equals backend state
- No unreconciled gaps

### C3 - Account Switch Safety
- [ ] Login as UserA, receive events, then logout
- [ ] Login as UserB on same device
- [ ] Generate UserB events

Expected:
- UserB receives own events; no missed events due to reused cursor
- No cross-user event leakage

### C4 - Session Revocation
- [ ] Revoke current session from admin or another device
- [ ] Verify client receives session revoked event and disconnect behavior

Expected:
- Socket/session is terminated correctly

---

## Section D: Notification Delivery and Dedup

### D1 - Dual Channel Dedup (WebSocket + Generic Event)
- [ ] Trigger notification event that emits both user channel and generic channel
- [ ] Verify app shows a single local notification and single in-app notification item

Expected:
- No duplicate popups or repeated cards

### D2 - Transport Message ID Dedup
- [ ] Send same `transportMessageId` twice via test endpoint or replay
- [ ] Verify second is suppressed

Expected:
- Single render/single receipt update

### D3 - iOS Foreground + APNs Fallback
- [ ] iOS app in foreground receives push with notification payload
- [ ] Verify no duplicate local display (APNs + local)

Expected:
- Exactly one visible alert behavior

### D4 - Background/Killed App Notification
- [ ] Put app in background/killed state
- [ ] Trigger push

Expected:
- User sees notification and can open app via tap

---

## Section E: Reminder Scheduler Reliability

### E1 - Reminder Send Timing
- [ ] Create meeting with reminder in near future
- [ ] Verify reminder is sent at expected lead time

Expected:
- Reminder delivered within acceptable drift window (define target, e.g. +/- 60s)

### E2 - Reminder Retry on Temporary Failure
- [ ] Simulate transient push failure
- [ ] Verify retry_count increments and next_attempt_at is set
- [ ] Verify eventual send success

Expected:
- Reminder transitions pending -> sent, not stuck

### E3 - Invalid Token Handling
- [ ] Use invalid/unregistered token for a user
- [ ] Trigger reminder

Expected:
- Token is cleared server-side
- Queue avoids repeated hard-fail retries for same dead token

### E4 - Backpressure Fairness
- [ ] Create many due reminders for one user and a few for another
- [ ] Run dispatcher

Expected:
- Other users are not starved; per-user dispatch cap enforced

---

## Section F: Receipt Tracking and Metrics

### F1 - Delivered Receipt
- [ ] Trigger notification in foreground
- [ ] Verify receipt row created with `status=delivered`

Expected:
- Notification row has `delivered_at`

### F2 - Opened Receipt
- [ ] Tap notification from tray
- [ ] Verify receipt row created with `status=opened`

Expected:
- Notification row has `opened_at`
- `is_read` set appropriately

### F3 - Offline Receipt Queue Flush
- [ ] Go offline
- [ ] Receive events that produce receipt attempts
- [ ] Return online

Expected:
- Pending receipts are retried and flushed successfully

### F4 - Delivery Metrics Endpoint
- [ ] Call admin delivery metrics endpoint for last N days

Expected:
- Response includes totals, delivery rate, open rate, p50 delivery latency, source breakdown

---

## Section G: Negative and Chaos Cases

### G1 - Backend Restart During Event Burst
- [ ] Generate continuous events
- [ ] Restart backend mid-stream

Expected:
- Clients reconnect and replay to consistent final state

### G2 - IMAP Listener Restart
- [ ] Restart listener during unread mailbox backlog

Expected:
- Unprocessed mails are still consumed after restart

### G3 - Database Retention Boundary
- [ ] Validate behavior when replay requested beyond retained sync window

Expected:
- Client eventually reconciles via refresh fallback or explicit recovery plan

---

## Exit Criteria (Release Gate)
- [ ] 0 critical defects open
- [ ] 0 high defects open in A/B/C/D/E sections
- [ ] No duplicate meeting records in tested scenarios
- [ ] No duplicate notifications in dual-channel scenarios
- [ ] Replay catch-up success >= 99% in planned stress runs
- [ ] Reminder send success meets agreed SLO
- [ ] Delivery/open receipt tracking verified on Android and iOS

---

## Defect Template (Use For Every Failure)

- Test Case ID:
- Build Version:
- Environment:
- User(s):
- Device + OS:
- Network State:
- App State (FG/BG/Killed):
- Steps to Reproduce:
- Expected Result:
- Actual Result:
- Evidence (screenshots/logs/API responses):
- Frequency (always/intermittent):
- Severity:

---

## Suggested Daily Test Run Order
1. Section A (local meetings)
2. Section B (IMAP meetings)
3. Section C (replay/offline/account switch)
4. Section D (notification dedup)
5. Section E (reminders)
6. Section F (receipts/metrics)
7. Section G (chaos/restart)

---

## Notes For QA Lead
- Prefer real devices over emulators for push/reminder validation.
- Run at least one full pass on unstable network (packet loss / reconnect) conditions.
- Capture both client and server timestamps for timing disputes.
- Keep one reference device always online for baseline comparison.
