import 'package:flutter/material.dart';
import '../models/user.dart';
import 'api_service.dart';

/// REST client for local backend authentication, registration, session
/// management, and profile updates.
class LocalAuthService {
  final ApiService _apiService = ApiService();

  // =========================================================================
  // INITIAL SETUP
  // =========================================================================

  /// Check if initial admin setup is needed
  Future<bool> checkNeedsSetup() async {
    try {
      final response = await _apiService.get('/auth/check-setup');

      if (!response['success']) {
        return false;
      }

      return response['data']['needsSetup'] ?? false;
    } catch (e) {
      debugPrint('❌ Check setup error: $e');
      return false;
    }
  }

  /// Setup initial admin user (no authentication required)
  Future<Map<String, dynamic>> setupAdmin({
    required String email,
    required String displayName,
    String? password,
    String? department,
    String? phone,
  }) async {
    try {
      final response = await _apiService.post(
        '/auth/setup-admin',
        body: {
          'email': email,
          'display_name': displayName,
          if (password != null && password.isNotEmpty) 'password': password,
          if (department != null) 'department': department,
          if (phone != null) 'phone': phone,
        },
      );

      if (!response['success']) {
        throw Exception(response['message'] ?? 'Admin setup failed');
      }

      final data = response['data'];
      final String token = data['token'];
      final AppUser user = AppUser.fromJson(data['user']);

      // Store token
      await _apiService.setToken(token);

      return {'token': token, 'user': user};
    } catch (e) {
      debugPrint('❌ Admin setup error: $e');
      rethrow;
    }
  }

  // =========================================================================
  // AUTHENTICATION
  // =========================================================================

  /// Register new user with email and password
  Future<Map<String, dynamic>> register({
    required String email,
    required String password,
    required String displayName,
    String? department,
    String? phone,
  }) async {
    try {
      final response = await _apiService.post(
        '/auth/register',
        body: {
          'email': email,
          'password': password,
          'displayName': displayName,
          if (department != null) 'department': department,
          if (phone != null) 'phone': phone,
        },
      );

      if (!response['success']) {
        throw Exception(response['message'] ?? 'Registration failed');
      }

      final data = response['data'];
      final String token = data['token'];
      final AppUser user = AppUser.fromJson(data['user']);

      // Store token
      await _apiService.setToken(token);

      return {'token': token, 'user': user};
    } catch (e) {
      debugPrint('❌ Registration error: $e');
      rethrow;
    }
  }

