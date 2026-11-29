const express = require('express');
const router = express.Router();
const { v4: uuidv4 } = require('uuid');
const { query, get, run, toTimestamp, parseJSON, stringifyJSON } = require('../database/db');
const { authenticateToken } = require('../middleware/auth');
const mailService = require('../services/mail');
const { scheduleMeetingReminders, cancelMeetingReminders } = require('../services/dynamicReminderScheduler');
const { publishSyncEvent } = require('../services/realtimeSync');
const {
  normalizeEmail,
  normalizeParticipantEmails,
  formatMeeting,
  parseBoundedInt,
  getSafeErrorMessage,
} = require('../utils/helpers');
const {
  resolveParticipantUsers,
  getMeetingAudienceUserIds,
  dispatchMeetingNotifications,
} = require('../services/notificationDispatcher');

function isUserInMeeting(meeting, userId, userEmail) {
  const normalizedUserEmail = normalizeEmail(userEmail);
  const normalizedOrganizerEmail = normalizeEmail(meeting.organizer_email);

  if (meeting.organizer_id === userId || (normalizedUserEmail && normalizedOrganizerEmail === normalizedUserEmail)) {
    return true;
  }
  const participants = normalizeParticipantEmails(parseJSON(meeting.participant_emails, []));
  return participants.includes(normalizedUserEmail);
}

function isOrganizerByIdOrEmail(meeting, user) {
  const meetingOrganizerEmail = normalizeEmail(meeting.organizer_email);
  const userEmail = normalizeEmail(user?.email);
  return meeting.organizer_id === user?.uid || (meetingOrganizerEmail.length > 0 && meetingOrganizerEmail === userEmail);
}

function canManageMeeting(meeting, user) {
  return isOrganizerByIdOrEmail(meeting, user) || user?.role === 'admin' || user?.role === 'superAdmin';
}

function hasRoomConflict(roomId, startTime, endTime, excludeMeetingId = null) {
  let sql = `
    SELECT COUNT(*) as count FROM meetings
    WHERE room_id = ?
    AND status IN ('scheduled', 'ongoing')
    AND (
      (start_time < ? AND end_time > ?)
      OR (start_time >= ? AND start_time < ?)
      OR (end_time > ? AND end_time <= ?)
    )
  `;

  const params = [roomId, endTime, startTime, startTime, endTime, startTime, endTime];
  if (excludeMeetingId) {
    sql += ' AND id != ?';
    params.push(excludeMeetingId);
  }

  const result = get(sql, params);
  return (result?.count || 0) > 0;
}

function buildMailPayload(meeting, participantEmails, overrideSequence = null) {
  const organizer = {
    email: meeting.organizer_email,
    display_name: meeting.organizer_name,
  };

  const participantList = participantEmails.map((email) => ({
    email,
    name: email.split('@')[0],
  }));

  const meetingInfo = {
    id: meeting.id,
    uid: meeting.exchange_uid || meeting.id,
    sequence: overrideSequence !== null ? overrideSequence : Number(meeting.exchange_sequence || 0),
    title: meeting.title,
    description: meeting.description || '',
    room_name: meeting.room_name,
    start_time: meeting.start_time,
    end_time: meeting.end_time,
    agenda: meeting.agenda || '',
  };

  return { organizer, participantList, meetingInfo };
}

function isValidTimeRange(startTime, endTime) {
  const start = Number(startTime);
  const end = Number(endTime);
  return Number.isFinite(start) && Number.isFinite(end) && start > 0 && end > start;
}

