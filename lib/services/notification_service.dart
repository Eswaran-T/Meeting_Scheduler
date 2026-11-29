import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz;
import '../models/meeting.dart';
import '../services/api_service.dart';
import '../services/local_auth_service.dart';
import '../main.dart';

// Top-level function to handle background messages
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('📩 Background message: ${message.messageId}');

  // Initialize local notifications if not already initialized
  final FlutterLocalNotificationsPlugin localNotifications =
      FlutterLocalNotificationsPlugin();

  // Android initialization
  const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
  const initSettings = InitializationSettings(android: androidSettings);
  await localNotifications.initialize(initSettings);

  // Get title and body from data payload (data-only messages)
  final data = message.data;
  final title = data['title'] ?? 'Notification';
  final body = data['body'] ?? '';

  // APNs alert fallback is rendered by iOS when app is background/killed.
  // Skip local duplicate rendering for iOS in background isolate.
  if (Platform.isIOS) {
    debugPrint(
      'ℹ️ Skipping background local notification on iOS to avoid duplicate alert',
    );
    return;
  }

  final androidDetails = AndroidNotificationDetails(
    data['type'] == 'announcement' ? 'announcements' : 'meeting_reminders',
    data['type'] == 'announcement' ? 'Announcements' : 'Meeting Reminders',
    importance: Importance.high,
    priority: Priority.high,
    showWhen: true,
    icon: '@mipmap/ic_launcher',
  );

  const iosDetails = DarwinNotificationDetails(
    presentAlert: true,
    presentBadge: true,
    presentSound: true,
  );

  final notificationDetails = NotificationDetails(
    android: androidDetails,
    iOS: iosDetails,
  );

  await localNotifications.show(
    DateTime.now().millisecondsSinceEpoch ~/ 1000,
    title,
    body,
    notificationDetails,
    payload: jsonEncode(data),
  );

  debugPrint('✅ Displayed background notification: $title');
}

