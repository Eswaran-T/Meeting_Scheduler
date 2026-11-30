const path = require('path');
const dotenv = require('dotenv');

let envLoaded = false;

function loadEnv() {
  if (!envLoaded) {
    if (process.env.SKIP_DOTENV !== 'true') {
      dotenv.config({ path: path.resolve(__dirname, '..', '.env') });
    }
    envLoaded = true;
  }
}

const INSECURE_JWT_PLACEHOLDERS = new Set([
  'your-secret-key-change-this',
  'your-super-secret-jwt-key-change-this-in-production',
  'replace-with-random-64-char-hex-secret',
  'change-me',
  'changeme',
  'secret',
]);

function parseBool(value, defaultValue = false) {
  if (value === undefined || value === null || value === '') {
    return defaultValue;
  }
  return String(value).trim().toLowerCase() === 'true';
}

function parseIntOrDefault(value, defaultValue) {
  if (value === undefined || value === null || value === '') {
    return defaultValue;
  }
  const parsed = Number.parseInt(String(value).trim(), 10);
  return Number.isFinite(parsed) ? parsed : NaN;
}

function parseOptionalInt(value) {
  if (value === undefined || value === null || String(value).trim() === '') {
    return null;
  }
  const parsed = Number.parseInt(String(value).trim(), 10);
  return Number.isFinite(parsed) ? parsed : NaN;
}

function parseList(value) {
  if (!value || !String(value).trim()) {
    return [];
  }
  return String(value)
    .split(',')
    .map((item) => item.trim())
    .filter(Boolean);
}

/**
 * Build a normalized configuration object from environment variables.
 * Reads .env once on first call so CLI utilities and tests share the same defaults.
 */
