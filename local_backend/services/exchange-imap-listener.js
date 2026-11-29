const Imap = require('node-imap');
const { simpleParser } = require('mailparser');
const { v4: uuidv4 } = require('uuid');
const { parseICS, extractAttendeeEmails, isValidICS } = require('../utils/ics-parser');
const { get, run, toTimestamp } = require('../database/db');
const { getConfig } = require('../config/env');
const {
  normalizeEmail,
  formatMeeting,
  getSafeErrorMessage,
} = require('../utils/helpers');
const {
  scheduleMeetingReminders,
  cancelMeetingReminders,
} = require('./dynamicReminderScheduler');
const { publishSyncEvent } = require('./realtimeSync');
const {
  getMeetingAudienceUserIds,
  dispatchMeetingNotifications,
} = require('./notificationDispatcher');

let imapConnection = null;
let io = null;
let reconnectTimeout = null;
let isStopping = false;
let isProcessing = false;
let currentReconnectDelayMs = 5000;

const INITIAL_RECONNECT_DELAY_MS = 5000;
const MAX_RECONNECT_DELAY_MS = 60000;
const APP_PRODID_MARKERS = ['meeting scheduler'];

function normalizeText(value) {
  return String(value || '').trim().toLowerCase();
}

function shouldDeleteProcessedReadMail() {
  return getConfig().exchange.deleteReadMessages;
}

function getImapConfig() {
  const { exchange } = getConfig();
  return {
    user: exchange.imapUser,
    password: exchange.imapPassword,
    host: exchange.imapHost,
    port: exchange.imapPort,
    tls: exchange.imapTls,
    tlsOptions: { rejectUnauthorized: exchange.imapTlsRejectUnauthorized },
    connTimeout: 15000,
    authTimeout: 15000,
    keepalive: {
      interval: 10000,
      idleInterval: 300000,
      forceNoop: true,
    },
  };
}

function destroyImapConnection() {
  if (!imapConnection) return;
  try {
    imapConnection.removeAllListeners();
    imapConnection.end();
  } catch (_) {
    // Ignore socket cleanup errors during reconnect/shutdown.
  }
  imapConnection = null;
  global.imapConnection = null;
}

/**
 * Schedule exponential-backoff IMAP reconnection unless shutting down or already scheduled.
 */
function scheduleReconnect() {
  if (isStopping || reconnectTimeout) {
    return;
  }

  const delayMs = currentReconnectDelayMs;
  console.log(`[IMAP] reconnect scheduled in ${Math.floor(delayMs / 1000)}s`);

  reconnectTimeout = setTimeout(() => {
    reconnectTimeout = null;
    if (isStopping) {
      return;
    }

    isProcessing = false;
    destroyImapConnection();

    imapConnection = createImapConnection();
    global.imapConnection = imapConnection;
    currentReconnectDelayMs = Math.min(currentReconnectDelayMs * 2, MAX_RECONNECT_DELAY_MS);
  }, delayMs);
}

function createImapConnection() {
  const config = getImapConfig();
  console.log(`[IMAP] connecting to ${config.host}:${config.port}`);

  const imap = new Imap(config);

  imap.once('ready', () => {
    currentReconnectDelayMs = INITIAL_RECONNECT_DELAY_MS;
    console.log('[IMAP] connected');
    openInbox(imap);
  });

  imap.once('error', (error) => {
    isProcessing = false;
    console.error('[IMAP] connection error:', getSafeErrorMessage(error));
    scheduleReconnect();
  });

  imap.once('end', () => {
    isProcessing = false;
    console.log('[IMAP] connection ended');
    scheduleReconnect();
  });

  imap.connect();
  return imap;
}

function openInbox(imap) {
  imap.openBox('INBOX', false, (error, box) => {
    if (error) {
      console.error('[IMAP] open INBOX failed:', getSafeErrorMessage(error));
      scheduleReconnect();
      return;
    }

    console.log(`[IMAP] INBOX ready (total=${box.messages.total})`);
    attachMailHandlers(imap);
    processUnreadMessages(imap);
  });
}

