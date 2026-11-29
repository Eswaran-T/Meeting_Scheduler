const { validateConfig } = require('./config/env');
const express = require('express');
const cors = require('cors');
const http = require('http');
const { Server } = require('socket.io');
const jwt = require('jsonwebtoken');
const { initializeDatabase, closeDatabase, get } = require('./database/db');
const {
  replayEventsForUser,
  ackEventForUser,
  getLastAckedEventId,
} = require('./services/realtimeSync');
const { getSession, touchSession } = require('./services/sessionService');
const { getSafeErrorMessage } = require('./utils/helpers');

let validated;
try {
  validated = validateConfig();
} catch (configError) {
  console.error(`❌ ${configError.message}`);
  process.exit(1);
}

const { config, warnings } = validated;
for (const warning of warnings) {
  console.warn(`⚠️  Config warning: ${warning}`);
}

const corsOrigin = config.allowedOrigins.length > 0 ? config.allowedOrigins : '*';

const app = express();
const server = http.createServer(app);
const io = new Server(server, {
  cors: {
    origin: corsOrigin,
    methods: ['GET', 'POST'],
  },
});
const PORT = config.port;

// Make io accessible to routes.
app.set('io', io);

// Baseline HTTP hardening headers and bounded body parsers.
app.disable('x-powered-by');
app.use((req, res, next) => {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  next();
});

app.use(cors({ origin: corsOrigin }));
app.use(express.json({ limit: '1mb' }));
app.use(express.urlencoded({ extended: true, limit: '1mb' }));

// Request logging middleware (method + path only; never logs headers, bodies, or tokens).
app.use((req, res, next) => {
  console.log(`${new Date().toISOString()} - ${req.method} ${req.path}`);
  next();
});

let isShuttingDown = false;

/**
 * Bootstrap database, migrations, HTTP routes, WebSocket auth handlers, and background workers.
 */
