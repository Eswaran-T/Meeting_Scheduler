// Migration Script: Add M365 Integration Support
// Run this to update existing database with M365 fields

const initSqlJs = require('sql.js');
const fs = require('fs');
const { getConfig } = require('../config/env');

const DB_PATH = getConfig().databasePath;

async function runMigration() {
  console.log('🔄 Starting M365 migration...\n');

  try {
    // Initialize SQL.js
    const SQL = await initSqlJs();
    
    // Load existing database
    const buffer = fs.readFileSync(DB_PATH);
    const db = new SQL.Database(buffer);

    // Helper function to safely add column
    const addColumn = (table, column, definition) => {
      try {
        db.run(`ALTER TABLE ${table} ADD COLUMN ${column} ${definition}`);
        console.log(`✅ Added ${table}.${column}`);
        return true;
      } catch (err) {
        if (err.message.includes('duplicate column name')) {
          console.log(`⏭️  ${table}.${column} already exists`);
          return false;
        } else {
          console.error(`❌ Error adding ${table}.${column}:`, err.message);
          throw err;
        }
      }
    };

    // Helper function to create table
    const createTable = (sql) => {
      try {
        db.run(sql);
        console.log(`✅ Created table`);
        return true;
      } catch (err) {
        if (err.message.includes('already exists')) {
          console.log(`⏭️  Table already exists`);
          return false;
        } else {
          console.error(`❌ Error creating table:`, err.message);
          throw err;
        }
      }
    };

    console.log('📝 Updating users table...');
    addColumn('users', 'password_hash', 'TEXT');
    addColumn('users', 'phone', 'TEXT');
    addColumn('users', 'm365_linked', 'INTEGER NOT NULL DEFAULT 0');
    addColumn('users', 'm365_email', 'TEXT');
    addColumn('users', 'm365_access_token', 'TEXT');
    addColumn('users', 'm365_refresh_token', 'TEXT');
    addColumn('users', 'm365_token_expiry', 'INTEGER');
    addColumn('users', 'm365_calendar_sync_enabled', 'INTEGER NOT NULL DEFAULT 1');
    addColumn('users', 'm365_email_sync_enabled', 'INTEGER NOT NULL DEFAULT 1');
    addColumn('users', 'm365_last_sync', 'INTEGER');
    addColumn('users', 'm365_sync_error', 'TEXT');

    console.log('\n📝 Updating meetings table...');
    addColumn('meetings', 'source', "TEXT NOT NULL DEFAULT 'local'");
    addColumn('meetings', 'source_user_id', 'TEXT');
    addColumn('meetings', 'is_read_only', 'INTEGER NOT NULL DEFAULT 0');
    addColumn('meetings', 'm365_event_id', 'TEXT');
    addColumn('meetings', 'm365_calendar_id', 'TEXT');
    addColumn('meetings', 'last_m365_sync', 'INTEGER');

    console.log('\n📝 Creating email_meetings table...');
    createTable(`
      CREATE TABLE IF NOT EXISTS email_meetings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        email_id TEXT NOT NULL,
        meeting_id TEXT,
        email_subject TEXT,
        email_from TEXT,
        email_received_at TEXT,
        processed_at TEXT,
        FOREIGN KEY (user_id) REFERENCES users(uid),
        FOREIGN KEY (meeting_id) REFERENCES meetings(id)
      )
    `);

    console.log('\n📝 Creating indexes...');
    try {
      db.run('CREATE INDEX IF NOT EXISTS idx_users_m365_linked ON users(m365_linked)');
      console.log('✅ Created index idx_users_m365_linked');
    } catch (err) {
      console.log('⏭️  Index idx_users_m365_linked already exists');
    }

    try {
      db.run('CREATE INDEX IF NOT EXISTS idx_meetings_source ON meetings(source)');
      console.log('✅ Created index idx_meetings_source');
    } catch (err) {
      console.log('⏭️  Index idx_meetings_source already exists');
    }

    try {
      db.run('CREATE INDEX IF NOT EXISTS idx_meetings_m365_event ON meetings(m365_event_id)');
      console.log('✅ Created index idx_meetings_m365_event');
    } catch (err) {
      console.log('⏭️  Index idx_meetings_m365_event already exists');
    }

    // Save updated database
    console.log('\n💾 Saving database...');
    const data = db.export();
    fs.writeFileSync(DB_PATH, Buffer.from(data));
    db.close();

    console.log('\n✅ Migration completed successfully!');
    console.log('\n🎉 Your database now supports:');
    console.log('   - Local email/password authentication');
    console.log('   - Optional Microsoft 365 account linking');
    console.log('   - One-way M365 calendar sync');
    console.log('   - #meeting email detection');
    console.log('   - Meeting source tracking (LOCAL/M365/EMAIL)');
    console.log('\n🚀 You can now restart the server: node server.js\n');

  } catch (error) {
    console.error('\n❌ Migration failed:', error);
    process.exit(1);
  }
}

// Run migration
runMigration();