function getConfig() {
  loadEnv();

  const rawDbPath = process.env.DATABASE_PATH;
  const databasePath = rawDbPath
    ? path.isAbsolute(rawDbPath)
      ? rawDbPath
      : path.resolve(__dirname, '..', rawDbPath)
    : path.resolve(__dirname, '..', 'database', 'meeting_scheduler.db');

  return {
    appName: (process.env.APP_NAME || 'Meeting Scheduler').trim(),
    organizationName: (process.env.ORGANIZATION_NAME || 'Your Organization').trim(),
    nodeEnv: (process.env.NODE_ENV || 'development').trim(),
    port: parseIntOrDefault(process.env.PORT, 3000),
    allowedOrigins: parseList(process.env.ALLOWED_ORIGINS),
    companyDomain: (process.env.COMPANY_DOMAIN || '').trim().toLowerCase(),
    allowedDomain: (process.env.ALLOWED_DOMAIN || '').trim().toLowerCase(),
    databasePath,
    syncEventRetentionDays: parseIntOrDefault(process.env.SYNC_EVENT_RETENTION_DAYS, 7),

    auth: {
      jwtSecret: process.env.JWT_SECRET ? String(process.env.JWT_SECRET).trim() : '',
      jwtExpiry: (process.env.JWT_EXPIRY || '7d').trim(),
      microsoftClientId: (process.env.MICROSOFT_CLIENT_ID || '').trim(),
      microsoftTenantId: (process.env.MICROSOFT_TENANT_ID || 'common').trim(),
    },

    smtp: {
      host: (process.env.SMTP_HOST || '').trim(),
      port: parseIntOrDefault(process.env.SMTP_PORT, 25),
      secure: parseBool(process.env.SMTP_SECURE, false),
      user: (process.env.SMTP_USER || '').trim(),
      password: process.env.SMTP_PASSWORD || '',
      fromName: (process.env.SMTP_FROM_NAME || 'Meeting Scheduler').trim(),
      fromEmail: (process.env.SMTP_FROM_EMAIL || 'noreply@meeting-scheduler.local').trim(),
      tlsRejectUnauthorized: parseBool(process.env.SMTP_TLS_REJECT_UNAUTHORIZED, false),
    },

    exchange: {
      syncEnabled: parseBool(process.env.EXCHANGE_SYNC_ENABLED, false),
      imapHost: (process.env.EXCHANGE_IMAP_HOST || '').trim(),
      imapPort: parseIntOrDefault(process.env.EXCHANGE_IMAP_PORT, 993),
      imapUser: (process.env.EXCHANGE_IMAP_USER || '').trim(),
      imapPassword: process.env.EXCHANGE_IMAP_PASSWORD || '',
      imapTls: parseBool(process.env.EXCHANGE_IMAP_TLS, false),
      imapTlsRejectUnauthorized: parseBool(process.env.EXCHANGE_IMAP_TLS_REJECT_UNAUTHORIZED, false),
      deleteReadMessages: process.env.EXCHANGE_DELETE_READ_MESSAGES !== 'false',
      autoDeleteProcessed: parseBool(process.env.EXCHANGE_AUTO_DELETE_PROCESSED, false),
      deleteImmediately: parseBool(process.env.EXCHANGE_DELETE_IMMEDIATELY, false),
      retentionDays: parseIntOrDefault(process.env.EXCHANGE_RETENTION_DAYS, 7),
      cleanupIntervalHours: parseIntOrDefault(process.env.EXCHANGE_CLEANUP_INTERVAL_HOURS, 6),
      defaultUtcOffsetMinutes: parseOptionalInt(process.env.EXCHANGE_DEFAULT_UTC_OFFSET_MINUTES),
      forceUtcOffsetMinutes: parseOptionalInt(process.env.EXCHANGE_FORCE_UTC_OFFSET_MINUTES),
    },

    reminders: {
      dispatchIntervalSeconds: parseIntOrDefault(process.env.REMINDER_DISPATCH_INTERVAL_SECONDS, 15),
      rebuildIntervalMinutes: parseIntOrDefault(process.env.REMINDER_REBUILD_INTERVAL_MINUTES, 10),
      horizonDays: parseIntOrDefault(process.env.REMINDER_HORIZON_DAYS, 7),
      maxRetryCount: parseIntOrDefault(process.env.REMINDER_MAX_RETRY_COUNT, 3),
      retryBaseSeconds: parseIntOrDefault(process.env.REMINDER_RETRY_BASE_SECONDS, 30),
      catchupWindowSeconds: parseIntOrDefault(process.env.REMINDER_CATCHUP_WINDOW_SECONDS, 3600),
      maxDispatchPerUser: parseIntOrDefault(process.env.REMINDER_MAX_DISPATCH_PER_USER, 5),
      processingStaleSeconds: parseIntOrDefault(process.env.REMINDER_PROCESSING_STALE_SECONDS, 120),
    },

    firebase: {
      projectId: (process.env.FIREBASE_PROJECT_ID || '').trim(),
      privateKeyId: (process.env.FIREBASE_PRIVATE_KEY_ID || '').trim(),
      privateKey: process.env.FIREBASE_PRIVATE_KEY
        ? process.env.FIREBASE_PRIVATE_KEY.replace(/\\n/g, '\n')
        : '',
      clientEmail: (process.env.FIREBASE_CLIENT_EMAIL || '').trim(),
      clientId: (process.env.FIREBASE_CLIENT_ID || '').trim(),
    },
  };
}

function isValidPort(port) {
  return Number.isInteger(port) && port >= 1 && port <= 65535;
}

/**
 * Validate required settings and value ranges at server startup.
 * Throws an Error listing all configuration problems so the server fails fast.
 */
