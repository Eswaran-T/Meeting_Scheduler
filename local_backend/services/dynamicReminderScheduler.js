// ============================================================================
// DYNAMIC REMINDER SCHEDULER (QUEUE-DRIVEN REWRITE)
// ============================================================================
// Durable queue model:
// - scheduled_reminders is the source of truth.
// - periodic dispatcher sends due reminders and retries on failures.
// - rebuilding queue is idempotent and uses INSERT OR REPLACE.

const { query, get, run, toTimestamp, fromTimestamp, saveDatabase } = require('../database/db');
const { sendNotification } = require('./firebase');
const { getConfig } = require('../config/env');
const { normalizeEmail, getSafeErrorMessage } = require('../utils/helpers');

const {
  dispatchIntervalSeconds: DISPATCH_INTERVAL_SECONDS,
  rebuildIntervalMinutes: REBUILD_INTERVAL_MINUTES,
  horizonDays: HORIZON_DAYS,
  maxRetryCount: MAX_RETRY_COUNT,
  retryBaseSeconds: BASE_RETRY_SECONDS,
  catchupWindowSeconds: CATCHUP_WINDOW_SECONDS,
  maxDispatchPerUser: MAX_DISPATCH_PER_USER,
  processingStaleSeconds: PROCESSING_STALE_SECONDS,
} = getConfig().reminders;

let dispatcherTimer = null;
let rebuildTimer = null;
let dispatcherRunning = false;
let rebuildRunning = false;
let engineStarted = false;

function formatTime(date) {
  return date.toLocaleTimeString('en-US', {
    hour: '2-digit',
    minute: '2-digit',
    hour12: true,
  });
}

function parseReminderMinutes(meeting, user) {
  let reminderMinutes = [];

  if (meeting.exchange_reminder_minutes !== null && meeting.exchange_reminder_minutes !== undefined) {
    reminderMinutes = [Number(meeting.exchange_reminder_minutes)];
  } else if (user.notification_reminder_minutes !== null && user.notification_reminder_minutes !== undefined) {
    const raw = String(user.notification_reminder_minutes);
    reminderMinutes = raw
      .split(',')
      .map((m) => parseInt(m.trim(), 10))
      .filter((m) => !isNaN(m) && m > 0 && m <= 1440);
  }

  if (reminderMinutes.length === 0) {
    reminderMinutes = [15];
  }

  // Always include final 1-minute reminder.
  reminderMinutes.push(1);

  return [...new Set(reminderMinutes)]
    .filter((m) => !isNaN(m) && m > 0)
    .sort((a, b) => b - a);
}

function writeDeadLetter(row, meeting, user, reason) {
  const nowTs = toTimestamp(new Date());
  run(
    `INSERT INTO reminder_dead_letters
     (reminder_id, meeting_id, user_id, reminder_minutes, failure_reason, payload_snapshot, failed_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)`,
    [
      row.id,
      row.meeting_id,
      row.user_id,
      row.reminder_minutes,
      String(reason || '').slice(0, 500),
      JSON.stringify({
        meeting: meeting || null,
        user: user
          ? {
              uid: user.uid,
              email: user.email,
              notification_enabled: user.notification_enabled,
              notification_meeting_reminders: user.notification_meeting_reminders,
              has_fcm_token: Boolean(user.fcm_token),
            }
          : null,
        queueRow: row,
      }),
      nowTs,
    ]
  );
}

function getMeetingUsers(meeting) {
  const participantEmails = JSON.parse(meeting.participant_emails || '[]');
  const emails = [...new Set([meeting.organizer_email, ...participantEmails])];

  const users = [];
  for (const email of emails) {
    const user = get(
      `SELECT uid, email, fcm_token,
              notification_enabled, notification_meeting_reminders,
              notification_reminder_minutes
       FROM users
       WHERE lower(email) = ? AND is_active = 1`,
      [normalizeEmail(email)]
    );

    if (user) {
      users.push(user);
    }
  }

  return users;
}

