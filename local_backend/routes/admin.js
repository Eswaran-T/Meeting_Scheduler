const express = require('express');
const router = express.Router();
const { query, get, run, toTimestamp, parseJSON, stringifyJSON } = require('../database/db');
const { getConfig } = require('../config/env');
const { authenticateToken, requireAdmin, requireSuperAdmin } = require('../middleware/auth');
const {
  normalizeEmail,
  isValidEmail,
  isValidDomain,
  parseBoundedInt,
  getSafeErrorMessage,
} = require('../utils/helpers');

function logActivity(userId, userEmail, action, targetType, targetId, description, oldValue = null, newValue = null) {
  const now = toTimestamp(new Date());

  run(
    `INSERT INTO activity_logs (
      user_id, user_email, action, target_type, target_id,
      description, old_value, new_value, timestamp
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      userId,
      userEmail,
      action,
      targetType,
      targetId || null,
      description,
      oldValue ? stringifyJSON(oldValue) : null,
      newValue ? stringifyJSON(newValue) : null,
      now,
    ]
  );
}

function formatSettingsResponse(settings, includeAnnouncement = false) {
  const payload = {
    organizationName: settings.organization_name,
    allowedDomains: parseJSON(settings.allowed_domains, []),
    requireApproval: settings.require_approval === 1,
    maxMeetingDuration: settings.max_meeting_duration,
    advanceBookingDays: settings.advance_booking_days,
    allowRecurringMeetings: settings.allow_recurring_meetings === 1,
    blockedEmails: parseJSON(settings.blocked_emails, []),
    workingHours: parseJSON(settings.working_hours, { start: '08:00', end: '20:00' }),
  };

  if (includeAnnouncement) {
    payload.announcementMessage = settings.announcement_message;
    payload.announcementExpiry = settings.announcement_expiry;
  }

  return payload;
}

// ============ USER MANAGEMENT ============

router.get('/users', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { role, isActive, search } = req.query;

    let sql = 'SELECT uid, email, display_name, photo_url, department, phone, role, is_active, created_at, last_login FROM users WHERE 1=1';
    const params = [];

    if (role) {
      sql += ' AND role = ?';
      params.push(role);
    }
    if (isActive !== undefined) {
      sql += ' AND is_active = ?';
      params.push(isActive === 'true' ? 1 : 0);
    }
    if (search) {
      sql += ' AND (email LIKE ? OR display_name LIKE ?)';
      params.push(`%${search}%`, `%${search}%`);
    }

    sql += ' ORDER BY created_at DESC';
    const users = query(sql, params);

    res.json(
      users.map((u) => ({
        uid: u.uid,
        email: u.email,
        displayName: u.display_name,
        photoUrl: u.photo_url,
        department: u.department,
        phone: u.phone,
        role: u.role,
        isActive: u.is_active === 1,
        createdAt: u.created_at,
        lastLogin: u.last_login,
      }))
    );
  } catch (error) {
    console.error('Error listing admin users:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to list users' });
  }
});

router.patch('/users/:uid/role', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { role } = req.body;
    if (!role || !['user', 'admin', 'superAdmin'].includes(role)) {
      return res.status(400).json({ error: 'Invalid role' });
    }
    if (role === 'superAdmin' && req.user.role !== 'superAdmin') {
      return res.status(403).json({ error: 'Only super admin can assign super admin role' });
    }

    const user = get('SELECT uid, email, role FROM users WHERE uid = ?', [req.params.uid]);
    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }

    const oldRole = user.role;
    run('UPDATE users SET role = ? WHERE uid = ?', [role, req.params.uid]);

    logActivity(
      req.user.uid,
      req.user.email,
      'user_role_changed',
      'user',
      req.params.uid,
      `Changed role from ${oldRole} to ${role} for ${user.email}`,
      { role: oldRole },
      { role }
    );

    res.json({ message: 'User role updated successfully', role });
  } catch (error) {
    console.error('Error updating user role:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update user role' });
  }
});

router.patch('/users/:uid/status', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { isActive } = req.body;
    if (isActive === undefined) {
      return res.status(400).json({ error: 'isActive is required' });
    }

    const user = get('SELECT uid, email, role FROM users WHERE uid = ?', [req.params.uid]);
    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }
    if (user.role === 'superAdmin' && req.user.role !== 'superAdmin') {
      return res.status(403).json({ error: 'Only super admin can deactivate super admin accounts' });
    }

    run('UPDATE users SET is_active = ? WHERE uid = ?', [isActive ? 1 : 0, req.params.uid]);

    logActivity(
      req.user.uid,
      req.user.email,
      isActive ? 'user_activated' : 'user_deactivated',
      'user',
      req.params.uid,
      `${isActive ? 'Activated' : 'Deactivated'} account for ${user.email}`
    );

    res.json({ message: `User ${isActive ? 'activated' : 'deactivated'} successfully`, isActive });
  } catch (error) {
    console.error('Error updating user status:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update user status' });
  }
});

router.patch('/users/:uid/department', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { department } = req.body;
    if (department === undefined) {
      return res.status(400).json({ error: 'Department is required' });
    }

    const user = get('SELECT uid FROM users WHERE uid = ?', [req.params.uid]);
    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }

    run('UPDATE users SET department = ? WHERE uid = ?', [department, req.params.uid]);
    res.json({ message: 'Department updated successfully', department });
  } catch (error) {
    console.error('Error updating user department:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update department' });
  }
});

router.patch('/users/:uid', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { email, displayName, department, phone } = req.body;

    const user = get('SELECT * FROM users WHERE uid = ?', [req.params.uid]);
    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }

    const isSuperAdmin = req.user.role === 'superAdmin';
    if (!isSuperAdmin && user.role !== 'user') {
      return res.status(403).json({ error: 'You can only edit regular users' });
    }

    const updates = [];
    const values = [];
    const oldValue = {};
    const newValue = {};

    if (email !== undefined) {
      const normalizedEmail = normalizeEmail(email);
      if (!isValidEmail(normalizedEmail)) {
        return res.status(400).json({ error: 'Invalid email format' });
      }

      const existing = get('SELECT uid FROM users WHERE lower(email) = ? AND uid != ?', [
        normalizedEmail,
        req.params.uid,
      ]);
      if (existing) {
        return res.status(409).json({ error: 'Email already in use' });
      }

      updates.push('email = ?');
      values.push(normalizedEmail);
      oldValue.email = user.email;
      newValue.email = normalizedEmail;
    }

    if (displayName !== undefined) {
      const normalizedName = String(displayName).trim();
      if (normalizedName.length < 2) {
        return res.status(400).json({ error: 'Display name must be at least 2 characters' });
      }
      updates.push('display_name = ?');
      values.push(normalizedName);
      oldValue.displayName = user.display_name;
      newValue.displayName = normalizedName;
    }

    if (department !== undefined) {
      const normalizedDepartment = String(department).trim();
      updates.push('department = ?');
      values.push(normalizedDepartment);
      oldValue.department = user.department;
      newValue.department = normalizedDepartment;
    }

    if (phone !== undefined) {
      const normalizedPhone = String(phone).trim();
      updates.push('phone = ?');
      values.push(normalizedPhone);
      oldValue.phone = user.phone || '';
      newValue.phone = normalizedPhone;
    }

    if (updates.length === 0) {
      return res.status(400).json({ error: 'No fields provided to update' });
    }

    values.push(req.params.uid);
    run(`UPDATE users SET ${updates.join(', ')} WHERE uid = ?`, values);

    const updatedUser = get('SELECT * FROM users WHERE uid = ?', [req.params.uid]);

    logActivity(
      req.user.uid,
      req.user.email,
      'user_profile_updated',
      'user',
      req.params.uid,
      `Updated profile details for ${updatedUser.email}`,
      oldValue,
      newValue
    );

    res.json({
      message: 'User details updated successfully',
      user: {
        uid: updatedUser.uid,
        email: updatedUser.email,
        displayName: updatedUser.display_name,
        photoUrl: updatedUser.photo_url,
        department: updatedUser.department,
        phone: updatedUser.phone,
        role: updatedUser.role,
        isActive: updatedUser.is_active === 1,
        createdAt: updatedUser.created_at,
        lastLogin: updatedUser.last_login,
      },
    });
  } catch (error) {
    console.error('Error editing user details:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update user details' });
  }
});

// ============ ANALYTICS ============

router.get('/analytics/users', authenticateToken, requireAdmin, (req, res) => {
  try {
    const totalUsers = get('SELECT COUNT(*) as count FROM users');
    const activeUsers = get('SELECT COUNT(*) as count FROM users WHERE is_active = 1');
    const adminUsers = get('SELECT COUNT(*) as count FROM users WHERE role IN ("admin", "superAdmin")');
    const usersByRole = query('SELECT role, COUNT(*) as count FROM users GROUP BY role');
    const recentUsers = query('SELECT uid, email, display_name, created_at FROM users ORDER BY created_at DESC LIMIT 10');

    res.json({
      total: totalUsers?.count || 0,
      active: activeUsers?.count || 0,
      admins: adminUsers?.count || 0,
      byRole: usersByRole.reduce((acc, r) => { acc[r.role] = r.count; return acc; }, {}),
      recent: recentUsers.map((u) => ({
        uid: u.uid,
        email: u.email,
        displayName: u.display_name,
        createdAt: u.created_at,
      })),
    });
  } catch (error) {
    console.error('Error computing user analytics:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to compute user analytics' });
  }
});

router.get('/analytics/meetings', authenticateToken, requireAdmin, (req, res) => {
  try {
    const totalMeetings = get('SELECT COUNT(*) as count FROM meetings');
    const upcomingMeetings = get('SELECT COUNT(*) as count FROM meetings WHERE status = "scheduled" AND start_time > ?', [
      toTimestamp(new Date()),
    ]);
    const completedMeetings = get('SELECT COUNT(*) as count FROM meetings WHERE status = "completed"');
    const cancelledMeetings = get('SELECT COUNT(*) as count FROM meetings WHERE status = "cancelled"');
    const meetingsByStatus = query('SELECT status, COUNT(*) as count FROM meetings GROUP BY status');
    const meetingsByPriority = query('SELECT priority, COUNT(*) as count FROM meetings GROUP BY priority');

    const nowDate = new Date();
    const meetingsThisMonth = get(
      'SELECT COUNT(*) as count FROM meetings WHERE start_time >= ? AND start_time < ?',
      [
        toTimestamp(new Date(nowDate.getFullYear(), nowDate.getMonth(), 1)),
        toTimestamp(new Date(nowDate.getFullYear(), nowDate.getMonth() + 1, 1)),
      ]
    );

    res.json({
      total: totalMeetings?.count || 0,
      upcoming: upcomingMeetings?.count || 0,
      completed: completedMeetings?.count || 0,
      cancelled: cancelledMeetings?.count || 0,
      thisMonth: meetingsThisMonth?.count || 0,
      byStatus: meetingsByStatus.reduce((acc, m) => { acc[m.status] = m.count; return acc; }, {}),
      byPriority: meetingsByPriority.reduce((acc, m) => { acc[m.priority] = m.count; return acc; }, {}),
    });
  } catch (error) {
    console.error('Error computing meeting analytics:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to compute meeting analytics' });
  }
});

router.get('/analytics/rooms', authenticateToken, requireAdmin, (req, res) => {
  try {
    const totalRooms = get('SELECT COUNT(*) as count FROM rooms');
    const activeRooms = get('SELECT COUNT(*) as count FROM rooms WHERE is_active = 1');
    const roomsByBuilding = query('SELECT building, COUNT(*) as count FROM rooms WHERE is_active = 1 GROUP BY building');
    const roomUtilization = query(
      `SELECT r.id, r.name, r.building, COUNT(m.id) as meeting_count
       FROM rooms r
       LEFT JOIN meetings m ON r.id = m.room_id AND m.status IN ('scheduled', 'completed')
       WHERE r.is_active = 1
       GROUP BY r.id
       ORDER BY meeting_count DESC
       LIMIT 10`
    );

    res.json({
      total: totalRooms?.count || 0,
      active: activeRooms?.count || 0,
      byBuilding: roomsByBuilding.reduce((acc, r) => { acc[r.building] = r.count; return acc; }, {}),
      topUtilized: roomUtilization.map((r) => ({
        id: r.id,
        name: r.name,
        building: r.building,
        meetingCount: r.meeting_count,
      })),
    });
  } catch (error) {
    console.error('Error computing room analytics:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to compute room analytics' });
  }
});

// ============ ACTIVITY LOGS ============

router.get('/logs', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { action, userId } = req.query;
    const limit = parseBoundedInt(req.query.limit, 50, 1, 500);
    const offset = parseBoundedInt(req.query.offset, 0, 0, 100000);

    let sql = 'SELECT * FROM activity_logs WHERE 1=1';
    const params = [];

    if (action) {
      sql += ' AND action = ?';
      params.push(action);
    }
    if (userId) {
      sql += ' AND user_id = ?';
      params.push(userId);
    }

    sql += ' ORDER BY timestamp DESC LIMIT ? OFFSET ?';
    params.push(limit, offset);

    const logs = query(sql, params);
    res.json(
      logs.map((log) => ({
        id: log.id,
        userId: log.user_id,
        userEmail: log.user_email,
        action: log.action,
        targetType: log.target_type,
        targetId: log.target_id,
        description: log.description,
        oldValue: parseJSON(log.old_value),
        newValue: parseJSON(log.new_value),
        timestamp: log.timestamp,
      }))
    );
  } catch (error) {
    console.error('Error fetching activity logs:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch activity logs' });
  }
});

// ============ SYSTEM SETTINGS ============

router.get('/settings', authenticateToken, requireAdmin, (req, res) => {
  try {
    const settings = get('SELECT * FROM system_settings WHERE id = 1');
    if (!settings) {
      return res.status(404).json({ error: 'System settings not found' });
    }
    res.json(formatSettingsResponse(settings, true));
  } catch (error) {
    console.error('Error fetching system settings:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch system settings' });
  }
});

router.put('/settings', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const {
      organizationName,
      allowedDomains,
      requireApproval,
      maxMeetingDuration,
      advanceBookingDays,
      allowRecurringMeetings,
      workingHours,
    } = req.body;

    const updates = [];
    const params = [];

    if (organizationName !== undefined) { updates.push('organization_name = ?'); params.push(organizationName); }
    if (allowedDomains !== undefined) { updates.push('allowed_domains = ?'); params.push(stringifyJSON(allowedDomains)); }
    if (requireApproval !== undefined) { updates.push('require_approval = ?'); params.push(requireApproval ? 1 : 0); }
    if (maxMeetingDuration !== undefined) { updates.push('max_meeting_duration = ?'); params.push(maxMeetingDuration); }
    if (advanceBookingDays !== undefined) { updates.push('advance_booking_days = ?'); params.push(advanceBookingDays); }
    if (allowRecurringMeetings !== undefined) { updates.push('allow_recurring_meetings = ?'); params.push(allowRecurringMeetings ? 1 : 0); }
    if (workingHours !== undefined) { updates.push('working_hours = ?'); params.push(stringifyJSON(workingHours)); }

    if (updates.length === 0) {
      return res.status(400).json({ error: 'No settings to update' });
    }

    params.push(1);
    run(`UPDATE system_settings SET ${updates.join(', ')} WHERE id = ?`, params);

    logActivity(req.user.uid, req.user.email, 'settings_updated', 'setting', null, 'Updated system settings');

    const settings = get('SELECT * FROM system_settings WHERE id = 1');
    res.json(formatSettingsResponse(settings, false));
  } catch (error) {
    console.error('Error updating system settings:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update system settings' });
  }
});

router.post('/settings/domains/add', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const normalizedDomain = String(req.body.domain || '').trim().toLowerCase();
    if (!normalizedDomain || !isValidDomain(normalizedDomain)) {
      return res.status(400).json({ error: 'Invalid domain format' });
    }

    const settings = get('SELECT allowed_domains FROM system_settings WHERE id = 1');
    const allowedDomains = parseJSON(settings?.allowed_domains, []);

    if (allowedDomains.some((d) => String(d).toLowerCase() === normalizedDomain)) {
      return res.status(400).json({ error: 'Domain already in allowed list' });
    }

    allowedDomains.push(normalizedDomain);
    run('UPDATE system_settings SET allowed_domains = ? WHERE id = 1', [stringifyJSON(allowedDomains)]);

    logActivity(req.user.uid, req.user.email, 'domain_added', 'setting', null, `Added allowed domain: ${normalizedDomain}`);
    res.json({ message: 'Domain added successfully', allowedDomains });
  } catch (error) {
    console.error('Error adding allowed domain:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to add allowed domain' });
  }
});

router.delete('/settings/domains/:domain', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const normalizedDomain = String(req.params.domain || '').trim().toLowerCase();
    const settings = get('SELECT allowed_domains FROM system_settings WHERE id = 1');
    const allowedDomains = parseJSON(settings?.allowed_domains, []);

    const index = allowedDomains.findIndex((d) => String(d).toLowerCase() === normalizedDomain);
    if (index === -1) {
      return res.status(404).json({ error: 'Domain not found in allowed list' });
    }

    allowedDomains.splice(index, 1);
    run('UPDATE system_settings SET allowed_domains = ? WHERE id = 1', [stringifyJSON(allowedDomains)]);

    logActivity(req.user.uid, req.user.email, 'domain_removed', 'setting', null, `Removed allowed domain: ${normalizedDomain}`);
    res.json({ message: 'Domain removed successfully', allowedDomains });
  } catch (error) {
    console.error('Error removing allowed domain:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to remove allowed domain' });
  }
});

// ============ ANNOUNCEMENTS ============

router.post('/settings/announcement', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { message, expiryDate } = req.body;
    if (!message) {
      return res.status(400).json({ error: 'Message is required' });
    }

    const expiry = expiryDate ? toTimestamp(new Date(expiryDate)) : null;
    if (expiryDate && Number.isNaN(expiry)) {
      return res.status(400).json({ error: 'Invalid expiryDate' });
    }

    run('UPDATE system_settings SET announcement_message = ?, announcement_expiry = ? WHERE id = 1', [
      message,
      expiry,
    ]);

    logActivity(
      req.user.uid,
      req.user.email,
      'announcement_sent',
      'setting',
      null,
      `Sent announcement: ${String(message).substring(0, 50)}...`
    );

    res.json({ message: 'Announcement created successfully' });
  } catch (error) {
    console.error('Error creating announcement:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to create announcement' });
  }
});

router.delete('/settings/announcement', authenticateToken, requireAdmin, (req, res) => {
  try {
    run('UPDATE system_settings SET announcement_message = NULL, announcement_expiry = NULL WHERE id = 1');
    logActivity(req.user.uid, req.user.email, 'announcement_cleared', 'setting', null, 'Cleared announcement');
    res.json({ message: 'Announcement cleared successfully' });
  } catch (error) {
    console.error('Error clearing announcement:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to clear announcement' });
  }
});

// ============ EMAIL BLOCKING ============

router.post('/settings/block-email', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const normalized = normalizeEmail(req.body.email);
    if (!normalized || !isValidEmail(normalized)) {
      return res.status(400).json({ error: 'Valid email is required' });
    }

    const settings = get('SELECT blocked_emails FROM system_settings WHERE id = 1');
    const blockedEmails = parseJSON(settings?.blocked_emails, []);

    if (blockedEmails.some((e) => normalizeEmail(e) === normalized)) {
      return res.status(400).json({ error: 'Email already blocked' });
    }

    blockedEmails.push(normalized);
    run('UPDATE system_settings SET blocked_emails = ? WHERE id = 1', [stringifyJSON(blockedEmails)]);

    logActivity(req.user.uid, req.user.email, 'email_blocked', 'setting', null, `Blocked email: ${normalized}`);
    res.json({ message: 'Email blocked successfully', blockedEmails });
  } catch (error) {
    console.error('Error blocking email:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to block email' });
  }
});

router.delete('/settings/unblock-email/:email', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const email = normalizeEmail(decodeURIComponent(req.params.email));
    const settings = get('SELECT blocked_emails FROM system_settings WHERE id = 1');
    const blockedEmails = parseJSON(settings?.blocked_emails, []);

    if (!blockedEmails.some((e) => normalizeEmail(e) === email)) {
      return res.status(404).json({ error: 'Email not in blocked list' });
    }

    const updated = blockedEmails.filter((e) => normalizeEmail(e) !== email);
    run('UPDATE system_settings SET blocked_emails = ? WHERE id = 1', [stringifyJSON(updated)]);

    logActivity(req.user.uid, req.user.email, 'email_unblocked', 'setting', null, `Unblocked email: ${email}`);
    res.json({ message: 'Email unblocked successfully', blockedEmails: updated });
  } catch (error) {
    console.error('Error unblocking email:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to unblock email' });
  }
});

// ============ REPORTS ============

router.get('/reports/meetings', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const { startDate, endDate, type } = req.query;
    if (!startDate || !endDate) {
      return res.status(400).json({ error: 'Start date and end date are required' });
    }

    const startTimestamp = toTimestamp(new Date(startDate));
    const endTimestamp = toTimestamp(new Date(endDate));
    if (!Number.isFinite(startTimestamp) || !Number.isFinite(endTimestamp)) {
      return res.status(400).json({ error: 'Invalid startDate or endDate' });
    }

    let sql = `
      SELECT
        m.id, m.title, m.description, m.start_time, m.end_time,
        m.status, m.priority, m.organizer_id, m.organizer_email,
        m.room_id, m.room_name, m.participant_emails, m.created_at,
        m.agenda, m.notes,
        u.display_name as organizer_name,
        r.name as room_display_name, r.building, r.floor
      FROM meetings m
      LEFT JOIN users u ON m.organizer_id = u.uid
      LEFT JOIN rooms r ON m.room_id = r.id
      WHERE m.start_time >= ? AND m.start_time <= ?
    `;
    const params = [startTimestamp, endTimestamp];

    if (type && type !== 'all') {
      sql += ' AND m.status = ?';
      params.push(type);
    }

    sql += ' ORDER BY m.start_time DESC';
    const meetings = query(sql, params);

    const csvHeader = [
      'ID', 'Title', 'Description', 'Start Time', 'End Time', 'Status',
      'Priority', 'Organizer Name', 'Organizer Email', 'Room Name',
      'Building', 'Floor', 'Participants', 'Agenda', 'Notes', 'Created At',
    ].join(',');

    const escapeCSV = (value) => {
      if (value === null || value === undefined) return '';
      const str = String(value);
      if (str.includes(',') || str.includes('"') || str.includes('\n')) {
        return `"${str.replace(/"/g, '""')}"`;
      }
      return str;
    };

    const csvRows = meetings.map((meeting) => {
      const startTime = new Date(meeting.start_time * 1000).toISOString();
      const endTime = new Date(meeting.end_time * 1000).toISOString();
      const createdAt = new Date(meeting.created_at * 1000).toISOString();
      const participantsList = parseJSON(meeting.participant_emails, []);
      const participants = Array.isArray(participantsList) ? participantsList.join('; ') : '';
      const roomName = meeting.room_display_name || meeting.room_name || '';

      return [
        escapeCSV(meeting.id),
        escapeCSV(meeting.title),
        escapeCSV(meeting.description || ''),
        escapeCSV(startTime),
        escapeCSV(endTime),
        escapeCSV(meeting.status),
        escapeCSV(meeting.priority),
        escapeCSV(meeting.organizer_name || ''),
        escapeCSV(meeting.organizer_email),
        escapeCSV(roomName),
        escapeCSV(meeting.building || ''),
        escapeCSV(meeting.floor || ''),
        escapeCSV(participants),
        escapeCSV(meeting.agenda || ''),
        escapeCSV(meeting.notes || ''),
        escapeCSV(createdAt),
      ].join(',');
    });

    const csv = [csvHeader, ...csvRows].join('\n');
    const filename = `meeting_report_${new Date().toISOString().split('T')[0]}.csv`;
    res.setHeader('Content-Type', 'text/csv');
    res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);

    logActivity(
      req.user.uid,
      req.user.email,
      'report_downloaded',
      'report',
      null,
      `Downloaded meeting report: ${type || 'all'} from ${startDate} to ${endDate}`,
      null,
      { type, startDate, endDate, count: meetings.length }
    );

    res.send(csv);
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Error generating report:', safeMsg);
    res.status(500).json({ error: 'Failed to generate report', details: safeMsg });
  }
});