function attachMailHandlers(imap) {
  imap.removeAllListeners('mail');
  imap.on('mail', (newMessageCount) => {
    console.log(`[IMAP] new mail event (${newMessageCount})`);
    processUnreadMessages(imap);
  });
}

function parseEmailIdentity(parsedMail) {
  const headerOrigin = normalizeText(parsedMail.headers?.get('x-meeting-scheduler-origin'));
  const headerEventType = normalizeText(parsedMail.headers?.get('x-meeting-scheduler-event-type'));

  return {
    messageId: parsedMail.messageId || `fallback-${Date.now()}-${Math.random().toString(16).slice(2)}`,
    from: parsedMail.from?.value?.[0]?.address || parsedMail.from?.text || 'unknown',
    subject: parsedMail.subject || 'No Subject',
    appOriginHeader: headerOrigin,
    appEventTypeHeader: headerEventType,
  };
}

/**
 * Detect emails sent by this backend itself (via custom headers, PRODID, or configured From address)
 * so journaling / shared-mailbox setups never re-import local meetings in a loop.
 */
function isAppGeneratedCalendarMail(parsedMeeting, emailIdentity) {
  const prodId = normalizeText(parsedMeeting.prodId);
  const calendarSource = normalizeText(parsedMeeting.calendarSource);
  const eventOrigin = normalizeText(parsedMeeting.eventOrigin);
  const from = normalizeText(emailIdentity.from);
  const appOriginHeader = normalizeText(emailIdentity.appOriginHeader);

  const { smtp } = getConfig();
  const configuredAppSender = normalizeText(smtp.fromEmail);
  const configuredAppName = normalizeText(smtp.fromName);

  if (appOriginHeader === 'local-app') return true;
  if (calendarSource === 'local-app' || eventOrigin === 'local-app') return true;
  if (APP_PRODID_MARKERS.some((marker) => prodId.includes(marker))) return true;
  if (configuredAppSender && from.includes(configuredAppSender)) return true;
  if (configuredAppName && from.includes(configuredAppName)) return true;

  return false;
}

function listIcsAttachments(parsedMail) {
  return (parsedMail.attachments || []).filter((attachment) => {
    const fileName = String(attachment.filename || '').toLowerCase();
    const contentType = String(attachment.contentType || '').toLowerCase();
    return fileName.endsWith('.ics') || contentType.includes('text/calendar');
  });
}

function findMeetingByExchangeUid(uid) {
  if (!uid) return null;

  return (
    get(
      `SELECT id, source, exchange_uid, exchange_sequence, exchange_last_modified, status
       FROM meetings
       WHERE exchange_uid = ?`,
      [uid]
    ) ||
    get(
      `SELECT id, source, exchange_uid, exchange_sequence, exchange_last_modified, status
       FROM meetings
       WHERE id = ?`,
      [uid]
    )
  );
}

function isStaleUpdate(existing, incomingSequence, incomingLastModified) {
  const currentSequence = Number(existing.exchange_sequence || 0);
  const incomingSeq = Number.isFinite(Number(incomingSequence)) ? Number(incomingSequence) : 0;

  if (incomingSeq > currentSequence) return false;
  if (incomingSeq < currentSequence) return true;

  const currentLastModified = Number(existing.exchange_last_modified || 0);
  const incomingLastModifiedTs = incomingLastModified ? toTimestamp(new Date(incomingLastModified)) : 0;
  return incomingLastModifiedTs <= currentLastModified;
}

function emitRealtime(eventName, payload, audienceUserIds = []) {
  if (!io) return;

  if (audienceUserIds.length > 0) {
    publishSyncEvent(io, eventName, payload, {
      userIds: audienceUserIds,
      audienceType: 'users',
    });
    return;
  }

  publishSyncEvent(io, eventName, payload, { audienceType: 'all' });
}

/**
 * Notify active participants (excluding organizer) and publish the meeting lifecycle sync event.
 */