function upsertReminder(meeting, user, reminderMinutes) {
  const reminderTime = meeting.start_time - (reminderMinutes * 60);
  const nowTs = toTimestamp(new Date());

  // Too old to be meaningful after restart catch-up.
  if (reminderTime < nowTs - CATCHUP_WINDOW_SECONDS) {
    return false;
  }

  if (meeting.start_time <= nowTs) {
    return false;
  }

  const existing = get(
    `SELECT id, reminder_time, status
     FROM scheduled_reminders
     WHERE meeting_id = ? AND user_id = ? AND reminder_minutes = ?`,
    [meeting.id, user.uid, reminderMinutes]
  );

  if (!existing) {
    run(
      `INSERT INTO scheduled_reminders
       (meeting_id, user_id, reminder_time, reminder_minutes, status, created_at, retry_count, next_attempt_at, updated_at)
       VALUES (?, ?, ?, ?, 'pending', ?, 0, ?, ?)`,
      [
        meeting.id,
        user.uid,
        reminderTime,
        reminderMinutes,
        nowTs,
        reminderTime,
        nowTs,
      ]
    );
    return true;
  }

  const sameReminderTime = Number(existing.reminder_time) === Number(reminderTime);

  // Keep already-dispatched rows immutable during periodic rebuilds to avoid duplicates.
  if ((existing.status === 'sent' || existing.status === 'skipped') && sameReminderTime) {
    return false;
  }

  // If timing changed (e.g., meeting rescheduled), re-arm as pending for the new schedule.
  const nextStatus = sameReminderTime && existing.status === 'failed' ? 'failed' : 'pending';
  const nextAttemptAt = nextStatus === 'pending' ? reminderTime : null;

  run(
    `UPDATE scheduled_reminders
     SET reminder_time = ?,
         status = ?,
         retry_count = CASE WHEN ? = 'pending' THEN 0 ELSE retry_count END,
         next_attempt_at = ?,
         last_error = CASE WHEN ? = 'pending' THEN NULL ELSE last_error END,
         updated_at = ?
     WHERE id = ?`,
    [
      reminderTime,
      nextStatus,
      nextStatus,
      nextAttemptAt,
      nextStatus,
      nowTs,
      existing.id,
    ]
  );

  return nextStatus === 'pending';
}

function queueRemindersForMeeting(meetingId) {
  const meeting = get(
    `SELECT * FROM meetings
     WHERE id = ? AND status = 'scheduled'`,
    [meetingId]
  );

  if (!meeting) {
    return 0;
  }

  const users = getMeetingUsers(meeting);
  let count = 0;

  for (const user of users) {
    if (!user.notification_enabled || !user.notification_meeting_reminders) {
      continue;
    }

    const minutesList = parseReminderMinutes(meeting, user);
    for (const reminderMinutes of minutesList) {
      if (upsertReminder(meeting, user, reminderMinutes)) {
        count += 1;
      }
    }
  }

  saveDatabase();
  return count;
}

function rebuildReminderQueue() {
  if (rebuildRunning) {
    return;
  }

  if (dispatcherRunning) {
    console.log('⏭️ Skipping reminder queue rebuild while dispatcher is active');
    return;
  }

  rebuildRunning = true;
  try {
    const nowTs = toTimestamp(new Date());
    const horizonTs = nowTs + (HORIZON_DAYS * 24 * 60 * 60);
    const staleProcessingBefore = nowTs - PROCESSING_STALE_SECONDS;

    // Unlock only stale processing rows from interrupted workers.
    run(
      `UPDATE scheduled_reminders
       SET status = 'pending', updated_at = ?
       WHERE status = 'processing' AND COALESCE(updated_at, created_at, 0) <= ?`,
      [nowTs, staleProcessingBefore]
    );

    // Cancel reminders for meetings no longer scheduled.
    run(
      `UPDATE scheduled_reminders
       SET status = 'cancelled', updated_at = ?
       WHERE status IN ('pending', 'processing')
         AND meeting_id IN (SELECT id FROM meetings WHERE status != 'scheduled')`,
      [nowTs]
    );

    const meetings = query(
      `SELECT id FROM meetings
       WHERE status = 'scheduled'
         AND start_time > ?
         AND start_time < ?
       ORDER BY start_time ASC`,
      [nowTs - 60, horizonTs]
    );

    let totalQueued = 0;
    for (const meeting of meetings) {
      totalQueued += queueRemindersForMeeting(meeting.id);
    }

    saveDatabase();
    console.log(`📅 Reminder queue rebuilt: ${totalQueued} queued rows for ${meetings.length} meetings`);
  } finally {
    rebuildRunning = false;
  }
}