router.get('/reminder-dead-letters', authenticateToken, requireAdmin, (req, res) => {
  try {
    const onlyOpen = String(req.query.onlyOpen || 'true') === 'true';
    const limit = parseBoundedInt(req.query.limit, 100, 1, 500);

    const rows = query(
      `SELECT * FROM reminder_dead_letters
       ${onlyOpen ? 'WHERE resolved = 0' : ''}
       ORDER BY failed_at DESC
       LIMIT ?`,
      [limit]
    );

    res.json({ success: true, data: { deadLetters: rows } });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Get reminder dead letters error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to fetch reminder dead letters',
      message: safeMsg,
    });
  }
});

router.patch('/reminder-dead-letters/:id/resolve', authenticateToken, requireAdmin, (req, res) => {
  try {
    const now = toTimestamp(new Date());
    run(
      `UPDATE reminder_dead_letters
       SET resolved = 1, resolved_at = ?
       WHERE id = ?`,
      [now, req.params.id]
    );

    res.json({ success: true, message: 'Dead-letter entry marked as resolved' });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Resolve dead letter error:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to resolve dead-letter entry',
      message: safeMsg,
    });
  }
});

// ============================================
// EXCHANGE & REMINDER MONITORING
// ============================================

router.get('/exchange-status', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const { getConnectionStatus } = require('../services/exchange-imap-listener');
    const connectionStatus = getConnectionStatus();
    const todayStart = toTimestamp(new Date(new Date().setHours(0, 0, 0, 0)));

    const totalProcessed = get('SELECT COUNT(*) as count FROM exchange_email_queue')?.count || 0;
    const processedToday =
      get('SELECT COUNT(*) as count FROM exchange_email_queue WHERE processed_at > ?', [todayStart])?.count || 0;
    const errorCount = get('SELECT COUNT(*) as count FROM exchange_email_queue WHERE success = 0')?.count || 0;
    const lastProcessed = get(
      'SELECT processed_at FROM exchange_email_queue WHERE processed_at IS NOT NULL ORDER BY processed_at DESC LIMIT 1'
    )?.processed_at;

    res.json({
      imap_connected: connectionStatus.connected,
      imap_state: connectionStatus.state,
      sync_enabled: getConfig().exchange.syncEnabled,
      queue_stats: {
        total_processed: totalProcessed,
        processed_today: processedToday,
        error_count: errorCount,
        last_processed: lastProcessed,
      },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Error getting Exchange status:', safeMsg);
    res.status(500).json({ error: 'Failed to get Exchange status', details: safeMsg });
  }
});

