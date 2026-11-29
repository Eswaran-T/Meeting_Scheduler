# Meeting Scheduler - Local Backend

Local LAN backend for Meeting Scheduler built with Node.js, Express, Socket.IO, and `sql.js` SQLite, bridging mobile clients with on-premises Exchange / IMAP / SMTP mail servers.

> For a full step-by-step deployment and TLS/VPN guide, see [docs/server-setup.md](../docs/server-setup.md) and [.env.README.md](./.env.README.md).

## Features

- **Authentication:** Email/password authentication, admin-managed onboarding, session tracking, and optional Microsoft Azure AD token verification
- **Meeting Management:** Full CRUD with room conflict detection and REST + Socket.IO real-time sync
- **Exchange / IMAP & SMTP Integration:** Real-time IMAP IDLE listener for incoming `.ics` calendar events and outbound RFC 5545 invitations/updates/cancellations
- **Room Management:** Room booking and availability checking
- **Admin Panel:** User management, analytics, CSV reports, activity logs, and domain restrictions
- **Notifications:** Dynamic server-side reminder scheduler, delivery receipts, and optional FCM push notifications

## Prerequisites

- Node.js 18+ installed
- npm package manager

## Installation

1. Navigate to the backend directory:
```bash
cd local_backend
```

2. Install dependencies:
```bash
npm install
```

3. Create and configure `.env`:
```bash
cp .env.example .env
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```
Set `JWT_SECRET` (at least 32 characters), `SMTP_HOST`, and optional `EXCHANGE_SYNC_ENABLED=true` settings in `local_backend/.env`.

## Running & Testing

```bash
npm test      # Run offline unit & mocked route test suite
npm run dev   # Start development server with auto-reload
npm start     # Start production server
```

The server listens on `http://localhost:3000` by default (configurable via `PORT`).

## API Documentation

### Authentication Endpoints

#### POST /api/auth/google
Authenticate with Google ID token and receive JWT token.

**Request Body:**
```json
{
  "idToken": "google-id-token-here"
}
```

**Response:**
```json
{
  "token": "jwt-token-here",
  "user": {
    "uid": "user-id",
    "email": "user@example.com",
    "displayName": "User Name",
    "role": "user",
    ...
  }
}
```

#### GET /api/auth/me
Get current user profile (requires authentication).

#### PUT /api/auth/profile
Update user profile.

#### PUT /api/auth/department
Update user department.

#### PUT /api/auth/fcm-token
Update FCM token for push notifications.

#### PUT /api/auth/notification-settings
Update notification preferences.

#### POST /api/auth/logout
Logout and clear FCM token.

### Meeting Endpoints

All meeting endpoints require authentication.

#### GET /api/meetings
Get all meetings with optional filters.

**Query Parameters:**
- `status`: Filter by status (scheduled, ongoing, completed, cancelled)
- `startDate`: Filter by start date (Unix timestamp)
- `endDate`: Filter by end date (Unix timestamp)
- `roomId`: Filter by room ID

#### GET /api/meetings/upcoming
Get upcoming meetings.

#### GET /api/meetings/today
Get today's meetings.

#### GET /api/meetings/date/:date
Get meetings for a specific date.

#### GET /api/meetings/:id
Get specific meeting details.

#### POST /api/meetings
Create a new meeting.

**Request Body:**
```json
{
  "title": "Meeting Title",
  "description": "Meeting description",
  "roomId": "room-id",
  "roomName": "Room Name",
  "startTime": 1706745600,
  "endTime": 1706749200,
  "participantEmails": ["user1@example.com", "user2@example.com"],
  "priority": "medium",
  "agenda": "Meeting agenda",
  "syncToCalendar": true
}
```

#### PUT /api/meetings/:id
Update a meeting (organizer or admin only).

#### PATCH /api/meetings/:id/status
Update meeting status.

#### PATCH /api/meetings/:id/calendar-sync
Update calendar sync information.

#### DELETE /api/meetings/:id
Delete a meeting (organizer or admin only).

### Room Endpoints

#### GET /api/rooms
Get all active rooms.

**Query Parameters:**
- `building`: Filter by building
- `minCapacity`: Minimum capacity
- `amenity`: Filter by amenity