async function processReminderRow(row) {
  const nowTs = toTimestamp(new Date());

  const lockResult = run(
    `UPDATE scheduled_reminders
     SET status = 'processing', updated_at = ?
     WHERE id = ? AND status = 'pending'`,
    [nowTs, row.id]
  );

  if (!lockResult || lockResult.changes === 0) {
    return;
  }

  const meeting = get(
    `SELECT id, title, room_id, room_name, start_time, status, source
     FROM meetings
     WHERE id = ?`,
    [row.meeting_id]
  );

  const user = get(
    `SELECT uid, email, fcm_token, notification_enabled, notification_meeting_reminders
     FROM users
     WHERE uid = ? AND is_active = 1`,
    [row.user_id]
  );

  if (!meeting || meeting.status !== 'scheduled' || meeting.start_time <= nowTs) {
    run(
      `UPDATE scheduled_reminders
       SET status = 'skipped', last_error = ?, updated_at = ?
       WHERE id = ?`,
      ['Meeting no longer eligible for reminders', nowTs, row.id]
    );
    return;
  }

  if (!user || !user.notification_enabled || !user.notification_meeting_reminders || !user.fcm_token) {
    run(
      `UPDATE scheduled_reminders
       SET status = 'skipped', last_error = ?, updated_at = ?
       WHERE id = ?`,
      ['User notifications disabled or FCM token missing', nowTs, row.id]
    );
    return;
  }

  const title =
    Number(row.reminder_minutes) === 1
      ? 'Meeting starts in 1 minute'
      : `Meeting in ${row.reminder_minutes} minutes`;
  const transportMessageId = `${row.meeting_id}:${row.user_id}:${row.reminder_minutes}:${row.id}`;

  try {
    const sendResult = await sendNotification(
      user.fcm_token,
      title,
      `${meeting.title} starts at ${formatTime(fromTimestamp(meeting.start_time))} in ${meeting.room_name}`,
      {
        type: 'meeting_reminder',
        meetingId: meeting.id,
        roomId: meeting.room_id,
        source: meeting.source || 'local',
        minutesBefore: String(row.reminder_minutes),
        meetingStartTime: String(meeting.start_time),
        transportMessageId,
      },
      {
        type: 'meeting_reminder',
        collapseKey: `meeting_reminder:${meeting.id}`,
      }
    );

    if (!sendResult) {
      throw new Error('FCM send returned empty response');
    }

    run(
      `UPDATE scheduled_reminders
       SET status = 'sent', sent_at = ?, last_error = NULL, updated_at = ?
       WHERE id = ?`,
      [nowTs, nowTs, row.id]
    );

    console.log(`✅ Reminder sent to user=${user.uid} (${row.reminder_minutes} min) meeting=${meeting.id}`);
  } catch (error) {
    const nextRetryCount = Number(row.retry_count || 0) + 1;
    const errMsg = getSafeErrorMessage(error).slice(0, 500);
    const lowerErr = errMsg.toLowerCase();
    const invalidToken =
      lowerErr.includes('registration-token-not-registered') ||
      lowerErr.includes('invalid registration token') ||
      (lowerErr.includes('invalid argument') && lowerErr.includes('token'));

    if (invalidToken && user?.uid) {
      run(
        `UPDATE users
         SET fcm_token = NULL, fcm_token_updated_at = ?
         WHERE uid = ?`,
        [nowTs, user.uid]
      );

      run(
        `UPDATE scheduled_reminders
         SET status = 'skipped', last_error = ?, updated_at = ?
         WHERE user_id = ? AND status IN ('pending', 'processing')`,
        ['Invalid FCM token cleared for user', nowTs, user.uid]
      );

      console.warn(`⚠️ Cleared invalid FCM token for user=${user.uid}`);
      return;
    }

    if (nextRetryCount >= MAX_RETRY_COUNT) {
      run(
        `UPDATE scheduled_reminders
         SET status = 'failed', retry_count = ?, last_error = ?, updated_at = ?
         WHERE id = ?`,
        [nextRetryCount, errMsg, nowTs, row.id]
      );
      writeDeadLetter(row, meeting, user, errMsg);
      console.error(`❌ Reminder failed permanently for user=${user.uid}: ${errMsg}`);
      return;
    }

    const backoffSeconds = Math.min(BASE_RETRY_SECONDS * (2 ** (nextRetryCount - 1)), 10 * 60);
    const nextAttemptAt = nowTs + backoffSeconds;

    run(
      `UPDATE scheduled_reminders
       SET status = 'pending', retry_count = ?, next_attempt_at = ?, last_error = ?, updated_at = ?
       WHERE id = ?`,
      [nextRetryCount, nextAttemptAt, errMsg, nowTs, row.id]
    );

    console.error(
      `⚠️ Reminder send failed for user=${user.uid}; retry ${nextRetryCount}/${MAX_RETRY_COUNT} at ${new Date(nextAttemptAt * 1000).toISOString()}`
    );
  }
}