router.get('/exchange-logs', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const limit = parseBoundedInt(req.query.limit, 50, 1, 500);
    const logs = query(
      `SELECT id, message_id, received_at, processed_at, from_email, subject, success, error
       FROM exchange_email_queue
       ORDER BY received_at DESC
       LIMIT ?`,
      [limit]
    );

    res.json({ logs });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Error getting Exchange logs:', safeMsg);
    res.status(500).json({ error: 'Failed to get Exchange logs', details: safeMsg });
  }
});

router.get('/reminder-stats', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const { getReminderStats } = require('../services/dynamicReminderScheduler');
    res.json(getReminderStats());
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Error getting reminder stats:', safeMsg);
    res.status(500).json({ error: 'Failed to get reminder stats', details: safeMsg });
  }
});

router.get('/notification-delivery-stats', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const days = parseBoundedInt(req.query.days, 7, 1, 30);
    const nowTs = toTimestamp(new Date());
    const sinceTs = nowTs - (days * 24 * 60 * 60);

    const totalNotifications =
      get('SELECT COUNT(*) as count FROM notifications WHERE created_at >= ?', [sinceTs])?.count || 0;
    const withTransportId =
      get('SELECT COUNT(*) as count FROM notifications WHERE created_at >= ? AND transport_message_id IS NOT NULL', [
        sinceTs,
      ])?.count || 0;
    const delivered =
      get('SELECT COUNT(*) as count FROM notifications WHERE created_at >= ? AND delivered_at IS NOT NULL', [
        sinceTs,
      ])?.count || 0;
    const opened =
      get('SELECT COUNT(*) as count FROM notifications WHERE created_at >= ? AND opened_at IS NOT NULL', [
        sinceTs,
      ])?.count || 0;
    const receiptEvents =
      get('SELECT COUNT(*) as count FROM notification_receipts WHERE created_at >= ?', [sinceTs])?.count || 0;

    const p50Delivery =
      get(
        `SELECT CAST(AVG(delta) AS INTEGER) as seconds
         FROM (
           SELECT (delivered_at - created_at) as delta
           FROM notifications
           WHERE created_at >= ?
             AND delivered_at IS NOT NULL
             AND delivered_at >= created_at
           ORDER BY delta
           LIMIT (
             SELECT CASE
               WHEN COUNT(*) = 0 THEN 0
               ELSE (COUNT(*) + 1) / 2
             END
             FROM notifications
             WHERE created_at >= ?
               AND delivered_at IS NOT NULL
               AND delivered_at >= created_at
           )
         )`,
        [sinceTs, sinceTs]
      )?.seconds || null;

    const sourceBreakdown = query(
      `SELECT source, status, COUNT(*) as count
       FROM notification_receipts
       WHERE created_at >= ?
       GROUP BY source, status
       ORDER BY count DESC`,
      [sinceTs]
    );

    const deliveryRate = totalNotifications > 0 ? Number(((delivered / totalNotifications) * 100).toFixed(2)) : 0;
    const openRate = totalNotifications > 0 ? Number(((opened / totalNotifications) * 100).toFixed(2)) : 0;

    res.json({
      success: true,
      data: {
        windowDays: days,
        totalNotifications,
        withTransportId,
        delivered,
        opened,
        deliveryRate,
        openRate,
        receiptEvents,
        deliveryLatencyP50Seconds: p50Delivery,
        sourceBreakdown,
      },
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Error getting notification delivery stats:', safeMsg);
    res.status(500).json({
      success: false,
      error: 'Failed to get notification delivery stats',
      message: safeMsg,
    });
  }
});