function notifyExchangeMeetingChange(meetingRow, {
  realtimeEvent,
  notificationType,
  notificationTitle,
  notificationBody,
}) {
  const audienceUserIds = getMeetingAudienceUserIds(meetingRow);
  const organizerUserId = meetingRow?.organizer_id || null;
  const participantUserIds = audienceUserIds.filter((uid) => uid && uid !== organizerUserId);

  if (participantUserIds.length > 0) {
    dispatchMeetingNotifications({
      io,
      recipientUsers: participantUserIds.map((uid) => ({ uid })),
      type: notificationType,
      title: notificationTitle,
      body: notificationBody,
      meetingId: meetingRow.id,
    });
  }

  const meetingPayload = formatMeeting(meetingRow);
  emitRealtime(realtimeEvent, meetingPayload || { id: meetingRow.id }, audienceUserIds);
}

function upsertExchangeMeeting(parsedMeeting) {
  const nowTs = toTimestamp(new Date());
  const startTs = Number.isFinite(Number(parsedMeeting.startTimestamp))
    ? Number(parsedMeeting.startTimestamp)
    : toTimestamp(new Date(parsedMeeting.dtstart));
  const endTs = Number.isFinite(Number(parsedMeeting.endTimestamp))
    ? Number(parsedMeeting.endTimestamp)
    : toTimestamp(new Date(parsedMeeting.dtend));
  const lastModifiedTs = Number.isFinite(Number(parsedMeeting.lastModifiedTimestamp))
    ? Number(parsedMeeting.lastModifiedTimestamp)
    : toTimestamp(new Date(parsedMeeting.lastModified || new Date()));

  const attendeeEmails = extractAttendeeEmails(parsedMeeting.attendees || []);
  const existing = findMeetingByExchangeUid(parsedMeeting.uid);

  if (existing && existing.source === 'local') {
    return { status: 'ignored', reason: 'local-origin meeting ignored', meetingId: existing.id };
  }

  if (existing) {
    if (isStaleUpdate(existing, parsedMeeting.sequence, parsedMeeting.lastModified)) {
      return { status: 'ignored', reason: 'stale sequence or timestamp', meetingId: existing.id };
    }

    run(
      `UPDATE meetings
       SET title = ?,
           description = ?,
           room_name = ?,
           start_time = ?,
           end_time = ?,
           participant_emails = ?,
           status = 'scheduled',
           source = 'exchange',
           is_read_only = 1,
           exchange_uid = ?,
           exchange_sequence = ?,
           exchange_last_modified = ?,
           exchange_reminder_minutes = ?,
           updated_at = ?
       WHERE id = ?`,
      [
        parsedMeeting.summary,
        parsedMeeting.description || '',
        parsedMeeting.location || 'Exchange Meeting',
        startTs,
        endTs,
        JSON.stringify(attendeeEmails),
        parsedMeeting.uid,
        Number(parsedMeeting.sequence || 0),
        lastModifiedTs,
        parsedMeeting.reminderMinutes || null,
        nowTs,
        existing.id,
      ]
    );

    const updatedMeeting = get('SELECT * FROM meetings WHERE id = ?', [existing.id]);
    cancelMeetingReminders(existing.id);
    scheduleMeetingReminders(existing.id);

    notifyExchangeMeetingChange(updatedMeeting, {
      realtimeEvent: 'meeting:updated',
      notificationType: 'meeting_updated',
      notificationTitle: 'Meeting Updated',
      notificationBody: `"${parsedMeeting.summary}" has been updated`,
    });

    return { status: 'updated', meetingId: existing.id, reason: 'exchange update applied' };
  }

  const organizerEmail = normalizeEmail(parsedMeeting.organizer?.email || 'unknown@exchange.local');
  const organizerName = parsedMeeting.organizer?.name || organizerEmail;
  const organizerUser = get('SELECT uid FROM users WHERE lower(email) = ?', [organizerEmail]);
  const newMeetingId = uuidv4();

  run(
    `INSERT INTO meetings (
      id, title, description, room_id, room_name,
      organizer_id, organizer_name, organizer_email,
      start_time, end_time, participant_emails,
      status, priority, created_at, updated_at,
      source, is_read_only, exchange_uid,
      exchange_reminder_minutes, exchange_sequence, exchange_last_modified
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      newMeetingId,
      parsedMeeting.summary,
      parsedMeeting.description || '',
      'exchange',
      parsedMeeting.location || 'Exchange Meeting',
      organizerUser?.uid || 'exchange',
      organizerName,
      organizerEmail,
      startTs,
      endTs,
      JSON.stringify(attendeeEmails),
      'scheduled',
      'medium',
      nowTs,
      nowTs,
      'exchange',
      1,
      parsedMeeting.uid,
      parsedMeeting.reminderMinutes || null,
      Number(parsedMeeting.sequence || 0),
      lastModifiedTs,
    ]
  );

  const createdMeeting = get('SELECT * FROM meetings WHERE id = ?', [newMeetingId]);
  scheduleMeetingReminders(newMeetingId);

  notifyExchangeMeetingChange(createdMeeting, {
    realtimeEvent: 'meeting:created',
    notificationType: 'meeting_created',
    notificationTitle: 'New Meeting Invitation',
    notificationBody: `${organizerName} invited you to "${parsedMeeting.summary}"`,
  });

  return { status: 'created', meetingId: newMeetingId, reason: 'new exchange meeting created' };
}

function cancelExchangeMeeting(parsedMeeting) {
  const nowTs = toTimestamp(new Date());
  const existing = findMeetingByExchangeUid(parsedMeeting.uid);

  if (!existing) {
    return { status: 'ignored', reason: 'cancel email for unknown uid', meetingId: null };
  }
  if (existing.source === 'local') {
    return { status: 'ignored', reason: 'local-origin meeting ignored', meetingId: existing.id };
  }
  if (isStaleUpdate(existing, parsedMeeting.sequence, parsedMeeting.lastModified)) {
    return { status: 'ignored', reason: 'stale cancel sequence or timestamp', meetingId: existing.id };
  }

  run(
    `UPDATE meetings
     SET status = 'cancelled',
         source = 'exchange',
         exchange_uid = ?,
         exchange_sequence = ?,
         exchange_last_modified = ?,
         updated_at = ?
     WHERE id = ?`,
    [
      parsedMeeting.uid,
      Number(parsedMeeting.sequence || 0),
      toTimestamp(new Date(parsedMeeting.lastModified || new Date())),
      nowTs,
      existing.id,
    ]
  );

  const cancelledMeeting = get('SELECT * FROM meetings WHERE id = ?', [existing.id]);
  cancelMeetingReminders(existing.id);

  notifyExchangeMeetingChange(cancelledMeeting, {
    realtimeEvent: 'meeting:updated',
    notificationType: 'meeting_cancelled',
    notificationTitle: 'Meeting Cancelled',
    notificationBody: `"${parsedMeeting.summary}" has been cancelled`,
  });

  return { status: 'cancelled', reason: 'exchange cancel applied', meetingId: existing.id };
}

function writeQueueAudit({ messageId, from, subject, icsData, success, error }) {
  const now = toTimestamp(new Date());
  run(
    `INSERT OR REPLACE INTO exchange_email_queue
     (message_id, received_at, processed_at, ics_data, from_email, subject, success, error)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
    [messageId, now, now, icsData || null, from || null, subject || null, success ? 1 : 0, error || null]
  );
}

