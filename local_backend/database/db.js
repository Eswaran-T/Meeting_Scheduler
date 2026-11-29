const initSqlJs = require('sql.js');
const fs = require('fs');
const path = require('path');
const { getConfig } = require('../config/env');

const schemaPath = path.join(__dirname, 'schema.sql');

let activeDbPath = null;
let db;
let transactionDepth = 0;

/**
 * Initialize the in-memory sql.js database from disk (if present) and apply base schema.
 */
async function initializeDatabase() {
  try {
    const SQL = await initSqlJs();
    activeDbPath = getConfig().databasePath;

    fs.mkdirSync(path.dirname(activeDbPath), { recursive: true });

    if (fs.existsSync(activeDbPath)) {
      const buffer = fs.readFileSync(activeDbPath);
      db = new SQL.Database(buffer);
      console.log('✅ Loaded existing database');
    } else {
      db = new SQL.Database();
      console.log('✅ Created new database');
    }

    const schema = fs.readFileSync(schemaPath, 'utf8');
    db.run(schema);
    db.run('PRAGMA foreign_keys = ON');

    saveDatabase();
    console.log('✅ Database initialized successfully');
  } catch (error) {
    console.error('❌ Database initialization failed:', error.message);
    throw error;
  }
}

/**
 * Persist the in-memory SQLite database buffer to disk.
 * Deferred automatically while inside an active transaction until outer COMMIT.
 */
function saveDatabase() {
  if (!db) return;
  const targetPath = activeDbPath || getConfig().databasePath;
  try {
    const data = db.export();
    fs.writeFileSync(targetPath, Buffer.from(data));
  } catch (error) {
    console.error('Error saving database:', error.message);
  }
}

/**
 * Flush and close the SQLite database instance cleanly on shutdown.
 */
function closeDatabase() {
  if (!db) return;
  try {
    saveDatabase();
    db.close();
    db = null;
    console.log('✅ Database closed cleanly');
  } catch (error) {
    console.error('Error closing database:', error.message);
  }
}

/**
 * Execute a read query and return all matching row objects.
 * @param {string} sql
 * @param {Array} [params]
 * @returns {Array<Object>}
 */
function query(sql, params = []) {
  const stmt = db.prepare(sql);
  try {
    stmt.bind(params);
    const results = [];
    while (stmt.step()) {
      results.push(stmt.getAsObject());
    }
    return results;
  } catch (error) {
    console.error('Database query error:', error.message);
    throw error;
  } finally {
    stmt.free();
  }
}

/**
 * Execute a read query and return the first matching row or null.
 * @param {string} sql
 * @param {Array} [params]
 * @returns {Object|null}
 */
function get(sql, params = []) {
  const stmt = db.prepare(sql);
  try {
    stmt.bind(params);
    return stmt.step() ? stmt.getAsObject() : null;
  } catch (error) {
    console.error('Database get error:', error.message);
    throw error;
  } finally {
    stmt.free();
  }
}

/**
 * Execute a mutating SQL statement (INSERT/UPDATE/DELETE) and persist to disk.
 * @param {string} sql
 * @param {Array} [params]
 * @returns {{changes: number, lastInsertRowid: number}}
 */
function run(sql, params = []) {
  const stmt = db.prepare(sql);
  try {
    stmt.bind(params);
    stmt.step();
    const changes = db.getRowsModified();
    let lastInsertRowid = db.lastInsertRowid;
    if (lastInsertRowid === undefined) {
      const row = get('SELECT last_insert_rowid() AS id');
      lastInsertRowid = row ? row.id : undefined;
    }
    return { changes, lastInsertRowid };
  } catch (error) {
    console.error('Database write error:', error.message);
    throw error;
  } finally {
    stmt.free();
    if (transactionDepth === 0) {
      saveDatabase();
    }
  }
}

/**
 * Execute a synchronous callback inside an atomic SQLite transaction.
 * Supports nested calls cleanly without flushing intermediate disk snapshots.
 * @template T
 * @param {() => T} callback
 * @returns {T}
 */
function transaction(callback) {
  const isOuter = transactionDepth === 0;
  transactionDepth += 1;
  try {
    if (isOuter) {
      db.run('BEGIN TRANSACTION');
    }
    const result = callback();
    if (isOuter) {
      db.run('COMMIT');
      saveDatabase();
    }
    return result;
  } catch (error) {
    if (isOuter) {
      try {
        db.run('ROLLBACK');
      } catch (_) {
        // Ignore rollback failure when transaction already aborted.
      }
    }
    throw error;
  } finally {
    transactionDepth -= 1;
  }
}

/**
 * Convert a Date/timestamp value to Unix seconds.
 * @param {Date|number|string} date
 * @returns {number}
 */
function toTimestamp(date) {
  const d = date instanceof Date ? date : new Date(date);
  return Math.floor(d.getTime() / 1000);
}

/**
 * Convert Unix seconds to a JS Date.
 * @param {number} timestamp
 * @returns {Date}
 */
function fromTimestamp(timestamp) {
  return new Date(Number(timestamp) * 1000);
}

/**
 * Safely parse JSON text with a fallback default.
 * @template T
 * @param {string|null|undefined} value
 * @param {T} [defaultValue]
 * @returns {T}
 */
function parseJSON(value, defaultValue = null) {
  if (!value) return defaultValue;
  if (typeof value !== 'string') return value;
  try {
    return JSON.parse(value);
  } catch (error) {
    console.error('JSON parse error:', error.message);
    return defaultValue;
  }
}

/**
 * Serialize a value to JSON or null when undefined/null.
 * @param {unknown} value
 * @returns {string|null}
 */
function stringifyJSON(value) {
  if (value === null || value === undefined) return null;
  return JSON.stringify(value);
}

module.exports = {
  get db() {
    return db;
  },
  initializeDatabase,
  closeDatabase,
  query,
  get,
  run,
  transaction,
  saveDatabase,
  toTimestamp,
  fromTimestamp,
  parseJSON,
  stringifyJSON,
};
