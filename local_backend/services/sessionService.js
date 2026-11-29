const { v4: uuidv4 } = require('uuid');
const { query, get, run, toTimestamp } = require('../database/db');

function parseExpirySeconds(expiryValue) {
  if (!expiryValue) return 7 * 24 * 60 * 60;

  if (typeof expiryValue === 'number') {
    return expiryValue;
  }

  const str = String(expiryValue).trim();
  const match = str.match(/^(\d+)([smhd])$/i);
  if (!match) {
    const asNum = parseInt(str, 10);
    return Number.isNaN(asNum) ? 7 * 24 * 60 * 60 : asNum;
  }

  const value = parseInt(match[1], 10);
  const unit = match[2].toLowerCase();
  if (unit === 's') return value;
  if (unit === 'm') return value * 60;
  if (unit === 'h') return value * 60 * 60;
  return value * 24 * 60 * 60;
}

function toSessionDTO(row) {
  return {
    sessionId: row.session_id,
    issuedAt: row.issued_at,
    expiresAt: row.expires_at,
    lastSeenAt: row.last_seen_at,
    deviceName: row.device_name,
    platform: row.platform,
    appVersion: row.app_version,
    ipAddress: row.ip_address,
    userAgent: row.user_agent,
    isActive: row.is_active === 1,
    revokedAt: row.revoked_at,
    revokeReason: row.revoke_reason,
  };
}

function getActiveSessions(userId) {
  const now = toTimestamp(new Date());
  // Mark expired sessions inactive.
  run(
    `UPDATE user_sessions
     SET is_active = 0, revoked_at = ?, revoke_reason = COALESCE(revoke_reason, 'expired')
     WHERE user_id = ? AND is_active = 1 AND expires_at <= ?`,
    [now, userId, now]
  );

  return query(
    `SELECT * FROM user_sessions
     WHERE user_id = ? AND is_active = 1 AND expires_at > ?
     ORDER BY last_seen_at DESC`,
    [userId, now]
  );
}

function createSession(userId, meta = {}) {
  const { getConfig } = require('../config/env');
  const now = toTimestamp(new Date());
  const expirySeconds = parseExpirySeconds(getConfig().auth.jwtExpiry);
  const expiresAt = now + expirySeconds;
  const sessionId = uuidv4();

  run(
    `INSERT INTO user_sessions
     (session_id, user_id, issued_at, expires_at, last_seen_at, device_name, platform, app_version, ip_address, user_agent, is_active)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)`,
    [
      sessionId,
      userId,
      now,
      expiresAt,
      now,
      meta.deviceName || null,
      meta.platform || null,
      meta.appVersion || null,
      meta.ipAddress || null,
      meta.userAgent || null,
    ]
  );

  return { sessionId, expiresAt, issuedAt: now };
}

function revokeSession(sessionId, reason = 'revoked') {
  const now = toTimestamp(new Date());
  run(
    `UPDATE user_sessions
     SET is_active = 0, revoked_at = ?, revoke_reason = ?
     WHERE session_id = ? AND is_active = 1`,
    [now, reason, sessionId]
  );
}

function revokeOtherSessions(userId, keepSessionId, reason = 'terminated_by_new_login') {
  const now = toTimestamp(new Date());
  run(
    `UPDATE user_sessions
     SET is_active = 0, revoked_at = ?, revoke_reason = ?
     WHERE user_id = ? AND is_active = 1 AND session_id != ?`,
    [now, reason, userId, keepSessionId]
  );
}

function touchSession(sessionId) {
  const now = toTimestamp(new Date());
  run(
    `UPDATE user_sessions SET last_seen_at = ? WHERE session_id = ? AND is_active = 1`,
    [now, sessionId]
  );
}

function getSession(sessionId) {
  return get(`SELECT * FROM user_sessions WHERE session_id = ?`, [sessionId]);
}

function listSessionsForUser(userId) {
  return query(
    `SELECT * FROM user_sessions
     WHERE user_id = ?
     ORDER BY issued_at DESC`,
    [userId]
  ).map(toSessionDTO);
}

function getSessionDTOsForUser(userId) {
  return getActiveSessions(userId).map(toSessionDTO);
}

module.exports = {
  createSession,
  getSession,
  touchSession,
  revokeSession,
  revokeOtherSessions,
  getActiveSessions,
  listSessionsForUser,
  getSessionDTOsForUser,
  toSessionDTO,
};
