// ============================================================================
// MICROSOFT 365 SYNC SERVICE
// ============================================================================
// One-way sync from Microsoft 365 to our app
// Features:
// 1. Sync calendar events from M365 → local database
// 2. Scan emails for #meeting tag and create meetings from them
// 3. Auto-refresh expired tokens
// ============================================================================

const axios = require('axios');
const { get, run, query, toTimestamp, parseJSON, stringifyJSON } = require('../database/db');
const { v4: uuidv4 } = require('uuid');
const { getSafeErrorMessage } = require('../utils/helpers');

const M365_HTTP_TIMEOUT_MS = 15000;
let periodicSyncInterval = null;

/**
 * Refresh M365 access token if expired
 */
const refreshTokenIfNeeded = async (user) => {
  const now = toTimestamp(new Date());
  
  // Check if token is expired or will expire in next 5 minutes
  if (user.m365_token_expiry && user.m365_token_expiry > now + 300) {
    return user.m365_access_token; // Token still valid
  }

  // Get M365 settings
  const settings = get('SELECT m365_client_id, m365_client_secret, m365_tenant_id FROM system_settings WHERE id = 1');
  
  if (!settings || !settings.m365_client_id || !settings.m365_client_secret) {
    throw new Error('M365 not properly configured');
  }

  try {
    // Refresh token
    const tokenResponse = await axios.post(
      `https://login.microsoftonline.com/${settings.m365_tenant_id}/oauth2/v2.0/token`,
      new URLSearchParams({
        client_id: settings.m365_client_id,
        client_secret: settings.m365_client_secret,
        refresh_token: user.m365_refresh_token,
        grant_type: 'refresh_token'
      }),
      {
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded'
        },
        timeout: M365_HTTP_TIMEOUT_MS
      }
    );

    const { access_token, refresh_token, expires_in } = tokenResponse.data;
    const tokenExpiry = now + expires_in;

    // Update tokens in database
    run(
      `UPDATE users SET 
        m365_access_token = ?,
        m365_refresh_token = ?,
        m365_token_expiry = ?
       WHERE uid = ?`,
      [access_token, refresh_token || user.m365_refresh_token, tokenExpiry, user.uid]
    );

    console.log(`✓ Refreshed M365 token for user=${user.uid}`);
    return access_token;

  } catch (error) {
    console.error(`✗ Failed to refresh M365 token for user=${user.uid}:`, getSafeErrorMessage(error));
    
    // Mark account as requiring re-link
    run(
      `UPDATE users SET 
        m365_linked = 0,
        m365_sync_error = 'Token refresh failed - please re-link your account'
       WHERE uid = ?`,
      [user.uid]
    );
    
    throw new Error('Token refresh failed - user needs to re-link account');
  }
};

/**
 * Sync calendar events from M365 for a specific user
 */