  /// Login with email and password
  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
    bool terminateExistingSessions = false,
    String? deviceName,
    String? platform,
    String? appVersion,
  }) async {
    try {
      final response = await _apiService.post(
        '/auth/login',
        body: {
          'email': email,
          'password': password,
          'terminateExistingSessions': terminateExistingSessions,
          if (deviceName != null) 'deviceName': deviceName,
          if (platform != null) 'platform': platform,
          if (appVersion != null) 'appVersion': appVersion,
        },
      );

      if (!response['success']) {
        throw Exception(response['message'] ?? 'Login failed');
      }

      final data = response['data'];
      final String token = data['token'];
      final AppUser user = AppUser.fromJson(data['user']);

      // Store token
      await _apiService.setToken(token);

      return {'token': token, 'user': user};
    } catch (e) {
      debugPrint('❌ Login error: $e');
      rethrow;
    }
  }

  /// Validate credentials and retrieve active sessions for takeover prompt
  Future<List<Map<String, dynamic>>> checkLoginSessions({
    required String email,
    required String password,
  }) async {
    final response = await _apiService.post(
      '/auth/login/check-sessions',
      body: {'email': email, 'password': password},
    );

    if (response['success'] != true) {
      throw Exception(response['message'] ?? 'Failed to check sessions');
    }

    final sessions = response['data']?['sessions'];
    if (sessions is List) {
      return sessions.map((s) => Map<String, dynamic>.from(s as Map)).toList();
    }

    return [];
  }

  /// List all sessions for current user
  Future<List<Map<String, dynamic>>> getSessions() async {
    final overview = await getSessionsOverview();
    return overview['sessions'] as List<Map<String, dynamic>>;
  }

  /// List all sessions and identify current active session id.
  Future<Map<String, dynamic>> getSessionsOverview() async {
    final response = await _apiService.get('/auth/sessions');
    if (response['success'] != true) {
      throw Exception(response['message'] ?? 'Failed to fetch sessions');
    }

    final sessions = response['data']?['sessions'];
    final currentSessionId = response['data']?['currentSessionId'];

    final parsedSessions = <Map<String, dynamic>>[];
    if (sessions is List) {
      parsedSessions.addAll(
        sessions.map((s) => Map<String, dynamic>.from(s as Map)),
      );
    }

    return {
      'sessions': parsedSessions,
      'currentSessionId': currentSessionId?.toString(),
    };
  }

  /// Revoke a specific session by id
  Future<void> revokeSession(String sessionId) async {
    final response = await _apiService.delete('/auth/sessions/$sessionId');
    if (response['success'] != true) {
      throw Exception(response['message'] ?? 'Failed to revoke session');
    }
  }

  /// Silent sign-in (restore session from stored token)
  Future<Map<String, dynamic>?> signInSilently() async {
    try {
      // Initialize API service to load token from storage
      await _apiService.initialize();

      final String? token = _apiService.token;

      if (token == null || token.isEmpty) {
        return null;
      }

      // Try to fetch current user
      final response = await _apiService.get('/auth/profile');

      if (!response['success']) {
        await signOut();
        return null;
      }

      final AppUser user = AppUser.fromJson(response['data']['user']);

      return {'token': token, 'user': user};
    } catch (e) {
      debugPrint('❌ Silent sign-in failed: $e');
      await signOut();
      return null;
    }
  }

  /// Get current user
  Future<AppUser> getCurrentUser() async {
    final response = await _apiService.get('/auth/profile');

    if (!response['success']) {
      throw Exception(response['message'] ?? 'Failed to get user profile');
    }

    return AppUser.fromJson(response['data']['user']);
  }

  /// Updates the current user's profile fields using the backend camelCase schema.
  Future<AppUser> updateProfile({
    String? displayName,
    String? department,
    String? phone,
    String? photoUrl,
  }) async {
    final response = await _apiService.put(
      '/auth/profile',
      body: {
        if (displayName != null) 'displayName': displayName,
        if (department != null) 'department': department,
        if (phone != null) 'phone': phone,
        if (photoUrl != null) 'photoUrl': photoUrl,
      },
    );

    if (!response['success']) {
      throw Exception(response['message'] ?? 'Failed to update profile');
    }

    return AppUser.fromJson(response['data']['user']);
  }

  /// Change password
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final response = await _apiService.put(
      '/auth/password',
      body: {'current_password': currentPassword, 'new_password': newPassword},
    );

    if (!response['success']) {
      throw Exception(response['message'] ?? 'Failed to change password');
    }
  }

  /// Update FCM token for push notifications
  Future<void> updateFcmToken(String fcmToken) async {
    try {
      await _apiService.put('/auth/fcm-token', body: {'fcmToken': fcmToken});
    } catch (e) {
      debugPrint('Failed to update FCM token: $e');
    }
  }

  /// Update notification settings
  Future<NotificationSettings> updateNotificationSettings({
    bool? enabled,
    bool? meetingReminders,
    bool? announcements,
    int? reminderMinutesBefore,
  }) async {
    final response = await _apiService.put(
      '/auth/notification-settings',
      body: {
        if (enabled != null) 'notification_enabled': enabled,
        if (meetingReminders != null)
          'notification_meeting_reminders': meetingReminders,
        if (announcements != null) 'notification_announcements': announcements,
        if (reminderMinutesBefore != null)
          'notification_reminder_minutes': reminderMinutesBefore,
      },
    );

    if (!response['success']) {
      throw Exception('Failed to update notification settings');
    }

    return NotificationSettings.fromMap(
      response['data']['notificationSettings'],
    );
  }

  /// Sign out
  Future<void> signOut() async {
    try {
      // Call backend logout endpoint
      await _apiService.post('/auth/logout');
    } catch (e) {
      debugPrint('Error during backend logout: $e');
    }

    // Clear stored token
    await _apiService.clearToken();
  }

  /// Check if user is signed in
  Future<bool> isSignedIn() async {
    await _apiService.initialize();
    final token = _apiService.token;
    return token != null && token.isNotEmpty;
  }
}