async function processIcsAttachment(icsData, emailIdentity) {
  if (!isValidICS(icsData)) {
    return { success: true, reason: 'invalid ics ignored' };
  }

  const parsedMeeting = parseICS(icsData);
  if (!parsedMeeting.uid || !parsedMeeting.dtstart || !parsedMeeting.dtend) {
    return { success: true, reason: 'incomplete ics ignored' };
  }

  if (isAppGeneratedCalendarMail(parsedMeeting, emailIdentity)) {
    console.log(`[IMAP] ignored app-generated mail: uid=${parsedMeeting.uid}`);
    writeQueueAudit({
      messageId: emailIdentity.messageId,
      from: emailIdentity.from,
      subject: emailIdentity.subject,
      icsData,
      success: true,
      error: 'Ignored app-generated calendar mail',
    });
    return { success: true, reason: 'app-generated calendar mail ignored' };
  }

  const isCancel = parsedMeeting.method === 'CANCEL' || parsedMeeting.status === 'CANCELLED';
  const result = isCancel ? cancelExchangeMeeting(parsedMeeting) : upsertExchangeMeeting(parsedMeeting);

  console.log(
    `[IMAP] ${result.status}: uid=${parsedMeeting.uid} method=${parsedMeeting.method} reason=${result.reason || 'n/a'}`
  );

  writeQueueAudit({
    messageId: emailIdentity.messageId,
    from: emailIdentity.from,
    subject: emailIdentity.subject,
    icsData,
    success: true,
    error: null,
  });

  return { success: true, reason: result.reason };
}

