const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const {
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
} = require('../utils/helpers');

describe('utils/helpers', () => {
  it('normalizes and validates emails and domains', () => {
    assert.equal(normalizeEmail('  Alice@Example.COM '), 'alice@example.com');
    assert.equal(normalizeEmail(null), '');

    assert.equal(isValidEmail('alice@example.com'), true);
    assert.equal(isValidEmail('invalid-email'), false);

    assert.equal(isValidDomain('example.com'), true);
    assert.equal(isValidDomain('sub.example.org'), true);
    assert.equal(isValidDomain('bad domain'), false);
    assert.equal(isValidDomain('localhost'), false);
  });

  it('deduplicates and normalizes participant email lists', () => {
    assert.deepEqual(
      normalizeParticipantEmails([' Alice@example.com ', 'bob@example.com', 'alice@example.com', '']),
      ['alice@example.com', 'bob@example.com']
    );
    assert.deepEqual(normalizeParticipantEmails('not-an-array'), []);
    assert.deepEqual(
      parseParticipantEmails('["ONE@Example.com", "one@example.com", "two@example.com"]'),
      ['one@example.com', 'two@example.com']
    );
    assert.deepEqual(parseParticipantEmails('malformed-json'), []);
  });

  it('maps meeting sources and formats DB rows safely without exposing secrets', () => {
    assert.equal(mapMeetingSource('exchange'), 'email');
    assert.equal(mapMeetingSource('microsoft_365'), 'microsoft_365');
    assert.equal(mapMeetingSource('local'), 'local');
    assert.equal(mapMeetingSource(undefined), 'local');

    const meetingDto = formatMeeting({
      id: 'm-1',
      title: 'Sync',
      description: 'Weekly sync',
      room_id: 'r-1',
      room_name: 'Room A',
      organizer_id: 'u-1',
      organizer_name: 'Alice',
      organizer_email: 'alice@example.com',
      start_time: 1700000000,
      end_time: 1700003600,
      participant_emails: '["bob@example.com"]',
      status: 'scheduled',
      priority: 'high',
      created_at: 1699990000,
      updated_at: 1699990000,
      is_recurring: 0,
      source: 'exchange',
      is_read_only: 1,
      sync_to_calendar: 1,
    });
    assert.equal(meetingDto.source, 'email');
    assert.equal(meetingDto.isReadOnly, true);
    assert.deepEqual(meetingDto.participantEmails, ['bob@example.com']);
    assert.equal(formatMeeting(null), null);

    const userDto = formatUserResponse({
      uid: 'u-1',
      email: 'alice@example.com',
      display_name: 'Alice',
      password_hash: '$2b$10$secret',
      role: 'admin',
      is_active: 1,
      must_change_password: 0,
      notification_enabled: 1,
      notification_meeting_reminders: 1,
      notification_announcements: 0,
      notification_reminder_minutes: 15,
    });
    assert.equal(userDto.uid, 'u-1');
    assert.equal('password_hash' in userDto, false);
    assert.equal(userDto.notificationSettings.announcements, false);

    const roomDto = formatRoom({
      id: 'r-1',
      name: 'Boardroom',
      building: 'North',
      floor: '3',
      capacity: 12,
      amenities: '["Projector","WiFi"]',
      is_active: 1,
    });
    assert.deepEqual(roomDto.amenities, ['Projector', 'WiFi']);
    assert.equal(roomDto.isActive, true);
  });

  it('bounds integers, escapes HTML, and extracts credential-free error messages', () => {
    assert.equal(parseBoundedInt('200', 10, 1, 100), 100);
    assert.equal(parseBoundedInt('-5', 10, 1, 100), 1);
    assert.equal(parseBoundedInt('abc', 10, 1, 100), 10);

    assert.equal(escapeHtml('<script>"alert"</script>'), '&lt;script&gt;&quot;alert&quot;&lt;/script&gt;');

    const axiosErr = {
      message: 'Request failed with status 401',
      config: { headers: { Authorization: 'Bearer super-secret-token' } },
      response: { data: { error_description: 'Token expired' } },
    };
    assert.equal(getSafeErrorMessage(axiosErr), 'Token expired');
    assert.equal(getSafeErrorMessage(new Error('Timeout')), 'Timeout');
    assert.equal(getSafeErrorMessage(null), 'Unknown error');
  });
});