/// Singleton service managing Firebase Cloud Messaging, local reminder
/// notifications, delivery receipts, and notification channel configuration.
class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final ApiService _apiService = ApiService();
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  FirebaseMessaging get _firebaseMessaging => FirebaseMessaging.instance;

  bool _isInitialized = false;
  String? _fcmToken;
  final Map<String, DateTime> _recentNotificationKeys = {};
  final Map<String, DateTime> _recentTransportMessageIds = {};
  bool _receiptFlushInProgress = false;

  static const Duration _notificationDedupWindow = Duration(seconds: 10);
  static const String _pendingReceiptsStorageKey =
      'notification_pending_receipts_v1';

  String? get fcmToken => _fcmToken;

  /// Retrieves the cached or current Firebase Cloud Messaging token.
  Future<String> getToken() async {
    if (_fcmToken != null) return _fcmToken!;

    try {
      _fcmToken = await _firebaseMessaging.getToken();
      return _fcmToken ?? '';
    } catch (e) {
      debugPrint('Error getting FCM token: $e');
      return '';
    }
  }

  // Notification channel for Android
  static const AndroidNotificationChannel _meetingChannel =
      AndroidNotificationChannel(
        'meeting_reminders',
        'Meeting Reminders',
        description: 'Notifications for upcoming meeting reminders',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      );

  static const AndroidNotificationChannel _announcementChannel =
      AndroidNotificationChannel(
        'announcements',
        'Announcements',
        description: 'Admin announcements and updates',
        importance: Importance.defaultImportance,
        playSound: true,
      );

  /// Initialize the notification service
  Future<void> initialize() async {
    if (_isInitialized) return;

    // Initialize timezone
    tz.initializeTimeZones();

    // Initialize local notifications
    await _initializeLocalNotifications();

    // Request permissions (Android 13+, iOS)
    await _requestPermissions();

    // Create notification channels (Android)
    await _createNotificationChannels();

    // Initialize Firebase Messaging
    await _initializeFirebaseMessaging();

    // Flush pending receipts collected while device/app was offline.
    await _flushPendingReceipts();

    _isInitialized = true;
    debugPrint('✅ NotificationService initialized');
  }

  /// Initialize Firebase Cloud Messaging
  Future<void> _initializeFirebaseMessaging() async {
    try {
      // Request FCM permissions
      NotificationSettings settings = await _firebaseMessaging
          .requestPermission(
            alert: true,
            badge: true,
            sound: true,
            provisional: false,
          );

      debugPrint('📱 FCM Permission Status: ${settings.authorizationStatus}');

      // Get FCM token without logging the raw token value.
      _fcmToken = await _firebaseMessaging.getToken();

      // Handle token refresh
      _firebaseMessaging.onTokenRefresh.listen((newToken) async {
        _fcmToken = newToken;
        // Update token on backend if user is logged in
        try {
          final authService = LocalAuthService();
          await authService.updateFcmToken(newToken);
        } catch (e) {
          debugPrint('Failed to update FCM token on backend: $e');
        }
      });

      // Handle foreground messages
      FirebaseMessaging.onMessage.listen(_handleForegroundMessage);

      // Handle background message handler
      FirebaseMessaging.onBackgroundMessage(
        _firebaseMessagingBackgroundHandler,
      );

      // Handle notification taps when app is in background
      FirebaseMessaging.onMessageOpenedApp.listen(_handleNotificationTap);

      // Check if app was opened from a terminated state via notification
      RemoteMessage? initialMessage = await _firebaseMessaging
          .getInitialMessage();
      if (initialMessage != null) {
        _handleNotificationTap(initialMessage);
      }
    } catch (e) {
      debugPrint('❌ Error initializing Firebase Messaging: $e');
    }
  }

  /// Handle foreground FCM message
  /// Handle foreground messages by showing a local notification
  void _handleForegroundMessage(RemoteMessage message) {
    // Get title and body from data payload (data-only messages)
    final data = message.data;
    final title = data['title'] ?? 'Notification';
    final body = data['body'] ?? '';

    _reportReceiptFromPayload(
      data,
      status: 'delivered',
      source: 'fcm_foreground',
    );

    // iOS may render APNs alert payload automatically in foreground depending
    // on presentation behavior. Skip local re-display when notification exists.
    if (Platform.isIOS && message.notification != null) {
      return;
    }

    // Show local notification when app is in foreground
    showNotification(title: title, body: body, payload: json.encode(data));
  }

  /// Handle notification tap
  void _handleNotificationTap(RemoteMessage message) {
    final data = message.data;
    _reportReceiptFromPayload(data, status: 'opened', source: 'fcm_opened_app');
    _navigateBasedOnNotification(data);
  }

  Future<void> _initializeLocalNotifications() async {
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
      onDidReceiveBackgroundNotificationResponse:
          _onBackgroundNotificationTapped,
    );
  }

  /// Request notification permissions
  Future<void> _requestPermissions() async {
    if (Platform.isAndroid) {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      // Request notification permission (Android 13+)
      final notificationPermission = await androidPlugin
          ?.requestNotificationsPermission();
      debugPrint(
        '📱 Notification permission: ${notificationPermission ?? "not requested"}',
      );

      // Request exact alarm permission (Android 12+)
      final exactAlarmPermission = await androidPlugin
          ?.requestExactAlarmsPermission();
      debugPrint(
        '⏰ Exact alarm permission: ${exactAlarmPermission ?? "not requested"}',
      );
    }
  }

  Future<void> _createNotificationChannels() async {
    if (Platform.isAndroid) {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      await androidPlugin?.createNotificationChannel(_meetingChannel);
      await androidPlugin?.createNotificationChannel(_announcementChannel);
    }
  }

  /// Callback when notification is tapped
  void _onNotificationTapped(NotificationResponse response) {
    debugPrint('Notification tapped: ${response.payload}');
    if (response.payload != null) {
      try {
        final data = json.decode(response.payload!);
        _reportReceiptFromPayload(
          data is Map<String, dynamic>
              ? data
              : Map<String, dynamic>.from(data as Map? ?? {}),
          status: 'opened',
          source: 'local_tap',
        );
        _navigateBasedOnNotification(data);
      } catch (e) {
        debugPrint('Error parsing notification payload: $e');
      }
    }
  }

  @pragma('vm:entry-point')
  static void _onBackgroundNotificationTapped(NotificationResponse response) {
    debugPrint('Background notification tapped: ${response.payload}');
    if (response.payload != null) {
      try {
        final data = json.decode(response.payload!);
        _navigateBasedOnNotification(data);
      } catch (e) {
        debugPrint('Error parsing background notification payload: $e');
      }
    }
  }

  /// Navigate to appropriate screen based on notification data
  static void _navigateBasedOnNotification(Map<String, dynamic> data) {
    final context = navigatorKey.currentContext;
    if (context == null) {
      debugPrint('⚠️ Navigation context not available');
      return;
    }

    final type = data['type'];
    final meetingId = data['meetingId'];

    debugPrint('📍 Navigating based on notification type: $type');

    switch (type) {
      case 'meeting_reminder':
      case 'meeting_update':
      case 'meeting_cancelled':
        if (meetingId != null) {
          // Navigate to meeting details
          // Note: You may need to implement a route or direct navigation
          debugPrint('Navigate to meeting: $meetingId');
          // Example: Navigator.of(context).pushNamed('/meeting-details', arguments: meetingId);
        }
        break;
      case 'announcement':
        // Navigate to announcements or home
        debugPrint('Navigate to announcements');
        // Example: Navigator.of(context).pushNamed('/home');
        break;
      default:
        debugPrint('Unknown notification type: $type');
    }
  }

  /// Show an immediate notification
  Future<void> showNotification({
    required String title,
    required String body,
    String? payload,
    String channelId = 'meeting_reminders',
  }) async {
    debugPrint('🔔 showNotification called: $title - $body');

    final dedupKey = '$channelId|$title|$body';
    final now = DateTime.now();
    String? transportMessageId;
    if (payload != null && payload.isNotEmpty) {
      try {
        final decoded = jsonDecode(payload);
        if (decoded is Map && decoded['transportMessageId'] != null) {
          transportMessageId = decoded['transportMessageId'].toString();
        }
      } catch (_) {
        // Non-JSON payloads are allowed; no transport-id dedup applied.
      }
    }

    if (transportMessageId != null && transportMessageId.isNotEmpty) {
      final seenAt = _recentTransportMessageIds[transportMessageId];
      if (seenAt != null &&
          now.difference(seenAt) <= const Duration(hours: 24)) {
        debugPrint(
          '⚠️ Duplicate notification suppressed by transport id: $transportMessageId',
        );
        return;
      }
      _recentTransportMessageIds[transportMessageId] = now;
    }

    final lastShown = _recentNotificationKeys[dedupKey];

    if (lastShown != null &&
        now.difference(lastShown) <= _notificationDedupWindow) {
      debugPrint('⚠️ Duplicate notification suppressed: $title');
      return;
    }

    // Keep dedupe map bounded by pruning stale keys.
    _recentNotificationKeys.removeWhere(
      (_, timestamp) => now.difference(timestamp) > const Duration(minutes: 5),
    );
    _recentTransportMessageIds.removeWhere(
      (_, timestamp) => now.difference(timestamp) > const Duration(hours: 24),
    );
    _recentNotificationKeys[dedupKey] = now;

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelId == 'announcements' ? 'Announcements' : 'Meeting Reminders',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      icon: '@mipmap/ic_launcher',
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      await _localNotifications.show(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title,
        body,
        details,
        payload: payload,
      );
      debugPrint('✅ Notification shown successfully');
    } catch (e) {
      debugPrint('❌ Error showing notification: $e');
    }
  }

  /// Report a delivered receipt from caller-provided payload data.
  Future<void> reportDeliveredReceipt(
    Map<String, dynamic> payload, {
    String source = 'app_local',
  }) async {
    await _reportReceiptFromPayload(
      payload,
      status: 'delivered',
      source: source,
    );
  }

  Future<void> _reportReceiptFromPayload(
    Map<String, dynamic> payload, {
    required String status,
    required String source,
  }) async {
    final rawMessageId = payload['transportMessageId'];
    if (rawMessageId == null) return;

    final transportMessageId = rawMessageId.toString().trim();
    if (transportMessageId.isEmpty) return;

    int? notificationId;
    final rawNotificationId = payload['notificationId'];
    if (rawNotificationId != null) {
      notificationId = int.tryParse(rawNotificationId.toString());
    }

    try {
      final receiptBody = {
        'transportMessageId': transportMessageId,
        'status': status,
        'source': source,
        if (notificationId != null) 'notificationId': notificationId,
        'payload': payload,
        'receivedAt': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      };

      await _apiService.post('/notifications/receipt', body: receiptBody);
      await _flushPendingReceipts();
    } catch (e) {
      debugPrint('⚠️ Failed to report notification receipt ($status): $e');
      await _enqueuePendingReceipt({
        'transportMessageId': transportMessageId,
        'status': status,
        'source': source,
        if (notificationId != null) 'notificationId': notificationId,
        'payload': payload,
        'receivedAt': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      });
    }
  }

  Future<void> _enqueuePendingReceipt(Map<String, dynamic> receipt) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingReceiptsStorageKey);
      final List<dynamic> list = raw != null
          ? jsonDecode(raw) as List<dynamic>
          : <dynamic>[];
      list.add(receipt);
      await prefs.setString(_pendingReceiptsStorageKey, jsonEncode(list));
    } catch (e) {
      debugPrint('⚠️ Failed to enqueue pending receipt: $e');
    }
  }

  Future<void> _flushPendingReceipts() async {
    if (_receiptFlushInProgress) return;

    _receiptFlushInProgress = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingReceiptsStorageKey);
      if (raw == null || raw.isEmpty) {
        return;
      }

      final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
      if (list.isEmpty) {
        await prefs.remove(_pendingReceiptsStorageKey);
        return;
      }

      final List<Map<String, dynamic>> remaining = [];
      for (final item in list) {
        final body = Map<String, dynamic>.from(item as Map);
        try {
          await _apiService.post('/notifications/receipt', body: body);
        } catch (_) {
          remaining.add(body);
        }
      }

      if (remaining.isEmpty) {
        await prefs.remove(_pendingReceiptsStorageKey);
      } else {
        await prefs.setString(
          _pendingReceiptsStorageKey,
          jsonEncode(remaining),
        );
      }
    } catch (e) {
      debugPrint('⚠️ Failed to flush pending receipts: $e');
    } finally {
      _receiptFlushInProgress = false;
    }
  }

  /// Schedule a notification for a future time
  Future<void> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledTime,
    String? payload,
    String channelId = 'meeting_reminders',
  }) async {
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelId == 'announcements' ? 'Announcements' : 'Meeting Reminders',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      icon: '@mipmap/ic_launcher',
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _localNotifications.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(scheduledTime, tz.local),
      details,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: payload,
      matchDateTimeComponents: null,
    );

    debugPrint('✅ Scheduled notification #$id for: $scheduledTime');
  }

  /// Schedule a meeting reminder (LOCAL - Only for testing/fallback)
  /// NOTE: Production meeting reminders are handled by server-side FCM scheduler
  /// This method is kept for backward compatibility and testing purposes
  Future<void> scheduleMeetingReminder({
    required Meeting meeting,
    required int minutesBefore,
  }) async {
    debugPrint(
      '⚠️ Local reminder scheduling called - Server-side FCM handles production reminders',
    );

    final reminderTime = meeting.startTime.subtract(
      Duration(minutes: minutesBefore),
    );

    debugPrint('═══════════════════════════════════════════');
    debugPrint('📅 SCHEDULING LOCAL MEETING REMINDER (Testing/Fallback)');
    debugPrint('Meeting: ${meeting.title}');
    debugPrint('Start Time: ${meeting.startTime}');
    debugPrint('Reminder Time: $reminderTime');
    debugPrint('Current Time: ${DateTime.now()}');
    debugPrint('═══════════════════════════════════════════');

    // Don't schedule if reminder time is in the past
    if (reminderTime.isBefore(DateTime.now())) {
      debugPrint('⚠️ Reminder time is in the past, skipping');
      return;
    }

    final payload = jsonEncode({
      'type': 'meeting_reminder',
      'meetingId': meeting.id,
      'roomId': meeting.roomId,
    });

    await scheduleNotification(
      id: meeting.id.hashCode,
      title: 'Meeting Reminder',
      body:
          '${meeting.title} starts in $minutesBefore minutes\nRoom: ${meeting.roomName}',
      scheduledTime: reminderTime,
      payload: payload,
    );
  }

  /// Cancel a scheduled notification
  Future<void> cancelNotification(int id) async {
    await _localNotifications.cancel(id);
    debugPrint('Cancelled notification: $id');
  }

  /// Cancel meeting reminder
  Future<void> cancelMeetingReminder(String meetingId) async {
    await cancelNotification(meetingId.hashCode);
  }

  /// Cancel all notifications
  Future<void> cancelAllNotifications() async {
    await _localNotifications.cancelAll();
    debugPrint('Cancelled all notifications');
  }

  /// Update FCM token for user
  Future<void> updateFcmToken(String userId, String? token) async {
    if (token == null) return;

    try {
      _fcmToken = token;
      await _apiService.put('/auth/fcm-token', body: {'fcmToken': token});
      debugPrint('FCM token updated for user: $userId');
    } catch (e) {
      debugPrint('Error updating FCM token: $e');
    }
  }

  // Removed FCM topic subscription - not needed for local backend

  /// Returns all currently scheduled local notification requests.
  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    return await _localNotifications.pendingNotificationRequests();
  }

  /// Triggers an immediate sample notification to verify local delivery.
  Future<void> showTestNotification() async {
    await showNotification(
      title: 'Test Notification',
      body: 'Local notifications are working!',
      payload: '{"type": "test"}',
    );
  }

  /// Check if notifications are enabled
  Future<bool> areNotificationsEnabled() async {
    if (Platform.isAndroid) {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      final enabled = await androidPlugin?.areNotificationsEnabled();
      return enabled ?? false;
    }
    return true; // iOS handles this differently
  }

  /// Check if exact alarm permission is granted (Android 12+)
  Future<bool> canScheduleExactAlarms() async {
    if (Platform.isAndroid) {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      final canSchedule = await androidPlugin?.canScheduleExactNotifications();
      return canSchedule ?? false;
    }
    return true; // iOS doesn't need this permission
  }

  /// Request exact alarm permission (Android 12+)
  /// Returns true if granted, false otherwise
  Future<bool> requestExactAlarmPermission() async {
    if (Platform.isAndroid) {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      // This will open the system settings page for the app
      final granted = await androidPlugin?.requestExactAlarmsPermission();
      return granted ?? false;
    }
    return true;
  }

  /// Get initialization status
  bool get isInitialized => _isInitialized;
}
