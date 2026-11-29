// ============================================================================
// LOCAL MAIL SERVICE
// ============================================================================
// Sends plain/HTML emails and RFC 5545 calendar invitations via SMTP (Exchange/relay)

const nodemailer = require('nodemailer');
const icsService = require('./ics');
const { getConfig } = require('../config/env');
const { normalizeEmail, escapeHtml, getSafeErrorMessage } = require('../utils/helpers');

const buildUniqueRecipients = (organizer, participants) => {
  const combined = [
    { email: organizer.email, name: organizer.name || organizer.displayName || organizer.display_name },
    ...(participants || []),
  ];

  const seen = new Set();
  const unique = [];

  for (const recipient of combined) {
    const email = normalizeEmail(recipient?.email);
    if (!email || seen.has(email)) {
      continue;
    }

    seen.add(email);
    unique.push({
      ...recipient,
      email,
    });
  }

  return unique;
};

let transporter = null;

/**
 * Create a pooled SMTP transporter from validated runtime configuration.
 */
const createTransporter = () => {
  const { smtp } = getConfig();
  if (!smtp.host) {
    throw new Error('SMTP_HOST is not configured. Set SMTP_HOST in .env before sending emails.');
  }

  const config = {
    host: smtp.host,
    port: smtp.port,
    secure: smtp.secure,
    ...(smtp.user && {
      auth: {
        user: smtp.user,
        pass: smtp.password,
      },
    }),
    tls: {
      rejectUnauthorized: smtp.tlsRejectUnauthorized,
    },
    connectionTimeout: 30000,
    socketTimeout: 30000,
    pool: true,
    maxConnections: 5,
  };

  console.log('Creating SMTP transporter:', {
    host: config.host,
    port: config.port,
    secure: config.secure,
    auth: Boolean(config.auth),
  });

  return nodemailer.createTransport(config);
};

const getTransporter = () => {
  if (!transporter) {
    transporter = createTransporter();
  }
  return transporter;
};

/**
 * Send an email message with optional calendar attachment metadata.
 * Never throws on transport failure; returns `{ success, messageId?, error? }`.
 */
const sendEmail = async (options) => {
  try {
    const attachments = Array.isArray(options.attachments) ? [...options.attachments] : [];
    const calendarAttachmentIndex = attachments.findIndex((attachment) => {
      const filename = String(attachment?.filename || '').toLowerCase();
      const contentType = String(attachment?.contentType || '').toLowerCase();
      return filename.endsWith('.ics') || contentType.includes('text/calendar');
    });

    const calendarAttachment = calendarAttachmentIndex >= 0 ? attachments[calendarAttachmentIndex] : null;
    const nonCalendarAttachments = calendarAttachmentIndex >= 0
      ? attachments.filter((_, index) => index !== calendarAttachmentIndex)
      : attachments;

    const { smtp } = getConfig();
    const mailOptions = {
      from: {
        name: smtp.fromName,
        address: smtp.fromEmail,
      },
      to: options.to,
      subject: options.subject,
      text: options.text || '',
      html: options.html || '',
      attachments: nonCalendarAttachments,
      headers: {
        ...(options.headers || {}),
        ...(calendarAttachment ? { 'Content-Class': 'urn:content-classes:calendarmessage' } : {}),
      },
    };

    if (calendarAttachment) {
      mailOptions.icalEvent = {
        method: calendarAttachment.method || 'REQUEST',
        filename: calendarAttachment.filename || 'meeting.ics',
        content: calendarAttachment.content,
      };
    }

    const result = await getTransporter().sendMail(mailOptions);
    console.log('✅ Email sent successfully:', result.messageId);

    return {
      success: true,
      messageId: result.messageId,
      response: result.response,
    };
  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('❌ Email sending failed:', safeMsg);
    return {
      success: false,
      error: safeMsg,
    };
  }
};

/**
 * Shared dispatch loop for invitation, update, and cancellation calendar emails.
 */
async function dispatchCalendarEmails(meeting, organizer, participants, {
  eventType,
  buildContent,
  buildIcs,
  resolveMethod,
  sequenceLog,
}) {
  const results = [];
  const allRecipients = buildUniqueRecipients(organizer, participants);
  const icsFilename = icsService.generateICSFilename(meeting);

  for (const participant of allRecipients) {
    try {
      const emailContent = buildContent(participant);
      const calendarMethod = resolveMethod(participant);
      const icsContent = buildIcs(participant, calendarMethod);
      const icsAttachment = icsService.generateICSAttachment(icsContent, icsFilename, calendarMethod);

      console.log(
        `📅 ${eventType} calendar payload -> method=${calendarMethod} uid=${meeting.uid || meeting.exchange_uid || meeting.id || 'n/a'} sequence=${sequenceLog}`
      );

      const result = await sendEmail({
        to: participant.email,
        subject: emailContent.subject,
        text: emailContent.text,
        html: emailContent.html,
        headers: {
          'X-Meeting-Scheduler-Origin': 'local-app',
          'X-Meeting-Scheduler-Event-Type': eventType,
        },
        attachments: [icsAttachment],
      });

      results.push({
        email: participant.email,
        success: result.success,
        error: result.error || null,
      });
    } catch (error) {
      const safeMsg = getSafeErrorMessage(error);
      console.error(`Failed to send ${eventType} email:`, safeMsg);
      results.push({
        email: participant.email,
        success: false,
        error: safeMsg,
      });
    }
  }

  return results;
}