async function dispatchDueReminders() {
  if (dispatcherRunning) {
    return;
  }

  dispatcherRunning = true;

  try {
    const nowTs = toTimestamp(new Date());

    const dueRows = query(
      `SELECT sr.id, sr.meeting_id, sr.user_id, sr.reminder_minutes,
              sr.retry_count, sr.reminder_time, sr.next_attempt_at
       FROM scheduled_reminders sr
       JOIN meetings m ON m.id = sr.meeting_id
       WHERE sr.status = 'pending'
         AND COALESCE(sr.next_attempt_at, sr.reminder_time) <= ?
         AND m.status = 'scheduled'
       ORDER BY sr.reminder_time ASC
       LIMIT 300`,
      [nowTs]
    );

    const selectedRows = [];
    const userDispatchCounts = new Map();

    for (const row of dueRows) {
      const currentCount = userDispatchCounts.get(row.user_id) || 0;
      if (currentCount >= MAX_DISPATCH_PER_USER) {
        continue;
      }

      userDispatchCounts.set(row.user_id, currentCount + 1);
      selectedRows.push(row);

      if (selectedRows.length >= 100) {
        break;
      }
    }

    for (const row of selectedRows) {
      await processReminderRow(row);
    }

    if (selectedRows.length > 0) {
      saveDatabase();
    }
  } catch (error) {
    console.error('❌ Reminder dispatcher loop error:', getSafeErrorMessage(error));
  } finally {
    dispatcherRunning = false;
  }
}

function scheduleMeetingReminders(meetingId) {
  cancelMeetingReminders(meetingId);
  const count = queueRemindersForMeeting(meetingId);
  console.log(`✅ Queued ${count} reminders for meeting: ${meetingId}`);
}

function cancelMeetingReminders(meetingId) {
  const nowTs = toTimestamp(new Date());
  run(
    `UPDATE scheduled_reminders
     SET status = 'cancelled', updated_at = ?
     WHERE meeting_id = ? AND status IN ('pending', 'processing')`,
    [nowTs, meetingId]
  );
  saveDatabase();
}

