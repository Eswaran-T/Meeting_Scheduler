import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/meeting.dart';
import '../services/api_service.dart';
import '../services/websocket_service.dart';
import '../services/notification_service.dart';
import '../config/api_config.dart';
import 'auth_provider.dart';
import 'calendar_provider.dart';

/// Manages meetings, local offline queue/cache, real-time WebSocket updates,
/// and optional Outlook/Exchange calendar synchronization.
class MeetingProvider extends ChangeNotifier {
  final ApiService _apiService = ApiService();
  final WebSocketService _wsService = WebSocketService();
  final NotificationService _notificationService = NotificationService();
  final Uuid _uuid = const Uuid();

  Meeting _parseMeetingFromResponse(dynamic response) {
    if (response is Map) {
      final map = Map<String, dynamic>.from(response);
      final data = map['data'];
      if (data is Map && data['meeting'] is Map) {
        return Meeting.fromJson(
          Map<String, dynamic>.from(data['meeting'] as Map),
        );
      }
      if (map['meeting'] is Map) {
        return Meeting.fromJson(
          Map<String, dynamic>.from(map['meeting'] as Map),
        );
      }
      return Meeting.fromJson(map);
    }
    throw FormatException(
      'Unexpected meeting response shape: ${response.runtimeType}',
    );
  }

  String _extractErrorMessage(Object error) {
    final message = error is ApiException ? error.message : error.toString();
    if (message.contains('Room conflict')) {
      return 'This room is already booked for the selected time';
    }
    return message;
  }

  List<Meeting> _meetings = [];
  List<Meeting> _pendingMeetings = []; // Meetings to sync when online
  bool _isLoading = false;
  String? _error;
  AuthProvider? _authProvider;
  CalendarProvider? _calendarProvider;
  Timer? _refreshTimer;
  bool _listenersSetup =
      false; // Track if WebSocket listeners are already setup

  List<Meeting> get meetings => _meetings;
  List<Meeting> get pendingMeetings => _pendingMeetings;
  bool get isLoading => _isLoading;
  String? get error => _error;

  // Computed getters
  List<Meeting> get todaysMeetings => getTodayMeetings();
  List<Meeting> get upcomingMeetings => getUpcomingMeetings();
  Map<DateTime, List<Meeting>> get meetingsByDate {
    final Map<DateTime, List<Meeting>> grouped = {};
    for (final meeting in _meetings) {
      final date = DateTime(
        meeting.startTime.year,
        meeting.startTime.month,
        meeting.startTime.day,
      );
      grouped.putIfAbsent(date, () => []).add(meeting);
    }
    return grouped;
  }

  void updateAuth(AuthProvider auth) {
    _authProvider = auth;
    if (auth.isAuthenticated) {
      loadMeetings();
      _loadPendingMeetings();
      _startPeriodicRefresh();

      // Only setup WebSocket listeners once
      if (!_listenersSetup) {
        _setupWebSocketListeners();
        _listenersSetup = true;
      }
    } else {
      _refreshTimer?.cancel();
      _meetings = [];
      _pendingMeetings = [];
      _listenersSetup = false;
      _wsService.disconnect();
    }
    notifyListeners();
  }

  void _setupWebSocketListeners() {
    // Listen for meeting created events
    _wsService.on('meeting:created', (data) {
      try {
        final meeting = Meeting.fromJson(data);

        // Check if meeting already exists (prevent duplicates)
        final existingIndex = _meetings.indexWhere((m) => m.id == meeting.id);
        if (existingIndex != -1) {
          debugPrint(
            '⚠️ Duplicate meeting detected via WebSocket: ${meeting.id}',
          );
          return;
        }

        _meetings.insert(0, meeting);
        _cacheMeetings();

        _showExchangeMeetingFallbackNotification(meeting, eventType: 'created');

        // Reminders are now handled by server-side FCM scheduler

        notifyListeners();
        debugPrint('✅ Real-time: Meeting created - ${meeting.title}');
      } catch (e) {
        debugPrint('❌ Error processing meeting:created: $e');
      }
    });

    // Listen for meeting updated events
    _wsService.on('meeting:updated', (data) {
      try {
        final meeting = Meeting.fromJson(data);
        final index = _meetings.indexWhere((m) => m.id == meeting.id);
        if (index != -1) {
          _meetings[index] = meeting;
          _cacheMeetings();
          _showExchangeMeetingFallbackNotification(
            meeting,
            eventType: 'updated',
          );
          notifyListeners();
          debugPrint('✅ Real-time: Meeting updated - ${meeting.title}');
        }
      } catch (e) {
        debugPrint('❌ Error processing meeting:updated: $e');
      }
    });

    // Listen for meeting deleted events
    _wsService.on('meeting:deleted', (data) {
      try {
        final id = data['id'];
        _meetings.removeWhere((m) => m.id == id);
        _cacheMeetings();
        notifyListeners();
        debugPrint('✅ Real-time: Meeting deleted - $id');
      } catch (e) {
        debugPrint('❌ Error processing meeting:deleted: $e');
      }
    });
  }

