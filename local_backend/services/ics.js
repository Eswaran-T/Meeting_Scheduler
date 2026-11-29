// ============================================================================
// ICS (iCalendar) GENERATION SERVICE
// ============================================================================
// Generates RFC 5545 .ics calendar payloads compatible with Outlook / Exchange

const { v4: uuidv4 } = require('uuid');
const { getConfig } = require('../config/env');
const { normalizeEmail } = require('../utils/helpers');

/**
 * Normalize date input to a JS Date.
 * Meetings are stored as Unix seconds in SQLite, while callers may pass ms, Date, or ISO string.
 * @param {Date|number|string} value
 * @returns {Date}
 */
const normalizeDateInput = (value) => {
  if (value instanceof Date) return value;

  if (typeof value === 'number' && Number.isFinite(value)) {
    return new Date(value < 1e12 ? value * 1000 : value);
  }

  return new Date(value);
};

const getOrganizerName = (organizer) =>
  (organizer && (organizer.display_name || organizer.displayName || organizer.name)) || 'Meeting Organizer';

const getParticipantName = (participant) =>
  (participant && (participant.display_name || participant.displayName || participant.name)) || 'Participant';

const isSameMailbox = (a, b) => normalizeEmail(a) === normalizeEmail(b);

const getUid = (meeting) => {
  if (meeting && meeting.uid) return String(meeting.uid);
  if (meeting && meeting.exchange_uid) return String(meeting.exchange_uid);

  // Keep UID equal to the local meeting ID when present so the IMAP listener
  // recognizes local-origin calendar emails and avoids re-import loops.
  if (meeting && meeting.id) return String(meeting.id);

  const fromEmail = getConfig().smtp.fromEmail || 'noreply@meeting-scheduler.local';
  const domain = fromEmail.split('@')[1] || 'meeting-scheduler.local';
  return `meeting-${uuidv4()}@${domain}`;
};

/**
 * Format date as UTC ICS timestamp: YYYYMMDDTHHmmssZ.
 * @param {Date|number|string} date
 * @returns {string}
 */
const formatICSDate = (date) => {
  const d = normalizeDateInput(date);
  const year = d.getUTCFullYear();
  const month = String(d.getUTCMonth() + 1).padStart(2, '0');
  const day = String(d.getUTCDate()).padStart(2, '0');
  const hours = String(d.getUTCHours()).padStart(2, '0');
  const minutes = String(d.getUTCMinutes()).padStart(2, '0');
  const seconds = String(d.getUTCSeconds()).padStart(2, '0');
  return `${year}${month}${day}T${hours}${minutes}${seconds}Z`;
};

const formatICSTimestamp = () => formatICSDate(new Date());

/**
 * Escape special characters in ICS text fields per RFC 5545.
 * @param {string} text
 * @returns {string}
 */
const escapeICSText = (text) => {
  if (!text) return '';

  return String(text)
    .replace(/\\/g, '\\\\')
    .replace(/;/g, '\\;')
    .replace(/,/g, '\\,')
    .replace(/\r?\n/g, '\\n');
};

/**
 * Fold ICS lines to at most 75 characters per RFC 5545.
 * @param {string} line
 * @returns {string}
 */
const foldLine = (line) => {
  if (line.length <= 75) return line;

  const folded = [];
  let remaining = line;

  folded.push(remaining.substring(0, 75));
  remaining = remaining.substring(75);

  while (remaining.length > 0) {
    folded.push(' ' + remaining.substring(0, 74));
    remaining = remaining.substring(74);
  }

  return folded.join('\r\n');
};

/**
 * Shared RFC 5545 VCALENDAR/VEVENT builder for invite, update, and cancellation payloads.
 */
