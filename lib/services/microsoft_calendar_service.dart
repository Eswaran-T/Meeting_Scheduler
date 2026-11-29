import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../config/microsoft_auth_config.dart';
import '../models/meeting.dart';

/// Legacy client-side Microsoft Graph calendar helper.
///
/// Server-side Exchange/Microsoft 365 synchronization is handled by the backend;
/// this service remains a clean, timeout-safe wrapper for optional Graph calls.
class MicrosoftCalendarService {
  static final MicrosoftCalendarService _instance =
      MicrosoftCalendarService._internal();
  factory MicrosoftCalendarService() => _instance;
  MicrosoftCalendarService._internal();

  static const Duration _requestTimeout = Duration(seconds: 30);

  bool _isInitialized = false;

  /// Initializes the calendar service.
  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;
  }

  /// Check if user has calendar access
  /// Note: M365 integration is now handled by backend
  Future<bool> hasCalendarAccess() async {
    // Backend handles M365 sync - this is a stub for compatibility
    return false;
  }

  /// Get access token for Microsoft Graph API
  /// Note: M365 integration is now handled by backend
  Future<String> _getAccessToken() async {
    // Backend handles M365 sync - this is a stub for compatibility
    throw Exception('M365 integration is handled by backend');
  }

  /// Create calendar event from meeting
  Future<String?> createCalendarEvent(Meeting meeting) async {
    try {
      final accessToken = await _getAccessToken();

      // Build event JSON for Microsoft Graph API using UTC timestamps so no locale is hardcoded.
      final eventData = {
        'subject': meeting.title,
        'body': {'contentType': 'HTML', 'content': meeting.description},
        'start': {
          'dateTime': meeting.startTime.toUtc().toIso8601String(),
          'timeZone': 'UTC',
        },
        'end': {
          'dateTime': meeting.endTime.toUtc().toIso8601String(),
          'timeZone': 'UTC',
        },
        'location': {'displayName': meeting.roomName},
        'attendees': meeting.participantEmails
            .map(
              (email) => {
                'emailAddress': {'address': email},
                'type': 'required',
              },
            )
            .toList(),
        'isOnlineMeeting': false,
        'reminderMinutesBeforeStart': 15,
      };

      // Create event via Microsoft Graph API
      final response = await http
          .post(
            Uri.parse('${MicrosoftAuthConfig.graphApiEndpoint}/me/events'),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'application/json',
            },
            body: json.encode(eventData),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 201) {
        final eventJson = json.decode(response.body);
        final eventId = eventJson['id'];
        debugPrint('✅ Calendar event created: $eventId');
        return eventId;
      } else {
        debugPrint(
          '❌ Failed to create calendar event: ${response.statusCode} - ${response.body}',
        );
        return null;
      }
    } catch (e) {
      debugPrint('❌ Error creating calendar event: $e');
      return null;
    }
  }

  /// Update existing calendar event
  Future<bool> updateCalendarEvent(String eventId, Meeting meeting) async {
    try {
      final accessToken = await _getAccessToken();

      // Determine the showAs status based on meeting status
      String showAs = 'busy';
      if (meeting.status == MeetingStatus.cancelled) {
        showAs = 'free'; // Show as free when cancelled
      } else if (meeting.status == MeetingStatus.completed) {
        showAs = 'free';
      }

      final eventData = {
        'subject': meeting.title,
        'body': {'contentType': 'HTML', 'content': meeting.description},
        'start': {
          'dateTime': meeting.startTime.toUtc().toIso8601String(),
          'timeZone': 'UTC',
        },
        'end': {
          'dateTime': meeting.endTime.toUtc().toIso8601String(),
          'timeZone': 'UTC',
        },
        'location': {'displayName': meeting.roomName},
        'attendees': meeting.participantEmails
            .map(
              (email) => {
                'emailAddress': {'address': email},
                'type': 'required',
              },
            )
            .toList(),
        'showAs': showAs,
        'isCancelled': meeting.status == MeetingStatus.cancelled,
      };

      final response = await http
          .patch(
            Uri.parse(
              '${MicrosoftAuthConfig.graphApiEndpoint}/me/events/$eventId',
            ),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'application/json',
            },
            body: json.encode(eventData),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 200) {
        debugPrint(
          '✅ Calendar event updated: $eventId (status: ${meeting.status})',
        );
        return true;
      } else {
        debugPrint('❌ Failed to update calendar event: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      debugPrint('❌ Error updating calendar event: $e');
      return false;
    }
  }

  /// Delete calendar event
  Future<bool> deleteCalendarEvent(String eventId) async {
    try {
      final accessToken = await _getAccessToken();

      final response = await http
          .delete(
            Uri.parse(
              '${MicrosoftAuthConfig.graphApiEndpoint}/me/events/$eventId',
            ),
            headers: {'Authorization': 'Bearer $accessToken'},
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 204) {
        debugPrint('✅ Calendar event deleted: $eventId');
        return true;
      } else {
        debugPrint('❌ Failed to delete calendar event: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      debugPrint('❌ Error deleting calendar event: $e');
      return false;
    }
  }

  /// Get user's calendar events for a date range
  Future<List<Map<String, dynamic>>> getCalendarEvents({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    try {
      final accessToken = await _getAccessToken();

      final startISO = startDate.toUtc().toIso8601String();
      final endISO = endDate.toUtc().toIso8601String();

      final response = await http
          .get(
            Uri.parse(
              '${MicrosoftAuthConfig.graphApiEndpoint}/me/calendarview'
              '?startDateTime=$startISO&endDateTime=$endISO'
              '&\$select=subject,start,end,location,attendees,organizer'
              '&\$orderby=start/dateTime',
            ),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Prefer': 'outlook.timezone="UTC"',
            },
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final events = (data['value'] as List).cast<Map<String, dynamic>>();
        debugPrint('✅ Retrieved ${events.length} calendar events');
        return events;
      } else {
        debugPrint('❌ Failed to get calendar events: ${response.statusCode}');
        return [];
      }
    } catch (e) {
      debugPrint('❌ Error getting calendar events: $e');
      return [];
    }
  }

  /// Check calendar availability (free/busy)
  Future<List<Map<String, dynamic>>> checkAvailability({
    required List<String> emails,
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    try {
      final accessToken = await _getAccessToken();

      final requestData = {
        'schedules': emails,
        'startTime': {
          'dateTime': startTime.toUtc().toIso8601String(),
          'timeZone': 'UTC',
        },
        'endTime': {
          'dateTime': endTime.toUtc().toIso8601String(),
          'timeZone': 'UTC',
        },
        'availabilityViewInterval': 30,
      };

      final response = await http
          .post(
            Uri.parse(
              '${MicrosoftAuthConfig.graphApiEndpoint}/me/calendar/getSchedule',
            ),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'application/json',
            },
            body: json.encode(requestData),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return (data['value'] as List).cast<Map<String, dynamic>>();
      } else {
        debugPrint('❌ Failed to check availability: ${response.statusCode}');
        return [];
      }
    } catch (e) {
      debugPrint('❌ Error checking availability: $e');
      return [];
    }
  }

  /// Send meeting invitation email
  Future<bool> sendMeetingInvitation({
    required String to,
    required Meeting meeting,
  }) async {
    try {
      final accessToken = await _getAccessToken();

      final emailData = {
        'message': {
          'subject': 'Meeting Invitation: ${meeting.title}',
          'body': {
            'contentType': 'HTML',
            'content':
                '''
              <h2>${meeting.title}</h2>
              <p><strong>Time:</strong> ${meeting.startTime.toString()} - ${meeting.endTime.toString()}</p>
              <p><strong>Location:</strong> ${meeting.roomName}</p>
              <p><strong>Description:</strong> ${meeting.description}</p>
            ''',
          },
          'toRecipients': [
            {
              'emailAddress': {'address': to},
            },
          ],
        },
        'saveToSentItems': true,
      };

      final response = await http
          .post(
            Uri.parse('${MicrosoftAuthConfig.graphApiEndpoint}/me/sendMail'),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'application/json',
            },
            body: json.encode(emailData),
          )
          .timeout(_requestTimeout);

      return response.statusCode == 202;
    } catch (e) {
      debugPrint('❌ Error sending meeting invitation: $e');
      return false;
    }
  }
}