const syncCalendarForUser = async (userId) => {
  try {
    // Get user data
    const user = get(`
      SELECT * FROM users 
      WHERE uid = ? AND m365_linked = 1 AND m365_calendar_sync_enabled = 1
    `, [userId]);

    if (!user) {
      console.log('User not found or M365 calendar sync not enabled');
      return { success: false, error: 'User not configured for M365 sync' };
    }

    // Refresh token if needed
    const accessToken = await refreshTokenIfNeeded(user);

    // Get events from the last 30 days to future 90 days
    const startDate = new Date();
    startDate.setDate(startDate.getDate() - 30);
    const endDate = new Date();
    endDate.setDate(endDate.getDate() + 90);

    const startDateTime = startDate.toISOString();
    const endDateTime = endDate.toISOString();

    // Fetch calendar events from Microsoft Graph
    const response = await axios.get(
      `https://graph.microsoft.com/v1.0/me/calendarView?startDateTime=${startDateTime}&endDateTime=${endDateTime}&$top=100`,
      {
        headers: {
          'Authorization': `Bearer ${accessToken}`
        },
        timeout: M365_HTTP_TIMEOUT_MS
      }
    );

    const events = response.data.value || [];
    let newMeetings = 0;
    let updatedMeetings = 0;
    let errors = [];

    console.log(`Found ${events.length} calendar events for user=${user.uid}`);

    for (const event of events) {
      try {
        // Convert M365 event to our meeting format
        const startTime = toTimestamp(new Date(event.start.dateTime));
        const endTime = toTimestamp(new Date(event.end.dateTime));

        // Check if meeting already exists
        const existingMeeting = get(
          'SELECT id FROM meetings WHERE m365_event_id = ? AND source_user_id = ?',
          [event.id, user.uid]
        );

        if (existingMeeting) {
          // Update existing meeting
          run(`
            UPDATE meetings SET
              title = ?,
              description = ?,
              start_time = ?,
              end_time = ?,
              last_m365_sync = ?
            WHERE id = ?
          `, [
            event.subject || 'No Title',
            event.bodyPreview || '',
            startTime,
            endTime,
            toTimestamp(new Date()),
            existingMeeting.id
          ]);
          updatedMeetings++;
        } else {
          // Create new meeting
          const meetingId = uuidv4();
          const now = toTimestamp(new Date());

          // Get attendee emails
          const attendeeEmails = (event.attendees || [])
            .map(a => a.emailAddress?.address)
            .filter(Boolean);
          
          run(`
            INSERT INTO meetings (
              id, title, description, room_id, room_name,
              organizer_id, organizer_name, organizer_email,
              start_time, end_time, participant_emails,
              status, priority, created_at, updated_at,
              source, source_user_id, m365_event_id,
              is_read_only, last_m365_sync
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          `, [
            meetingId,
            event.subject || 'No Title',
            event.bodyPreview || '',
            'virtual',  // Default room for synced meetings
            event.location?.displayName || 'Microsoft 365 Meeting',
            user.uid,
            user.display_name,
            user.email,
            startTime,
            endTime,
            stringifyJSON(attendeeEmails),
            'scheduled',
            'medium',
            now,
            now,
            'microsoft_365',
            user.uid,
            event.id,
            1,  // Read-only (cannot be edited in local app)
            now
          ]);
          newMeetings++;
        }
      } catch (eventError) {
        console.error(`Error processing event ${event.id}:`, eventError.message);
        errors.push({ eventId: event.id, error: eventError.message });
      }
    }

    // Update sync status
    const now = toTimestamp(new Date());
    run(`
      UPDATE users SET
        m365_last_sync = ?,
        m365_sync_error = NULL
      WHERE uid = ?
    `, [now, user.uid]);

    // Log sync status
    run(`
      INSERT INTO sync_status (sync_type, user_email, last_sync_time, sync_count, status, metadata)
      VALUES (?, ?, ?, ?, ?, ?)
    `, [
      'microsoft_365',
      user.email,
      now,
      events.length,
      'success',
      stringifyJSON({ newMeetings, updatedMeetings, errors })
    ]);

    console.log(`✓ M365 calendar sync completed for user=${user.uid}: ${newMeetings} new, ${updatedMeetings} updated`);

    return {
      success: true,
      newMeetings,
      updatedMeetings,
      totalEvents: events.length,
      errors
    };

  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Calendar sync error:', safeMsg);
    
    // Update error status
    run(`
      UPDATE users SET
        m365_sync_error = ?
      WHERE uid = ?
    `, [safeMsg, userId]);

    return {
      success: false,
      error: safeMsg
    };
  }
};

/**
 * Scan emails for #meeting tag and create meetings
 */
