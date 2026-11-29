const express = require('express');
const router = express.Router();
const crypto = require('crypto');
const bcrypt = require('bcrypt');
const jwt = require('jsonwebtoken');
const { query, get, run, toTimestamp, parseJSON } = require('../database/db');
const { authenticateToken, requireAdmin } = require('../middleware/auth');
const { getConfig } = require('../config/env');
const { reloadUserReminders } = require('../services/dynamicReminderScheduler');
const {
  createSession,
  revokeSession,
  revokeOtherSessions,
  getSessionDTOsForUser,
  listSessionsForUser,
} = require('../services/sessionService');
const {
  normalizeEmail,
  isValidEmail,
  formatUserResponse,
  getSafeErrorMessage,
} = require('../utils/helpers');

function generateUserId() {
  return `user_${Date.now()}_${crypto.randomBytes(5).toString('hex')}`;
}

/**
 * Issue a signed JWT bound to an active `user_sessions` record.
 */
function generateToken(user, sessionId) {
  const { jwtSecret, jwtExpiry } = getConfig().auth;
  if (!jwtSecret) {
    throw new Error('JWT_SECRET is not configured');
  }
  return jwt.sign(
    {
      uid: user.uid,
      email: user.email,
      role: user.role,
      sid: sessionId,
    },
    jwtSecret,
    { expiresIn: jwtExpiry }
  );
}

function buildSessionMeta(req) {
  return {
    deviceName: req.body.deviceName || req.body.device_name || null,
    platform: req.body.platform || null,
    appVersion: req.body.appVersion || req.body.app_version || null,
    ipAddress: req.ip,
    userAgent: req.headers['user-agent'] || null,
  };
}

/**
 * Check whether an email's domain is permitted under `system_settings.allowed_domains`.
 * When no domains are configured yet, only the initial bootstrap user is permitted.
 */
function isEmailDomainAllowed(email) {
  const settings = get('SELECT allowed_domains FROM system_settings WHERE id = 1');
  const allowedDomains = settings?.allowed_domains ? parseJSON(settings.allowed_domains, []) : [];

  if (!Array.isArray(allowedDomains) || allowedDomains.length === 0) {
    const userCount = get('SELECT COUNT(*) as count FROM users');
    return (userCount?.count || 0) === 0;
  }

  const emailDomain = normalizeEmail(email).split('@')[1];
  return allowedDomains.some((domain) => String(domain).trim().toLowerCase() === emailDomain);
}

/**
 * Check whether an email is listed in `system_settings.blocked_emails`.
 */
function isEmailBlocked(email) {
  const settings = get('SELECT blocked_emails FROM system_settings WHERE id = 1');
  if (!settings || !settings.blocked_emails) return false;

  const normalized = normalizeEmail(email);
  const blockedEmails = parseJSON(settings.blocked_emails, []);
  return Array.isArray(blockedEmails) && blockedEmails.some((e) => normalizeEmail(e) === normalized);
}

function forceLogoutSession(io, sessionId, reason, message) {
  if (!io || !sessionId) return;

  io.to(`session:${sessionId}`).emit('session:revoked', {
    sessionId,
    reason,
    message,
    timestamp: toTimestamp(new Date()),
  });

  io.in(`session:${sessionId}`).disconnectSockets(true);
}

// ============================================
// SYSTEM SETUP CHECK
// ============================================

// GET /api/auth/check-setup - Report whether initial admin setup is still required
router.get('/check-setup', (req, res) => {
  try {
    const userCount = get('SELECT COUNT(*) as count FROM users');
    const hasUsers = Boolean(userCount && userCount.count > 0);

    res.json({
      success: true,
      data: { needsSetup: !hasUsers },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Check setup error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to check setup status',
      message: safeMsg,
    });
  }
});