  void _showExchangeMeetingFallbackNotification(
    Meeting meeting, {
    required String eventType,
  }) {
    if (meeting.source != MeetingSource.email) {
      return;
    }

    String title;
    String body;

    if (eventType == 'created') {
      title = 'New Exchange Meeting';
      body = meeting.title;
    } else if (meeting.status == MeetingStatus.cancelled) {
      title = 'Exchange Meeting Cancelled';
      body = meeting.title;
    } else {
      title = 'Exchange Meeting Updated';
      body = meeting.title;
    }

    _notificationService.showNotification(title: title, body: body);
  }

  void setCalendarProvider(CalendarProvider provider) {
    _calendarProvider = provider;
  }

  void _startPeriodicRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      loadMeetings();
    });
  }

  Future<void> loadMeetings() async {
    if (_authProvider == null || !_authProvider!.isAuthenticated) return;

    try {
      _isLoading = true;
      notifyListeners();

      final response = await _apiService.get(ApiConfig.meetings);
      _meetings = (response as List)
          .map((json) => Meeting.fromJson(json))
          .toList();

      // Sort: upcoming first, then by date
      _meetings.sort((a, b) {
        if (a.status != b.status) {
          if (a.status == MeetingStatus.scheduled ||
              a.status == MeetingStatus.ongoing) {
            return -1;
          }
          if (b.status == MeetingStatus.scheduled ||
              b.status == MeetingStatus.ongoing) {
            return 1;
          }
        }
        return b.startTime.compareTo(a.startTime);
      });

      await _cacheMeetings();
      _error = null;

      // Auto-update meeting statuses based on current time
      updateMeetingStatuses();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error loading meetings: $e');
      // Load from cache on error
      await _loadCachedMeetings();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _cacheMeetings() async {
    final prefs = await SharedPreferences.getInstance();
    final meetingsJson = _meetings.map((m) => m.toJson()).toList();
    await prefs.setString('cached_meetings', jsonEncode(meetingsJson));
  }

  Future<void> _loadCachedMeetings() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('cached_meetings');
    if (cached != null) {
      final List<dynamic> decoded = jsonDecode(cached);
      _meetings = decoded.map((json) => Meeting.fromJson(json)).toList();
    }
  }

  Future<void> _loadPendingMeetings() async {
    final prefs = await SharedPreferences.getInstance();
    final pending = prefs.getString('pending_meetings');
    if (pending != null) {
      final List<dynamic> decoded = jsonDecode(pending);
      _pendingMeetings = decoded.map((json) => Meeting.fromJson(json)).toList();
    }
  }

  Future<void> _savePendingMeetings() async {
    final prefs = await SharedPreferences.getInstance();
    final meetingsJson = _pendingMeetings.map((m) => m.toJson()).toList();
    await prefs.setString('pending_meetings', jsonEncode(meetingsJson));
  }

  // Sync pending meetings when back online
  Future<void> syncPendingMeetings() async {
    if (_pendingMeetings.isEmpty) return;

    try {
      for (final meeting in List<Meeting>.from(_pendingMeetings)) {
        try {
          await _apiService.post(ApiConfig.meetings, body: meeting.toJson());
          _pendingMeetings.remove(meeting);
        } catch (e) {
          debugPrint('Failed to sync meeting ${meeting.id}: $e');
        }
      }
      await _savePendingMeetings();
      await loadMeetings(); // Reload to get server versions
    } catch (e) {
      debugPrint('Error syncing pending meetings: $e');
    }
  }

  Future<Meeting> createMeeting({
    required String title,
    required String description,
    required String roomId,
    required String roomName,
    required DateTime startTime,
    required DateTime endTime,
    required List<String> participantEmails,
    MeetingPriority priority = MeetingPriority.medium,
    MeetingStatus status = MeetingStatus.scheduled,
    String? agenda,
    bool syncToCalendar = true,
  }) async {
    if (_authProvider?.appUser == null) {
      throw Exception('User not authenticated');
    }

    final user = _authProvider!.appUser!;
    final meetingId = _uuid.v4();

    final meeting = Meeting(
      id: meetingId,
      title: title,
      description: description,
      roomId: roomId,
      roomName: roomName,
      organizerId: user.uid,
      organizerName: user.displayName,
      organizerEmail: user.email,
      startTime: startTime,
      endTime: endTime,
      participantEmails: participantEmails,
      status: status,
      priority: priority,
      agenda: agenda,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncToCalendar: syncToCalendar,
    );

    try {
      final response = await _apiService.post(
        ApiConfig.meetings,
        body: meeting.toJson(),
      );

      final createdMeeting = _parseMeetingFromResponse(response);

      // Only add if not already present (prevent duplicates from WebSocket)
      if (!_meetings.any((m) => m.id == createdMeeting.id)) {
        _meetings.insert(0, createdMeeting);
        await _cacheMeetings();
      }

      // Sync to calendar if enabled
      if (syncToCalendar && _calendarProvider != null) {
        await _syncToCalendar(createdMeeting);
      }

      // Reminders are now handled by server-side FCM scheduler
      notifyListeners();
      return createdMeeting;
    } catch (e) {
      debugPrint('Error creating meeting: $e');
      _error = _extractErrorMessage(e);

      // Add to pending if offline
      _pendingMeetings.add(meeting);
      await _savePendingMeetings();
      _meetings.insert(0, meeting);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateMeeting(
    String meetingId, {
    String? title,
    String? description,
    String? roomId,
    String? roomName,
    DateTime? startTime,
    DateTime? endTime,
    List<String>? participantEmails,
    MeetingPriority? priority,
    String? agenda,
    String? notes,
  }) async {
    try {
      final updates = <String, dynamic>{};
      if (title != null) updates['title'] = title;
      if (description != null) updates['description'] = description;
      if (roomId != null) updates['roomId'] = roomId;
      if (roomName != null) updates['roomName'] = roomName;
      if (startTime != null) {
        updates['startTime'] = startTime.millisecondsSinceEpoch ~/ 1000;
      }
      if (endTime != null) {
        updates['endTime'] = endTime.millisecondsSinceEpoch ~/ 1000;
      }
      if (participantEmails != null) {
        updates['participantEmails'] = participantEmails;
      }
      if (priority != null) updates['priority'] = priority.name;
      if (agenda != null) updates['agenda'] = agenda;
      if (notes != null) updates['notes'] = notes;

      final response = await _apiService.put(
        ApiConfig.meetingById(meetingId),
        body: updates,
      );

      final updatedMeeting = _parseMeetingFromResponse(response);
      final index = _meetings.indexWhere((m) => m.id == meetingId);
      if (index != -1) {
        _meetings[index] = updatedMeeting;
        await _cacheMeetings();

        // Update calendar if needed
        if (updatedMeeting.syncToCalendar && _calendarProvider != null) {
          await _syncToCalendar(updatedMeeting);
        }

        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error updating meeting: $e');
      _error = _extractErrorMessage(e);
      rethrow;
    }
  }

  /// Updates the status of [meetingId] via the dedicated PATCH status endpoint.
  Future<void> updateMeetingStatus(
    String meetingId,
    MeetingStatus status,
  ) async {
    try {
      await _apiService.patch(
        ApiConfig.meetingStatus(meetingId),
        body: {'status': status.name},
      );

      final index = _meetings.indexWhere((m) => m.id == meetingId);
      if (index != -1) {
        _meetings[index] = _meetings[index].copyWith(
          status: status,
          updatedAt: DateTime.now(),
        );

        // Sync status updates to Outlook calendar
        if (_meetings[index].syncToCalendar && _calendarProvider != null) {
          await _syncToCalendar(_meetings[index]);
        }

        await _cacheMeetings();
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating meeting status: $e');
      rethrow;
    }
  }

  Future<void> deleteMeeting(String meetingId) async {
    try {
      // Delete from Outlook calendar first if synced
      final meeting = _meetings.firstWhere((m) => m.id == meetingId);
      if (meeting.outlookCalendarEventId != null && _calendarProvider != null) {
        try {
          await _calendarProvider!.deleteMeetingFromCalendar(
            meeting.outlookCalendarEventId!,
          );
          debugPrint('✅ Deleted meeting from Outlook calendar');
        } catch (e) {
          debugPrint('⚠️ Failed to delete from Outlook calendar: $e');
          // Continue with local deletion even if calendar deletion fails
        }
      }

      await _apiService.delete(ApiConfig.meetingById(meetingId));

      _meetings.removeWhere((m) => m.id == meetingId);
      await _cacheMeetings();

      // Cancel notification (server-side FCM handles reminders, no local cancel needed)
      // Kept for backward compatibility

      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error deleting meeting: $e');
      rethrow;
    }
  }

  Future<void> _syncToCalendar(Meeting meeting) async {
    if (_calendarProvider == null) return;

    try {
      if (_calendarProvider!.isConnected) {
        final eventId = await _calendarProvider!.syncMeetingToCalendar(meeting);

        // Save the Outlook event ID to the database
        if (eventId != null && eventId != meeting.outlookCalendarEventId) {
          await _apiService.patch(
            ApiConfig.meetingCalendarSync(meeting.id),
            body: {'outlookCalendarEventId': eventId},
          );

          // Update local meeting with the event ID
          final index = _meetings.indexWhere((m) => m.id == meeting.id);
          if (index != -1) {
            _meetings[index] = _meetings[index].copyWith(
              outlookCalendarEventId: eventId,
              lastOutlookSync: DateTime.now(),
            );
            await _cacheMeetings();
          }

          debugPrint('✅ Saved Outlook calendar event ID: $eventId');
        }
      }
    } catch (e) {
      debugPrint('Error syncing to calendar: $e');
    }
  }

  List<Meeting> getUpcomingMeetings() {
    final now = DateTime.now();
    return _meetings
        .where(
          (m) =>
              m.startTime.isAfter(now) && m.status == MeetingStatus.scheduled,
        )
        .toList();
  }

  List<Meeting> getTodayMeetings() {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));

    return _meetings
        .where(
          (m) =>
              m.startTime.isAfter(startOfDay) && m.startTime.isBefore(endOfDay),
        )
        .toList();
  }

  List<Meeting> getMeetingsByDate(DateTime date) {
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));

    return _meetings
        .where(
          (m) =>
              m.startTime.isAfter(startOfDay) && m.startTime.isBefore(endOfDay),
        )
        .toList();
  }

  List<Meeting> getMeetingsForDate(DateTime date) {
    return getMeetingsByDate(date);
  }

  /// Cancel meeting (updates status to cancelled)
  Future<void> cancelMeeting(String meetingId) async {
    await updateMeetingStatus(meetingId, MeetingStatus.cancelled);
  }

  List<Meeting> getMeetingsByRoom(String roomId) {
    return _meetings.where((m) => m.roomId == roomId).toList();
  }

  List<Meeting> getMeetingsByStatus(MeetingStatus status) {
    return _meetings.where((m) => m.status == status).toList();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Automatically updates meeting statuses based on current time
  void updateMeetingStatuses() {
    final now = DateTime.now();
    bool hasUpdates = false;

    for (var meeting in _meetings) {
      MeetingStatus newStatus = meeting.status;

      // Don't auto-update cancelled meetings
      if (meeting.status == MeetingStatus.cancelled) {
        continue;
      }

      // Determine status based on time
      if (now.isBefore(meeting.startTime)) {
        newStatus = MeetingStatus.scheduled;
      } else if (now.isAfter(meeting.endTime)) {
        newStatus = MeetingStatus.completed;
      } else if (now.isAfter(meeting.startTime) &&
          now.isBefore(meeting.endTime)) {
        newStatus = MeetingStatus.ongoing;
      }

      // Update if status changed
      if (newStatus != meeting.status) {
        hasUpdates = true;
        final index = _meetings.indexOf(meeting);
        _meetings[index] = meeting.copyWith(status: newStatus);

        // Sync time-based status transition to the dedicated backend status endpoint.
        _apiService
            .patch(
              ApiConfig.meetingStatus(meeting.id),
              body: {'status': newStatus.name},
            )
            .catchError((e) {
              debugPrint(
                'Failed to sync status update for meeting ${meeting.id}: $e',
              );
            });
      }
    }

    // Notify listeners if any updates occurred
    if (hasUpdates) {
      _cacheMeetings(); // Cache updated meetings
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }
}