const scanEmailsForMeetings = async (userId) => {
  try {
    // Get user data
    const user = get(`
      SELECT * FROM users 
      WHERE uid = ? AND m365_linked = 1 AND m365_email_sync_enabled = 1
    `, [userId]);

    if (!user) {
      return { success: false, error: 'User not configured for M365 email sync' };
    }

    // Refresh token if needed
    const accessToken = await refreshTokenIfNeeded(user);

    // Search for emails with #meeting in subject or body (last 7 days)
    const searchQuery = `#meeting`;
    const response = await axios.get(
      `https://graph.microsoft.com/v1.0/me/messages?$search="${searchQuery}"&$top=50&$select=id,subject,bodyPreview,from,receivedDateTime`,
      {
        headers: {
          'Authorization': `Bearer ${accessToken}`,
          'ConsistencyLevel': 'eventual'
        },
        timeout: M365_HTTP_TIMEOUT_MS
      }
    );

    const emails = response.data.value || [];
    let newMeetingsCreated = 0;
    let skipped = 0;

    console.log(`Found ${emails.length} emails with #meeting tag for user=${user.uid}`);

    for (const email of emails) {
      try {
        // Check if we've already processed this email
        const existingEmailMeeting = get(
          'SELECT id FROM email_meetings WHERE m365_message_id = ?',
          [email.id]
        );

        if (existingEmailMeeting) {
          skipped++;
          continue;
        }

        // Extract meeting details from email
        // This is a simple extraction - you can make it more sophisticated
        const meetingDetails = extractMeetingDetailsFromEmail(email);

        if (meetingDetails) {
          // Create meeting in database
          const meetingId = uuidv4();
          const now = toTimestamp(new Date());

          run(`
            INSERT INTO meetings (
              id, title, description, room_id, room_name,
              organizer_id, organizer_name, organizer_email,
              start_time, end_time, participant_emails,
              status, priority, created_at, updated_at,
              source, source_user_id, is_read_only
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          `, [
            meetingId,
            meetingDetails.title,
            meetingDetails.description,
            'virtual',
            'Email Meeting',
            user.uid,
            user.display_name,
            user.email,
            meetingDetails.startTime,
            meetingDetails.endTime,
            stringifyJSON([user.email]),
            'scheduled',
            'medium',
            now,
            now,
            'email',
            user.uid,
            0  // Not read-only, can be edited
          ]);

          // Record email processing
          run(`
            INSERT INTO email_meetings (
              user_id, email_subject, email_body, email_from,
              email_date, meeting_id, processed, processed_at,
              m365_message_id, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          `, [
            user.uid,
            email.subject,
            email.bodyPreview,
            email.from?.emailAddress?.address || '',
            toTimestamp(new Date(email.receivedDateTime)),
            meetingId,
            1,
            now,
            email.id,
            now
          ]);

          newMeetingsCreated++;
        } else {
          // Mark as processed but no meeting created (couldn't extract details)
          const now = toTimestamp(new Date());
          run(`
            INSERT INTO email_meetings (
              user_id, email_subject, email_body, email_from,
              email_date, processed, processed_at,
              m365_message_id, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
          `, [
            user.uid,
            email.subject,
            email.bodyPreview,
            email.from?.emailAddress?.address || '',
            toTimestamp(new Date(email.receivedDateTime)),
            1,
            now,
            email.id,
            now
          ]);
          skipped++;
        }
      } catch (emailError) {
        console.error(`Error processing email ${email.id}:`, emailError.message);
      }
    }

    console.log(`✓ Email scan completed for user=${user.uid}: ${newMeetingsCreated} meetings created, ${skipped} skipped`);

    return {
      success: true,
      totalEmails: emails.length,
      newMeetingsCreated,
      skipped
    };

  } catch (error) {
    const safeMsg = getSafeErrorMessage(error);
    console.error('Email scan error:', safeMsg);
    return {
      success: false,
      error: safeMsg
    };
  }
};

/**
 * Extract meeting details from email
 * Simple parser - can be enhanced with NLP or more sophisticated parsing
 */
