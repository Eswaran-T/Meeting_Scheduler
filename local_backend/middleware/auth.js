const jwt = require('jsonwebtoken');
const { get } = require('../database/db');
const { touchSession } = require('../services/sessionService');
const { getConfig } = require('../config/env');

/**
 * Express middleware that verifies Bearer JWT tokens, active user status, and active session rows.
 */
function authenticateToken(req, res, next) {
  const authHeader = req.headers.authorization;
  const token = authHeader && authHeader.split(' ')[1];

  if (!token) {
    return res.status(401).json({ error: 'Access token required' });
  }

  const { jwtSecret } = getConfig().auth;
  if (!jwtSecret) {
    return res.status(500).json({ error: 'Server authentication configuration error' });
  }

  jwt.verify(token, jwtSecret, (err, payload) => {
    if (err) {
      return res.status(403).json({ error: 'Invalid or expired token' });
    }

    // Load only non-sensitive profile columns required for request authorization.
    const dbUser = get(
      'SELECT uid, email, display_name, role, department, is_active FROM users WHERE uid = ?',
      [payload.uid]
    );

    if (!dbUser) {
      return res.status(404).json({ error: 'User not found' });
    }

    if (!dbUser.is_active) {
      return res.status(403).json({ error: 'Account is deactivated' });
    }

    const sessionId = payload.sid;
    if (!sessionId) {
      return res.status(403).json({ error: 'Session is invalid' });
    }

    const session = get(
      `SELECT session_id, is_active, expires_at
       FROM user_sessions
       WHERE session_id = ? AND user_id = ?`,
      [sessionId, dbUser.uid]
    );

    if (!session || !session.is_active) {
      return res.status(403).json({ error: 'Session expired or revoked' });
    }

    const now = Math.floor(Date.now() / 1000);
    if (session.expires_at <= now) {
      return res.status(403).json({ error: 'Session expired or revoked' });
    }

    touchSession(sessionId);

    req.user = {
      uid: dbUser.uid,
      email: dbUser.email,
      displayName: dbUser.display_name,
      role: dbUser.role,
      department: dbUser.department,
      sessionId,
    };

    next();
  });
}

/**
 * Require 'admin' or 'superAdmin' role.
 */
function requireAdmin(req, res, next) {
  if (!req.user) {
    return res.status(401).json({ error: 'Authentication required' });
  }

  if (req.user.role !== 'admin' && req.user.role !== 'superAdmin') {
    return res.status(403).json({ error: 'Admin access required' });
  }

  next();
}

/**
 * Require 'superAdmin' role.
 */
function requireSuperAdmin(req, res, next) {
  if (!req.user) {
    return res.status(401).json({ error: 'Authentication required' });
  }

  if (req.user.role !== 'superAdmin') {
    return res.status(403).json({ error: 'Super admin access required' });
  }

  next();
}

/**
 * Require either ownership of the target resource or admin/superAdmin role.
 * @param {(req: import('express').Request) => string} resourceUserIdGetter
 */
function requireOwnerOrAdmin(resourceUserIdGetter) {
  return (req, res, next) => {
    if (!req.user) {
      return res.status(401).json({ error: 'Authentication required' });
    }

    const resourceUserId = resourceUserIdGetter(req);
    if (req.user.uid === resourceUserId || req.user.role === 'admin' || req.user.role === 'superAdmin') {
      return next();
    }

    return res.status(403).json({ error: 'Access denied' });
  };
}

module.exports = {
  authenticateToken,
  requireAdmin,
  requireSuperAdmin,
  requireOwnerOrAdmin,
};
