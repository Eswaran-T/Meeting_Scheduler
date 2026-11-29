const { describe, it, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert/strict');
const EventEmitter = require('node:events');
const Imap = require('node-imap');

describe('services/exchange-imap-listener', () => {
  const savedEnv = {};
  const keys = [
    'EXCHANGE_SYNC_ENABLED',
    'EXCHANGE_IMAP_HOST',
    'EXCHANGE_IMAP_PORT',
    'EXCHANGE_IMAP_USER',
    'EXCHANGE_IMAP_PASSWORD',
  ];
  let originalConnect;

  beforeEach(() => {
    for (const k of keys) {
      savedEnv[k] = process.env[k];
      delete process.env[k];
    }
    originalConnect = Imap.prototype.connect;
    Imap.prototype.connect = function mockConnect() {
      // Simulate asynchronous socket end without touching network.
      this.state = 'disconnected';
    };
    delete require.cache[require.resolve('../services/exchange-imap-listener')];
  });

  afterEach(() => {
    const listener = require('../services/exchange-imap-listener');
    listener.stopExchangeIMAPListener();
    Imap.prototype.connect = originalConnect;
    for (const k of keys) {
      if (savedEnv[k] === undefined) delete process.env[k];
      else process.env[k] = savedEnv[k];
    }
  });

  it('skips startup when EXCHANGE_SYNC_ENABLED is false or IMAP config is incomplete', () => {
    const listener = require('../services/exchange-imap-listener');
    listener.startExchangeIMAPListener(null);
    assert.equal(listener.getConnectionStatus().connected, false);
    assert.equal(listener.getConnectionStatus().state, 'disconnected');

    process.env.EXCHANGE_SYNC_ENABLED = 'true';
    listener.startExchangeIMAPListener(null);
    assert.equal(listener.getConnectionStatus().connected, false);
  });

  it('connects using mocked node-imap and handles ready/error/stop lifecycle cleanly', () => {
    const createdInstances = [];
    const origOnce = Imap.prototype.once;
    const origOpenBox = Imap.prototype.openBox;

    Imap.prototype.connect = function mockReadyConnect() {
      createdInstances.push(this);
      this.state = 'authenticated';
    };
    Imap.prototype.openBox = (_box, _readOnly, cb) => cb(null, { messages: { total: 0 } });

    try {
      process.env.EXCHANGE_SYNC_ENABLED = 'true';
      process.env.EXCHANGE_IMAP_HOST = 'imap.test.local';
      process.env.EXCHANGE_IMAP_PORT = '993';
      process.env.EXCHANGE_IMAP_USER = 'sync@test.local';
      process.env.EXCHANGE_IMAP_PASSWORD = 'password';

      const listener = require('../services/exchange-imap-listener');
      listener.startExchangeIMAPListener(new EventEmitter());

      assert.equal(createdInstances.length, 1);
      assert.equal(listener.getConnectionStatus().connected, true);

      // Stopping clears active connection and prevents queued reconnects.
      listener.stopExchangeIMAPListener();
      assert.equal(listener.getConnectionStatus().connected, false);
      assert.equal(listener.getConnectionStatus().state, 'disconnected');
    } finally {
      Imap.prototype.once = origOnce;
      Imap.prototype.openBox = origOpenBox;
    }
  });
});
