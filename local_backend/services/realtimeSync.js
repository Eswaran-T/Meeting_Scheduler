const { get, query, run, stringifyJSON, parseJSON, toTimestamp } = require('../database/db');

const SYNC_PROTOCOL_VERSION = '1.0';

const EVENT_CONTRACTS = {
  'meeting:created': { eventType: 'meeting.lifecycle.created', schemaVersion: 1 },
  'meeting:updated': { eventType: 'meeting.lifecycle.updated', schemaVersion: 1 },
  'meeting:deleted': { eventType: 'meeting.lifecycle.deleted', schemaVersion: 1 },
  'room:created': { eventType: 'room.lifecycle.created', schemaVersion: 1 },
  'room:updated': { eventType: 'room.lifecycle.updated', schemaVersion: 1 },
  'room:deleted': { eventType: 'room.lifecycle.deleted', schemaVersion: 1 },
  'notification:event': { eventType: 'notification.push.event', schemaVersion: 1 },
};

function resolveContract(eventName) {
  return EVENT_CONTRACTS[eventName] || {
    eventType: 'generic.event',
    schemaVersion: 1,
  };
}

function persistSyncEvent(eventName, payload, options = {}) {
  const audienceType = options.audienceType || (options.userIds && options.userIds.length ? 'users' : 'all');
  const userIds = options.userIds && options.userIds.length ? options.userIds : null;
  const now = toTimestamp(new Date());

  const result = run(
    `INSERT INTO sync_events (event_name, payload, audience_type, audience_user_ids, created_at)
     VALUES (?, ?, ?, ?, ?)`,
    [eventName, stringifyJSON(payload), audienceType, stringifyJSON(userIds), now]
  );

  // sql.js exposes lastInsertRowid in our db helper.
  return {
    eventId: result.lastInsertRowid,
    createdAt: now,
    eventName,
    payload,
    audienceType,
    userIds,
  };
}

function emitSyncEvent(io, eventRecord) {
  const contract = resolveContract(eventRecord.eventName);

  const envelope = {
    protocolVersion: SYNC_PROTOCOL_VERSION,
    contractVersion: contract.schemaVersion,
    eventType: contract.eventType,
    eventId: eventRecord.eventId,
    eventName: eventRecord.eventName,
    payload: eventRecord.payload,
    createdAt: eventRecord.createdAt,
  };

  if (eventRecord.audienceType === 'all' || !eventRecord.userIds || eventRecord.userIds.length === 0) {
    io.emit('sync:event', envelope);
    return;
  }

  for (const userId of eventRecord.userIds) {
    io.to(`user:${userId}`).emit('sync:event', envelope);
  }
}

function publishSyncEvent(io, eventName, payload, options = {}) {
  const record = persistSyncEvent(eventName, payload, options);
  emitSyncEvent(io, record);
  return record;
}

function isEventVisibleToUser(eventRow, userId) {
  if (eventRow.audience_type === 'all') {
    return true;
  }

  const audienceUsers = parseJSON(eventRow.audience_user_ids, []);
  return Array.isArray(audienceUsers) && audienceUsers.includes(userId);
}

function replayEventsForUser(socket, userId, afterEventId = 0, limit = 300) {
  const cappedLimit = Math.max(1, Math.min(Number(limit) || 300, 1000));
  const afterId = Number(afterEventId) || 0;

  const rows = query(
    `SELECT id, event_name, payload, audience_type, audience_user_ids, created_at
     FROM sync_events
     WHERE id > ?
     ORDER BY id ASC
     LIMIT ?`,
    [afterId, cappedLimit]
  );

  let delivered = 0;
  let lastEventId = afterId;
  for (const row of rows) {
    if (row.id > lastEventId) {
      lastEventId = row.id;
    }

    if (!isEventVisibleToUser(row, userId)) {
      continue;
    }

    const contract = resolveContract(row.event_name);

    socket.emit('sync:event', {
      protocolVersion: SYNC_PROTOCOL_VERSION,
      contractVersion: contract.schemaVersion,
      eventType: contract.eventType,
      eventId: row.id,
      eventName: row.event_name,
      payload: parseJSON(row.payload, {}),
      createdAt: row.created_at,
    });

    delivered += 1;
  }

  const hasMore =
    rows.length >= cappedLimit &&
    Boolean(get('SELECT id FROM sync_events WHERE id > ? LIMIT 1', [lastEventId]));

  const summary = {
    delivered,
    afterEventId: afterId,
    lastEventId,
    hasMore,
  };

  socket.emit('sync:replay:done', summary);
  return summary;
}

function ackEventForUser(userId, eventId) {
  const numericEventId = Number(eventId);
  if (!numericEventId || numericEventId < 1) {
    return;
  }

  const now = toTimestamp(new Date());

  run(
    `INSERT OR REPLACE INTO sync_event_acks (user_id, event_id, acked_at)
     VALUES (?, ?, ?)`,
    [userId, numericEventId, now]
  );
}

function getLastAckedEventId(userId) {
  const row = get(
    `SELECT MAX(event_id) as last_event_id
     FROM sync_event_acks
     WHERE user_id = ?`,
    [userId]
  );

  return Number(row?.last_event_id || 0);
}

module.exports = {
  publishSyncEvent,
  replayEventsForUser,
  ackEventForUser,
  getLastAckedEventId,
};
