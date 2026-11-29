import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/microsoft_calendar_service.dart';
import '../models/meeting.dart';

/// Provider for managing Microsoft Calendar (Outlook) connection and sync state
/// Follows the same pattern as NotificationProvider
class CalendarProvider extends ChangeNotifier {
  final MicrosoftCalendarService _calendarService = MicrosoftCalendarService();

  bool _isConnected = false;
  bool _isSyncing = false;
  String? _userEmail;
  String? _error;

  // Preferences key
  static const String _autoSyncKey = 'calendar_auto_sync';
  bool _autoSyncEnabled = true;

  bool get isConnected => _isConnected;
  bool get isSyncing => _isSyncing;
  String? get userEmail => _userEmail;
  String? get error => _error;
  bool get autoSyncEnabled => _autoSyncEnabled;

  CalendarProvider() {
    _init();
  }

  /// Initialize and check connection status
  Future<void> _init() async {
    _isConnected = await _calendarService.hasCalendarAccess();
    await _loadPreferences();
    notifyListeners();
  }

  /// Load user preferences
  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    _autoSyncEnabled = prefs.getBool(_autoSyncKey) ?? true;
  }

  /// Save user preferences
  Future<void> _savePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoSyncKey, _autoSyncEnabled);
  }

  /// Connect to Microsoft Calendar (Outlook)
  Future<bool> connectToMicrosoftCalendar() async {
    _error = null;
    notifyListeners();

    try {
      // Initialize calendar service
      await _calendarService.initialize();
      final hasAccess = await _calendarService.hasCalendarAccess();

      if (hasAccess) {
        _isConnected = true;
        _error = null;
        notifyListeners();
        return true;
      } else {
        _error = 'Failed to connect to Microsoft Calendar';
        notifyListeners();
        return false;
      }
    } catch (e) {
      _error = 'Error connecting to Microsoft Calendar: $e';
      notifyListeners();
      return false;
    }
  }

  /// Disconnect from Microsoft Calendar
  Future<void> disconnectFromMicrosoftCalendar() async {
    try {
      _isConnected = false;
      _userEmail = null;
      _error = null;
      notifyListeners();
    } catch (e) {
      _error = 'Error disconnecting: $e';
      notifyListeners();
    }
  }

  /// Toggle auto-sync setting
  Future<void> toggleAutoSync(bool enabled) async {
    _autoSyncEnabled = enabled;
    await _savePreferences();
    notifyListeners();
  }

  /// Sync a single meeting to calendar
  Future<String?> syncMeetingToCalendar(Meeting meeting) async {
    if (!_isConnected) {
      _error = 'Not connected to Microsoft Calendar';
      notifyListeners();
      return null;
    }

    try {
      if (meeting.outlookCalendarEventId != null) {
        // Update existing event
        final success = await _calendarService.updateCalendarEvent(
          meeting.outlookCalendarEventId!,
          meeting,
        );
        return success ? meeting.outlookCalendarEventId : null;
      } else {
        // Create new event
        final eventId = await _calendarService.createCalendarEvent(meeting);
        return eventId;
      }
    } catch (e) {
      _error = 'Failed to sync meeting: $e';
      notifyListeners();
      return null;
    }
  }

  /// Delete a meeting from calendar
  Future<bool> deleteMeetingFromCalendar(String eventId) async {
    if (!_isConnected) {
      _error = 'Not connected to Microsoft Calendar';
      notifyListeners();
      return false;
    }

    try {
      return await _calendarService.deleteCalendarEvent(eventId);
    } catch (e) {
      _error = 'Failed to delete event: $e';
      notifyListeners();
      return false;
    }
  }

  /// Bulk sync multiple meetings to calendar
  Future<void> syncAllMeetings(List<Meeting> meetings) async {
    if (!_isConnected) {
      _error = 'Not connected to Microsoft Calendar';
      notifyListeners();
      return;
    }

    _isSyncing = true;
    _error = null;
    notifyListeners();

    int successCount = 0;
    int failCount = 0;

    for (final meeting in meetings) {
      if (meeting.syncToCalendar && meeting.googleCalendarEventId == null) {
        final eventId = await syncMeetingToCalendar(meeting);
        if (eventId != null) {
          successCount++;
        } else {
          failCount++;
        }

        // Small delay to avoid rate limiting
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }

    _isSyncing = false;

    if (failCount > 0) {
      _error = 'Synced $successCount meetings, $failCount failed';
    }

    notifyListeners();
  }

  /// Retry failed syncs
  Future<void> retryFailedSyncs(List<Meeting> meetings) async {
    final failedMeetings = meetings
        .where(
          (m) =>
              m.syncToCalendar &&
              m.calendarSyncError != null &&
              m.googleCalendarEventId == null,
        )
        .toList();

    await syncAllMeetings(failedMeetings);
  }

  /// Clear error message
  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Check connection status
  Future<void> checkConnection() async {
    _isConnected = await _calendarService.hasCalendarAccess();
    notifyListeners();
  }
}