async function processMessage(rawMessageBuffer) {
  const parsedMail = await simpleParser(rawMessageBuffer);
  const emailIdentity = parseEmailIdentity(parsedMail);

  if (normalizeText(emailIdentity.appOriginHeader) === 'local-app') {
    writeQueueAudit({
      messageId: emailIdentity.messageId,
      from: emailIdentity.from,
      subject: emailIdentity.subject,
      icsData: null,
      success: true,
      error: 'Ignored app-origin header mail',
    });
    return { success: true, reason: 'app-origin header mail ignored' };
  }

  const icsAttachments = listIcsAttachments(parsedMail);
  if (icsAttachments.length === 0) {
    writeQueueAudit({
      messageId: emailIdentity.messageId,
      from: emailIdentity.from,
      subject: emailIdentity.subject,
      icsData: null,
      success: true,
      error: 'No ICS attachment',
    });
    return { success: true, reason: 'no-ics' };
  }

  let allSucceeded = true;
  let lastReason = 'processed';

  for (const attachment of icsAttachments) {
    const icsData = Buffer.isBuffer(attachment.content)
      ? attachment.content.toString('utf8')
      : String(attachment.content || '');

    try {
      const result = await processIcsAttachment(icsData, emailIdentity);
      allSucceeded = allSucceeded && result.success;
      lastReason = result.reason || lastReason;
    } catch (error) {
      const safeMsg = getSafeErrorMessage(error);
      allSucceeded = false;
      lastReason = safeMsg;
      writeQueueAudit({
        messageId: emailIdentity.messageId,
        from: emailIdentity.from,
        subject: emailIdentity.subject,
        icsData,
        success: false,
        error: safeMsg,
      });
      console.error(`[IMAP] failed to process ICS (msg=${emailIdentity.messageId}):`, safeMsg);
    }
  }

  return { success: allSucceeded, reason: lastReason };
}

function deleteReadMessages(imap, messageUids) {
  if (!shouldDeleteProcessedReadMail() || !Array.isArray(messageUids) || messageUids.length === 0) {
    return Promise.resolve(0);
  }

  return new Promise((resolve, reject) => {
    const finishExpunge = () => {
      imap.expunge(messageUids, (expungeError) => {
        if (!expungeError) {
          resolve(messageUids.length);
          return;
        }
        // Some IMAP servers reject UID-targeted expunge; fall back to full-mailbox expunge.
        imap.expunge((fallbackError) => {
          if (fallbackError) {
            reject(fallbackError);
            return;
          }
          resolve(messageUids.length);
        });
      });
    };

    imap.addFlags(messageUids, '\\Deleted', (flagError) => {
      if (flagError) {
        reject(flagError);
        return;
      }
      finishExpunge();
    });
  });
}

function markMessagesSeen(imap, messageUids) {
  if (!Array.isArray(messageUids) || messageUids.length === 0) {
    return Promise.resolve(0);
  }

  return new Promise((resolve, reject) => {
    imap.addFlags(messageUids, '\\Seen', (error) => {
      if (error) {
        reject(error);
        return;
      }
      resolve(messageUids.length);
    });
  });
}

