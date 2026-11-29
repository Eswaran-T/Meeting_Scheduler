const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const icsService = require('../services/ics');
const {
  parseICS,
  parseVALARM,
  extractAttendeeEmails,
  isCancellation,
  isValidICS,
} = require('../utils/ics-parser');

describe('ICS generation and parsing', () => {
  const sampleMeeting = {
    id: 'mtg-123',
    title: 'Quarterly Planning, Team A; Phase 2',
    description: 'Line 1\nLine 2 & agenda items',
    room_name: 'Conference Room 101',
    start_time: 1735732800, // 2025-01-01T12:00:00Z
    end_time: 1735736400,   // 2025-01-01T13:00:00Z
    sequence: 0,
  };
  const organizer = { email: 'org@example.com', display_name: 'Organizer One' };
  const participant = { email: 'attendee@example.com', display_name: 'Attendee Two' };

  it('generates and round-trip parses a valid RFC 5545 meeting invitation', () => {
    const icsText = icsService.generateMeetingInvitationICS(sampleMeeting, organizer, participant);
    assert.equal(isValidICS(icsText), true);
    assert.equal(isCancellation(icsText), false);

    const parsed = parseICS(icsText);
    assert.equal(parsed.uid, 'mtg-123');
    assert.equal(parsed.method, 'REQUEST');
    assert.equal(parsed.status, 'CONFIRMED');
    assert.equal(parsed.sequence, 0);
    assert.equal(parsed.summary, sampleMeeting.title);
    assert.equal(parsed.location, sampleMeeting.room_name);
    assert.equal(parsed.startTimestamp, sampleMeeting.start_time);
    assert.equal(parsed.endTimestamp, sampleMeeting.end_time);
    assert.equal(parsed.organizer.email, 'org@example.com');
    assert.deepEqual(extractAttendeeEmails(parsed.attendees), ['attendee@example.com']);
    assert.equal(parsed.reminderMinutes, 15);
  });

  it('omits attendee line when participant is same mailbox as organizer and generates attachment metadata', () => {
    const icsText = icsService.generateMeetingInvitationICS(sampleMeeting, organizer, {
      email: 'ORG@example.com',
    });
    const parsed = parseICS(icsText);
    assert.equal(parsed.attendees.length, 0);

    const attachment = icsService.generateICSAttachment(icsText, 'invite.ics', 'REQUEST');
    assert.equal(attachment.filename, 'invite.ics');
    assert.match(attachment.contentType, /text\/calendar/);
    assert.equal(attachment.headers['Content-Class'], 'urn:content-classes:calendarmessage');
  });

  it('generates cancellation ICS with incremented sequence and METHOD:CANCEL', () => {
    const cancelIcs = icsService.generateMeetingCancellationICS(
      { ...sampleMeeting, sequence: 2 },
      organizer,
      participant
    );
    assert.equal(isCancellation(cancelIcs), true);

    const parsed = parseICS(cancelIcs);
    assert.equal(parsed.method, 'CANCEL');
    assert.equal(parsed.status, 'CANCELLED');
    assert.equal(parsed.sequence, 3);
    assert.match(parsed.summary, /^CANCELLED: /);
  });

  it('handles Windows Exchange TZID labels and GMT offset strings cleanly', () => {
    const outlookIcs = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Microsoft Corporation//Outlook 16.0 MIMEDIR//EN',
      'METHOD:REQUEST',
      'BEGIN:VEVENT',
      'UID:exchange-tz-1',
      'DTSTART;TZID="(GMT+05.30) Chennai, Kolkata, Mumbai, New Delhi":20250110T100000',
      'DTEND;TZID="India Standard Time":20250110T110000',
      'SUMMARY:Exchange Timezone Meeting',
      'ORGANIZER;CN=Alice:MAILTO:alice@example.com',
      'END:VEVENT',
      'END:VCALENDAR',
    ].join('\r\n');

    const parsed = parseICS(outlookIcs);
    // 10:00 +05:30 == 04:30 UTC on 2025-01-10
    assert.equal(parsed.startTimestamp, Math.floor(Date.UTC(2025, 0, 10, 4, 30, 0) / 1000));
    assert.equal(parsed.endTimestamp, Math.floor(Date.UTC(2025, 0, 10, 5, 30, 0) / 1000));
  });

  it('rejects malformed or VEVENT-less ICS payloads cleanly', () => {
    assert.equal(isValidICS(null), false);
    assert.equal(isValidICS('garbage payload'), false);
    assert.equal(parseVALARM('-PT30M'), 30);
    assert.equal(parseVALARM('-PT2H'), 120);
    assert.equal(parseVALARM(null), null);

    assert.throws(() => parseICS('not an ics file'), /Failed to parse \.ics file/);

    const noVevent = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nEND:VCALENDAR';
    assert.equal(isValidICS(noVevent), false);
    assert.throws(() => parseICS(noVevent), /No VEVENT component found/);
  });
});
