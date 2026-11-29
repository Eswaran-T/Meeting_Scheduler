const { parseJSON } = require('../database/db');

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const DOMAIN_REGEX = /^[a-zA-Z0-9][a-zA-Z0-9-]{0,61}[a-zA-Z0-9](?:\.[a-zA-Z0-9-]{1,62})*\.[a-zA-Z]{2,}$/;

/**
 * Normalize an email address for case-insensitive lookups and comparisons.
 * @param {string} value
 * @returns {string}
 */
function normalizeEmail(value) {
  return String(value || '').trim().toLowerCase();
}

/**
 * Validate basic email syntax after trimming.
 * @param {string} value
 * @returns {boolean}
 */
function isValidEmail(value) {
  return EMAIL_REGEX.test(normalizeEmail(value));
}

/**
 * Validate domain name syntax.
 * @param {string} value
 * @returns {boolean}
 */
function isValidDomain(value) {
  return DOMAIN_REGEX.test(String(value || '').trim().toLowerCase());
}

/**
 * Normalize and deduplicate a list of participant email strings.
 * @param {unknown} emails
 * @returns {string[]}
 */
function normalizeParticipantEmails(emails) {
  if (!Array.isArray(emails)) {
    return [];
  }

  const normalized = emails
    .map((email) => normalizeEmail(email))
    .filter((email) => email.length > 0);

  return Array.from(new Set(normalized));
}

/**
 * Parse raw JSON array of participant emails safely.
 * @param {string|string[]} rawValue
 * @returns {string[]}
 */
function parseParticipantEmails(rawValue) {
  if (Array.isArray(rawValue)) {
    return normalizeParticipantEmails(rawValue);
  }
  const parsed = parseJSON(rawValue, []);
  return Array.isArray(parsed) ? normalizeParticipantEmails(parsed) : [];
}

/**
 * Map DB meeting source value to the mobile client API enum.
 * @param {string|null|undefined} source
 * @returns {'local'|'email'|'microsoft_365'}
 */
function mapMeetingSource(source) {
  if (source === 'exchange') return 'email';
  if (source === 'microsoft_365') return 'microsoft_365';
  return 'local';
}

/**
 * Format a meeting DB row into the client API DTO.
 * @param {Object|null} meeting
 * @returns {Object|null}
 */
function formatMeeting(meeting) {
  if (!meeting) return null;

  return {
    id: meeting.id,
    title: meeting.title,
    description: meeting.description,
    roomId: meeting.room_id,
    roomName: meeting.room_name,
    organizerId: meeting.organizer_id,
    organizerName: meeting.organizer_name,
    organizerEmail: meeting.organizer_email,
    startTime: meeting.start_time,
    endTime: meeting.end_time,
    participantEmails: parseJSON(meeting.participant_emails, []),
    status: meeting.status,
    priority: meeting.priority,
    agenda: meeting.agenda,
    notes: meeting.notes,
    createdAt: meeting.created_at,
    updatedAt: meeting.updated_at,
    isRecurring: meeting.is_recurring === 1,
    recurrenceRule: meeting.recurrence_rule,
    source: mapMeetingSource(meeting.source),
    isReadOnly: meeting.is_read_only === 1,
    googleCalendarEventId: meeting.google_calendar_event_id,
    syncToCalendar: meeting.sync_to_calendar === 1,
    lastCalendarSync: meeting.last_calendar_sync,
    calendarSyncError: meeting.calendar_sync_error,
    outlookCalendarEventId: meeting.outlook_calendar_event_id,
    lastOutlookSync: meeting.last_outlook_sync,
    outlookSyncError: meeting.outlook_sync_error,
  };
}

/**
 * Format a user DB row into a public profile DTO (never includes secrets/hashes).
 * @param {Object|null} user
 * @returns {Object|null}
 */
function formatUserResponse(user) {
  if (!user) return null;

  return {
    uid: user.uid,
    email: user.email,
    displayName: user.display_name,
    photoUrl: user.photo_url,
    department: user.department,
    phone: user.phone || '',
    role: user.role,
    isActive: user.is_active === 1,
    mustChangePassword: user.must_change_password === 1,
    createdAt: user.created_at,
    lastLogin: user.last_login,
    notificationSettings: {
      enabled: user.notification_enabled === 1,
      meetingReminders: user.notification_meeting_reminders === 1,
      announcements: user.notification_announcements === 1,
      reminderMinutesBefore: user.notification_reminder_minutes,
    },
  };
}

/**
 * Format a room DB row for API responses.
 * @param {Object|null} room
 * @returns {Object|null}
 */
function formatRoom(room) {
  if (!room) return null;

  return {
    id: room.id,
    name: room.name,
    building: room.building,
    floor: room.floor,
    capacity: room.capacity,
    amenities: parseJSON(room.amenities, []),
    description: room.description,
    isActive: room.is_active === 1,
    imageUrl: room.image_url,
    createdAt: room.created_at,
  };
}

/**
 * Parse a bounded integer query parameter safely.
 * @param {unknown} value
 * @param {number} defaultValue
 * @param {number} min
 * @param {number} max
 * @returns {number}
 */
function parseBoundedInt(value, defaultValue, min = 0, max = Number.MAX_SAFE_INTEGER) {
  const parsed = Number.parseInt(String(value ?? ''), 10);
  if (!Number.isFinite(parsed)) return defaultValue;
  return Math.min(Math.max(parsed, min), max);
}

/**
 * Escape HTML special characters before embedding user content in HTML emails.
 * @param {unknown} value
 * @returns {string}
 */
function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/**
 * Extract a concise, credential-free error message for logs and HTTP responses.
 * Avoids serializing Axios request/config objects that may carry Bearer tokens or secrets.
 * @param {unknown} error
 * @returns {string}
 */
function getSafeErrorMessage(error) {
  if (!error) return 'Unknown error';
  if (typeof error === 'string') return error;
  const responseMsg = error.response?.data?.error_description || error.response?.data?.message;
  if (responseMsg) return String(responseMsg);
  if (error.message) return String(error.message);
  return 'Unexpected error';
}

module.exports = {
  normalizeEmail,
  isValidEmail,
  isValidDomain,
  normalizeParticipantEmails,
  parseParticipantEmails,
  mapMeetingSource,
  formatMeeting,
  formatUserResponse,
  formatRoom,
  parseBoundedInt,
  escapeHtml,
  getSafeErrorMessage,
};
