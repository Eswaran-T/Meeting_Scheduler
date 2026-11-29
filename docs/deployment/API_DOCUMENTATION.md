# Meeting Scheduler API Documentation

## Base URL
```
Production: https://api.yourdomain.com
Development: http://localhost:3000
```

## Authentication

All API requests (except login) require JWT authentication:

```
Authorization: Bearer YOUR_JWT_TOKEN
```

## Endpoints

### Authentication

#### POST /api/auth/login
Login with Microsoft Azure AD

**Request Body:**
```json
{
  "email": "user@example.com",
  "microsoftToken": "azure_ad_token",
  "name": "User Name"
}
```

**Response:**
```json
{
  "success": true,
  "token": "jwt_token",
  "user": {
    "uid": "user_id",
    "email": "user@example.com",
    "displayName": "User Name",
    "role": "user"
  }
}
```

---

### Meetings

#### GET /api/meetings
Get all meetings for authenticated user

**Query Parameters:**
- `status` (optional): `scheduled`, `completed`, `cancelled`
- `startDate` (optional): ISO date string
- `endDate` (optional): ISO date string

**Response:**
```json
{
  "success": true,
  "meetings": [
    {
      "id": "meeting_id",
      "title": "Team Standup",
      "description": "Daily team sync",
      "startTime": "2026-02-08T09:00:00Z",
      "endTime": "2026-02-08T09:30:00Z",
      "status": "scheduled",
      "priority": "medium",
      "roomId": "room_id",
      "roomName": "Conference Room A",
      "organizerId": "user_id",
      "organizerName": "John Doe",
      "participantEmails": ["user1@example.com"],
      "agenda": "Sprint planning",
      "notes": null,
      "syncToCalendar": true,
      "createdAt": "2026-02-01T10:00:00Z",
      "updatedAt": "2026-02-01T10:00:00Z"
    }
  ]
}
```

#### POST /api/meetings
Create a new meeting

**Request Body:**
```json
{
  "title": "Team Meeting",
  "description": "Weekly sync",
  "startTime": "2026-02-10T10:00:00Z",
  "endTime": "2026-02-10T11:00:00Z",
  "roomId": "room_id",
  "priority": "high",
  "participantEmails": ["user1@example.com", "user2@example.com"],
  "agenda": "Project updates",
  "syncToCalendar": true
}
```

**Response:**
```json
{
  "success": true,
  "meeting": { /* meeting object */ }
}
```

#### GET /api/meetings/:id
Get meeting by ID

#### PUT /api/meetings/:id
Update meeting

#### DELETE /api/meetings/:id
Delete meeting (organizer only)

#### POST /api/meetings/:id/status
Update meeting status

**Request Body:**
```json
{
  "status": "completed",  // or "cancelled"
  "notes": "Meeting completed successfully"
}
```

---

### Rooms

#### GET /api/rooms
Get all available rooms

**Response:**
```json
{
  "success": true,
  "rooms": [
    {
      "id": "room_id",
      "name": "Conference Room A",
      "building": "Main Building",
      "floor": "2nd Floor",
      "capacity": 20,
      "facilities": ["Projector", "Whiteboard", "Video Conference"],
      "isActive": true,
      "createdAt": "2026-01-01T00:00:00Z"
    }
  ]
}
```

#### GET /api/rooms/available
Check room availability

**Query Parameters:**
- `startTime`: ISO date string
- `endTime`: ISO date string

**Response:**
```json
{
  "success": true,
  "availableRooms": [/* room objects */]
}
```

---

### Admin Endpoints

#### GET /api/admin/users
Get all users (admin only)

#### PUT /api/admin/users/:id/role
Update user role

**Request Body:**
```json
{
  "role": "admin"  // or "user", "superAdmin"
}
```

#### GET /api/admin/activity-logs
Get activity logs

**Query Parameters:**
- `action` (optional): Filter by action type
- `userId` (optional): Filter by user
- `startDate` (optional): ISO date string
- `endDate` (optional): ISO date string

#### GET /api/admin/reports/meetings
Download meeting reports as CSV

**Query Parameters:**
- `startDate`: ISO date string
- `endDate`: ISO date string
- `type`: `all`, `scheduled`, `completed`, `cancelled`

**Response:** CSV file download

---

### System

#### GET /api/health
Health check endpoint

**Response:**
```json
{
  "status": "ok",
  "timestamp": "2026-02-08T10:00:00Z",
  "uptime": 3600,
  "database": "connected"
}
```

---

## WebSocket Events

Connect to WebSocket server:
```javascript
const socket = io('wss://api.yourdomain.com');
```

### Client → Server Events

#### authenticate
```javascript
socket.emit('authenticate', { token: 'jwt_token' });
```

### Server → Client Events

#### meeting:created
Emitted when a new meeting is created

```javascript
socket.on('meeting:created', (meeting) => {
  console.log('New meeting:', meeting);
});
```

#### meeting:updated
Emitted when a meeting is updated

#### meeting:deleted
Emitted when a meeting is deleted

#### meeting:reminder
Emitted 15 minutes before meeting start

```javascript
socket.on('meeting:reminder', (meeting) => {
  // Show notification
});
```

---

## Error Responses

### 400 Bad Request
```json
{
  "success": false,
  "error": "Invalid request parameters"
}
```

### 401 Unauthorized
```json
{
  "success": false,
  "error": "Unauthorized: No token provided"
}
```

### 403 Forbidden
```json
{
  "success": false,
  "error": "Forbidden: Insufficient permissions"
}
```

### 404 Not Found
```json
{
  "success": false,
  "error": "Resource not found"
}
```

### 500 Internal Server Error
```json
{
  "success": false,
  "error": "Internal server error"
}
```

---

## Rate Limiting

- **Limit**: 100 requests per 15 minutes per IP
- **Response Header**: `X-RateLimit-Remaining`

When limit exceeded:
```json
{
  "success": false,
  "error": "Too many requests, please try again later"
}
```

---

## Testing

Use tools like Postman or curl:

```bash
# Health check
curl https://api.yourdomain.com/api/health

# Login
curl -X POST https://api.yourdomain.com/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"user@example.com","microsoftToken":"token","name":"User"}'

# Get meetings
curl -X GET https://api.yourdomain.com/api/meetings \
  -H "Authorization: Bearer YOUR_JWT_TOKEN"
```

---

**API Version**: 1.0.0  
**Last Updated**: February 8, 2026
