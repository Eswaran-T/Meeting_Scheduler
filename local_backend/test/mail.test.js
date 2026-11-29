const { describe, it, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert/strict');
const nodemailer = require('nodemailer');

describe('services/mail', () => {
  const sentPayloads = [];
  let shouldFailSend = false;
  let originalCreateTransport;
  let savedSmtpHost;
  let savedSmtpFrom;

  beforeEach(() => {
    sentPayloads.length = 0;
    shouldFailSend = false;
    savedSmtpHost = process.env.SMTP_HOST;
    savedSmtpFrom = process.env.SMTP_FROM_EMAIL;
    process.env.SMTP_HOST = 'smtp.test.local';
    process.env.SMTP_FROM_EMAIL = 'noreply@test.local';

    originalCreateTransport = nodemailer.createTransport;
    nodemailer.createTransport = () => ({
      async sendMail(mailOptions) {
        if (shouldFailSend) {
          throw new Error('SMTP connection timed out');
        }
        sentPayloads.push(mailOptions);
        return { messageId: `<msg-${sentPayloads.length}@test.local>`, response: '250 OK' };
      },
      async verify() {
        return !shouldFailSend;
      },
    });

    // Clear module cache so mail.js uses fresh mocked transporter state per test.
    delete require.cache[require.resolve('../services/mail')];
  });

  afterEach(() => {
    nodemailer.createTransport = originalCreateTransport;
    if (savedSmtpHost === undefined) delete process.env.SMTP_HOST;
    else process.env.SMTP_HOST = savedSmtpHost;

    if (savedSmtpFrom === undefined) delete process.env.SMTP_FROM_EMAIL;
    else process.env.SMTP_FROM_EMAIL = savedSmtpFrom;
  });

  it('sends email via mocked SMTP transporter and embeds .ics payload as icalEvent', async () => {
    const mailService = require('../services/mail');
    const result = await mailService.sendEmail({
      to: 'bob@example.com',
      subject: 'Test Subject',
      text: 'Hello',
      attachments: [
        {
          filename: 'invite.ics',
          content: 'BEGIN:VCALENDAR\r\nEND:VCALENDAR',
          method: 'REQUEST',
          contentType: 'text/calendar; charset=utf-8; method=REQUEST',
        },
      ],
    });

    assert.equal(result.success, true);
    assert.equal(sentPayloads.length, 1);
    assert.equal(sentPayloads[0].icalEvent.method, 'REQUEST');
    assert.equal(sentPayloads[0].attachments.length, 0);
  });

  it('returns { success: false } cleanly on SMTP timeout or missing SMTP_HOST', async () => {
    const mailService = require('../services/mail');
    shouldFailSend = true;

    const failResult = await mailService.sendEmail({ to: 'bob@example.com', subject: 'Hi' });
    assert.equal(failResult.success, false);
    assert.match(failResult.error, /timed out/);

    delete process.env.SMTP_HOST;
    delete require.cache[require.resolve('../services/mail')];
    const unconfiguredMail = require('../services/mail');
    const noHostResult = await unconfiguredMail.sendEmail({ to: 'bob@example.com', subject: 'Hi' });
    assert.equal(noHostResult.success, false);
    assert.match(noHostResult.error, /SMTP_HOST is not configured/);
  });

  it('deduplicates organizer & participant mailboxes and escapes HTML in invitations', async () => {
    const mailService = require('../services/mail');
    const meeting = {
      id: 'mtg-mail-1',
      title: 'Design <Review>',
      description: 'Review <script>alert(1)</script>',
      room_name: 'Room & Co',
      start_time: 1735732800,
      end_time: 1735736400,
    };
    const organizer = { email: 'Alice@Example.com', display_name: 'Alice <Lead>' };
    const participants = [
      { email: 'alice@example.com', name: 'Alice Duplicate' },
      { email: 'bob@example.com', name: 'Bob' },
    ];

    const results = await mailService.sendMeetingInvitation(meeting, organizer, participants);
    assert.equal(results.length, 2);
    assert.deepEqual(results.map((r) => r.email), ['alice@example.com', 'bob@example.com']);
    assert.ok(sentPayloads[0].html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
    assert.equal(await mailService.verifyConnection(), true);
  });
});