function processUnreadMessages(imap) {
  if (isProcessing) return;
  isProcessing = true;

  imap.search(['UNSEEN'], (searchError, results) => {
    if (searchError) {
      console.error('[IMAP] search UNSEEN failed:', getSafeErrorMessage(searchError));
      isProcessing = false;
      return;
    }

    if (!results || results.length === 0) {
      isProcessing = false;
      return;
    }

    const fetcher = imap.fetch(results, {
      bodies: '',
      // Keep unread until processing finishes so crashes never drop unprocessed invites.
      markSeen: false,
      struct: true,
    });

    const tasks = [];
    const deletableUids = [];

    fetcher.on('message', (msg) => {
      const chunks = [];
      let uid = null;

      msg.on('attributes', (attrs) => {
        uid = attrs.uid;
      });

      msg.on('body', (stream) => {
        stream.on('data', (chunk) => chunks.push(chunk));
      });

      msg.once('end', () => {
        const task = (async () => {
          const processed = await processMessage(Buffer.concat(chunks));
          if (processed.success && uid) {
            deletableUids.push(uid);
          }
        })();
        tasks.push(task);
      });
    });

    fetcher.once('error', (fetchError) => {
      console.error('[IMAP] fetch error:', getSafeErrorMessage(fetchError));
      isProcessing = false;
    });

    fetcher.once('end', async () => {
      try {
        await Promise.allSettled(tasks);

        const uniqueUids = Array.from(new Set(deletableUids.filter(Boolean)));
        if (uniqueUids.length > 0) {
          if (shouldDeleteProcessedReadMail()) {
            const deletedCount = await deleteReadMessages(imap, uniqueUids);
            if (deletedCount > 0) {
              console.log(`[IMAP] deleted ${deletedCount} processed read email(s)`);
            }
          } else {
            const seenCount = await markMessagesSeen(imap, uniqueUids);
            if (seenCount > 0) {
              console.log(`[IMAP] marked ${seenCount} processed email(s) as read`);
            }
          }
        }
      } catch (error) {
        console.error('[IMAP] post-process flag/delete failed:', getSafeErrorMessage(error));
      } finally {
        isProcessing = false;
      }
    });
  });
}

/**
 * Start the Exchange IMAP IDLE listener when EXCHANGE_SYNC_ENABLED=true.
 * @param {import('socket.io').Server} ioInstance
 */
function startExchangeIMAPListener(ioInstance) {
  const { exchange } = getConfig();
  if (!exchange.syncEnabled) {
    console.log('[IMAP] exchange sync disabled');
    return;
  }

  if (!exchange.imapUser || !exchange.imapPassword || !exchange.imapHost) {
    console.error('[IMAP] missing EXCHANGE_IMAP_USER / EXCHANGE_IMAP_PASSWORD / EXCHANGE_IMAP_HOST');
    return;
  }

  isStopping = false;
  io = ioInstance;
  imapConnection = createImapConnection();
  global.imapConnection = imapConnection;
  console.log('[IMAP] listener started');
}

/**
 * Stop the Exchange IMAP listener and cancel pending reconnect timers.
 */
function stopExchangeIMAPListener() {
  isStopping = true;
  isProcessing = false;

  if (reconnectTimeout) {
    clearTimeout(reconnectTimeout);
    reconnectTimeout = null;
  }

  destroyImapConnection();
  console.log('[IMAP] listener stopped');
}

/**
 * Return current IMAP connection state for admin diagnostics.
 */
function getConnectionStatus() {
  return {
    connected: Boolean(imapConnection && imapConnection.state === 'authenticated'),
    state: imapConnection?.state || 'disconnected',
    reconnectDelayMs: currentReconnectDelayMs,
  };
}

module.exports = {
  startExchangeIMAPListener,
  stopExchangeIMAPListener,
  getConnectionStatus,
};