function validateConfig() {
  const cfg = getConfig();
  const errors = [];
  const warnings = [];

  if (!isValidPort(cfg.port)) {
    errors.push('PORT must be an integer between 1 and 65535.');
  }

  if (!cfg.auth.jwtSecret) {
    errors.push('JWT_SECRET is required. Generate one with: node -e "console.log(require(\'crypto\').randomBytes(32).toString(\'hex\'))"');
  } else if (INSECURE_JWT_PLACEHOLDERS.has(cfg.auth.jwtSecret.toLowerCase())) {
    errors.push('JWT_SECRET is set to an insecure example placeholder. Replace it with a strong random secret.');
  } else if (cfg.auth.jwtSecret.length < 32) {
    const msg = 'JWT_SECRET is shorter than 32 characters; use at least 32 characters for adequate security.';
    if (cfg.nodeEnv === 'production') {
      errors.push(msg);
    } else {
      warnings.push(msg);
    }
  }

  if (!isValidPort(cfg.smtp.port)) {
    errors.push('SMTP_PORT must be an integer between 1 and 65535.');
  }

  if (!cfg.smtp.host) {
    warnings.push('SMTP_HOST is not set; outbound email invitations and notifications will fail until configured.');
  }

  if (cfg.exchange.syncEnabled) {
    if (!cfg.exchange.imapHost) {
      errors.push('EXCHANGE_IMAP_HOST is required when EXCHANGE_SYNC_ENABLED=true.');
    }
    if (!isValidPort(cfg.exchange.imapPort)) {
      errors.push('EXCHANGE_IMAP_PORT must be an integer between 1 and 65535 when EXCHANGE_SYNC_ENABLED=true.');
    }
    if (!cfg.exchange.imapUser) {
      errors.push('EXCHANGE_IMAP_USER is required when EXCHANGE_SYNC_ENABLED=true.');
    }
    if (!cfg.exchange.imapPassword) {
      errors.push('EXCHANGE_IMAP_PASSWORD is required when EXCHANGE_SYNC_ENABLED=true.');
    }
  }

  if (Number.isNaN(cfg.exchange.defaultUtcOffsetMinutes)) {
    errors.push('EXCHANGE_DEFAULT_UTC_OFFSET_MINUTES must be an integer offset in minutes (e.g. 330).');
  }
  if (Number.isNaN(cfg.exchange.forceUtcOffsetMinutes)) {
    errors.push('EXCHANGE_FORCE_UTC_OFFSET_MINUTES must be an integer offset in minutes (e.g. 330).');
  }

  const positiveIntChecks = [
    ['SYNC_EVENT_RETENTION_DAYS', cfg.syncEventRetentionDays],
    ['EXCHANGE_RETENTION_DAYS', cfg.exchange.retentionDays],
    ['EXCHANGE_CLEANUP_INTERVAL_HOURS', cfg.exchange.cleanupIntervalHours],
    ['REMINDER_DISPATCH_INTERVAL_SECONDS', cfg.reminders.dispatchIntervalSeconds],
    ['REMINDER_REBUILD_INTERVAL_MINUTES', cfg.reminders.rebuildIntervalMinutes],
    ['REMINDER_HORIZON_DAYS', cfg.reminders.horizonDays],
    ['REMINDER_MAX_RETRY_COUNT', cfg.reminders.maxRetryCount],
    ['REMINDER_RETRY_BASE_SECONDS', cfg.reminders.retryBaseSeconds],
    ['REMINDER_CATCHUP_WINDOW_SECONDS', cfg.reminders.catchupWindowSeconds],
    ['REMINDER_MAX_DISPATCH_PER_USER', cfg.reminders.maxDispatchPerUser],
    ['REMINDER_PROCESSING_STALE_SECONDS', cfg.reminders.processingStaleSeconds],
  ];

  for (const [name, val] of positiveIntChecks) {
    if (!Number.isInteger(val) || val < 1) {
      errors.push(`${name} must be a positive integer.`);
    }
  }

  if (cfg.nodeEnv === 'production' && cfg.allowedOrigins.length === 0) {
    warnings.push('ALLOWED_ORIGINS is empty in production; CORS currently allows requests from any origin.');
  }

  if (errors.length > 0) {
    throw new Error(`Invalid backend configuration:\n  - ${errors.join('\n  - ')}`);
  }

  return { config: cfg, warnings };
}

module.exports = {
  getConfig,
  validateConfig,
  INSECURE_JWT_PLACEHOLDERS,
};
