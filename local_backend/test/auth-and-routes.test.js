const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const http = require('node:http');
const { PassThrough } = require('node:stream');
const express = require('express');
const nodemailer = require('nodemailer');

/**
 * Dispatch an HTTP request directly into an Express app in-memory (no TCP port binding),
 * so integration tests run hermetically even inside network-restricted sandboxes.
 */
function dispatchToApp(app, { method = 'GET', url, token = null, body = null }) {
  return new Promise((resolve, reject) => {
    const socket = new PassThrough();
    socket.remoteAddress = '127.0.0.1';

    const req = new http.IncomingMessage(socket);
    req.method = method;
    req.url = url;
    req.headers = { 'content-type': 'application/json' };
    if (token) {
      req.headers.authorization = `Bearer ${token}`;
    }

    const res = new http.ServerResponse(req);
    res.assignSocket(socket);
    const chunks = [];
    let resolved = false;
    res.write = (chunk) => {
      if (chunk) chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
      return true;
    };
    res.end = (chunk, encoding, cb) => {
      if (chunk && typeof chunk !== 'function') {
        chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk, encoding));
      }
      if (typeof chunk === 'function') chunk();
      if (typeof encoding === 'function') encoding();
      if (typeof cb === 'function') cb();

      if (!resolved) {
        resolved = true;
        const raw = Buffer.concat(chunks).toString('utf8');
        const headerEndIdx = raw.indexOf('\r\n\r\n');
        const bodyText = headerEndIdx >= 0 ? raw.slice(headerEndIdx + 4) : raw;
        let json = null;
        try {
          json = bodyText ? JSON.parse(bodyText) : null;
        } catch (_) {
          json = bodyText;
        }
        resolve({ status: res.statusCode, data: json });
      }
      return res;
    };

    if (body !== null && body !== undefined) {
      const payload = Buffer.from(JSON.stringify(body), 'utf8');
      req.headers['content-length'] = String(payload.length);
      req.push(payload);
    }
    req.push(null);

    app.handle(req, res, (err) => {
      if (err) reject(err);
    });
  });
}

describe('Auth middleware, sessions, rooms, and meetings API routes', () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'meeting-scheduler-test-'));
  const tempDbPath = path.join(tempDir, 'test.db');

  let app;
  let dbModule;
  let adminToken;
  let roomId;
  let createdMeetingId;
  let originalCreateTransport;
  const savedEnv = {
    DATABASE_PATH: process.env.DATABASE_PATH,
    JWT_SECRET: process.env.JWT_SECRET,
    SMTP_HOST: process.env.SMTP_HOST,
  };

  before(async () => {
    process.env.DATABASE_PATH = tempDbPath;
    process.env.JWT_SECRET = 'test-jwt-secret-key-at-least-32-chars-long';
    process.env.SMTP_HOST = 'smtp.test.local';

    originalCreateTransport = nodemailer.createTransport;
    nodemailer.createTransport = () => ({
      async sendMail() {
        return { messageId: '<mock@test.local>', response: '250 OK' };
      },
      async verify() {
        return true;
      },
    });

    dbModule = require('../database/db');
    await dbModule.initializeDatabase();
    const { runMigrations } = require('../database/migrations');
    runMigrations();

    app = express();
    app.use(express.json());
    app.use('/api/auth', require('../routes/auth'));
    app.use('/api/rooms', require('../routes/rooms'));
    app.use('/api/meetings', require('../routes/meetings'));
  });

  after(() => {
    if (dbModule) {
      dbModule.closeDatabase();
    }
    nodemailer.createTransport = originalCreateTransport;
    for (const [key, val] of Object.entries(savedEnv)) {
      if (val === undefined) delete process.env[key];
      else process.env[key] = val;
    }
    fs.rmSync(tempDir, { recursive: true, force: true });
  });

  it('bootstraps initial superAdmin and rejects unauthenticated protected requests', async () => {
    const checkBefore = await dispatchToApp(app, { url: '/api/auth/check-setup' });
    assert.equal(checkBefore.status, 200);
    assert.equal(checkBefore.data.data.needsSetup, true);

    const setupRes = await dispatchToApp(app, {
      method: 'POST',
      url: '/api/auth/setup-admin',
      body: {
        email: 'admin@example.com',
        display_name: 'Admin User',
        password: 'Password123!',
      },
    });
    assert.equal(setupRes.status, 201);
    assert.equal(setupRes.data.success, true);
    adminToken = setupRes.data.data.token;
    assert.ok(adminToken);

    const checkAfter = await dispatchToApp(app, { url: '/api/auth/check-setup' });
    assert.equal(checkAfter.data.data.needsSetup, false);

    const unauthRooms = await dispatchToApp(app, { url: '/api/rooms' });
    assert.equal(unauthRooms.status, 401);

    const badTokenRooms = await dispatchToApp(app, {
      url: '/api/rooms',
      token: 'invalid.jwt.token',
    });
    assert.equal(badTokenRooms.status, 403);
  });

  it('creates a room and manages meetings with conflict and status enforcement', async () => {
    const createRoom = await dispatchToApp(app, {
      method: 'POST',
      url: '/api/rooms',
      token: adminToken,
      body: {
        name: 'Conference Room A',
        building: 'North Wing',
        floor: '2',
        capacity: 10,
        amenities: ['Projector', 'WiFi'],
      },
    });
    assert.equal(createRoom.status, 201);
    roomId = createRoom.data.id;

    const nowSec = Math.floor(Date.now() / 1000) + 3600;
    const badRange = await dispatchToApp(app, {
      method: 'POST',
      url: '/api/meetings',
      token: adminToken,
      body: {
        title: 'Invalid Time',
        roomId,
        roomName: 'Conference Room A',
        startTime: nowSec + 1800,
        endTime: nowSec,
      },
    });
    assert.equal(badRange.status, 400);

    const createMeeting = await dispatchToApp(app, {
      method: 'POST',
      url: '/api/meetings',
      token: adminToken,
      body: {
        title: 'Architecture Review',
        description: 'Discuss open-source readiness',
        roomId,
        roomName: 'Conference Room A',
        startTime: nowSec,
        endTime: nowSec + 3600,
        participantEmails: ['peer@example.com'],
        priority: 'high',
      },
    });
    assert.equal(createMeeting.status, 201);
    assert.equal(createMeeting.data.success, true);
    createdMeetingId = createMeeting.data.data.meeting.id;
    assert.equal(createMeeting.data.data.meeting.source, 'local');

    // Overlapping slot in the same room should return 409 conflict.
    const conflictRes = await dispatchToApp(app, {
      method: 'POST',
      url: '/api/meetings',
      token: adminToken,
      body: {
        title: 'Overlapping Slot',
        roomId,
        roomName: 'Conference Room A',
        startTime: nowSec + 900,
        endTime: nowSec + 2700,
      },
    });
    assert.equal(conflictRes.status, 409);

    const listRes = await dispatchToApp(app, { url: '/api/meetings', token: adminToken });
    assert.equal(listRes.status, 200);
    assert.equal(listRes.data.length, 1);

    const statusRes = await dispatchToApp(app, {
      method: 'PATCH',
      url: `/api/meetings/${createdMeetingId}/status`,
      token: adminToken,
      body: { status: 'cancelled' },
    });
    assert.equal(statusRes.status, 200);
    assert.equal(statusRes.data.status, 'cancelled');

    const delRes = await dispatchToApp(app, {
      method: 'DELETE',
      url: `/api/meetings/${createdMeetingId}`,
      token: adminToken,
    });
    assert.equal(delRes.status, 200);
  });
});
