/**
 * Populate the local SQLite database with generic sample rooms, users, meetings,
 * notifications, and audit logs for screenshots, demo videos, and local UI testing.
 *
 * Usage:
 *   cd local_backend
 *   npm run seed
 */

const bcrypt = require('bcrypt');
const { initializeDatabase, closeDatabase, run, saveDatabase } = require('./db');
const { runMigrations } = require('./migrations');

const DEMO_PASSWORD = 'DemoPass123!';

function unixAtDayHour(dayOffset, hour, minute = 0) {
  const now = new Date();
  const dt = new Date(
    now.getFullYear(),
    now.getMonth(),
    now.getDate() + dayOffset,
    hour,
    minute,
    0,
    0
  );
  return Math.floor(dt.getTime() / 1000);
}

async function seedDemoDatabase() {
  await initializeDatabase();
  runMigrations();

  const nowSec = Math.floor(Date.now() / 1000);
  const passwordHash = await bcrypt.hash(DEMO_PASSWORD, 10);

  // 1. System settings & active banner announcement
  run(
    `INSERT OR REPLACE INTO system_settings (
      id, organization_name, allowed_domains, require_approval,
      max_meeting_duration, advance_booking_days, allow_recurring_meetings,
      announcement_message, announcement_expiry, blocked_emails, working_hours
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      1,
      'Acme Engineering',
      JSON.stringify(['example.com']),
      0,
      240,
      30,
      1,
      'Welcome to Meeting Scheduler! Rooms on Floor 3 now include dual 4K displays.',
      unixAtDayHour(14, 23, 59),
      JSON.stringify(['blocked-bot@example.com']),
      JSON.stringify({ start: '08:00', end: '20:00' }),
    ]
  );

  // 2. Demo users across all 3 roles (user, admin, superAdmin)
  const users = [
    {
      uid: 'demo-superadmin',
      email: 'admin@example.com',
      displayName: 'Elena Vance',
      department: 'Engineering',
      phone: '+1 555-0101',
      role: 'superAdmin',
      isActive: 1,
    },
    {
      uid: 'demo-admin-alice',
      email: 'alice@example.com',
      displayName: 'Alice Chen',
      department: 'Product',
      phone: '+1 555-0102',
      role: 'admin',
      isActive: 1,
    },
    {
      uid: 'demo-user-bob',
      email: 'bob@example.com',
      displayName: 'Bob Patel',
      department: 'Platform',
      phone: '+1 555-0103',
      role: 'user',
      isActive: 1,
    },
    {
      uid: 'demo-user-carol',
      email: 'carol@example.com',
      displayName: 'Carol Kim',
      department: 'Design',
      phone: '+1 555-0104',
      role: 'user',
      isActive: 1,
    },
    {
      uid: 'demo-user-inactive',
      email: 'former.contractor@example.com',
      displayName: 'Samira Lee',
      department: 'QA',
      phone: '+1 555-0105',
      role: 'user',
      isActive: 0,
    },
  ];

  for (const user of users) {
    run(
      `INSERT OR REPLACE INTO users (
        uid, email, display_name, department, phone, role,
        created_at, last_login, is_active, password_hash, must_change_password,
        notification_enabled, notification_meeting_reminders,
        notification_announcements, notification_reminder_minutes
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 1, 1, 1, 15)`,
      [
        user.uid,
        user.email,
        user.displayName,
        user.department,
        user.phone,
        user.role,
        nowSec - 86400 * 30,
        nowSec - 1800,
        user.isActive,
        passwordHash,
      ]
    );
  }

  // 3. Conference rooms across two buildings
  const rooms = [
    {
      id: 'demo-room-horizon',
      name: 'Horizon Boardroom',
      building: 'Building A',
      floor: '3',
      capacity: 16,
      amenities: ['Projector', 'Video Conferencing', 'Whiteboard', 'AC', 'WiFi'],
      description: 'Executive boardroom equipped with dual displays and spatial audio.',
      isActive: 1,
    },
    {
      id: 'demo-room-atlas',
      name: 'Atlas Conference Room',
      building: 'Building A',
      floor: '2',
      capacity: 10,
      amenities: ['TV Screen', 'Video Conferencing', 'Whiteboard', 'WiFi'],
      description: 'Mid-size engineering & sprint review room.',
      isActive: 1,
    },
    {
      id: 'demo-room-focus',
      name: 'Focus Pod 104',
      building: 'Building A',
      floor: '1',
      capacity: 4,
      amenities: ['WiFi', 'Power Outlets', 'Audio System'],
      description: 'Quiet 4-person huddle room for pair programming and 1:1s.',
      isActive: 1,
    },
    {
      id: 'demo-room-summit',
      name: 'Summit Auditorium',
      building: 'Building B',
      floor: '1',
      capacity: 30,
      amenities: ['Projector', 'Audio System', 'Video Conferencing', 'AC', 'WiFi'],
      description: 'All-hands presentation and architecture talk venue.',
      isActive: 1,
    },
    {
      id: 'demo-room-spark',
      name: 'Spark Design Studio',
      building: 'Building B',
      floor: '2',
      capacity: 8,
      amenities: ['Whiteboard', 'TV Screen', 'WiFi'],
      description: 'Collaborative whiteboard workshop room.',
      isActive: 1,
    },
  ];

  for (const room of rooms) {
    run(
      `INSERT OR REPLACE INTO rooms (
        id, name, building, floor, capacity, amenities, description, is_active, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        room.id,
        room.name,
        room.building,
        room.floor,
        room.capacity,
        JSON.stringify(room.amenities),
        room.description,
        room.isActive,
        nowSec - 86400 * 60,
      ]
    );
  }

  // Clear previous demo meetings/logs/notifications before re-seeding fresh dates
  run(`DELETE FROM scheduled_reminders WHERE meeting_id LIKE 'demo-mtg-%'`);
  run(`DELETE FROM meetings WHERE id LIKE 'demo-mtg-%'`);
  run(`DELETE FROM notifications WHERE user_id LIKE 'demo-%'`);
  run(`DELETE FROM activity_logs WHERE user_id LIKE 'demo-%'`);

  // 4. Meetings (yesterday, today completed/ongoing/upcoming, upcoming week, cancelled, Exchange-synced)
  const meetings = [
    {
      id: 'demo-mtg-yesterday-1',
      title: 'Backend Release Readiness',
      description: 'Final sign-off on SQLite migration scripts and JWT validation.',
      roomId: 'demo-room-atlas',
      roomName: 'Atlas Conference Room',
      organizerId: 'demo-superadmin',
      organizerName: 'Elena Vance',
      organizerEmail: 'admin@example.com',
      startTime: unixAtDayHour(-1, 10, 0),
      endTime: unixAtDayHour(-1, 11, 0),
      participants: ['alice@example.com', 'bob@example.com'],
      status: 'completed',
      priority: 'high',
      agenda: '1. Review smoke test checklist\n2. Verify SMTP relay fallback\n3. Tag v1.0',
      source: 'local',
      isReadOnly: 0,
    },
    {
      id: 'demo-mtg-yesterday-2',
      title: 'UX Polish & Accessibility Audit',
      description: 'Review dark/light contrast tokens and screen-reader labels.',
      roomId: 'demo-room-spark',
      roomName: 'Spark Design Studio',
      organizerId: 'demo-user-carol',
      organizerName: 'Carol Kim',
      organizerEmail: 'carol@example.com',
      startTime: unixAtDayHour(-1, 15, 0),
      endTime: unixAtDayHour(-1, 16, 0),
      participants: ['admin@example.com', 'alice@example.com'],
      status: 'completed',
      priority: 'medium',
      agenda: 'Walk through dashboard and meeting detail cards.',
      source: 'local',
      isReadOnly: 0,
    },
    {
      id: 'demo-mtg-today-morning',
      title: 'Platform Standup',
      description: 'Daily cross-team engineering sync covering mobile and backend tasks.',
      roomId: 'demo-room-focus',
      roomName: 'Focus Pod 104',
      organizerId: 'demo-superadmin',
      organizerName: 'Elena Vance',
      organizerEmail: 'admin@example.com',
      startTime: unixAtDayHour(0, 9, 30),
      endTime: unixAtDayHour(0, 10, 0),
      participants: ['alice@example.com', 'bob@example.com', 'carol@example.com'],
      status: 'completed',
      priority: 'medium',
      agenda: 'Yesterday progress, blockers, today goals.',
      source: 'local',
      isReadOnly: 0,
    },
    {
      id: 'demo-mtg-today-live',
      title: 'Architecture & Exchange Sync Review',
      description: 'Live session reviewing IMAP IDLE reconnection and .ics timezone parsing.',
      roomId: 'demo-room-horizon',
      roomName: 'Horizon Boardroom',
      organizerId: 'demo-superadmin',
      organizerName: 'Elena Vance',
      organizerEmail: 'admin@example.com',
      startTime: nowSec - 900,
      endTime: nowSec + 2700,
      participants: ['alice@example.com', 'bob@example.com'],
      status: 'ongoing',
      priority: 'high',
      agenda: '1. Inspect IMAP listener metrics\n2. Review offline queue replay',
      source: 'exchange',
      isReadOnly: 1,
    },
    {
      id: 'demo-mtg-today-later',
      title: 'Q4 Mobile Roadmap Planning',
      description: 'Prioritize offline caching improvements and push notification telemetry.',
      roomId: 'demo-room-atlas',
      roomName: 'Atlas Conference Room',
      organizerId: 'demo-admin-alice',
      organizerName: 'Alice Chen',
      organizerEmail: 'alice@example.com',
      startTime: nowSec + 5400,
      endTime: nowSec + 9000,
      participants: ['admin@example.com', 'carol@example.com', 'bob@example.com'],
      status: 'scheduled',
      priority: 'high',
      agenda: '1. Milestone timeline\n2. Android/iOS QA targets',
      source: 'local',
      isReadOnly: 0,
    },
    {
      id: 'demo-mtg-tomorrow-1',
      title: 'Infrastructure Security Walkthrough',
      description: 'Review TLS reverse-proxy setup and VPN access rules for remote mobile clients.',
      roomId: 'demo-room-horizon',
      roomName: 'Horizon Boardroom',
      organizerId: 'demo-superadmin',
      organizerName: 'Elena Vance',
      organizerEmail: 'admin@example.com',
      startTime: unixAtDayHour(1, 11, 0),
      endTime: unixAtDayHour(1, 12, 30),
      participants: ['bob@example.com', 'alice@example.com'],
      status: 'scheduled',
      priority: 'high',
      agenda: '1. Nginx WebSocket headers\n2. Certificate renewal schedule',
      source: 'exchange',
      isReadOnly: 1,
    },
    {
      id: 'demo-mtg-tomorrow-2',
      title: 'Design Critique: Room Filter Chips',
      description: 'Iterate on mobile filter drawer and empty-state illustrations.',
      roomId: 'demo-room-spark',
      roomName: 'Spark Design Studio',
      organizerId: 'demo-user-carol',
      organizerName: 'Carol Kim',
      organizerEmail: 'carol@example.com',
      startTime: unixAtDayHour(1, 14, 30),
      endTime: unixAtDayHour(1, 15, 30),
      participants: ['admin@example.com', 'alice@example.com'],
      status: 'scheduled',
      priority: 'low',
      agenda: 'Component spacing & typography contrast check.',
      source: 'local',
      isReadOnly: 0,
    },
    {
      id: 'demo-mtg-week-1',
      title: 'Engineering All-Hands',
      description: 'Monthly technical showcase and open-source launch retrospective.',
      roomId: 'demo-room-summit',
      roomName: 'Summit Auditorium',
      organizerId: 'demo-superadmin',
      organizerName: 'Elena Vance',
      organizerEmail: 'admin@example.com',
      startTime: unixAtDayHour(3, 10, 0),
      endTime: unixAtDayHour(3, 11, 30),
      participants: ['alice@example.com', 'bob@example.com', 'carol@example.com'],
      status: 'scheduled',
      priority: 'medium',
      agenda: '1. Demo walkthrough\n2. Q&A',
      source: 'local',
      isReadOnly: 0,
    },
    {
      id: 'demo-mtg-week-cancelled',
      title: 'Vendor Hardware Demo (Rescheduled)',
      description: 'Cancelled due to shipping delay; will rebook next sprint.',
      roomId: 'demo-room-focus',
      roomName: 'Focus Pod 104',
      organizerId: 'demo-user-bob',
      organizerName: 'Bob Patel',
      organizerEmail: 'bob@example.com',
      startTime: unixAtDayHour(2, 16, 0),
      endTime: unixAtDayHour(2, 16, 45),
      participants: ['admin@example.com'],
      status: 'cancelled',
      priority: 'low',
      agenda: 'Hardware kit overview.',
      source: 'local',
      isReadOnly: 0,
    },
  ];

  for (const m of meetings) {
    run(
      `INSERT INTO meetings (
        id, title, description, room_id, room_name,
        organizer_id, organizer_name, organizer_email,
        start_time, end_time, participant_emails, status, priority,
        agenda, created_at, updated_at, is_recurring, sync_to_calendar,
        exchange_uid, exchange_sequence, source, is_read_only
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 1, ?, 0, ?, ?)`,
      [
        m.id,
        m.title,
        m.description,
        m.roomId,
        m.roomName,
        m.organizerId,
        m.organizerName,
        m.organizerEmail,
        m.startTime,
        m.endTime,
        JSON.stringify(m.participants),
        m.status,
        m.priority,
        m.agenda,
        nowSec - 86400 * 3,
        nowSec - 3600,
        m.id,
        m.source,
        m.isReadOnly,
      ]
    );
  }

  // 5. In-app notifications
  const notifications = [
    {
      userId: 'demo-superadmin',
      type: 'meeting_reminder',
      title: 'Upcoming Meeting: Q4 Mobile Roadmap Planning',
      body: 'Starts today in Atlas Conference Room.',
      isRead: 0,
      createdAt: nowSec - 600,
    },
    {
      userId: 'demo-superadmin',
      type: 'meeting_created',
      title: 'Exchange Sync Imported',
      body: 'Infrastructure Security Walkthrough was synced from IMAP.',
      isRead: 0,
      createdAt: nowSec - 3600,
    },
    {
      userId: 'demo-superadmin',
      type: 'announcement',
      title: 'System Announcement',
      body: 'Rooms on Floor 3 now include dual 4K displays.',
      isRead: 1,
      createdAt: nowSec - 86400,
    },
  ];

  for (const n of notifications) {
    run(
      `INSERT INTO notifications (user_id, type, title, body, is_read, created_at)
       VALUES (?, ?, ?, ?, ?, ?)`,
      [n.userId, n.type, n.title, n.body, n.isRead, n.createdAt]
    );
  }

  // 6. Admin activity logs
  const logs = [
    {
      userId: 'demo-superadmin',
      userEmail: 'admin@example.com',
      action: 'room_created',
      targetType: 'room',
      targetId: 'demo-room-horizon',
      description: 'Created room "Horizon Boardroom" in Building A',
      timestamp: nowSec - 7200,
    },
    {
      userId: 'demo-superadmin',
      userEmail: 'admin@example.com',
      action: 'user_role_changed',
      targetType: 'user',
      targetId: 'demo-admin-alice',
      description: 'Updated Alice Chen role from user to admin',
      timestamp: nowSec - 14400,
    },
    {
      userId: 'demo-superadmin',
      userEmail: 'admin@example.com',
      action: 'settings_updated',
      targetType: 'setting',
      targetId: 'system',
      description: 'Updated allowed domains to [example.com]',
      timestamp: nowSec - 43200,
    },
    {
      userId: 'demo-superadmin',
      userEmail: 'admin@example.com',
      action: 'announcement_sent',
      targetType: 'setting',
      targetId: 'announcement',
      description: 'Published organization announcement banner',
      timestamp: nowSec - 86400,
    },
    {
      userId: 'demo-admin-alice',
      userEmail: 'alice@example.com',
      action: 'meeting_cancelled',
      targetType: 'meeting',
      targetId: 'demo-mtg-week-cancelled',
      description: 'Cancelled "Vendor Hardware Demo (Rescheduled)"',
      timestamp: nowSec - 129600,
    },
  ];

  for (const log of logs) {
    run(
      `INSERT INTO activity_logs (
        user_id, user_email, action, target_type, target_id, description, timestamp
      ) VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [
        log.userId,
        log.userEmail,
        log.action,
        log.targetType,
        log.targetId,
        log.description,
        log.timestamp,
      ]
    );
  }

  saveDatabase();
  closeDatabase();

  console.log('\n🎉 Demo database populated successfully!');
  console.log('   Demo accounts (password for all: DemoPass123!):');
  console.log('   - admin@example.com  (Super Admin)');
  console.log('   - alice@example.com  (Admin)');
  console.log('   - bob@example.com    (User)');
  console.log('   - carol@example.com  (User)');
  console.log(`   Seeded ${rooms.length} rooms, ${meetings.length} meetings, ${notifications.length} notifications, ${logs.length} audit logs.`);
}

seedDemoDatabase().catch((err) => {
  console.error('❌ Demo seed failed:', err);
  process.exit(1);
});