/**
 * Send meeting invitation emails with ICS REQUEST/PUBLISH attachments.
 */
const sendMeetingInvitation = (meeting, organizer, participants) =>
  dispatchCalendarEmails(meeting, organizer, participants, {
    eventType: 'invite',
    sequenceLog: meeting.sequence || 0,
    resolveMethod: (participant) =>
      normalizeEmail(participant.email) === normalizeEmail(organizer.email) ? 'PUBLISH' : 'REQUEST',
    buildContent: (participant) => generateMeetingInvitationEmail(meeting, organizer, participant),
    buildIcs: (participant, method) =>
      icsService.generateMeetingInvitationICS(meeting, organizer, participant, { method }),
  });

/**
 * Send meeting update emails with incremented SEQUENCE ICS attachments.
 */
const sendMeetingUpdate = (meeting, organizer, participants, updateType, sequence = 1) =>
  dispatchCalendarEmails(meeting, organizer, participants, {
    eventType: 'update',
    sequenceLog: sequence,
    resolveMethod: (participant) =>
      normalizeEmail(participant.email) === normalizeEmail(organizer.email) ? 'PUBLISH' : 'REQUEST',
    buildContent: (participant) => generateMeetingUpdateEmail(meeting, organizer, participant, updateType),
    buildIcs: (participant, method) =>
      icsService.generateMeetingUpdateICS(meeting, organizer, participant, sequence, { method }),
  });

/**
 * Send meeting cancellation emails with METHOD:CANCEL ICS attachments.
 */
const sendMeetingCancellation = (meeting, organizer, participants) =>
  dispatchCalendarEmails(meeting, organizer, participants, {
    eventType: 'cancel',
    sequenceLog: meeting.sequence || 'n/a',
    resolveMethod: () => 'CANCEL',
    buildContent: (participant) => generateMeetingCancellationEmail(meeting, organizer, participant),
    buildIcs: (participant) => icsService.generateMeetingCancellationICS(meeting, organizer, participant),
  });

const generateMeetingInvitationEmail = (meeting, organizer) => {
  const startDate = new Date(meeting.start_time * 1000);
  const endDate = new Date(meeting.end_time * 1000);
  const subject = `Meeting Invitation: ${meeting.title}`;
  const dateLabel = startDate.toLocaleDateString('en-US', { weekday: 'long', year: 'numeric', month: 'long', day: 'numeric' });
  const timeLabel = `${startDate.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' })} - ${endDate.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' })}`;

  const text = `
You have been invited to a meeting

Title: ${meeting.title}
Organizer: ${organizer.display_name}
Date: ${dateLabel}
Time: ${timeLabel}
Room: ${meeting.room_name || 'Not specified'}

${meeting.description ? `Description:\n${meeting.description}\n` : ''}
Please respond to this invitation through the Meeting Scheduler app.

--
This is an automated message from Meeting Scheduler
  `.trim();

  const html = `
<!DOCTYPE html>
<html>
<head>
  <style>
    body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
    .container { max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background-color: #0078d4; color: white; padding: 20px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background-color: #f9f9f9; padding: 20px; border: 1px solid #ddd; border-radius: 0 0 8px 8px; }
    .detail { margin: 10px 0; }
    .label { font-weight: bold; color: #555; }
    .footer { margin-top: 20px; padding: 15px; background-color: #f0f0f0; font-size: 12px; color: #777; text-align: center; border-radius: 8px; }
    .source-badge { display: inline-block; background-color: #28a745; color: white; padding: 4px 8px; border-radius: 4px; font-size: 11px; margin-left: 8px; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h2>📅 Meeting Invitation</h2>
    </div>
    <div class="content">
      <h3>${escapeHtml(meeting.title)} <span class="source-badge">LOCAL</span></h3>
      <div class="detail"><span class="label">Organizer:</span> ${escapeHtml(organizer.display_name)} (${escapeHtml(organizer.email)})</div>
      <div class="detail"><span class="label">Date:</span> ${escapeHtml(dateLabel)}</div>
      <div class="detail"><span class="label">Time:</span> ${escapeHtml(timeLabel)}</div>
      <div class="detail"><span class="label">Room:</span> ${escapeHtml(meeting.room_name || 'Not specified')}</div>
      ${meeting.description ? `<div class="detail" style="margin-top: 20px;"><span class="label">Description:</span><p>${escapeHtml(meeting.description)}</p></div>` : ''}
      <div style="margin-top: 25px; padding: 15px; background-color: #fff3cd; border-left: 4px solid #ffc107; border-radius: 4px;">
        <strong>📱 Action Required:</strong> Please respond to this invitation through the Meeting Scheduler mobile app.
      </div>
    </div>
    <div class="footer">
      This is an automated message from Meeting Scheduler. Please do not reply to this email.
    </div>
  </div>
</body>
</html>
  `.trim();

  return { subject, text, html };
};