function buildCalendarEventICS({
  meeting,
  organizer,
  participant,
  method = 'REQUEST',
  sequence = 0,
  status = 'CONFIRMED',
  summaryPrefix = '',
  includeCreated = false,
  includeDetailsAndAlarm = true,
  includeRsvp = true,
}) {
  const normalizedMethod = String(method || 'REQUEST').toUpperCase();
  const uid = getUid(meeting);
  const now = formatICSTimestamp();
  const startTime = formatICSDate(meeting.start_time);
  const endTime = formatICSDate(meeting.end_time);
  const organizerName = getOrganizerName(organizer);
  const participantName = getParticipantName(participant);
  const summaryText = `${summaryPrefix}${escapeICSText(meeting.title)}`;

  const lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Meeting Scheduler//EN',
    `METHOD:${normalizedMethod}`,
    'CALSCALE:GREGORIAN',
    'X-WR-CALNAME:Meeting Scheduler',
    'X-MEETING-SCHEDULER-SOURCE:LOCAL-APP',
    'BEGIN:VEVENT',
    foldLine(`UID:${uid}`),
    foldLine(`DTSTAMP:${now}`),
  ];

  if (includeCreated) {
    lines.push(foldLine(`CREATED:${now}`));
  }

  lines.push(
    foldLine(`LAST-MODIFIED:${now}`),
    foldLine(`DTSTART:${startTime}`),
    foldLine(`DTEND:${endTime}`),
    foldLine(`SUMMARY:${summaryText}`),
    'X-MEETING-SCHEDULER-ORIGIN:LOCAL-APP'
  );

  if (includeDetailsAndAlarm && meeting.description) {
    lines.push(foldLine(`DESCRIPTION:${escapeICSText(meeting.description)}`));
  }

  if (includeDetailsAndAlarm && meeting.room_name) {
    lines.push(foldLine(`LOCATION:${escapeICSText(meeting.room_name)}`));
  }

  lines.push(foldLine(`ORGANIZER;CN=${escapeICSText(organizerName)}:MAILTO:${organizer.email}`));
  if (participant?.email && !isSameMailbox(participant.email, organizer.email)) {
    const attendeeLine = includeRsvp
      ? `ATTENDEE;CUTYPE=INDIVIDUAL;CN=${escapeICSText(participantName)};ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:MAILTO:${participant.email}`
      : `ATTENDEE;CUTYPE=INDIVIDUAL;CN=${escapeICSText(participantName)};ROLE=REQ-PARTICIPANT:MAILTO:${participant.email}`;
    lines.push(foldLine(attendeeLine));
  }

  lines.push(`STATUS:${status}`, `SEQUENCE:${sequence}`);

  if (includeDetailsAndAlarm) {
    lines.push(
      'PRIORITY:5',
      'CLASS:PUBLIC',
      'TRANSP:OPAQUE',
      'X-MICROSOFT-CDO-BUSYSTATUS:BUSY',
      'X-MICROSOFT-CDO-INTENDEDSTATUS:BUSY',
      'X-MICROSOFT-DISALLOW-COUNTER:FALSE',
      'BEGIN:VALARM',
      'TRIGGER:-PT15M',
      'ACTION:DISPLAY',
      foldLine(`DESCRIPTION:Reminder: ${escapeICSText(meeting.title)}`),
      'END:VALARM'
    );
  }

  lines.push('END:VEVENT', 'END:VCALENDAR', '');
  return lines.join('\r\n');
}

/**
 * Generate an ICS payload for a new meeting invitation.
 */
const generateMeetingInvitationICS = (meeting, organizer, participant, options = {}) =>
  buildCalendarEventICS({
    meeting,
    organizer,
    participant,
    method: options.method || 'REQUEST',
    sequence: 0,
    status: 'CONFIRMED',
    includeCreated: true,
    includeDetailsAndAlarm: true,
    includeRsvp: true,
  });

/**
 * Generate an ICS payload for a meeting update with incremented SEQUENCE.
 */
const generateMeetingUpdateICS = (meeting, organizer, participant, sequence = 1, options = {}) =>
  buildCalendarEventICS({
    meeting,
    organizer,
    participant,
    method: options.method || 'REQUEST',
    sequence,
    status: 'CONFIRMED',
    includeCreated: false,
    includeDetailsAndAlarm: true,
    includeRsvp: true,
  });

/**
 * Generate an ICS cancellation payload (METHOD:CANCEL).
 */
const generateMeetingCancellationICS = (meeting, organizer, participant) =>
  buildCalendarEventICS({
    meeting,
    organizer,
    participant,
    method: 'CANCEL',
    sequence: Number.isFinite(Number(meeting.sequence)) ? Number(meeting.sequence) + 1 : 1,
    status: 'CANCELLED',
    summaryPrefix: 'CANCELLED: ',
    includeCreated: false,
    includeDetailsAndAlarm: false,
    includeRsvp: false,
  });

/**
 * Build a nodemailer calendar attachment descriptor.
 */
const generateICSAttachment = (icsContent, filename = 'meeting.ics', method = 'REQUEST') => ({
  filename,
  content: icsContent,
  method,
  contentType: `text/calendar; charset=utf-8; method=${method}`,
  contentDisposition: 'attachment',
  headers: {
    'Content-Class': 'urn:content-classes:calendarmessage',
  },
});

/**
 * Generate a safe `.ics` attachment filename derived from the meeting title.
 */
const generateICSFilename = (meeting) => {
  const safeTitle = String(meeting?.title || 'meeting')
    .replace(/[^a-zA-Z0-9]/g, '_')
    .substring(0, 50);

  return `meeting_${safeTitle || 'event'}.ics`;
};

module.exports = {
  generateMeetingInvitationICS,
  generateMeetingUpdateICS,
  generateMeetingCancellationICS,
  generateICSAttachment,
  generateICSFilename,
  formatICSDate,
  escapeICSText,
};
