const express = require('express');
const router = express.Router();
const { query, get, run, toTimestamp, parseJSON, stringifyJSON } = require('../database/db');
const { authenticateToken } = require('../middleware/auth');
const { normalizeEmail, parseBoundedInt, getSafeErrorMessage } = require('../utils/helpers');

function formatNotification(notification) {
  if (!notification) return null;

  return {
    id: notification.id,
    userId: notification.user_id,
    type: notification.type,
    title: notification.title,
    body: notification.body,
    data: parseJSON(notification.data),
    transportMessageId: notification.transport_message_id || null,
    isRead: notification.is_read === 1,
    deliveredAt: notification.delivered_at || null,
    openedAt: notification.opened_at || null,
    createdAt: notification.created_at,
  };
}

/**
 * Shared handler for legacy participant meeting notification endpoints.
 */
function notifyParticipantsForMeetingEvent(req, res, { type, title, buildBody }) {
  try {
    const { meetingId, participantEmails } = req.body;
    if (!meetingId || !Array.isArray(participantEmails)) {
      return res.status(400).json({ error: 'Missing required fields' });
    }

    const meeting = get('SELECT * FROM meetings WHERE id = ?', [meetingId]);
    if (!meeting) {
      return res.status(404).json({ error: 'Meeting not found' });
    }

    const now = toTimestamp(new Date());
    const body = buildBody(meeting);
    const dataJson = JSON.stringify({ meetingId });

    for (const email of participantEmails) {
      const user = get('SELECT uid FROM users WHERE lower(email) = ?', [normalizeEmail(email)]);
      if (user) {
        run(
          `INSERT INTO notifications (user_id, type, title, body, data, is_read, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?)`,
          [user.uid, type, title, body, dataJson, 0, now]
        );
      }
    }

    return res.json({ message: 'Notifications sent successfully' });
  } catch (error) {
    console.error(`Error sending ${type} notifications:`, getSafeErrorMessage(error));
    return res.status(500).json({ error: 'Failed to send notifications' });
  }
}

// GET /api/notifications - Fetch authenticated user's notifications with bounded pagination
router.get('/', authenticateToken, (req, res) => {
  try {
    const { isRead, limit = 50, offset = 0 } = req.query;

    let sql = 'SELECT * FROM notifications WHERE user_id = ?';
    const params = [req.user.uid];

    if (isRead !== undefined) {
      sql += ' AND is_read = ?';
      params.push(isRead === 'true' ? 1 : 0);
    }

    const limitValue = parseBoundedInt(limit, 50, 1, 100);
    const offsetValue = parseBoundedInt(offset, 0, 0, 100000);
    sql += ' ORDER BY created_at DESC LIMIT ? OFFSET ?';
    params.push(limitValue, offsetValue);

    const notifications = query(sql, params);
    res.json(notifications.map(formatNotification));
  } catch (error) {
    console.error('Error fetching notifications:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch notifications' });
  }
});