// GET /api/meetings - List meetings visible to the authenticated user
router.get('/', authenticateToken, (req, res) => {
  try {
    const { status, startDate, endDate, roomId } = req.query;
    const { email: userEmail, uid: userId } = req.user;

    let sql = 'SELECT * FROM meetings WHERE 1=1';
    const params = [];

    if (status) {
      sql += ' AND status = ?';
      params.push(status);
    }

    if (startDate !== undefined) {
      const startNum = Number.parseInt(String(startDate), 10);
      if (!Number.isFinite(startNum)) {
        return res.status(400).json({ error: 'Invalid startDate parameter' });
      }
      sql += ' AND start_time >= ?';
      params.push(startNum);
    }

    if (endDate !== undefined) {
      const endNum = Number.parseInt(String(endDate), 10);
      if (!Number.isFinite(endNum)) {
        return res.status(400).json({ error: 'Invalid endDate parameter' });
      }
      sql += ' AND end_time <= ?';
      params.push(endNum);
    }

    if (roomId) {
      sql += ' AND room_id = ?';
      params.push(roomId);
    }

    sql += ' ORDER BY start_time DESC';

    const allMeetings = query(sql, params);
    const userMeetings = allMeetings.filter((meeting) => isUserInMeeting(meeting, userId, userEmail));
    res.json(userMeetings.map(formatMeeting));
  } catch (error) {
    console.error('Error fetching meetings:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch meetings' });
  }
});

// GET /api/meetings/upcoming - List upcoming scheduled meetings for the authenticated user
router.get('/upcoming', authenticateToken, (req, res) => {
  try {
    const now = toTimestamp(new Date());
    const limit = parseBoundedInt(req.query.limit, 10, 1, 100);
    const { email: userEmail, uid: userId } = req.user;

    const allMeetings = query(
      `SELECT * FROM meetings
       WHERE start_time > ?
         AND status = 'scheduled'
       ORDER BY start_time ASC`,
      [now]
    );

    const userMeetings = allMeetings.filter((meeting) => isUserInMeeting(meeting, userId, userEmail));
    res.json(userMeetings.slice(0, limit).map(formatMeeting));
  } catch (error) {
    console.error('Error fetching upcoming meetings:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch upcoming meetings' });
  }
});

// GET /api/meetings/today - List today's meetings for the authenticated user
router.get('/today', authenticateToken, (req, res) => {
  try {
    const now = new Date();
    const startOfDay = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const endOfDay = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
    const { email: userEmail, uid: userId } = req.user;

    const allMeetings = query(
      `SELECT * FROM meetings
       WHERE start_time >= ? AND start_time < ?
       ORDER BY start_time ASC`,
      [toTimestamp(startOfDay), toTimestamp(endOfDay)]
    );

    const userMeetings = allMeetings.filter((meeting) => isUserInMeeting(meeting, userId, userEmail));
    res.json(userMeetings.map(formatMeeting));
  } catch (error) {
    console.error('Error fetching today meetings:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch today meetings' });
  }
});

// GET /api/meetings/date/:date - List meetings for a specific YYYY-MM-DD / ISO date
router.get('/date/:date', authenticateToken, (req, res) => {
  try {
    const date = new Date(req.params.date);
    if (Number.isNaN(date.getTime())) {
      return res.status(400).json({ error: 'Invalid date parameter' });
    }

    const startOfDay = new Date(date.getFullYear(), date.getMonth(), date.getDate());
    const endOfDay = new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1);
    const { email: userEmail, uid: userId } = req.user;

    const allMeetings = query(
      `SELECT * FROM meetings
       WHERE start_time >= ? AND start_time < ?
       ORDER BY start_time ASC`,
      [toTimestamp(startOfDay), toTimestamp(endOfDay)]
    );

    const userMeetings = allMeetings.filter((meeting) => isUserInMeeting(meeting, userId, userEmail));
    res.json(userMeetings.map(formatMeeting));
  } catch (error) {
    console.error('Error fetching meetings by date:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch meetings for date' });
  }
});

// GET /api/meetings/:id - Get meeting details (participants, organizer, or admins only)
router.get('/:id', authenticateToken, (req, res) => {
  try {
    const meeting = get('SELECT * FROM meetings WHERE id = ?', [req.params.id]);
    if (!meeting) {
      return res.status(404).json({ error: 'Meeting not found' });
    }

    const isAdmin = req.user.role === 'admin' || req.user.role === 'superAdmin';
    if (!isAdmin && !isUserInMeeting(meeting, req.user.uid, req.user.email)) {
      return res.status(403).json({ error: 'Access denied' });
    }

    res.json(formatMeeting(meeting));
  } catch (error) {
    console.error('Error fetching meeting details:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch meeting' });
  }
});

