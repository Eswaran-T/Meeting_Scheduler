const { v4: uuidv4 } = require('uuid');
const { get, run, toTimestamp, stringifyJSON } = require('../database/db');
const { publishSyncEvent } = require('./realtimeSync');
const { normalizeEmail, normalizeParticipantEmails, getSafeErrorMessage } = require('../utils/helpers');

let sendMulticastNotification = null;
try {
  ({ sendMulticastNotification } = require('./firebase'));
} catch (_) {
  // Firebase Admin is optional; WebSocket and in-app notifications still function.
}

/**
 * Look up active participant users (excluding organizer) with their FCM tokens.
 * @param {string[]} participantEmails
 * @param {string|null} excludeUserId
 * @returns {Array<{uid: string, fcm_token: string|null}>}
 */
function resolveParticipantUsers(participantEmails, excludeUserId = null) {
  const users = [];
  const seenUserIds = new Set();

  for (const email of normalizeParticipantEmails(participantEmails)) {
    const user = get(
      'SELECT uid, fcm_token FROM users WHERE lower(email) = ? AND is_active = 1',
      [normalizeEmail(email)]
    );
    if (!user || (excludeUserId && user.uid === excludeUserId) || seenUserIds.has(user.uid)) {
      continue;
    }

    seenUserIds.add(user.uid);
    users.push(user);
  }

  return users;
}

/**
 * Collect distinct user IDs belonging to a meeting's organizer and active participants.
 * @param {Object} meeting
 * @returns {string[]}
 */
function getMeetingAudienceUserIds(meeting) {
  const audience = new Set();

  if (meeting?.organizer_id) {
    audience.add(meeting.organizer_id);
  }

  if (meeting?.organizer_email) {
    const organizer = get('SELECT uid FROM users WHERE lower(email) = ? AND is_active = 1', [
      normalizeEmail(meeting.organizer_email),
    ]);
    if (organizer?.uid) {
      audience.add(organizer.uid);
    }
  }

  let rawParticipants = meeting?.participant_emails || [];
  if (typeof rawParticipants === 'string') {
    try {
      rawParticipants = JSON.parse(rawParticipants);
    } catch (_) {
      rawParticipants = [];
    }
  }

  for (const email of normalizeParticipantEmails(rawParticipants)) {
    const user = get('SELECT uid FROM users WHERE lower(email) = ? AND is_active = 1', [email]);
    if (user?.uid) {
      audience.add(user.uid);
    }
  }

  return Array.from(audience);
}

/**
 * Fan out a meeting notification across in-app DB storage, Socket.IO durable sync, and FCM push.
 * @param {Object} params
 * @param {import('socket.io').Server|null} params.io
 * @param {Array<{uid: string, fcm_token?: string|null}>} params.recipientUsers
 * @param {string} params.type
 * @param {string} params.title
 * @param {string} params.body
 * @param {string} params.meetingId
 * @param {number} [params.timestamp]
 * @returns {string} transportMessageId
 */
function dispatchMeetingNotifications({
  io,
  recipientUsers,
  type,
  title,
  body,
  meetingId,
  timestamp = toTimestamp(new Date()),
}) {
  const transportMessageId = uuidv4();
  const payloadData = {
    meetingId,
    type,
    transportMessageId,
  };
  const dataJson = stringifyJSON(payloadData);

  for (const user of recipientUsers) {
    run(
      `INSERT INTO notifications (user_id, type, title, body, data, transport_message_id, is_read, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [user.uid, type, title, body, dataJson, transportMessageId, 0, timestamp]
    );
  }

  const fcmTokens = Array.from(
    new Set(
      recipientUsers
        .map((u) => u.fcm_token)
        .filter((token) => token && String(token).trim() !== '')
    )
  );

  if (fcmTokens.length > 0 && sendMulticastNotification) {
    sendMulticastNotification(
      fcmTokens,
      title,
      body,
      payloadData,
      { type, collapseKey: `${type}:${meetingId}` }
    ).catch((err) => console.error(`Push notification dispatch failed (${type}):`, getSafeErrorMessage(err)));
  }

  if (io) {
    const eventPayload = {
      type,
      title,
      body,
      meetingId,
      transportMessageId,
      timestamp,
    };

    for (const user of recipientUsers) {
      publishSyncEvent(io, `notification:${user.uid}`, eventPayload, {
        userIds: [user.uid],
        audienceType: 'users',
      });

      publishSyncEvent(io, 'notification:event', eventPayload, {
        userIds: [user.uid],
        audienceType: 'users',
      });

      // Preserve direct room event for legacy clients listening on notification:<uid>.
      io.to(`user:${user.uid}`).emit(`notification:${user.uid}`, eventPayload);
    }
  }

  return transportMessageId;
}

module.exports = {
  resolveParticipantUsers,
  getMeetingAudienceUserIds,
  dispatchMeetingNotifications,
};
