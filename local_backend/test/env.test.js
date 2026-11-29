const { describe, it, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert/strict');
const { getConfig, validateConfig } = require('../config/env');

describe('config/env', () => {
  const savedEnv = {};
  const managedKeys = [
    'APP_NAME',
    'ORGANIZATION_NAME',
    'NODE_ENV',
    'PORT',
    'JWT_SECRET',
    'ALLOWED_ORIGINS',
    'SMTP_HOST',
    'SMTP_PORT',
    'EXCHANGE_SYNC_ENABLED',
    'EXCHANGE_IMAP_HOST',
    'EXCHANGE_IMAP_PORT',
    'EXCHANGE_IMAP_USER',
    'EXCHANGE_IMAP_PASSWORD',
    'EXCHANGE_DEFAULT_UTC_OFFSET_MINUTES',
    'EXCHANGE_FORCE_UTC_OFFSET_MINUTES',
    'SYNC_EVENT_RETENTION_DAYS',
    'REMINDER_DISPATCH_INTERVAL_SECONDS',
  ];

  beforeEach(() => {
    for (const key of managedKeys) {
      savedEnv[key] = process.env[key];
      delete process.env[key];
    }
  });

  afterEach(() => {
    for (const key of managedKeys) {
      if (savedEnv[key] === undefined) {
        delete process.env[key];
      } else {
        process.env[key] = savedEnv[key];
      }
    }
  });

  it('returns neutral open-source defaults when env vars are unset', () => {
    const cfg = getConfig();
    assert.equal(cfg.appName, 'Meeting Scheduler');
    assert.equal(cfg.organizationName, 'Your Organization');
    assert.equal(cfg.port, 3000);
    assert.equal(cfg.smtp.fromEmail, 'noreply@meeting-scheduler.local');
    assert.equal(cfg.exchange.syncEnabled, false);
    assert.equal(cfg.reminders.dispatchIntervalSeconds, 15);
  });

  it('fails validation when JWT_SECRET is missing or uses an insecure placeholder', () => {
    assert.throws(() => validateConfig(), /JWT_SECRET is required/);

    process.env.JWT_SECRET = 'change-me';
    assert.throws(() => validateConfig(), /insecure example placeholder/);
  });

  it('rejects short JWT secrets in production but allows with warning in development', () => {
    process.env.JWT_SECRET = 'short-secret-value';
    process.env.NODE_ENV = 'development';
    const devResult = validateConfig();
    assert.ok(devResult.warnings.some((w) => w.includes('shorter than 32 characters')));

    process.env.NODE_ENV = 'production';
    assert.throws(() => validateConfig(), /shorter than 32 characters/);
  });

  it('rejects invalid ports, missing Exchange IMAP settings, and invalid intervals', () => {
    process.env.JWT_SECRET = 'a'.repeat(64);
    process.env.PORT = '99999';
    assert.throws(() => validateConfig(), /PORT must be an integer between 1 and 65535/);

    process.env.PORT = '3000';
    process.env.EXCHANGE_SYNC_ENABLED = 'true';
    assert.throws(() => validateConfig(), /EXCHANGE_IMAP_HOST is required/);
    assert.throws(() => validateConfig(), /EXCHANGE_IMAP_USER is required/);
    assert.throws(() => validateConfig(), /EXCHANGE_IMAP_PASSWORD is required/);

    process.env.EXCHANGE_SYNC_ENABLED = 'false';
    process.env.EXCHANGE_DEFAULT_UTC_OFFSET_MINUTES = 'not-a-number';
    assert.throws(() => validateConfig(), /EXCHANGE_DEFAULT_UTC_OFFSET_MINUTES/);

    delete process.env.EXCHANGE_DEFAULT_UTC_OFFSET_MINUTES;
    process.env.SYNC_EVENT_RETENTION_DAYS = '0';
    assert.throws(() => validateConfig(), /SYNC_EVENT_RETENTION_DAYS must be a positive integer/);
  });

  it('passes validation with strong secret and valid IMAP configuration', () => {
    process.env.JWT_SECRET = 'b'.repeat(64);
    process.env.PORT = '3001';
    process.env.SMTP_HOST = 'smtp.example.com';
    process.env.EXCHANGE_SYNC_ENABLED = 'true';
    process.env.EXCHANGE_IMAP_HOST = 'mail.example.com';
    process.env.EXCHANGE_IMAP_PORT = '993';
    process.env.EXCHANGE_IMAP_USER = 'calendar-sync@example.com';
    process.env.EXCHANGE_IMAP_PASSWORD = 'app-password';

    const { config, warnings } = validateConfig();
    assert.equal(config.port, 3001);
    assert.equal(config.exchange.imapPort, 993);
    assert.equal(warnings.length, 0);
  });
});