router.post('/exchange-retry-errors', authenticateToken, requireSuperAdmin, (req, res) => {
  try {
    const errorEmails = query('SELECT id, message_id FROM exchange_email_queue WHERE success = 0');
    run('UPDATE exchange_email_queue SET success = 1, error = NULL WHERE success = 0');

    logActivity(
      req.user.uid,
      req.user.email,
      'retry_exchange_errors',
      'exchange',
      null,
      `Retried ${errorEmails.length} failed Exchange emails`,
      null,
      { count: errorEmails.length }
    );

    res.json({
      success: true,
      message: `Marked ${errorEmails.length} emails for retry`,
      count: errorEmails.length,
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Error retrying Exchange errors:', safeMsg);
    res.status(500).json({ error: 'Failed to retry errors', details: safeMsg });
  }
});

router.post('/mailbox-cleanup', authenticateToken, requireSuperAdmin, async (req, res) => {
  try {
    const { cleanupMailbox, cleanupDatabase } = require('../services/exchange-mailbox-cleanup');

    const emailResult = await cleanupMailbox();
    const dbResult = cleanupDatabase();

    logActivity(
      req.user.uid,
      req.user.email,
      'manual_mailbox_cleanup',
      'exchange',
      null,
      `Deleted ${emailResult.deleted} emails, ${dbResult.deleted} DB entries`,
      null,
      { emailsDeleted: emailResult.deleted, dbEntriesDeleted: dbResult.deleted }
    );

    res.json({
      success: true,
      emailsDeleted: emailResult.deleted,
      dbEntriesDeleted: dbResult.deleted,
    });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Error during manual cleanup:', safeMsg);
    res.status(500).json({ error: 'Cleanup failed', details: safeMsg });
  }
});

router.get('/mailbox-stats', authenticateToken, requireSuperAdmin, async (req, res) => {
  try {
    const { getMailboxStats } = require('../services/exchange-mailbox-cleanup');
    const stats = await getMailboxStats();
    res.json({ success: true, ...stats });
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Error getting mailbox stats:', safeMsg);
    res.status(500).json({ error: 'Failed to get stats', details: safeMsg });
  }
});

module.exports = router;