// POST /api/auth/setup-admin - Bootstrap initial superAdmin account when DB has 0 users
router.post('/setup-admin', async (req, res) => {
  try {
    const { email, display_name, password, department, phone } = req.body;

    const userCount = get('SELECT COUNT(*) as count FROM users');
    if (userCount && userCount.count > 0) {
      return res.status(403).json({
        success: false,
        error: 'Setup already completed',
        message: 'Initial admin setup has already been completed',
      });
    }

    if (!email || !display_name) {
      return res.status(400).json({
        success: false,
        error: 'Missing required fields',
        message: 'Email and display name are required',
      });
    }

    const normalizedEmail = normalizeEmail(email);
    if (!isValidEmail(normalizedEmail)) {
      return res.status(400).json({
        success: false,
        error: 'Invalid email',
        message: 'Please provide a valid email address',
      });
    }

    let hashedPassword = null;
    if (password && String(password).length > 0) {
      if (String(password).length < 6) {
        return res.status(400).json({
          success: false,
          error: 'Invalid password',
          message: 'Password must be at least 6 characters long',
        });
      }
      hashedPassword = await bcrypt.hash(String(password), 10);
    }

    const uid = generateUserId();
    const now = toTimestamp(new Date());

    run(
      `INSERT INTO users (
        uid, email, display_name, photo_url, department, phone, role,
        created_at, last_login, is_active, password_hash, must_change_password
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        uid,
        normalizedEmail,
        String(display_name).trim(),
        null,
        department || '',
        phone ? String(phone).trim() : '',
        'superAdmin',
        now,
        now,
        1,
        hashedPassword,
        hashedPassword ? 1 : 0,
      ]
    );

    const user = get('SELECT * FROM users WHERE uid = ?', [uid]);
    const session = createSession(user.uid, buildSessionMeta(req));
    const token = generateToken(user, session.sessionId);

    console.log(`✅ Initial superAdmin created: user=${uid}`);

    res.status(201).json({
      success: true,
      message: 'Initial admin setup completed successfully',
      data: {
        token,
        sessionId: session.sessionId,
        user: formatUserResponse(user),
      },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Setup admin error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Setup failed',
      message: safeMsg,
    });
  }
});

// ============================================
// AUTHENTICATION ROUTES
// ============================================

// POST /api/auth/login/check-sessions - Verify credentials and list active sessions before login
router.post('/login/check-sessions', async (req, res) => {
  try {
    const { email, password } = req.body;
    if (!email || !password) {
      return res.status(400).json({
        success: false,
        error: 'Missing credentials',
        message: 'Email and password are required',
      });
    }

    const normalizedEmail = normalizeEmail(email);
    const user = get('SELECT * FROM users WHERE lower(email) = ?', [normalizedEmail]);
    if (!user || !user.password_hash) {
      return res.status(401).json({
        success: false,
        error: 'Invalid credentials',
        message: 'Invalid email or password',
      });
    }

    const isPasswordValid = await bcrypt.compare(String(password), user.password_hash);
    if (!isPasswordValid) {
      return res.status(401).json({
        success: false,
        error: 'Invalid credentials',
        message: 'Invalid email or password',
      });
    }

    const sessions = getSessionDTOsForUser(user.uid);
    res.json({
      success: true,
      data: {
        sessions,
        hasActiveSessions: sessions.length > 0,
      },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Check login sessions error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to validate login sessions',
      message: safeMsg,
    });
  }
});

// POST /api/auth/register - Register new local account
router.post('/register', async (req, res) => {
  try {
    const { email, password, displayName } = req.body;

    if (!email || !password || !displayName) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'Email, password, and display name are required',
      });
    }

    const normalizedEmail = normalizeEmail(email);
    if (!isValidEmail(normalizedEmail)) {
      return res.status(400).json({
        error: 'Invalid email',
        message: 'Please provide a valid email address',
      });
    }

    if (String(password).length < 6) {
      return res.status(400).json({
        error: 'Invalid password',
        message: 'Password must be at least 6 characters long',
      });
    }

    if (String(displayName).trim().length < 2) {
      return res.status(400).json({
        error: 'Invalid display name',
        message: 'Display name must be at least 2 characters long',
      });
    }

    if (isEmailBlocked(normalizedEmail)) {
      return res.status(403).json({
        error: 'Email blocked',
        message: 'This email address has been blocked by administrators',
      });
    }

    const existingUser = get('SELECT uid FROM users WHERE lower(email) = ?', [normalizedEmail]);
    if (existingUser) {
      return res.status(409).json({
        error: 'Email already exists',
        message: 'An account with this email already exists',
      });
    }

    const userCount = get('SELECT COUNT(*) as count FROM users');
    const isFirstUser = (userCount?.count || 0) === 0;

    if (!isFirstUser && !isEmailDomainAllowed(normalizedEmail)) {
      return res.status(403).json({
        error: 'Domain not allowed',
        message: 'Your email domain is not in the list of allowed domains. Please contact the administrator.',
      });
    }

    const hashedPassword = await bcrypt.hash(String(password), 10);
    const uid = generateUserId();
    const now = toTimestamp(new Date());

    run(
      `INSERT INTO users (
        uid, email, display_name, photo_url, department, role,
        created_at, last_login, is_active, password_hash, must_change_password
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        uid,
        normalizedEmail,
        String(displayName).trim(),
        null,
        '',
        isFirstUser ? 'superAdmin' : 'user',
        now,
        now,
        1,
        hashedPassword,
        0,
      ]
    );

    const user = get('SELECT * FROM users WHERE uid = ?', [uid]);
    const session = createSession(user.uid, buildSessionMeta(req));
    const token = generateToken(user, session.sessionId);

    console.log(`✅ New user registered: user=${uid} role=${user.role}`);

    res.status(201).json({
      success: true,
      message: isFirstUser ? 'First user registered as Super Admin' : 'Registration successful',
      data: {
        token,
        sessionId: session.sessionId,
        user: formatUserResponse(user),
      },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Registration error:', safeMsg);
    res.status(500).json({
      error: 'Registration failed',
      message: safeMsg,
    });
  }
});

// POST /api/auth/login - Authenticate credentials and enforce single-session policy
router.post('/login', async (req, res) => {
  try {
    const { email, password } = req.body;
    const terminateExistingSessions = req.body.terminateExistingSessions === true;

    if (!email || !password) {
      return res.status(400).json({
        error: 'Missing credentials',
        message: 'Email and password are required',
      });
    }

    const normalizedEmail = normalizeEmail(email);
    const user = get('SELECT * FROM users WHERE lower(email) = ?', [normalizedEmail]);
    if (!user) {
      return res.status(401).json({
        error: 'Invalid credentials',
        message: 'Invalid email or password',
      });
    }

    if (!user.password_hash) {
      return res.status(401).json({
        error: 'Invalid login method',
        message: 'This account was created without a password. Please contact an administrator.',
      });
    }

    const isPasswordValid = await bcrypt.compare(String(password), user.password_hash);
    if (!isPasswordValid) {
      return res.status(401).json({
        error: 'Invalid credentials',
        message: 'Invalid email or password',
      });
    }

    if (!user.is_active) {
      return res.status(403).json({
        error: 'Account deactivated',
        message: 'Your account has been deactivated. Please contact an administrator.',
      });
    }

    if (isEmailBlocked(normalizedEmail)) {
      return res.status(403).json({
        error: 'Email blocked',
        message: 'This email address has been blocked by administrators',
      });
    }

    const activeSessions = getSessionDTOsForUser(user.uid);
    if (activeSessions.length > 0 && !terminateExistingSessions) {
      return res.status(409).json({
        success: false,
        error: 'Active session exists',
        code: 'ACTIVE_SESSION_EXISTS',
        message: 'Another active login exists. Confirm to terminate other sessions and continue.',
        data: {
          requiresSessionAction: true,
          sessions: activeSessions,
        },
      });
    }

    const now = toTimestamp(new Date());
    run('UPDATE users SET last_login = ? WHERE uid = ?', [now, user.uid]);

    const io = req.app.get('io');
    const previousSessionIds = activeSessions
      .map((s) => s.sessionId)
      .filter((sid) => sid && typeof sid === 'string');

    const session = createSession(user.uid, buildSessionMeta(req));
    revokeOtherSessions(user.uid, session.sessionId, 'single_session_enforced');

    for (const oldSessionId of previousSessionIds) {
      if (oldSessionId === session.sessionId) continue;
      forceLogoutSession(
        io,
        oldSessionId,
        'single_session_enforced',
        'Your account was logged in on another device. You have been logged out.'
      );
    }

    const token = generateToken(user, session.sessionId);
    user.last_login = now;

    console.log(`✅ User logged in: user=${user.uid} session=${session.sessionId}`);

    res.json({
      success: true,
      message: 'Login successful',
      data: {
        token,
        sessionId: session.sessionId,
        user: formatUserResponse(user),
      },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Login error:', safeMsg);
    res.status(500).json({
      error: 'Login failed',
      message: safeMsg,
    });
  }
});

// ============================================
// PROFILE MANAGEMENT ROUTES
// ============================================

// GET /api/auth/profile - Fetch current user's profile wrapped in standard envelope
router.get('/profile', authenticateToken, (req, res) => {
  try {
    const user = get('SELECT * FROM users WHERE uid = ?', [req.user.uid]);
    if (!user) {
      return res.status(404).json({
        success: false,
        error: 'User not found',
        message: 'User account not found',
      });
    }

    res.json({
      success: true,
      data: { user: formatUserResponse(user) },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Get profile error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to get profile',
      message: safeMsg,
    });
  }
});

// GET /api/auth/me - Direct profile alias retained for backward compatibility
router.get('/me', authenticateToken, (req, res) => {
  try {
    const user = get('SELECT * FROM users WHERE uid = ?', [req.user.uid]);
    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }
    res.json(formatUserResponse(user));
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Get me error:', safeMsg);
    res.status(500).json({ error: 'Failed to get user', message: safeMsg });
  }
});

// PUT /api/auth/profile - Update display name, photo URL, or department
router.put('/profile', authenticateToken, (req, res) => {
  try {
    const { displayName, photoUrl, department } = req.body;
    const updates = [];
    const params = [];

    if (displayName !== undefined) {
      const trimmed = String(displayName).trim();
      if (trimmed.length < 2) {
        return res.status(400).json({
          error: 'Invalid display name',
          message: 'Display name must be at least 2 characters long',
        });
      }
      updates.push('display_name = ?');
      params.push(trimmed);
    }

    if (photoUrl !== undefined) {
      updates.push('photo_url = ?');
      params.push(photoUrl);
    }

    if (department !== undefined) {
      updates.push('department = ?');
      params.push(department);
    }

    if (updates.length === 0) {
      return res.status(400).json({
        error: 'No fields to update',
        message: 'Please provide at least one field to update',
      });
    }

    params.push(req.user.uid);
    run(`UPDATE users SET ${updates.join(', ')} WHERE uid = ?`, params);

    const user = get('SELECT * FROM users WHERE uid = ?', [req.user.uid]);
    console.log(`✅ Profile updated: user=${req.user.uid}`);

    res.json({
      success: true,
      message: 'Profile updated successfully',
      data: { user: formatUserResponse(user) },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Update profile error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to update profile',
      message: safeMsg,
    });
  }
});

// PUT /api/auth/department - Legacy endpoint for updating department
router.put('/department', authenticateToken, (req, res) => {
  try {
    const { department } = req.body;
    if (department === undefined) {
      return res.status(400).json({
        error: 'Department is required',
        message: 'Please provide a department value',
      });
    }

    run('UPDATE users SET department = ? WHERE uid = ?', [department, req.user.uid]);
    console.log(`✅ Department updated: user=${req.user.uid}`);

    res.json({
      success: true,
      message: 'Department updated successfully',
      department,
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Update department error:', safeMsg);
    res.status(500).json({ error: 'Failed to update department', message: safeMsg });
  }
});

// ============================================
// PASSWORD MANAGEMENT
// ============================================

// PUT /api/auth/password - Change authenticated user's password
router.put('/password', authenticateToken, async (req, res) => {
  try {
    const currentPassword = req.body.current_password || req.body.currentPassword;
    const newPassword = req.body.new_password || req.body.newPassword;

    if (!currentPassword || !newPassword) {
      return res.status(400).json({
        success: false,
        error: 'Missing required fields',
        message: 'Current password and new password are required',
      });
    }

    if (String(newPassword).length < 6) {
      return res.status(400).json({
        success: false,
        error: 'Invalid password',
        message: 'New password must be at least 6 characters long',
      });
    }

    const user = get('SELECT * FROM users WHERE uid = ?', [req.user.uid]);
    if (!user) {
      return res.status(404).json({
        success: false,
        error: 'User not found',
        message: 'User account not found',
      });
    }

    if (!user.password_hash) {
      return res.status(400).json({
        success: false,
        error: 'Invalid operation',
        message: 'This account does not have a password set. Please contact an administrator.',
      });
    }

    const isPasswordValid = await bcrypt.compare(String(currentPassword), user.password_hash);
    if (!isPasswordValid) {
      return res.status(401).json({
        success: false,
        error: 'Invalid password',
        message: 'Current password is incorrect',
      });
    }

    const isSamePassword = await bcrypt.compare(String(newPassword), user.password_hash);
    if (isSamePassword) {
      return res.status(400).json({
        success: false,
        error: 'Invalid password',
        message: 'New password must be different from current password',
      });
    }

    const hashedPassword = await bcrypt.hash(String(newPassword), 10);
    run('UPDATE users SET password_hash = ?, must_change_password = 0 WHERE uid = ?', [
      hashedPassword,
      req.user.uid,
    ]);

    console.log(`✅ Password changed: user=${req.user.uid}`);
    res.json({ success: true, message: 'Password changed successfully' });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Change password error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to change password',
      message: safeMsg,
    });
  }
});

// ============================================
// NOTIFICATION SETTINGS
// ============================================

// PUT /api/auth/fcm-token - Register or clear FCM device token
router.put('/fcm-token', authenticateToken, (req, res) => {
  try {
    const fcmToken = req.body.fcmToken ?? req.body.fcm_token;
    if (fcmToken === undefined || fcmToken === null) {
      return res.status(400).json({
        success: false,
        error: 'FCM token is required',
        message: 'Please provide a valid FCM token',
      });
    }

    const now = toTimestamp(new Date());
    const normalizedToken = String(fcmToken).trim();
    const tokenValue = normalizedToken.length > 0 ? normalizedToken : null;

    run('UPDATE users SET fcm_token = ?, fcm_token_updated_at = ? WHERE uid = ?', [
      tokenValue,
      now,
      req.user.uid,
    ]);

    reloadUserReminders(req.user.uid);
    console.log(`✅ FCM token ${tokenValue ? 'updated' : 'cleared'}: user=${req.user.uid}`);

    res.json({
      success: true,
      message: tokenValue ? 'FCM token updated successfully' : 'FCM token cleared successfully',
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Update FCM token error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to update FCM token',
      message: safeMsg,
    });
  }
});

// PUT /api/auth/notification-settings - Update user notification preferences
router.put('/notification-settings', authenticateToken, (req, res) => {
  try {
    const enabled = req.body.enabled ?? req.body.notification_enabled;
    const meetingReminders = req.body.meetingReminders ?? req.body.notification_meeting_reminders;
    const announcements = req.body.announcements ?? req.body.notification_announcements;
    const reminderMinutesBefore =
      req.body.reminderMinutesBefore ?? req.body.notification_reminder_minutes;

    const updates = [];
    const params = [];

    if (enabled !== undefined) {
      updates.push('notification_enabled = ?');
      params.push(enabled ? 1 : 0);
    }
    if (meetingReminders !== undefined) {
      updates.push('notification_meeting_reminders = ?');
      params.push(meetingReminders ? 1 : 0);
    }
    if (announcements !== undefined) {
      updates.push('notification_announcements = ?');
      params.push(announcements ? 1 : 0);
    }
    if (reminderMinutesBefore !== undefined) {
      const minutesNum = Number(reminderMinutesBefore);
      if (!Number.isFinite(minutesNum) || minutesNum < 0 || minutesNum > 1440) {
        return res.status(400).json({
          error: 'Invalid reminder time',
          message: 'Reminder minutes must be between 0 and 1440 (24 hours)',
        });
      }
      updates.push('notification_reminder_minutes = ?');
      params.push(Math.floor(minutesNum));
    }

    if (updates.length === 0) {
      return res.status(400).json({
        error: 'No settings to update',
        message: 'Please provide at least one setting to update',
      });
    }

    params.push(req.user.uid);
    run(`UPDATE users SET ${updates.join(', ')} WHERE uid = ?`, params);

    const user = get('SELECT * FROM users WHERE uid = ?', [req.user.uid]);
    console.log(`✅ Notification settings updated: user=${req.user.uid}`);

    if (reminderMinutesBefore !== undefined || meetingReminders !== undefined) {
      reloadUserReminders(req.user.uid);
    }

    const notificationSettings = {
      enabled: user.notification_enabled === 1,
      meetingReminders: user.notification_meeting_reminders === 1,
      announcements: user.notification_announcements === 1,
      reminderMinutesBefore: user.notification_reminder_minutes,
    };

    res.json({
      success: true,
      message: 'Notification settings updated successfully',
      data: { notificationSettings },
      notificationSettings,
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Update notification settings error:', safeMsg);
    res.status(500).json({
      error: 'Failed to update notification settings',
      message: safeMsg,
    });
  }
});

// ============================================
// USER SEARCH
// ============================================

// GET /api/auth/users/search - Autocomplete active directory users by email or display name
router.get('/users/search', authenticateToken, (req, res) => {
  try {
    const q = String(req.query.q || '').trim();
    if (q.length < 2) {
      return res.json([]);
    }

    const searchPattern = `%${q}%`;
    const users = query(
      `SELECT uid, email, display_name, photo_url, department, role
       FROM users
       WHERE is_active = 1
         AND (email LIKE ? OR display_name LIKE ?)
       ORDER BY display_name
       LIMIT 20`,
      [searchPattern, searchPattern]
    );

    res.json(
      users.map((u) => ({
        uid: u.uid,
        email: u.email,
        displayName: u.display_name,
        photoUrl: u.photo_url,
        department: u.department,
        role: u.role,
      }))
    );
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Search users error:', safeMsg);
    res.status(500).json({ error: 'Failed to search users', message: safeMsg });
  }
});

// ============================================
// SESSION MANAGEMENT & LOGOUT
// ============================================

// POST /api/auth/logout - Revoke current session and clear FCM token
router.post('/logout', authenticateToken, (req, res) => {
  try {
    run('UPDATE users SET fcm_token = NULL WHERE uid = ?', [req.user.uid]);
    if (req.user.sessionId) {
      revokeSession(req.user.sessionId, 'logout');
    }

    console.log(`✅ User logged out: user=${req.user.uid}`);
    res.json({ success: true, message: 'Logged out successfully' });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Logout error:', safeMsg);
    res.status(500).json({ error: 'Logout failed', message: safeMsg });
  }
});

// GET /api/auth/sessions - List active and historical sessions for current user
router.get('/sessions', authenticateToken, (req, res) => {
  try {
    const sessions = listSessionsForUser(req.user.uid);
    res.json({
      success: true,
      data: {
        sessions,
        currentSessionId: req.user.sessionId || null,
      },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('List sessions error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to fetch sessions',
      message: safeMsg,
    });
  }
});

// DELETE /api/auth/sessions/:sessionId - Revoke a specific session (supports remote device logout)
router.delete('/sessions/:sessionId', authenticateToken, (req, res) => {
  try {
    const io = req.app.get('io');
    const targetSessionId = req.params.sessionId;
    const ownedSession = get(
      'SELECT session_id FROM user_sessions WHERE session_id = ? AND user_id = ?',
      [targetSessionId, req.user.uid]
    );

    if (!ownedSession) {
      return res.status(404).json({
        success: false,
        error: 'Session not found',
        message: 'No session found for current user',
      });
    }

    revokeSession(targetSessionId, 'revoked_by_user');
    forceLogoutSession(
      io,
      targetSessionId,
      'revoked_by_user',
      'This session was revoked from your account sessions list.'
    );

    const isCurrent = req.user.sessionId === targetSessionId;
    if (isCurrent) {
      run('UPDATE users SET fcm_token = NULL WHERE uid = ?', [req.user.uid]);
    }

    res.json({
      success: true,
      message: isCurrent ? 'Current session logged out' : 'Session revoked successfully',
      data: { sessionId: targetSessionId, isCurrent },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Revoke session error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to revoke session',
      message: safeMsg,
    });
  }
});

// ============================================
// ADMIN USER MANAGEMENT
// ============================================

// POST /api/auth/admin/create-user - Provision a user with temporary password (admin+)
router.post('/admin/create-user', authenticateToken, requireAdmin, async (req, res) => {
  try {
    const { email, display_name, default_password, department, phone, role } = req.body;

    if (!email || !display_name || !default_password) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'Email, display name, and default password are required',
      });
    }

    const normalizedEmail = normalizeEmail(email);
    if (!isValidEmail(normalizedEmail)) {
      return res.status(400).json({
        error: 'Invalid email',
        message: 'Please provide a valid email address',
      });
    }

    if (String(default_password).length < 6) {
      return res.status(400).json({
        error: 'Invalid password',
        message: 'Password must be at least 6 characters long',
      });
    }

    const existingUser = get('SELECT uid FROM users WHERE lower(email) = ?', [normalizedEmail]);
    if (existingUser) {
      return res.status(409).json({
        error: 'Email already exists',
        message: 'An account with this email already exists',
      });
    }

    const userRole = role && ['user', 'admin', 'superAdmin'].includes(role) ? role : 'user';
    if (userRole === 'superAdmin' && req.user.role !== 'superAdmin') {
      return res.status(403).json({
        error: 'Permission denied',
        message: 'Only super admin can create super admin accounts',
      });
    }

    const hashedPassword = await bcrypt.hash(String(default_password), 10);
    const uid = generateUserId();
    const now = toTimestamp(new Date());

    run(
      `INSERT INTO users (
        uid, email, display_name, photo_url, department, phone, role,
        created_at, last_login, is_active, password_hash, must_change_password
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        uid,
        normalizedEmail,
        String(display_name).trim(),
        null,
        department || '',
        phone ? String(phone).trim() : '',
        userRole,
        now,
        now,
        1,
        hashedPassword,
        1,
      ]
    );

    const user = get('SELECT * FROM users WHERE uid = ?', [uid]);
    console.log(`✅ User created by admin=${req.user.uid}: user=${uid} role=${userRole}`);

    res.status(201).json({
      success: true,
      message: 'User created successfully',
      data: formatUserResponse(user),
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Create user error:', safeMsg);
    res.status(500).json({ error: 'Failed to create user', message: safeMsg });
  }
});

// POST /api/auth/admin/reset-password - Reset password and revoke all active sessions (admin+)
router.post('/admin/reset-password', authenticateToken, requireAdmin, async (req, res) => {
  try {
    const { user_id, new_password } = req.body;
    if (!user_id || !new_password) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'User ID and new password are required',
      });
    }

    if (String(new_password).length < 6) {
      return res.status(400).json({
        error: 'Invalid password',
        message: 'New password must be at least 6 characters long',
      });
    }

    const user = get('SELECT * FROM users WHERE uid = ?', [user_id]);
    if (!user) {
      return res.status(404).json({
        error: 'User not found',
        message: 'User account not found',
      });
    }

    if (user.role === 'superAdmin' && req.user.role !== 'superAdmin') {
      return res.status(403).json({
        error: 'Permission denied',
        message: 'Only super admin can reset super admin passwords',
      });
    }

    const hashedPassword = await bcrypt.hash(String(new_password), 10);
    const activeSessions = getSessionDTOsForUser(user_id);

    run('UPDATE users SET password_hash = ?, must_change_password = 1 WHERE uid = ?', [
      hashedPassword,
      user_id,
    ]);

    const io = req.app.get('io');
    for (const session of activeSessions) {
      revokeSession(session.sessionId, 'password_changed_by_admin');
      forceLogoutSession(
        io,
        session.sessionId,
        'password_changed_by_admin',
        'Password has been changed by admin.'
      );
    }

    console.log(`✅ Password reset by admin=${req.user.uid} for user=${user_id}`);
    res.json({ success: true, message: 'Password reset successfully' });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Reset password error:', safeMsg);
    res.status(500).json({ error: 'Failed to reset password', message: safeMsg });
  }
});

module.exports = router;