// POST /api/meetings - Create meeting, emit notifications/sync events, and email ICS invites
router.post('/', authenticateToken, async (req, res) => {
  try {
    const {
      title,
      description,
      roomId,
      roomName,
      startTime,
      endTime,
      participantEmails,
      priority,
      agenda,
      syncToCalendar,
    } = req.body;

    if (!title || !roomId || !roomName || startTime === undefined || endTime === undefined) {
      return res.status(400).json({ error: 'Missing required fields' });
    }

    const startTs = Number(startTime);
    const endTs = Number(endTime);
    if (!isValidTimeRange(startTs, endTs)) {
      return res.status(400).json({
        error: 'Invalid meeting time range',
        message: 'endTime must be greater than startTime',
      });
    }

    if (hasRoomConflict(roomId, startTs, endTs)) {
      return res.status(409).json({
        error: 'Room conflict',
        message: 'This room is already booked for the selected time',
      });
    }

    const room = get('SELECT id FROM rooms WHERE id = ? AND is_active = 1', [roomId]);
    if (!room) {
      return res.status(404).json({ error: 'Room not found or inactive' });
    }

    const meetingId = uuidv4();
    const now = toTimestamp(new Date());
    const normalizedParticipantEmails = normalizeParticipantEmails(participantEmails || []);

    run(
      `INSERT INTO meetings (
        id, title, description, room_id, room_name,
        organizer_id, organizer_name, organizer_email,
        start_time, end_time, participant_emails,
        status, priority, agenda, notes,
        created_at, updated_at, is_recurring, sync_to_calendar,
        exchange_uid, exchange_sequence, source
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        meetingId,
        String(title).trim(),
        description || '',
        roomId,
        roomName,
        req.user.uid,
        req.user.displayName,
        normalizeEmail(req.user.email),
        startTs,
        endTs,
        stringifyJSON(normalizedParticipantEmails),
        'scheduled',
        priority || 'medium',
        agenda || null,
        null,
        now,
        now,
        0,
        syncToCalendar !== false ? 1 : 0,
        // Set exchange_uid = meetingId so IMAP journaling recognizes local-origin invites.
        meetingId,
        0,
        'local',
      ]
    );

    const meeting = get('SELECT * FROM meetings WHERE id = ?', [meetingId]);
    if (!meeting) {
      return res.status(500).json({ error: 'Failed to retrieve created meeting' });
    }

    const participants = normalizeParticipantEmails(parseJSON(meeting.participant_emails, []));
    const participantUsers = resolveParticipantUsers(participants, meeting.organizer_id);
    const io = req.app.get('io');

    console.log(`📧 Notifying ${participantUsers.length} active participant(s) for meeting=${meeting.id}`);
    dispatchMeetingNotifications({
      io,
      recipientUsers: participantUsers,
      type: 'meeting_created',
      title: 'New Meeting Invitation',
      body: `${meeting.organizer_name} invited you to "${meeting.title}"`,
      meetingId: meeting.id,
      timestamp: now,
    });

    if (io) {
      const audienceUserIds = getMeetingAudienceUserIds(meeting);
      publishSyncEvent(io, 'meeting:created', formatMeeting(meeting), {
        userIds: audienceUserIds,
        audienceType: 'users',
      });
    }

    let emailResults = [];
    let emailError = null;
    try {
      const { organizer, participantList, meetingInfo } = buildMailPayload(meeting, participants);
      emailResults = await mailService.sendMeetingInvitation(meetingInfo, organizer, participantList);
      console.log(
        `✅ Invitation emails sent: ${emailResults.filter((r) => r.success).length}/${emailResults.length}`
      );
    } catch (err) {
      emailError = getSafeErrorMessage(err);
      console.error('❌ Email invitation dispatch failed:', emailError);
    } finally {
      scheduleMeetingReminders(meetingId);
    }

    return res.status(201).json({
      success: true,
      data: {
        meeting: formatMeeting(meeting),
        emailResults,
        ...(emailError ? { emailError } : {}),
      },
    });
  } catch (error) {
    console.error('Error creating meeting:', getSafeErrorMessage(error));
    return res.status(500).json({ error: 'Failed to create meeting' });
  }
});

// PUT /api/meetings/:id - Update meeting details, emit updates, and email updated ICS
router.put('/:id', authenticateToken, async (req, res) => {
  try {
    const meeting = get('SELECT * FROM meetings WHERE id = ?', [req.params.id]);
    if (!meeting) {
      return res.status(404).json({ error: 'Meeting not found' });
    }

    if (!canManageMeeting(meeting, req.user)) {
      return res.status(403).json({ error: 'Only the organizer or admin can update this meeting' });
    }

    const {
      title,
      description,
      roomId,
      roomName,
      startTime,
      endTime,
      participantEmails,
      priority,
      agenda,
      notes,
      syncToCalendar,
    } = req.body;

    const nextRoomId = roomId ?? meeting.room_id;
    const nextStartTime = startTime !== undefined ? Number(startTime) : meeting.start_time;
    const nextEndTime = endTime !== undefined ? Number(endTime) : meeting.end_time;

    if (!isValidTimeRange(nextStartTime, nextEndTime)) {
      return res.status(400).json({
        error: 'Invalid meeting time range',
        message: 'endTime must be greater than startTime',
      });
    }

    if (
      (roomId && roomId !== meeting.room_id) ||
      (startTime !== undefined && nextStartTime !== meeting.start_time) ||
      (endTime !== undefined && nextEndTime !== meeting.end_time)
    ) {
      if (hasRoomConflict(nextRoomId, nextStartTime, nextEndTime, req.params.id)) {
        return res.status(409).json({
          error: 'Room conflict',
          message: 'This room is already booked for the selected time',
        });
      }
    }

    const updates = [];
    const params = [];

    if (title !== undefined) { updates.push('title = ?'); params.push(String(title).trim()); }
    if (description !== undefined) { updates.push('description = ?'); params.push(description); }
    if (roomId !== undefined) { updates.push('room_id = ?'); params.push(roomId); }
    if (roomName !== undefined) { updates.push('room_name = ?'); params.push(roomName); }
    if (startTime !== undefined) { updates.push('start_time = ?'); params.push(nextStartTime); }
    if (endTime !== undefined) { updates.push('end_time = ?'); params.push(nextEndTime); }
    if (participantEmails !== undefined) {
      updates.push('participant_emails = ?');
      params.push(stringifyJSON(normalizeParticipantEmails(participantEmails)));
    }
    if (priority !== undefined) { updates.push('priority = ?'); params.push(priority); }
    if (agenda !== undefined) { updates.push('agenda = ?'); params.push(agenda); }
    if (notes !== undefined) { updates.push('notes = ?'); params.push(notes); }
    if (syncToCalendar !== undefined) { updates.push('sync_to_calendar = ?'); params.push(syncToCalendar ? 1 : 0); }

    if (updates.length === 0) {
      return res.status(400).json({ error: 'No fields to update' });
    }

    const now = toTimestamp(new Date());
    updates.push('updated_at = ?');
    params.push(now);
    updates.push('exchange_sequence = COALESCE(exchange_sequence, 0) + 1');
    params.push(req.params.id);

    run(`UPDATE meetings SET ${updates.join(', ')} WHERE id = ?`, params);

    const updatedMeeting = get('SELECT * FROM meetings WHERE id = ?', [req.params.id]);
    const participants = normalizeParticipantEmails(parseJSON(updatedMeeting.participant_emails, []));
    const participantUsers = resolveParticipantUsers(participants, updatedMeeting.organizer_id);
    const io = req.app.get('io');

    dispatchMeetingNotifications({
      io,
      recipientUsers: participantUsers,
      type: 'meeting_updated',
      title: 'Meeting Updated',
      body: `"${updatedMeeting.title}" has been updated`,
      meetingId: updatedMeeting.id,
      timestamp: now,
    });

    if (io) {
      const audienceUserIds = getMeetingAudienceUserIds(updatedMeeting);
      publishSyncEvent(io, 'meeting:updated', formatMeeting(updatedMeeting), {
        userIds: audienceUserIds,
        audienceType: 'users',
      });
    }

    let emailResults = [];
    let emailError = null;
    try {
      const { organizer, participantList, meetingInfo } = buildMailPayload(updatedMeeting, participants);
      emailResults = await mailService.sendMeetingUpdate(
        meetingInfo,
        organizer,
        participantList,
        'time_changed',
        Number(updatedMeeting.exchange_sequence || 1)
      );
      console.log(
        `✅ Update emails sent: ${emailResults.filter((r) => r.success).length}/${emailResults.length}`
      );
    } catch (err) {
      emailError = getSafeErrorMessage(err);
      console.error('❌ Failed to send update emails:', emailError);
    } finally {
      cancelMeetingReminders(req.params.id);
      scheduleMeetingReminders(req.params.id);
    }

    return res.json({
      ...formatMeeting(updatedMeeting),
      emailResults,
      ...(emailError ? { emailError } : {}),
    });
  } catch (error) {
    console.error('Error updating meeting:', getSafeErrorMessage(error));
    return res.status(500).json({ error: 'Failed to update meeting' });
  }
});

// PATCH /api/meetings/:id/status - Update meeting lifecycle status
router.patch('/:id/status', authenticateToken, async (req, res) => {
  try {
    const { status } = req.body;
    if (!status || !['scheduled', 'ongoing', 'completed', 'cancelled'].includes(status)) {
      return res.status(400).json({ error: 'Invalid status' });
    }

    const meeting = get('SELECT * FROM meetings WHERE id = ?', [req.params.id]);
    if (!meeting) {
      return res.status(404).json({ error: 'Meeting not found' });
    }

    if (!canManageMeeting(meeting, req.user)) {
      return res.status(403).json({ error: 'Only the organizer or admin can update this meeting' });
    }

    const now = toTimestamp(new Date());
    run(
      `UPDATE meetings
       SET status = ?,
           updated_at = ?,
           exchange_sequence = CASE
             WHEN ? = 'cancelled' THEN COALESCE(exchange_sequence, 0) + 1
             ELSE exchange_sequence
           END
       WHERE id = ?`,
      [status, now, status, req.params.id]
    );

    const updatedMeeting = get('SELECT * FROM meetings WHERE id = ?', [req.params.id]);

    if (status === 'cancelled') {
      cancelMeetingReminders(req.params.id);

      const participants = normalizeParticipantEmails(parseJSON(updatedMeeting.participant_emails, []));
      const participantUsers = resolveParticipantUsers(participants, updatedMeeting.organizer_id);
      const io = req.app.get('io');

      dispatchMeetingNotifications({
        io,
        recipientUsers: participantUsers,
        type: 'meeting_cancelled',
        title: 'Meeting Cancelled',
        body: `"${updatedMeeting.title}" has been cancelled`,
        meetingId: updatedMeeting.id,
        timestamp: now,
      });

      if (io) {
        const audienceUserIds = getMeetingAudienceUserIds(updatedMeeting);
        publishSyncEvent(io, 'meeting:updated', formatMeeting(updatedMeeting), {
          userIds: audienceUserIds,
          audienceType: 'users',
        });
      }

      try {
        const { organizer, participantList, meetingInfo } = buildMailPayload(
          updatedMeeting,
          participants,
          updatedMeeting.exchange_sequence || 1
        );
        const emailResults = await mailService.sendMeetingCancellation(
          meetingInfo,
          organizer,
          participantList
        );
        console.log(
          `✅ Status-cancel emails sent: ${emailResults.filter((r) => r.success).length}/${emailResults.length}`
        );
      } catch (emailError) {
        console.error('❌ Failed to send status-cancel emails:', getSafeErrorMessage(emailError));
      }
    }

    res.json(formatMeeting(updatedMeeting));
  } catch (error) {
    console.error('Error updating meeting status:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update meeting status' });
  }
});

// PATCH /api/meetings/:id/calendar-sync - Record external client calendar sync metadata
router.patch('/:id/calendar-sync', authenticateToken, (req, res) => {
  try {
    const {
      googleCalendarEventId,
      outlookCalendarEventId,
      calendarSyncError,
      outlookSyncError,
    } = req.body;

    const meeting = get('SELECT * FROM meetings WHERE id = ?', [req.params.id]);
    if (!meeting) {
      return res.status(404).json({ error: 'Meeting not found' });
    }

    if (!isOrganizerByIdOrEmail(meeting, req.user)) {
      return res.status(403).json({ error: 'Only the organizer can update calendar sync' });
    }

    const updates = [];
    const params = [];
    const now = toTimestamp(new Date());

    if (googleCalendarEventId !== undefined) {
      updates.push('google_calendar_event_id = ?', 'last_calendar_sync = ?');
      params.push(googleCalendarEventId, now);
    }
    if (outlookCalendarEventId !== undefined) {
      updates.push('outlook_calendar_event_id = ?', 'last_outlook_sync = ?');
      params.push(outlookCalendarEventId, now);
    }
    if (calendarSyncError !== undefined) {
      updates.push('calendar_sync_error = ?');
      params.push(calendarSyncError);
    }
    if (outlookSyncError !== undefined) {
      updates.push('outlook_sync_error = ?');
      params.push(outlookSyncError);
    }

    if (updates.length === 0) {
      return res.status(400).json({ error: 'No sync fields to update' });
    }

    params.push(req.params.id);
    run(`UPDATE meetings SET ${updates.join(', ')} WHERE id = ?`, params);

    const updatedMeeting = get('SELECT * FROM meetings WHERE id = ?', [req.params.id]);
    res.json(formatMeeting(updatedMeeting));
  } catch (error) {
    console.error('Error updating calendar sync metadata:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update calendar sync metadata' });
  }
});

// DELETE /api/meetings/:id - Delete meeting, notify participants, and send ICS cancellation
router.delete('/:id', authenticateToken, async (req, res) => {
  try {
    const meeting = get('SELECT * FROM meetings WHERE id = ?', [req.params.id]);
    if (!meeting) {
      return res.status(404).json({ error: 'Meeting not found' });
    }

    if (!canManageMeeting(meeting, req.user)) {
      return res.status(403).json({ error: 'Only the organizer or admin can delete this meeting' });
    }

    const participants = normalizeParticipantEmails(parseJSON(meeting.participant_emails, []));
    const participantUsers = resolveParticipantUsers(participants, meeting.organizer_id);
    const now = toTimestamp(new Date());
    const io = req.app.get('io');

    dispatchMeetingNotifications({
      io,
      recipientUsers: participantUsers,
      type: 'meeting_deleted',
      title: 'Meeting Deleted',
      body: `"${meeting.title}" has been deleted`,
      meetingId: meeting.id,
      timestamp: now,
    });

    try {
      const { organizer, participantList, meetingInfo } = buildMailPayload(
        meeting,
        participants,
        Number(meeting.exchange_sequence || 0) + 1
      );
      const emailResults = await mailService.sendMeetingCancellation(
        meetingInfo,
        organizer,
        participantList
      );
      console.log(
        `✅ Cancellation emails sent: ${emailResults.filter((r) => r.success).length}/${emailResults.length}`
      );
    } catch (emailError) {
      console.error('❌ Failed to send cancellation emails:', getSafeErrorMessage(emailError));
    }

    cancelMeetingReminders(req.params.id);
    run('DELETE FROM meetings WHERE id = ?', [req.params.id]);

    if (io) {
      const audienceUserIds = getMeetingAudienceUserIds(meeting);
      publishSyncEvent(io, 'meeting:deleted', { id: req.params.id }, {
        userIds: audienceUserIds,
        audienceType: 'users',
      });
    }

    res.json({ message: 'Meeting deleted successfully' });
  } catch (error) {
    console.error('Error deleting meeting:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to delete meeting' });
  }
});

module.exports = router;
