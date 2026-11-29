const { run, query, get, saveDatabase } = require('./db');
const { getConfig } = require('../config/env');

/**
 * Run all database migrations
 */
function runMigrations() {
  console.log('🔄 Checking for database migrations...');
  
  try {
    // Migration 1: Add must_change_password column to users table
    const columns = query(`PRAGMA table_info(users)`);
    const hasMustChangePassword = columns.some(col => col.name === 'must_change_password');
    
    if (!hasMustChangePassword) {
      console.log('  📝 Running migration: Add must_change_password column');
      try {
        run(`ALTER TABLE users ADD COLUMN must_change_password INTEGER NOT NULL DEFAULT 0`);
        console.log('  ✅ Migration completed: must_change_password column added');
      } catch (error) {
        // Column might already exist
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        } else {
          console.log('  ℹ️  Column already exists, skipping');
        }
      }
    } else {
      console.log('  ℹ️  must_change_password column already exists');
    }

    // Migration 1.1: Add phone column to users table
    const hasPhone = columns.some(col => col.name === 'phone');

    if (!hasPhone) {
      console.log('  📝 Running migration: Add phone column to users table');
      try {
        run(`ALTER TABLE users ADD COLUMN phone TEXT DEFAULT ''`);
        console.log('  ✅ Migration completed: phone column added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        } else {
          console.log('  ℹ️  phone column already exists, skipping');
        }
      }
    } else {
      console.log('  ℹ️  phone column already exists');
    }

    // Migration 2: Exchange sync - Add exchange_email_queue table
    const hasExchangeQueue = query(`SELECT name FROM sqlite_master WHERE type='table' AND name='exchange_email_queue'`).length > 0;
    
    if (!hasExchangeQueue) {
      console.log('  📝 Running migration: Create exchange_email_queue table');
      try {
        run(`
          CREATE TABLE IF NOT EXISTS exchange_email_queue (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            message_id TEXT UNIQUE NOT NULL,
            received_at INTEGER NOT NULL,
            processed_at INTEGER,
            ics_data TEXT,
            from_email TEXT,
            subject TEXT,
            success INTEGER DEFAULT 1,
            error TEXT
          )
        `);
        run(`CREATE INDEX IF NOT EXISTS idx_exchange_queue_processed ON exchange_email_queue(processed_at)`);
        run(`CREATE INDEX IF NOT EXISTS idx_exchange_queue_received ON exchange_email_queue(received_at)`);
        console.log('  ✅ Migration completed: exchange_email_queue table created');
      } catch (error) {
        console.error('  ❌ Migration failed:', error.message);
      }
    } else {
      console.log('  ℹ️  exchange_email_queue table already exists');
    }

    // Migration 3: Exchange sync - Add exchange fields to meetings table
    const meetingColumns = query(`PRAGMA table_info(meetings)`);
    const hasExchangeUid = meetingColumns.some(col => col.name === 'exchange_uid');
    
    if (!hasExchangeUid) {
      console.log('  📝 Running migration: Add Exchange fields to meetings table');
      try {
        run(`ALTER TABLE meetings ADD COLUMN exchange_uid TEXT`);
        run(`ALTER TABLE meetings ADD COLUMN exchange_reminder_minutes INTEGER`);
        run(`ALTER TABLE meetings ADD COLUMN exchange_last_modified INTEGER`);
        run(`ALTER TABLE meetings ADD COLUMN exchange_sequence INTEGER DEFAULT 0`);
        run(`ALTER TABLE meetings ADD COLUMN source TEXT DEFAULT 'local'`);
        run(`CREATE UNIQUE INDEX IF NOT EXISTS idx_meetings_exchange_uid ON meetings(exchange_uid)`);
        console.log('  ✅ Migration completed: Exchange fields added to meetings table');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    } else {
      console.log('  ℹ️  Exchange fields already exist in meetings table');
    }

    // Migration 3.5: Add source column if missing (for duplicate prevention)
    const hasSource = meetingColumns.some(col => col.name === 'source');
    if (!hasSource) {
      console.log('  📝 Running migration: Add source column to meetings table');
      try {
        run(`ALTER TABLE meetings ADD COLUMN source TEXT DEFAULT 'local'`);
        console.log('  ✅ Migration completed: source column added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    } else {
      console.log('  ℹ️  source column already exists in meetings table');
    }

    // Migration 3.6: Add is_read_only column if missing (for Exchange meetings)
    const hasIsReadOnly = meetingColumns.some(col => col.name === 'is_read_only');
    if (!hasIsReadOnly) {
      console.log('  📝 Running migration: Add is_read_only column to meetings table');
      try {
        run(`ALTER TABLE meetings ADD COLUMN is_read_only INTEGER DEFAULT 0`);
        console.log('  ✅ Migration completed: is_read_only column added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    } else {
      console.log('  ℹ️  is_read_only column already exists in meetings table');
    }

    // Migration 4: Dynamic reminders - Add scheduled_reminders table
    const hasScheduledReminders = query(`SELECT name FROM sqlite_master WHERE type='table' AND name='scheduled_reminders'`).length > 0;
    
    if (!hasScheduledReminders) {
      console.log('  📝 Running migration: Create scheduled_reminders table');
      try {
        run(`
          CREATE TABLE IF NOT EXISTS scheduled_reminders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            meeting_id TEXT NOT NULL,
            user_id TEXT NOT NULL,
            reminder_time INTEGER NOT NULL,
            reminder_minutes INTEGER NOT NULL,
            status TEXT DEFAULT 'pending',
            created_at INTEGER NOT NULL,
            UNIQUE(meeting_id, user_id, reminder_minutes),
            FOREIGN KEY (meeting_id) REFERENCES meetings(id),
            FOREIGN KEY (user_id) REFERENCES users(uid)
          )
        `);
        run(`CREATE INDEX IF NOT EXISTS idx_scheduled_reminders_status ON scheduled_reminders(status)`);
        run(`CREATE INDEX IF NOT EXISTS idx_scheduled_reminders_time ON scheduled_reminders(reminder_time)`);
        run(`CREATE INDEX IF NOT EXISTS idx_scheduled_reminders_meeting ON scheduled_reminders(meeting_id)`);
        console.log('  ✅ Migration completed: scheduled_reminders table created');
      } catch (error) {
        console.error('  ❌ Migration failed:', error.message);
      }
    } else {
      console.log('  ℹ️  scheduled_reminders table already exists');
    }

    // Migration 4.1: Extend scheduled_reminders for queue retries/observability
    const scheduledReminderColumns = query(`PRAGMA table_info(scheduled_reminders)`);
    const hasRetryCount = scheduledReminderColumns.some(col => col.name === 'retry_count');
    const hasNextAttemptAt = scheduledReminderColumns.some(col => col.name === 'next_attempt_at');
    const hasLastError = scheduledReminderColumns.some(col => col.name === 'last_error');
    const hasSentAt = scheduledReminderColumns.some(col => col.name === 'sent_at');
    const hasUpdatedAt = scheduledReminderColumns.some(col => col.name === 'updated_at');

    if (!hasRetryCount) {
      try {
        run(`ALTER TABLE scheduled_reminders ADD COLUMN retry_count INTEGER NOT NULL DEFAULT 0`);
        console.log('  ✅ Migration completed: scheduled_reminders.retry_count added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    }

    if (!hasNextAttemptAt) {
      try {
        run(`ALTER TABLE scheduled_reminders ADD COLUMN next_attempt_at INTEGER`);
        run(`UPDATE scheduled_reminders SET next_attempt_at = reminder_time WHERE next_attempt_at IS NULL`);
        console.log('  ✅ Migration completed: scheduled_reminders.next_attempt_at added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    }

    if (!hasLastError) {
      try {
        run(`ALTER TABLE scheduled_reminders ADD COLUMN last_error TEXT`);
        console.log('  ✅ Migration completed: scheduled_reminders.last_error added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    }

    if (!hasSentAt) {
      try {
        run(`ALTER TABLE scheduled_reminders ADD COLUMN sent_at INTEGER`);
        console.log('  ✅ Migration completed: scheduled_reminders.sent_at added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    }

    if (!hasUpdatedAt) {
      try {
        run(`ALTER TABLE scheduled_reminders ADD COLUMN updated_at INTEGER`);
        run(`UPDATE scheduled_reminders SET updated_at = created_at WHERE updated_at IS NULL`);
        console.log('  ✅ Migration completed: scheduled_reminders.updated_at added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    }

    run(`CREATE INDEX IF NOT EXISTS idx_scheduled_reminders_status_next_attempt ON scheduled_reminders(status, next_attempt_at)`);
    run(`CREATE INDEX IF NOT EXISTS idx_scheduled_reminders_user_status ON scheduled_reminders(user_id, status)`);

    // Migration 4.2: Dead-letter table for permanently failed reminders
    const hasReminderDeadLetter = query(`SELECT name FROM sqlite_master WHERE type='table' AND name='reminder_dead_letters'`).length > 0;
    if (!hasReminderDeadLetter) {
      try {
        run(`
          CREATE TABLE IF NOT EXISTS reminder_dead_letters (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            reminder_id INTEGER,
            meeting_id TEXT NOT NULL,
            user_id TEXT NOT NULL,
            reminder_minutes INTEGER NOT NULL,
            failure_reason TEXT,
            payload_snapshot TEXT,
            failed_at INTEGER NOT NULL,
            resolved INTEGER NOT NULL DEFAULT 0,
            resolved_at INTEGER,
            FOREIGN KEY (meeting_id) REFERENCES meetings(id),
            FOREIGN KEY (user_id) REFERENCES users(uid)
          )
        `);
        run(`CREATE INDEX IF NOT EXISTS idx_reminder_dead_letters_failed_at ON reminder_dead_letters(failed_at)`);
        run(`CREATE INDEX IF NOT EXISTS idx_reminder_dead_letters_resolved ON reminder_dead_letters(resolved)`);
        console.log('  ✅ Migration completed: reminder_dead_letters table created');
      } catch (error) {
        console.error('  ❌ Migration failed:', error.message);
      }
    } else {
      console.log('  ℹ️  reminder_dead_letters table already exists');
    }

    // Migration 8: User session table for single active login enforcement
    const hasUserSessions = query(`SELECT name FROM sqlite_master WHERE type='table' AND name='user_sessions'`).length > 0;
    if (!hasUserSessions) {
      try {
        run(`
          CREATE TABLE IF NOT EXISTS user_sessions (
            session_id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL,
            issued_at INTEGER NOT NULL,
            expires_at INTEGER NOT NULL,
            last_seen_at INTEGER NOT NULL,
            device_name TEXT,
            platform TEXT,
            app_version TEXT,
            ip_address TEXT,
            user_agent TEXT,
            is_active INTEGER NOT NULL DEFAULT 1,
            revoked_at INTEGER,
            revoke_reason TEXT,
            FOREIGN KEY (user_id) REFERENCES users(uid)
          )
        `);
        run(`CREATE INDEX IF NOT EXISTS idx_user_sessions_user_active ON user_sessions(user_id, is_active)`);
        run(`CREATE INDEX IF NOT EXISTS idx_user_sessions_expires_at ON user_sessions(expires_at)`);
        console.log('  ✅ Migration completed: user_sessions table created');
      } catch (error) {
        console.error('  ❌ Migration failed:', error.message);
      }
    } else {
      console.log('  ℹ️  user_sessions table already exists');
    }

    // Migration 5: Durable real-time sync event log
    const hasSyncEvents = query(`SELECT name FROM sqlite_master WHERE type='table' AND name='sync_events'`).length > 0;
    if (!hasSyncEvents) {
      console.log('  📝 Running migration: Create sync_events table');
      try {
        run(`
          CREATE TABLE IF NOT EXISTS sync_events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            event_name TEXT NOT NULL,
            payload TEXT NOT NULL,
            audience_type TEXT NOT NULL DEFAULT 'all',
            audience_user_ids TEXT,
            created_at INTEGER NOT NULL
          )
        `);
        run(`CREATE INDEX IF NOT EXISTS idx_sync_events_created_at ON sync_events(created_at)`);
        run(`CREATE INDEX IF NOT EXISTS idx_sync_events_audience_type ON sync_events(audience_type)`);
        console.log('  ✅ Migration completed: sync_events table created');
      } catch (error) {
        console.error('  ❌ Migration failed:', error.message);
      }
    } else {
      console.log('  ℹ️  sync_events table already exists');
    }

    // Migration 6: Sync event acknowledgement tracking
    const hasSyncAcks = query(`SELECT name FROM sqlite_master WHERE type='table' AND name='sync_event_acks'`).length > 0;
    if (!hasSyncAcks) {
      console.log('  📝 Running migration: Create sync_event_acks table');
      try {
        run(`
          CREATE TABLE IF NOT EXISTS sync_event_acks (
            user_id TEXT NOT NULL,
            event_id INTEGER NOT NULL,
            acked_at INTEGER NOT NULL,
            PRIMARY KEY (user_id, event_id),
            FOREIGN KEY (user_id) REFERENCES users(uid),
            FOREIGN KEY (event_id) REFERENCES sync_events(id)
          )
        `);
        run(`CREATE INDEX IF NOT EXISTS idx_sync_event_acks_user_event ON sync_event_acks(user_id, event_id)`);
        run(`CREATE INDEX IF NOT EXISTS idx_sync_event_acks_acked_at ON sync_event_acks(acked_at)`);
        console.log('  ✅ Migration completed: sync_event_acks table created');
      } catch (error) {
        console.error('  ❌ Migration failed:', error.message);
      }
    } else {
      console.log('  ℹ️  sync_event_acks table already exists');
    }

    // Migration 7: Keep sync event log bounded (retention)
    try {
      const retentionDays = getConfig().syncEventRetentionDays;
      const cutoff = Math.floor(Date.now() / 1000) - (retentionDays * 24 * 60 * 60);
      run(`DELETE FROM sync_events WHERE created_at < ?`, [cutoff]);
      run(`DELETE FROM sync_event_acks WHERE acked_at < ?`, [cutoff]);
      console.log(`  ✅ Retention cleanup applied for sync tables (${retentionDays} day window)`);
    } catch (error) {
      console.error('  ⚠️ Retention cleanup skipped:', error.message);
    }

    // Migration 9: Notification transport metadata + receipt tracking
    const notificationColumns = query(`PRAGMA table_info(notifications)`);
    const hasTransportMessageId = notificationColumns.some(col => col.name === 'transport_message_id');
    const hasDeliveredAt = notificationColumns.some(col => col.name === 'delivered_at');
    const hasOpenedAt = notificationColumns.some(col => col.name === 'opened_at');

    if (!hasTransportMessageId) {
      try {
        run(`ALTER TABLE notifications ADD COLUMN transport_message_id TEXT`);
        console.log('  ✅ Migration completed: notifications.transport_message_id added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    }

    if (!hasDeliveredAt) {
      try {
        run(`ALTER TABLE notifications ADD COLUMN delivered_at INTEGER`);
        console.log('  ✅ Migration completed: notifications.delivered_at added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    }

    if (!hasOpenedAt) {
      try {
        run(`ALTER TABLE notifications ADD COLUMN opened_at INTEGER`);
        console.log('  ✅ Migration completed: notifications.opened_at added');
      } catch (error) {
        if (!error.message.includes('duplicate column')) {
          console.error('  ❌ Migration failed:', error.message);
        }
      }
    }

    run(`CREATE INDEX IF NOT EXISTS idx_notifications_transport_message_id ON notifications(transport_message_id)`);

    const hasNotificationReceipts = query(`SELECT name FROM sqlite_master WHERE type='table' AND name='notification_receipts'`).length > 0;
    if (!hasNotificationReceipts) {
      try {
        run(`
          CREATE TABLE IF NOT EXISTS notification_receipts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            transport_message_id TEXT NOT NULL,
            user_id TEXT NOT NULL,
            status TEXT NOT NULL,
            source TEXT,
            notification_id INTEGER,
            payload TEXT,
            received_at INTEGER NOT NULL,
            created_at INTEGER NOT NULL,
            FOREIGN KEY (user_id) REFERENCES users(uid),
            FOREIGN KEY (notification_id) REFERENCES notifications(id)
          )
        `);
        run(`CREATE INDEX IF NOT EXISTS idx_notification_receipts_transport ON notification_receipts(transport_message_id)`);
        run(`CREATE INDEX IF NOT EXISTS idx_notification_receipts_user ON notification_receipts(user_id)`);
        run(`CREATE INDEX IF NOT EXISTS idx_notification_receipts_status ON notification_receipts(status)`);
        run(`CREATE INDEX IF NOT EXISTS idx_notification_receipts_received_at ON notification_receipts(received_at)`);
        console.log('  ✅ Migration completed: notification_receipts table created');
      } catch (error) {
        console.error('  ❌ Migration failed:', error.message);
      }
    } else {
      console.log('  ℹ️  notification_receipts table already exists');
    }
    
    // Save database after all migrations
    saveDatabase();
    console.log('✅ Database migrations completed');
  } catch (error) {
    console.error('❌ Migration check failed:', error);
  }
}

module.exports = { runMigrations };
