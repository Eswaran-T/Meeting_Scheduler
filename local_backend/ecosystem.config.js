// PM2 Ecosystem File for Production Deployment
// Usage: pm2 start ecosystem.config.js --env production

module.exports = {
  apps: [{
    name: 'meeting-scheduler-api',
    script: './server.js',
    
    // sql.js holds the SQLite DB in memory per process and persists snapshots to disk,
    // so run a single process to avoid split-brain writes across cluster workers.
    instances: 1,
    exec_mode: 'fork',
    
    // Environment
    env: {
      NODE_ENV: 'development',
      PORT: 3000
    },
    env_production: {
      NODE_ENV: 'production',
      PORT: 3000
    },
    
    // Logging
    error_file: './logs/err.log',
    out_file: './logs/out.log',
    log_file: './logs/combined.log',
    time: true,
    
    // Advanced features
    watch: false,  // Set to true in development
    ignore_watch: ['node_modules', 'logs', 'database'],
    max_memory_restart: '500M',
    
    // Auto restart
    autorestart: true,
    max_restarts: 10,
    min_uptime: '10s',
    
    // Graceful shutdown
    kill_timeout: 5000,
    wait_ready: true,
    listen_timeout: 10000,
    
    // Source maps
    source_map_support: true,
    
    // Cron restart (optional - restart every day at 3 AM)
    cron_restart: '0 3 * * *',
  }]
};