async function startServer() {
  try {
    await initializeDatabase();
    const { runMigrations } = require('./database/migrations');
    runMigrations();
  } catch (error) {
    console.error('❌ Failed to initialize database:', getSafeErrorMessage(error));
    process.exit(1);
  }

  // Import routes after DB initialization so module-level DB helpers operate on an open handle.
  const authRoutes = require('./routes/auth');
  const meetingRoutes = require('./routes/meetings');
  const roomRoutes = require('./routes/rooms');
  const adminRoutes = require('./routes/admin');
  const calendarRoutes = require('./routes/calendar');
  const notificationRoutes = require('./routes/notifications');

  app.use('/api/auth', authRoutes);
  app.use('/api/meetings', meetingRoutes);
  app.use('/api/rooms', roomRoutes);
  app.use('/api/admin', adminRoutes);
  app.use('/api/calendar', calendarRoutes);
  app.use('/api/notifications', notificationRoutes);

  app.get('/health', (req, res) => {
    res.json({
      status: 'ok',
      timestamp: new Date().toISOString(),
      uptime: process.uptime(),
    });
  });

  app.get('/', (req, res) => {
    res.json({
      name: `${config.appName} API`,
      version: '1.0.0',
      status: 'running',
    });
  });

  app.use((req, res) => {
    res.status(404).json({
      error: 'Not Found',
      message: `Cannot ${req.method} ${req.path}`,
    });
  });

  app.use((err, req, res, next) => {
    const statusCode = err.status || 500;
    console.error('Unhandled request error:', getSafeErrorMessage(err));
    res.status(statusCode).json({
      error: statusCode >= 500 && config.nodeEnv === 'production'
        ? 'Internal Server Error'
        : (err.message || 'Internal Server Error'),
      ...(config.nodeEnv === 'development' && { stack: err.stack }),
    });
  });

  // Authenticate WebSocket connections with the same JWT + active-session guarantees as HTTP.
  io.use((socket, next) => {
    try {
      const authToken = socket.handshake.auth?.token;
      const headerToken = socket.handshake.headers?.authorization?.replace('Bearer ', '');
      const token = authToken || headerToken;

      if (!token) {
        return next(new Error('Authentication token required'));
      }

      const decoded = jwt.verify(token, config.auth.jwtSecret);
      const dbUser = get(
        'SELECT uid, email, display_name, role, is_active FROM users WHERE uid = ?',
        [decoded.uid]
      );

      if (!dbUser || !dbUser.is_active) {
        return next(new Error('User not found or inactive'));
      }

      const sessionId = decoded.sid;
      const session = sessionId ? getSession(sessionId) : null;
      const now = Math.floor(Date.now() / 1000);
      if (!session || !session.is_active || session.expires_at <= now || session.user_id !== dbUser.uid) {
        return next(new Error('Session expired or revoked'));
      }

      touchSession(sessionId);

      socket.data.user = {
        uid: dbUser.uid,
        email: dbUser.email,
        displayName: dbUser.display_name,
        role: dbUser.role,
        sessionId,
      };

      next();
    } catch (_) {
      next(new Error('Invalid or expired token'));
    }
  });

  io.on('connection', (socket) => {
    const userId = socket.data.user?.uid;
    const sessionId = socket.data.user?.sessionId;
    socket.join(`user:${userId}`);
    if (sessionId) {
      socket.join(`session:${sessionId}`);
    }

    console.log(`✅ Client connected: ${socket.id} (user: ${userId})`);

    socket.emit('sync:connected', {
      userId,
      serverTime: Math.floor(Date.now() / 1000),
      protocolVersion: '1.0',
      lastAckedEventId: getLastAckedEventId(userId),
    });

    socket.on('sync:ack', (data = {}) => {
      try {
        ackEventForUser(userId, data.eventId);
      } catch (error) {
        console.error(`❌ Failed to ack event for user ${userId}:`, getSafeErrorMessage(error));
      }
    });

    socket.on('sync:replay', (data = {}) => {
      try {
        const afterEventId = Number(data.afterEventId) || 0;
        const replaySummary = replayEventsForUser(socket, userId, afterEventId, 500);
        console.log(
          `🔄 Replayed ${replaySummary.delivered} events to user ${userId} after #${afterEventId} (last=${replaySummary.lastEventId}, hasMore=${replaySummary.hasMore})`
        );
      } catch (error) {
        console.error(`❌ Replay failed for user ${userId}:`, getSafeErrorMessage(error));
      }
    });

    socket.on('disconnect', () => {
      console.log(`❌ Client disconnected: ${socket.id} (user: ${userId})`);
    });
  });

  // Listen on 0.0.0.0 so LAN mobile clients can reach the server.
  server.listen(PORT, '0.0.0.0', () => {
    console.log('═══════════════════════════════════════════');
    console.log(`🚀 ${config.appName} Backend`);
    console.log(`📡 Server running on http://localhost:${PORT}`);
    console.log(`📡 Network access: http://0.0.0.0:${PORT}`);
    console.log(`🌍 Environment: ${config.nodeEnv}`);
    console.log(`📊 Database: ${config.databasePath}`);
    console.log('🔌 WebSocket: Enabled');
    console.log('═══════════════════════════════════════════');

    const { startDynamicReminderScheduler } = require('./services/dynamicReminderScheduler');
    startDynamicReminderScheduler();

    if (config.exchange.syncEnabled) {
      const { startExchangeIMAPListener } = require('./services/exchange-imap-listener');
      startExchangeIMAPListener(io);

      const { startCleanupScheduler } = require('./services/exchange-mailbox-cleanup');
      startCleanupScheduler();
    }
  });
}

/**
 * Stop background schedulers, close IMAP/Socket.IO/HTTP transports, and flush SQLite on exit.
 * @param {string} signal
 */
function gracefulShutdown(signal) {
  if (isShuttingDown) return;
  isShuttingDown = true;

  console.log(`\n👋 Received ${signal}; shutting down gracefully...`);

  const forceExitTimer = setTimeout(() => {
    console.error('⏱️  Forced exit after shutdown timeout');
    process.exit(1);
  }, 5000);
  forceExitTimer.unref();

  try {
    const { shutdown: shutdownScheduler } = require('./services/dynamicReminderScheduler');
    shutdownScheduler();
  } catch (err) {
    console.error('Error stopping reminder scheduler:', getSafeErrorMessage(err));
  }

  if (config.exchange.syncEnabled) {
    try {
      const { stopCleanupScheduler } = require('./services/exchange-mailbox-cleanup');
      stopCleanupScheduler();
    } catch (err) {
      console.error('Error stopping cleanup scheduler:', getSafeErrorMessage(err));
    }

    try {
      const { stopExchangeIMAPListener } = require('./services/exchange-imap-listener');
      stopExchangeIMAPListener();
    } catch (err) {
      console.error('Error stopping IMAP listener:', getSafeErrorMessage(err));
    }
  }

  const finalize = () => {
    closeDatabase();
    clearTimeout(forceExitTimer);
    process.exit(0);
  };

  try {
    io.close(() => {
      server.close(finalize);
    });
  } catch (_) {
    finalize();
  }
}

process.on('SIGINT', () => gracefulShutdown('SIGINT'));
process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));

startServer();