#### GET /api/rooms/all
Get all rooms including inactive (admin only).

#### GET /api/rooms/buildings
Get list of all buildings.

#### GET /api/rooms/amenities
Get list of all amenities.

#### GET /api/rooms/:id
Get specific room details.

#### GET /api/rooms/:id/availability
Check room availability for a time range.

**Query Parameters:**
- `startTime`: Start time (Unix timestamp)
- `endTime`: End time (Unix timestamp)

#### POST /api/rooms
Create a new room (admin only).

#### PUT /api/rooms/:id
Update a room (admin only).

#### PATCH /api/rooms/:id/status
Activate/deactivate a room (admin only).

#### DELETE /api/rooms/:id
Delete a room (admin only).

### Admin Endpoints

All admin endpoints require admin or super admin role.

#### GET /api/admin/users
Get all users.

#### PATCH /api/admin/users/:uid/role
Update user role.

#### PATCH /api/admin/users/:uid/status
Activate/deactivate user.

#### PATCH /api/admin/users/:uid/department
Update user department.

#### GET /api/admin/analytics/users
Get user analytics.

#### GET /api/admin/analytics/meetings
Get meeting analytics.

#### GET /api/admin/analytics/rooms
Get room analytics.

#### GET /api/admin/logs
Get activity logs.

#### GET /api/admin/settings
Get system settings.

#### PUT /api/admin/settings
Update system settings (super admin only).

#### POST /api/admin/settings/announcement
Create an announcement.

#### DELETE /api/admin/settings/announcement
Clear announcement.

#### POST /api/admin/settings/block-email
Block an email address (super admin only).

#### DELETE /api/admin/settings/unblock-email/:email
Unblock an email address (super admin only).

### Notification Endpoints

#### GET /api/notifications
Get user notifications.

#### POST /api/notifications
Create a notification.

#### PATCH /api/notifications/:id/read
Mark notification as read.

#### DELETE /api/notifications/:id
Delete a notification.

#### POST /api/notifications/meeting-created
Notify participants about new meeting.

#### POST /api/notifications/meeting-updated
Notify participants about meeting update.

#### POST /api/notifications/meeting-cancelled
Notify participants about meeting cancellation.

### Calendar Endpoints

#### GET /api/calendar/status
Get calendar connection status.

#### POST /api/calendar/google/connect
Connect Google Calendar.

#### POST /api/calendar/google/disconnect
Disconnect Google Calendar.

#### POST /api/calendar/outlook/connect
Connect Outlook Calendar.

#### POST /api/calendar/outlook/disconnect
Disconnect Outlook Calendar.

## Database

The backend uses SQLite for local data storage. The database file is created automatically at `./database/meeting_scheduler.db`.

### Database Schema

- **users**: User accounts and profiles
- **meetings**: Meeting records with calendar sync info
- **rooms**: Meeting room information
- **activity_logs**: Admin action audit trail
- **system_settings**: Application-wide settings
- **notifications**: In-app notifications

## Security

- JWT tokens for authentication
- Role-based access control (User, Admin, SuperAdmin)
- Domain restriction (@example.com)
- Email blocking capability
- First user automatically becomes SuperAdmin

## Development

### Project Structure

```
local_backend/
├── database/
│   ├── schema.sql          # Database schema
│   └── db.js               # Database connection and helpers
├── middleware/
│   └── auth.js             # Authentication middleware
├── routes/
│   ├── auth.js             # Authentication routes
│   ├── meetings.js         # Meeting management routes
│   ├── rooms.js            # Room management routes
│   ├── admin.js            # Admin panel routes
│   ├── calendar.js         # Calendar integration routes
│   └── notifications.js    # Notification routes
├── .env.example            # Environment variables template
├── .gitignore              # Git ignore file
├── package.json            # Dependencies
└── server.js               # Main server file
```

## Troubleshooting

### Database Issues

If you encounter database errors, delete the database file and restart the server:
```bash
rm database/meeting_scheduler.db
npm start
```

### Port Already in Use

Change the port in `.env`:
```
PORT=3001
```

## License

open-source under this repository license. All rights reserved.
