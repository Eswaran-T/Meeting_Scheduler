import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/user.dart';
import '../models/meeting.dart';
import '../models/app_notification.dart';
import '../services/notification_service.dart';
import '../services/api_service.dart';
import '../services/websocket_service.dart';
import '../config/api_config.dart';

/// Coordinates notification history polling, real-time WebSocket alerts,
/// reminder preferences, and unread state for the signed-in user.
class NotificationProvider extends ChangeNotifier {
  final NotificationService _notificationService = NotificationService();
  final ApiService _apiService = ApiService();
  final WebSocketService _wsService = WebSocketService();

  bool _isInitialized = false;
  bool _isLoading = false;
  String? _error;
  NotificationSettings _settings = NotificationSettings();
  List<AppNotification> _notifications = [];
  Timer? _pollTimer;
  Timer? _refreshDebounceTimer;
  final Map<String, DateTime> _recentRealtimeNotificationKeys = {};

  bool get isInitialized => _isInitialized;
  bool get isLoading => _isLoading;
  String? get error => _error;
  NotificationSettings get settings => _settings;
  String? get fcmToken => _notificationService.fcmToken;
  List<AppNotification> get notifications => _notifications;
  int get unreadCount => _notifications.where((n) => !n.isRead).length;

  /// Initialize the notification provider
  Future<void> initialize(String? userId) async {
    if (_isInitialized) return;

    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      // Initialize notification service
      await _notificationService.initialize();

      // Load user settings if logged in
      if (userId != null) {
        await loadSettings(userId);
        final token = await _notificationService.getToken();
        await _notificationService.updateFcmToken(userId, token);

        // Fetch initial notifications
        await fetchNotifications();

        // Listen for instant WebSocket notifications
        _wsService.on('notification:$userId', (data) {
          debugPrint('📨 Received instant notification: $data');
          _handleInstantNotification(data);
        });

        // Generic channel used by durable sync envelopes.
        _wsService.on('notification:event', (data) {
          debugPrint('📨 Received instant notification (generic): $data');
          _handleInstantNotification(data);
        });

        // Start polling for new notifications every 5 minutes as backup
        // WebSocket provides instant notifications, polling is just a safety net
        _pollTimer = Timer.periodic(const Duration(minutes: 5), (_) {
          fetchNotifications();
        });
      }

      _isInitialized = true;
    } catch (e) {
      _error = 'Failed to initialize notifications: $e';
      debugPrint(_error);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Load notification settings from API
  Future<void> loadSettings(String userId) async {
    try {
      final response = await _apiService.get(ApiConfig.authProfile);
      final settingsMap = _extractSettingsMap(response);

      if (settingsMap != null) {
        _settings = NotificationSettings.fromMap(settingsMap);
      }

      notifyListeners();
    } catch (e) {
      debugPrint('Error loading notification settings: $e');
    }
  }

  /// Update notification settings
  Future<bool> updateSettings(
    String userId,
    NotificationSettings newSettings,
  ) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      // Update via API
      final response = await _apiService.put(
        ApiConfig.authNotificationSettings,
        body: newSettings.toMap(),
      );

      final settingsMap = _extractSettingsMap(response);
      _settings = settingsMap != null
          ? NotificationSettings.fromMap(settingsMap)
          : newSettings;
      return true;
    } catch (e) {
      _error = 'Failed to update settings: $e';
      debugPrint(_error);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Map<String, dynamic>? _extractSettingsMap(dynamic response) {
    if (response is! Map<String, dynamic>) {
      return null;
    }

    final direct = response['notificationSettings'];
    if (direct is Map<String, dynamic>) {
      return direct;
    }

    final data = response['data'];
    if (data is Map<String, dynamic>) {
      final nested = data['notificationSettings'];
      if (nested is Map<String, dynamic>) {
        return nested;
      }

      final user = data['user'];
      if (user is Map<String, dynamic>) {
        final userSettings = user['notificationSettings'];
        if (userSettings is Map<String, dynamic>) {
          return userSettings;
        }
      }
    }

    return null;
  }

  /// Toggle notifications enabled
  Future<bool> toggleNotifications(String userId, bool enabled) async {
    return updateSettings(userId, _settings.copyWith(enabled: enabled));
  }

  /// Toggle meeting reminders
  Future<bool> toggleMeetingReminders(String userId, bool enabled) async {
    return updateSettings(
      userId,
      _settings.copyWith(meetingReminders: enabled),
    );
  }

  /// Toggle announcements
  Future<bool> toggleAnnouncements(String userId, bool enabled) async {
    return updateSettings(userId, _settings.copyWith(announcements: enabled));
  }

  /// Update reminder time
  Future<bool> updateReminderTime(String userId, int minutes) async {
    return updateSettings(
      userId,
      _settings.copyWith(reminderMinutesBefore: minutes),
    );
  }

  /// Schedule reminder for a meeting
  /// NOTE: Meeting reminders are now handled by server-side FCM scheduler
  /// This method is kept for backward compatibility but does nothing
  Future<void> scheduleMeetingReminder(Meeting meeting) async {
    debugPrint(
      'ℹ️ Local meeting reminder scheduling disabled - server handles via FCM',
    );
    return;
  }

  /// Cancel meeting reminder
  /// NOTE: Reminders are handled server-side, no local cancellation needed
  Future<void> cancelMeetingReminder(String meetingId) async {
    debugPrint(
      'ℹ️ Local reminder cancellation not needed - server handles via FCM',
    );
    return;
  }

  /// Schedule reminders for all upcoming meetings
  Future<void> scheduleAllMeetingReminders(
    String userEmail,
    List<Meeting> meetings,
  ) async {
    if (!_settings.enabled || !_settings.meetingReminders) return;

    final now = DateTime.now();
    int scheduledCount = 0;

    for (final meeting in meetings) {
      // Only schedule for future meetings
      if (!meeting.startTime.isAfter(now)) continue;

      // Reminders are now handled by server-side FCM scheduler
      // No need for local scheduling
    }

    debugPrint('✅ Scheduled $scheduledCount meeting reminders for $userEmail');
  }

  /// Cancel all scheduled reminders
  Future<void> cancelAllReminders() async {
    await _notificationService.cancelAllNotifications();
  }

  /// Show immediate notification
  Future<void> showNotification({
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_settings.enabled) return;

    await _notificationService.showNotification(
      title: title,
      body: body,
      payload: payload,
    );
  }

  /// Update FCM token (call when user logs in)
  Future<void> onUserLogin(String userId) async {
    final token = await _notificationService.getToken();
    await _notificationService.updateFcmToken(userId, token);
    await loadSettings(userId);

    // Settings are loaded from auth provider
  }

  /// Handle user logout
  Future<void> onUserLogout(String userId) async {
    // Clear FCM token via API
    try {
      await _notificationService.updateFcmToken(userId, '');
    } catch (e) {
      debugPrint('Error removing FCM token: $e');
    }

    // Cancel all scheduled notifications
    await cancelAllReminders();

    _settings = NotificationSettings();
    notifyListeners();
  }

  /// Get pending notifications count
  Future<int> getPendingNotificationsCount() async {
    final pending = await _notificationService.getPendingNotifications();
    return pending.length;
  }

  /// Fetch notifications from backend
  Future<void> fetchNotifications({bool silent = false}) async {
    try {
      if (!silent) {
        _isLoading = true;
        notifyListeners();
      }

      final response = await _apiService.get(ApiConfig.notifications);

      if (response is List) {
        _notifications = response
            .map((json) => AppNotification.fromJson(json))
            .toList();

        // Don't show local notifications here - they're already shown via WebSocket
        // This prevents duplicate notifications during polling
      }

      _error = null;
    } catch (e) {
      _error = 'Failed to load notifications: $e';
      debugPrint(_error);
    } finally {
      if (!silent) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Mark notification as read
  Future<void> markAsRead(String notificationId) async {
    try {
      await _apiService.patch(ApiConfig.notificationRead(notificationId));

      final index = _notifications.indexWhere((n) => n.id == notificationId);
      if (index != -1) {
        _notifications[index] = _notifications[index].copyWith(isRead: true);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error marking notification as read: $e');
    }
  }

  /// Delete notification
  Future<void> deleteNotification(String notificationId) async {
    try {
      await _apiService.delete('${ApiConfig.notifications}/$notificationId');
      _notifications.removeWhere((n) => n.id == notificationId);
      notifyListeners();
    } catch (e) {
      debugPrint('Error deleting notification: $e');
    }
  }

  /// Mark all notifications as read
  Future<void> markAllAsRead() async {
    try {
      for (var notification in _notifications.where((n) => !n.isRead)) {
        await markAsRead(notification.id);
      }
    } catch (e) {
      debugPrint('Error marking all as read: $e');
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _refreshDebounceTimer?.cancel();
    super.dispose();
  }

  void _scheduleDebouncedRefresh() {
    _refreshDebounceTimer?.cancel();
    _refreshDebounceTimer = Timer(const Duration(seconds: 10), () {
      fetchNotifications(silent: true);
    });
  }

  /// Handle instant WebSocket notification
  void _handleInstantNotification(dynamic data) {
    try {
      debugPrint('🔥 _handleInstantNotification called with data: $data');

      final payload = data is Map<String, dynamic>
          ? data
          : Map<String, dynamic>.from(data as Map? ?? {});

      final title = payload['title'] ?? 'New Notification';
      final body = payload['body'] ?? '';
      final type = payload['type'] ?? 'notification';

      final now = DateTime.now();
      final dedupKey =
          (payload['transportMessageId']?.toString().trim().isNotEmpty ?? false)
          ? 'tmid:${payload['transportMessageId']}'
          : 'evt:$type|${payload['meetingId'] ?? ''}|$title|$body';
      final lastSeen = _recentRealtimeNotificationKeys[dedupKey];
      if (lastSeen != null &&
          now.difference(lastSeen) <= const Duration(seconds: 30)) {
        debugPrint('⚠️ Duplicate realtime notification suppressed: $dedupKey');
        return;
      }

      _recentRealtimeNotificationKeys.removeWhere(
        (_, timestamp) =>
            now.difference(timestamp) > const Duration(minutes: 5),
      );
      _recentRealtimeNotificationKeys[dedupKey] = now;

      // Check settings based on notification type
      if (!_settings.enabled) {
        debugPrint('⚠️ Notifications are disabled');
        return;
      }

      if (type == 'meeting_created' ||
          type == 'meeting_updated' ||
          type == 'meeting_deleted' ||
          type == 'meeting_cancelled') {
        if (!_settings.meetingReminders) {
          debugPrint('⚠️ Meeting notifications are disabled');
          return;
        }
      } else if (type == 'announcement') {
        if (!_settings.announcements) {
          debugPrint('⚠️ Announcements are disabled');
          return;
        }
      }

      debugPrint('📢 Showing instant notification: $title - $body');

      // Show local notification immediately
      _notificationService.showNotification(
        title: title,
        body: body,
        payload: jsonEncode(payload),
      );

      _notificationService.reportDeliveredReceipt(
        payload,
        source: 'websocket_instant',
      );

      final instantNotification = AppNotification(
        id: 'instant_${now.microsecondsSinceEpoch}',
        userId: '',
        type: type,
        title: title,
        body: body,
        data: payload,
        isRead: false,
        createdAt: now,
      );

      _notifications = [
        instantNotification,
        ..._notifications.where((n) => n.id != instantNotification.id),
      ];
      notifyListeners();

      // Keep backend list aligned without hammering UI or API per event.
      _scheduleDebouncedRefresh();
    } catch (e) {
      debugPrint('❌ Error handling instant notification: $e');
    }
  }
}