function reloadUserReminders(userId) {
  const nowTs = toTimestamp(new Date());
  const user = get(`SELECT uid, email FROM users WHERE uid = ? AND is_active = 1`, [userId]);

  if (!user) {
    console.log(`⏭️ User not found or inactive: ${userId}`);
    return;
  }

  run(
    `UPDATE scheduled_reminders
     SET status = 'cancelled', updated_at = ?
     WHERE user_id = ? AND status IN ('pending', 'processing')`,
    [nowTs, userId]
  );

  const normalizedEmail = normalizeEmail(user.email);
  const meetings = query(
    `SELECT id FROM meetings
     WHERE status = 'scheduled'
       AND start_time > ?
       AND (organizer_id = ? OR lower(organizer_email) = ? OR lower(participant_emails) LIKE ?)`,
    [nowTs, userId, normalizedEmail, `%${normalizedEmail}%`]
  );

  let totalQueued = 0;
  for (const meeting of meetings) {
    totalQueued += queueRemindersForMeeting(meeting.id);
  }

  saveDatabase();
  console.log(`🔄 Reloaded reminder queue for user=${user.uid}: ${totalQueued} rows`);
}

function getReminderStats() {
  const nowTs = toTimestamp(new Date());
  const oneHourLater = nowTs + 3600;
  const todayStart = toTimestamp(new Date(new Date().setHours(0, 0, 0, 0)));

  const pending = get(`SELECT COUNT(*) as count FROM scheduled_reminders WHERE status = 'pending'`)?.count || 0;
  const processing = get(`SELECT COUNT(*) as count FROM scheduled_reminders WHERE status = 'processing'`)?.count || 0;
  const sentToday =
    get(
      `SELECT COUNT(*) as count
       FROM scheduled_reminders
       WHERE status = 'sent' AND COALESCE(sent_at, reminder_time) >= ?`,
      [todayStart]
    )?.count || 0;
  const failed = get(`SELECT COUNT(*) as count FROM scheduled_reminders WHERE status = 'failed'`)?.count || 0;
  const upcoming1Hour =
    get(
      `SELECT COUNT(*) as count
       FROM scheduled_reminders
       WHERE status = 'pending' AND reminder_time > ? AND reminder_time < ?`,
      [nowTs, oneHourLater]
    )?.count || 0;

  return {
    total_scheduled: pending,
    processing,
    sent_today: sentToday,
    failed,
    upcoming_1hour: upcoming1Hour,
    active_jobs: pending + processing,
  };
}

function startDynamicReminderScheduler() {
  if (engineStarted) {
    console.log('ℹ️ Reminder scheduler already started');
    return;
  }

  console.log('🔔 Starting reminder scheduler (queue-driven)...');

  rebuildReminderQueue();
  dispatchDueReminders();

  dispatcherTimer = setInterval(
    () => dispatchDueReminders(),
    DISPATCH_INTERVAL_SECONDS * 1000
  );

  rebuildTimer = setInterval(
    () => rebuildReminderQueue(),
    REBUILD_INTERVAL_MINUTES * 60 * 1000
  );

  engineStarted = true;
  console.log(
    `✅ Reminder scheduler started (dispatch ${DISPATCH_INTERVAL_SECONDS}s, rebuild ${REBUILD_INTERVAL_MINUTES}m)`
  );
}

function shutdown() {
  if (dispatcherTimer) {
    clearInterval(dispatcherTimer);
    dispatcherTimer = null;
  }

  if (rebuildTimer) {
    clearInterval(rebuildTimer);
    rebuildTimer = null;
  }

  engineStarted = false;
  console.log('🛑 Reminder scheduler stopped');
}

module.exports = {
  startDynamicReminderScheduler,
  scheduleMeetingReminders,
  cancelMeetingReminders,
  reloadUserReminders,
  getReminderStats,
  shutdown,
};