// POST /api/notifications - Create a notification entry
router.post('/', authenticateToken, (req, res) => {
  try {
    const { userId, type, title, body, data, transportMessageId } = req.body;
    if (!userId || !type || !title || !body) {
      return res.status(400).json({ error: 'Missing required fields' });
    }

    const now = toTimestamp(new Date());
    const result = run(
      `INSERT INTO notifications (user_id, type, title, body, data, transport_message_id, is_read, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        userId,
        type,
        title,
        body,
        data ? JSON.stringify(data) : null,
        transportMessageId || null,
        0,
        now,
      ]
    );

    const notification = get('SELECT * FROM notifications WHERE id = ?', [result.lastInsertRowid]);
    res.status(201).json(formatNotification(notification));
  } catch (error) {
    console.error('Error creating notification:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to create notification' });
  }
});

// PATCH /api/notifications/:id/read - Mark user notification as read
router.patch('/:id/read', authenticateToken, (req, res) => {
  try {
    const notification = get('SELECT * FROM notifications WHERE id = ?', [req.params.id]);
    if (!notification) {
      return res.status(404).json({ error: 'Notification not found' });
    }
    if (notification.user_id !== req.user.uid) {
      return res.status(403).json({ error: 'Access denied' });
    }

    run('UPDATE notifications SET is_read = 1 WHERE id = ?', [req.params.id]);
    const updatedNotification = get('SELECT * FROM notifications WHERE id = ?', [req.params.id]);
    res.json(formatNotification(updatedNotification));
  } catch (error) {
    console.error('Error marking notification read:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update notification' });
  }
});

// POST /api/notifications/receipt - Record device-level push delivery/open telemetry
router.post('/receipt', authenticateToken, (req, res) => {
  try {
    const { transportMessageId, status, source, notificationId, payload, receivedAt } = req.body;

    if (!transportMessageId || typeof transportMessageId !== 'string') {
      return res.status(400).json({ error: 'transportMessageId is required' });
    }
    if (!status || !['delivered', 'opened'].includes(status)) {
      return res.status(400).json({ error: 'status must be delivered or opened' });
    }

    const now = toTimestamp(new Date());
    const receivedAtTs = Number(receivedAt) > 0 ? Number(receivedAt) : now;
    const resolvedNotificationId = notificationId ? Number(notificationId) : null;

    run(
      `INSERT INTO notification_receipts
       (transport_message_id, user_id, status, source, notification_id, payload, received_at, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        transportMessageId,
        req.user.uid,
        status,
        source || null,
        Number.isFinite(resolvedNotificationId) ? resolvedNotificationId : null,
        stringifyJSON(payload ?? null),
        receivedAtTs,
        now,
      ]
    );

    if (status === 'delivered') {
      run(
        `UPDATE notifications
         SET delivered_at = COALESCE(delivered_at, ?)
         WHERE user_id = ? AND transport_message_id = ?`,
        [receivedAtTs, req.user.uid, transportMessageId]
      );
    } else {
      run(
        `UPDATE notifications
         SET opened_at = COALESCE(opened_at, ?),
             delivered_at = COALESCE(delivered_at, ?),
             is_read = 1
         WHERE user_id = ? AND transport_message_id = ?`,
        [receivedAtTs, receivedAtTs, req.user.uid, transportMessageId]
      );
    }

    res.json({ success: true, message: 'Receipt recorded' });
  } catch (error) {
    console.error('Error recording notification receipt:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to record notification receipt' });
  }
});

// DELETE /api/notifications/:id - Delete user notification
router.delete('/:id', authenticateToken, (req, res) => {
  try {
    const notification = get('SELECT * FROM notifications WHERE id = ?', [req.params.id]);
    if (!notification) {
      return res.status(404).json({ error: 'Notification not found' });
    }
    if (notification.user_id !== req.user.uid) {
      return res.status(403).json({ error: 'Access denied' });
    }

    run('DELETE FROM notifications WHERE id = ?', [req.params.id]);
    res.json({ message: 'Notification deleted successfully' });
  } catch (error) {
    console.error('Error deleting notification:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to delete notification' });
  }
});

router.post('/meeting-created', authenticateToken, (req, res) =>
  notifyParticipantsForMeetingEvent(req, res, {
    type: 'meeting_created',
    title: 'New Meeting Invitation',
    buildBody: (meeting) => `You've been invited to "${meeting.title}" by ${meeting.organizer_name}`,
  })
);

router.post('/meeting-updated', authenticateToken, (req, res) =>
  notifyParticipantsForMeetingEvent(req, res, {
    type: 'meeting_updated',
    title: 'Meeting Updated',
    buildBody: (meeting) => `"${meeting.title}" has been updated by ${meeting.organizer_name}`,
  })
);

router.post('/meeting-cancelled', authenticateToken, (req, res) =>
  notifyParticipantsForMeetingEvent(req, res, {
    type: 'meeting_cancelled',
    title: 'Meeting Cancelled',
    buildBody: (meeting) => `"${meeting.title}" has been cancelled by ${meeting.organizer_name}`,
  })
);

module.exports = router;
