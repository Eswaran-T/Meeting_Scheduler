# Server Setup Guide (`local_backend`)

This guide covers installing, configuring, testing, and running the Node.js LAN backend that bridges your on-premises Exchange / IMAP / SMTP mail server with the Flutter client.

---

## 1. Prerequisites

- **Node.js:** v18 or higher (LTS recommended)
- **npm:** Included with Node.js
- **Mail Server (Optional for local testing, required for Exchange sync / email invites):**
  - SMTP endpoint (`25` unauthenticated LAN relay, `587` STARTTLS, or `465` SMTPS)
  - IMAP endpoint (`993` IMAPS or `143` STARTTLS/plain on trusted LAN) with a dedicated mailbox (e.g., `meetingsync@example.com`)

---

## 2. Install & Configure Environment Variables

```bash
cd local_backend
npm install
cp .env.example .env
```

Generate a strong `JWT_SECRET`:

```bash
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

Edit `local_backend/.env`:

```env
PORT=3000
NODE_ENV=production
APP_NAME=Meeting Scheduler
ORGANIZATION_NAME=Your Organization
ALLOWED_ORIGINS=https://meetings.example.com

# Security (REQUIRED)
JWT_SECRET=<paste-64-char-hex-secret>
JWT_EXPIRY=7d

# Database
DATABASE_PATH=./database/meeting_scheduler.db

# Outbound SMTP
SMTP_HOST=mail.example.com
SMTP_PORT=25
SMTP_SECURE=false
SMTP_FROM_NAME=Meeting Scheduler
SMTP_FROM_EMAIL=noreply@example.com
SMTP_TLS_REJECT_UNAUTHORIZED=false

# Inbound Exchange / IMAP Sync (set true to monitor mailbox via IMAP IDLE)
EXCHANGE_SYNC_ENABLED=true
EXCHANGE_IMAP_HOST=mail.example.com
EXCHANGE_IMAP_PORT=993
EXCHANGE_IMAP_TLS=true
EXCHANGE_IMAP_TLS_REJECT_UNAUTHORIZED=false
EXCHANGE_IMAP_USER=meetingsync@example.com
EXCHANGE_IMAP_PASSWORD=<mailbox-password>
```

See [local_backend/.env.README.md](../local_backend/.env.README.md) for every optional setting (reminder retry intervals, Exchange cleanup retention, timezone offset overrides, and Firebase Admin credentials).

---

## 3. Database Initialization & Migrations

The server uses embedded `sql.js` SQLite (`DATABASE_PATH`). Tables and schema migrations run automatically on startup, or you can apply migrations explicitly:

```bash
cd local_backend
node database/migrate.js
```

> **Note:** Back up `local_backend/database/meeting_scheduler.db` regularly. Because `sql.js` keeps snapshots in memory inside the Node process, always run a single backend instance (`instances: 1` in `ecosystem.config.js`).

---

## 4. Verify Mail & LAN Connectivity

Before enabling Exchange sync in production, test TCP, SMTP, and IMAP connectivity using the bundled diagnostic scripts:

```bash
cd local_backend
node test-connectivity.js
node test-mail.js recipient@example.com
node test-exchange-imap.js
```

Run the automated offline test suite at any time:

```bash
npm test
```

---

## 5. Running the Server

### Development
```bash
npm run dev
```

### Production with PM2
```bash
npm install -g pm2
pm2 start ecosystem.config.js --env production
pm2 save
```

Health check endpoint:

```bash
curl http://localhost:3000/api/health
```

---

## 6. Remote Mobile Access & TLS Hardening

Mobile clients connecting outside the office LAN **must** communicate over encrypted transport (`https://` / `wss://`):

1. **Option A — VPN / WireGuard (Recommended for Private Internal Use):**
   Bind the server inside the LAN firewall (`PORT=3000`) and allow mobile devices to reach the LAN IP over WireGuard / corporate VPN.
2. **Option B — Reverse Proxy with TLS (Nginx / Caddy):**
   Terminate HTTPS on port `443` and proxy REST + WebSocket (`Upgrade` / `Connection` headers) to `http://127.0.0.1:3000`:

   ```nginx
   server {
       listen 443 ssl;
       server_name meetings.example.com;

       ssl_certificate     /etc/ssl/certs/meetings.crt;
       ssl_certificate_key /etc/ssl/private/meetings.key;

       location / {
           proxy_pass http://127.0.0.1:3000;
           proxy_http_version 1.1;
           proxy_set_header Upgrade $http_upgrade;
           proxy_set_header Connection "upgrade";
           proxy_set_header Host $host;
           proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
           proxy_set_header X-Forwarded-Proto $scheme;
       }
   }
   ```
3. Set `ALLOWED_ORIGINS=https://meetings.example.com` in `local_backend/.env` when deploying in production.