const generateMeetingUpdateEmail = (meeting, organizer, _participant, updateType) => {
  const startDate = new Date(meeting.start_time * 1000);
  const endDate = new Date(meeting.end_time * 1000);

  let updateMessage = 'The meeting has been updated';
  if (updateType === 'time_changed') updateMessage = 'The meeting time has been changed';
  if (updateType === 'room_changed') updateMessage = 'The meeting room has been changed';

  const subject = `Meeting Updated: ${meeting.title}`;
  const dateLabel = startDate.toLocaleDateString();
  const timeLabel = `${startDate.toLocaleTimeString()} - ${endDate.toLocaleTimeString()}`;

  const text = `
Meeting Update

${updateMessage}

Title: ${meeting.title}
Organizer: ${organizer.display_name}
Date: ${dateLabel}
Time: ${timeLabel}
Room: ${meeting.room_name || 'Not specified'}

${meeting.description ? `Description:\n${meeting.description}` : ''}

Please check the Meeting Scheduler app for details.
  `.trim();

  const html = `
<!DOCTYPE html>
<html>
<head>
  <style>
    body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
    .container { max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background-color: #ff9800; color: white; padding: 20px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background-color: #f9f9f9; padding: 20px; border: 1px solid #ddd; border-radius: 0 0 8px 8px; }
    .alert { background-color: #fff3cd; padding: 15px; border-left: 4px solid #ff9800; margin-bottom: 20px; border-radius: 4px; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h2>🔔 Meeting Updated</h2>
    </div>
    <div class="content">
      <div class="alert"><strong>${escapeHtml(updateMessage)}</strong></div>
      <h3>${escapeHtml(meeting.title)}</h3>
      <div><strong>Organizer:</strong> ${escapeHtml(organizer.display_name)}</div>
      <div><strong>Date:</strong> ${escapeHtml(dateLabel)}</div>
      <div><strong>Time:</strong> ${escapeHtml(timeLabel)}</div>
      <div><strong>Room:</strong> ${escapeHtml(meeting.room_name || 'Not specified')}</div>
      ${meeting.description ? `<div><strong>Description:</strong> ${escapeHtml(meeting.description)}</div>` : ''}
    </div>
  </div>
</body>
</html>
  `.trim();

  return { subject, text, html };
};

const generateMeetingCancellationEmail = (meeting, organizer) => {
  const startDate = new Date(meeting.start_time * 1000);
  const subject = `Meeting Cancelled: ${meeting.title}`;
  const scheduledLabel = `${startDate.toLocaleDateString()} at ${startDate.toLocaleTimeString()}`;

  const text = `
Meeting Cancellation

The following meeting has been cancelled:

Title: ${meeting.title}
Organizer: ${organizer.display_name}
Originally scheduled: ${scheduledLabel}

This meeting has been removed from your schedule.
  `.trim();

  const html = `
<!DOCTYPE html>
<html>
<head>
  <style>
    body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
    .container { max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background-color: #dc3545; color: white; padding: 20px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background-color: #f9f9f9; padding: 20px; border: 1px solid #ddd; border-radius: 0 0 8px 8px; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h2>❌ Meeting Cancelled</h2>
    </div>
    <div class="content">
      <p><strong>The following meeting has been cancelled:</strong></p>
      <div><strong>Title:</strong> ${escapeHtml(meeting.title)}</div>
      <div><strong>Organizer:</strong> ${escapeHtml(organizer.display_name)}</div>
      <div><strong>Originally scheduled:</strong> ${escapeHtml(scheduledLabel)}</div>
      <p style="margin-top: 20px;">This meeting has been removed from your schedule.</p>
    </div>
  </div>
</body>
</html>
  `.trim();

  return { subject, text, html };
};

/**
 * Verify SMTP server connectivity and authentication.
 */
const verifyConnection = async () => {
  try {
    await getTransporter().verify();
    console.log('✓ SMTP connection verified successfully');
    return true;
  } catch (error) {
    console.error('✗ SMTP connection verification failed:', getSafeErrorMessage(error));
    return false;
  }
};

module.exports = {
  sendEmail,
  sendMeetingInvitation,
  sendMeetingUpdate,
  sendMeetingCancellation,
  verifyConnection,
};
