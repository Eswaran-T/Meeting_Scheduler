// ============================================================================
// EXCHANGE MAILBOX CLEANUP SERVICE
// ============================================================================
// Periodically deletes processed emails from the sync mailbox and trims old DB queue rows.

const Imap = require('node-imap');
const { run } = require('../database/db');
const { getConfig } = require('../config/env');
const { getSafeErrorMessage } = require('../utils/helpers');

let cleanupInterval = null;
let initialCleanupTimeout = null;

/**
 * Open an IMAP INBOX connection with bounded timeouts and clean lifecycle teardown.
 */
function withImapInbox(readonly, handler) {
  const { exchange } = getConfig();
  if (!exchange.imapHost || !exchange.imapUser || !exchange.imapPassword) {
    return Promise.reject(new Error('IMAP credentials are not configured'));
  }

  const imap = new Imap({
    user: exchange.imapUser,
    password: exchange.imapPassword,
    host: exchange.imapHost,
    port: exchange.imapPort,
    tls: exchange.imapTls,
    tlsOptions: { rejectUnauthorized: exchange.imapTlsRejectUnauthorized },
    connTimeout: 15000,
    authTimeout: 15000,
  });

  return new Promise((resolve, reject) => {
    let settled = false;
    const finishResolve = (value) => {
      if (settled) return;
      settled = true;
      try { imap.end(); } catch (_) {}
      resolve(value);
    };
    const finishReject = (err) => {
      if (settled) return;
      settled = true;
      try { imap.end(); } catch (_) {}
      reject(err);
    };

    imap.once('ready', () => {
      imap.openBox('INBOX', readonly, (err, box) => {
        if (err) {
          finishReject(err);
          return;
        }
        handler(imap, box, finishResolve, finishReject);
      });
    });

    imap.once('error', (err) => {
      finishReject(err);
    });

    imap.connect();
  });
}

/**
 * Delete processed or expired emails from the Exchange IMAP INBOX.
 * @returns {Promise<{deleted: number}>}
 */
async function cleanupMailbox() {
  const { exchange } = getConfig();
  if (!exchange.autoDeleteProcessed) {
    console.log('⏭️  Mailbox cleanup disabled');
    return { deleted: 0 };
  }

  console.log('🧹 Starting mailbox cleanup...');

  return withImapInbox(false, (imap, _box, resolve, reject) => {
    let searchCriteria;
    if (exchange.deleteImmediately) {
      searchCriteria = ['SEEN'];
      console.log('🗑️  Deleting all processed (SEEN) messages');
    } else {
      const cutoffDate = new Date();
      cutoffDate.setDate(cutoffDate.getDate() - exchange.retentionDays);
      searchCriteria = [['BEFORE', cutoffDate]];
      console.log(`🗑️  Deleting messages older than ${exchange.retentionDays} days`);
    }

    imap.search(searchCriteria, (err, results) => {
      if (err) {
        console.error('❌ Cleanup: Search error:', getSafeErrorMessage(err));
        reject(err);
        return;
      }

      if (!results || results.length === 0) {
        console.log('✅ Cleanup: No emails to delete');
        resolve({ deleted: 0 });
        return;
      }

      console.log(`🗑️  Cleanup: Found ${results.length} email(s) to delete`);

      imap.addFlags(results, '\\Deleted', (flagErr) => {
        if (flagErr) {
          console.error('❌ Cleanup: Error marking for deletion:', getSafeErrorMessage(flagErr));
          reject(flagErr);
          return;
        }

        imap.expunge((expungeErr) => {
          if (expungeErr) {
            console.error('❌ Cleanup: Error expunging:', getSafeErrorMessage(expungeErr));
            reject(expungeErr);
            return;
          }
          console.log(`✅ Cleanup: Deleted ${results.length} email(s)`);
          resolve({ deleted: results.length });
        });
      });
    });
  });
}

/**
 * Remove processed entries from `exchange_email_queue` older than `exchange.retentionDays`.
 */
function cleanupDatabase() {
  const { exchange } = getConfig();
  const cutoffTimestamp = Math.floor(Date.now() / 1000) - (exchange.retentionDays * 24 * 60 * 60);

  try {
    const result = run(
      'DELETE FROM exchange_email_queue WHERE processed_at < ? AND success = 1',
      [cutoffTimestamp]
    );

    const deleted = result?.changes || 0;
    console.log(`🗑️  Database cleanup: Removed ${deleted} old queue entries`);
    return { deleted };
  } catch (err) {
    const safeMsg = getSafeErrorMessage(err);
    console.error('❌ Database cleanup error:', safeMsg);
    return { deleted: 0, error: safeMsg };
  }
}

/**
 * Start the periodic mailbox and DB queue cleanup timers.
 */
function startCleanupScheduler() {
  const { exchange } = getConfig();
  if (!exchange.autoDeleteProcessed) {
    console.log('⏭️  Mailbox cleanup scheduler disabled');
    return;
  }

  stopCleanupScheduler();

  const intervalHours = exchange.cleanupIntervalHours;
  const intervalMs = intervalHours * 60 * 60 * 1000;

  console.log(`🧹 Starting mailbox cleanup scheduler (every ${intervalHours} hours)`);

  initialCleanupTimeout = setTimeout(() => {
    initialCleanupTimeout = null;
    cleanupMailbox()
      .then((result) => console.log(`✅ Initial cleanup completed: ${result.deleted} emails deleted`))
      .catch((err) => console.error('❌ Initial cleanup error:', getSafeErrorMessage(err)));
    cleanupDatabase();
  }, 30000);

  cleanupInterval = setInterval(() => {
    cleanupMailbox()
      .then((result) => console.log(`✅ Scheduled cleanup completed: ${result.deleted} emails deleted`))
      .catch((err) => console.error('❌ Scheduled cleanup error:', getSafeErrorMessage(err)));
    cleanupDatabase();
  }, intervalMs);
}

/**
 * Cancel all pending mailbox cleanup timers cleanly.
 */
function stopCleanupScheduler() {
  if (initialCleanupTimeout) {
    clearTimeout(initialCleanupTimeout);
    initialCleanupTimeout = null;
  }

  if (cleanupInterval) {
    clearInterval(cleanupInterval);
    cleanupInterval = null;
    console.log('🧹 Mailbox cleanup scheduler stopped');
  }
}

/**
 * Query message counts in the Exchange INBOX.
 * @returns {Promise<{total: number, unread: number, read: number}>}
 */
async function getMailboxStats() {
  return withImapInbox(true, (_imap, box, resolve) => {
    const total = Number(box.messages?.total || 0);
    const unread = Number(box.messages?.new || 0);
    resolve({
      total,
      unread,
      read: Math.max(0, total - unread),
    });
  });
}

module.exports = {
  cleanupMailbox,
  cleanupDatabase,
  startCleanupScheduler,
  stopCleanupScheduler,
  getMailboxStats,
};
