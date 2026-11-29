-- Meeting Scheduler Database Schema
-- SQLite Database

-- Users table
CREATE TABLE IF NOT EXISTS users (
    uid TEXT PRIMARY KEY,
    email TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    photo_url TEXT,
    department TEXT DEFAULT '',
    phone TEXT DEFAULT '',
    role TEXT NOT NULL DEFAULT 'user', -- user, admin, superAdmin
    created_at INTEGER NOT NULL,
    last_login INTEGER NOT NULL,
    is_active INTEGER NOT NULL DEFAULT 1,
    password_hash TEXT, -- For local authentication (email/password)
    must_change_password INTEGER NOT NULL DEFAULT 0, -- Force password change on next login
    fcm_token TEXT,
    fcm_token_updated_at INTEGER,
    -- Notification settings
    notification_enabled INTEGER NOT NULL DEFAULT 1,
    notification_meeting_reminders INTEGER NOT NULL DEFAULT 1,
    notification_announcements INTEGER NOT NULL DEFAULT 1,
    notification_reminder_minutes INTEGER NOT NULL DEFAULT 15,
    -- Permissions (stored as JSON for flexibility)
    permissions TEXT
);

-- Meetings table
CREATE TABLE IF NOT EXISTS meetings (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    room_id TEXT NOT NULL,
    room_name TEXT NOT NULL,
    organizer_id TEXT NOT NULL,
    organizer_name TEXT NOT NULL,
    organizer_email TEXT NOT NULL,
    start_time INTEGER NOT NULL,
    end_time INTEGER NOT NULL,
    participant_emails TEXT NOT NULL, -- JSON array
    status TEXT NOT NULL DEFAULT 'scheduled', -- scheduled, ongoing, completed, cancelled
    priority TEXT NOT NULL DEFAULT 'medium', -- low, medium, high
    agenda TEXT,
    notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    is_recurring INTEGER NOT NULL DEFAULT 0,
    recurrence_rule TEXT,
    -- Google Calendar integration
    google_calendar_event_id TEXT,
    sync_to_calendar INTEGER NOT NULL DEFAULT 1,
    last_calendar_sync INTEGER,
    calendar_sync_error TEXT,
    -- Outlook Calendar integration
    outlook_calendar_event_id TEXT,
    last_outlook_sync INTEGER,
    outlook_sync_error TEXT,
    FOREIGN KEY (organizer_id) REFERENCES users(uid),
    FOREIGN KEY (room_id) REFERENCES rooms(id)
);

-- Rooms table
CREATE TABLE IF NOT EXISTS rooms (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    building TEXT NOT NULL,
    floor TEXT NOT NULL,
    capacity INTEGER NOT NULL,
    amenities TEXT NOT NULL, -- JSON array
    description TEXT,
    is_active INTEGER NOT NULL DEFAULT 1,
    image_url TEXT,
    created_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

-- Activity logs table (for admin audit trail)
CREATE TABLE IF NOT EXISTS activity_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    user_email TEXT NOT NULL,
    action TEXT NOT NULL,
    target_type TEXT NOT NULL, -- user, meeting, room, setting
    target_id TEXT,
    description TEXT NOT NULL,
    old_value TEXT, -- JSON
    new_value TEXT, -- JSON
    timestamp INTEGER NOT NULL,
    FOREIGN KEY (user_id) REFERENCES users(uid)
);

-- System settings table
CREATE TABLE IF NOT EXISTS system_settings (
    id INTEGER PRIMARY KEY CHECK (id = 1), -- Only one row
    organization_name TEXT NOT NULL DEFAULT 'Your Organization',
    allowed_domains TEXT NOT NULL DEFAULT '[]', -- JSON array of allowed domains
    require_approval INTEGER NOT NULL DEFAULT 0,
    max_meeting_duration INTEGER NOT NULL DEFAULT 240,
    advance_booking_days INTEGER NOT NULL DEFAULT 30,
    allow_recurring_meetings INTEGER NOT NULL DEFAULT 1,
    announcement_message TEXT,
    announcement_expiry INTEGER,
    blocked_emails TEXT, -- JSON array
    working_hours TEXT NOT NULL DEFAULT '{"start":"08:00","end":"20:00"}' -- JSON
);

-- Notifications table (for in-app notifications)
CREATE TABLE IF NOT EXISTS notifications (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    type TEXT NOT NULL, -- meeting_reminder, announcement, meeting_update, etc.
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    data TEXT, -- JSON payload
    transport_message_id TEXT,
    is_read INTEGER NOT NULL DEFAULT 0,
    delivered_at INTEGER,
    opened_at INTEGER,
    created_at INTEGER NOT NULL,
    FOREIGN KEY (user_id) REFERENCES users(uid)
);

-- Notification receipts table (device-level delivery/open tracking)
CREATE TABLE IF NOT EXISTS notification_receipts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    transport_message_id TEXT NOT NULL,
    user_id TEXT NOT NULL,
    status TEXT NOT NULL, -- delivered, opened
    source TEXT, -- fcm_foreground, fcm_opened_app, local_tap, etc.
    notification_id INTEGER,
    payload TEXT,
    received_at INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    FOREIGN KEY (user_id) REFERENCES users(uid),
    FOREIGN KEY (notification_id) REFERENCES notifications(id)
);

-- Indexes for performance
CREATE INDEX IF NOT EXISTS idx_users_email ON users(email);
CREATE INDEX IF NOT EXISTS idx_users_role ON users(role);
CREATE INDEX IF NOT EXISTS idx_users_is_active ON users(is_active);

CREATE INDEX IF NOT EXISTS idx_meetings_organizer ON meetings(organizer_id);
CREATE INDEX IF NOT EXISTS idx_meetings_room ON meetings(room_id);
CREATE INDEX IF NOT EXISTS idx_meetings_status ON meetings(status);
CREATE INDEX IF NOT EXISTS idx_meetings_start_time ON meetings(start_time);
CREATE INDEX IF NOT EXISTS idx_meetings_room_status ON meetings(room_id, status);

CREATE INDEX IF NOT EXISTS idx_rooms_is_active ON rooms(is_active);
CREATE INDEX IF NOT EXISTS idx_rooms_building ON rooms(building);

CREATE INDEX IF NOT EXISTS idx_activity_logs_user ON activity_logs(user_id);
CREATE INDEX IF NOT EXISTS idx_activity_logs_timestamp ON activity_logs(timestamp);
CREATE INDEX IF NOT EXISTS idx_activity_logs_action ON activity_logs(action);

CREATE INDEX IF NOT EXISTS idx_notifications_user ON notifications(user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_is_read ON notifications(is_read);

CREATE INDEX IF NOT EXISTS idx_notification_receipts_transport ON notification_receipts(transport_message_id);
CREATE INDEX IF NOT EXISTS idx_notification_receipts_user ON notification_receipts(user_id);
CREATE INDEX IF NOT EXISTS idx_notification_receipts_status ON notification_receipts(status);

-- Insert default system settings
INSERT OR IGNORE INTO system_settings (id, organization_name, allowed_domains)
VALUES (1, 'Your Organization', '[]');