const extractMeetingDetailsFromEmail = (email) => {
  try {
    const subject = email.subject || '';
    const body = email.bodyPreview || '';
    
    // Remove #meeting tag from title
    let title = subject.replace(/#meeting/gi, '').trim();
    if (!title) title = 'Meeting from Email';

    // Try to find date/time in the email body
    // This is a very basic implementation
    // Format expected: "Date: YYYY-MM-DD" and "Time: HH:MM"
    const dateMatch = body.match(/date[:\s]+(\d{4}-\d{2}-\d{2})/i);
    const timeMatch = body.match(/time[:\s]+(\d{1,2}:\d{2})/i);
    
    let startTime, endTime;
    
    if (dateMatch && timeMatch) {
      const dateStr = dateMatch[1];
      const timeStr = timeMatch[1];
      const meetingDate = new Date(`${dateStr}T${timeStr}:00`);
      
      if (!isNaN(meetingDate.getTime())) {
        startTime = toTimestamp(meetingDate);
        // Default 1 hour duration
        endTime = startTime + 3600;
      }
    }

    // If we couldn't extract date/time, use tomorrow at 10:00 AM as default
    if (!startTime) {
      const tomorrow = new Date();
      tomorrow.setDate(tomorrow.getDate() + 1);
      tomorrow.setHours(10, 0, 0, 0);
      startTime = toTimestamp(tomorrow);
      endTime = startTime + 3600;
    }

    return {
      title,
      description: `Created from email: ${subject}\n\n${body.substring(0, 500)}`,
      startTime,
      endTime
    };
  } catch (error) {
    console.error('Error extracting meeting details:', error);
    return null;
  }
};

/**
 * Sync all users who have M365 linked
 */
const syncAllM365Users = async () => {
  try {
    const users = query(`
      SELECT uid FROM users 
      WHERE m365_linked = 1 AND (m365_calendar_sync_enabled = 1 OR m365_email_sync_enabled = 1)
    `);

    console.log(`Starting M365 sync for ${users.length} users`);

    const results = [];
    for (const user of users) {
      let calendarResult = null;
      let emailResult = null;

      const userSettings = get('SELECT m365_calendar_sync_enabled, m365_email_sync_enabled FROM users WHERE uid = ?', [user.uid]);

      if (userSettings.m365_calendar_sync_enabled) {
        calendarResult = await syncCalendarForUser(user.uid);
      }

      if (userSettings.m365_email_sync_enabled) {
        emailResult = await scanEmailsForMeetings(user.uid);
      }

      results.push({
        userId: user.uid,
        calendar: calendarResult,
        email: emailResult
      });

      // Wait a bit between users to avoid rate limiting
      await new Promise(resolve => setTimeout(resolve, 1000));
    }

    return {
      success: true,
      totalUsers: users.length,
      results
    };

  } catch (error) {
    console.error('Sync all M365 users error:', error);
    return {
      success: false,
      error: error.message
    };
  }
};

/**
 * Schedule periodic M365 sync (call this from your main server file)
 * @param {Number} intervalMinutes - How often to sync (default: 15 minutes)
 */
const startPeriodicSync = (intervalMinutes = 15) => {
  console.log(`Starting periodic M365 sync every ${intervalMinutes} minutes`);
  
  // Run immediately
  syncAllM365Users().catch(err => console.error('Periodic sync error:', getSafeErrorMessage(err)));
  
  if (periodicSyncInterval) {
    clearInterval(periodicSyncInterval);
  }

  // Then run on interval
  periodicSyncInterval = setInterval(() => {
    syncAllM365Users().catch(err => console.error('Periodic sync error:', getSafeErrorMessage(err)));
  }, intervalMinutes * 60 * 1000);
};

const stopPeriodicSync = () => {
  if (periodicSyncInterval) {
    clearInterval(periodicSyncInterval);
    periodicSyncInterval = null;
  }
};

module.exports = {
  syncCalendarForUser,
  scanEmailsForMeetings,
  syncAllM365Users,
  startPeriodicSync,
  stopPeriodicSync,
  refreshTokenIfNeeded
};
