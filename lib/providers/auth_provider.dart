import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../models/user.dart';
import '../models/admin_permissions.dart';
import '../services/local_auth_service.dart';
import '../services/websocket_service.dart';
import '../services/notification_service.dart';
import '../services/api_service.dart';

/// Manages authenticated session state, user profile caching, permissions,
/// WebSocket lifecycle, and push-token registration.
class AuthProvider extends ChangeNotifier {
  final LocalAuthService _authService = LocalAuthService();

  AppUser? _appUser;
  AdminPermissions? _permissions;
  bool _isLoading = false;
  String? _error;

  // Domain restrictions are now managed in backend system settings

  AppUser? get appUser => _appUser;
  AppUser? get currentUser => _appUser; // Alias for compatibility
  AdminPermissions? get permissions => _permissions;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isAuthenticated => _appUser != null;
  bool get isAdmin => _appUser?.isAdmin ?? false;
  bool get isSuperAdmin => _appUser?.role == UserRole.superAdmin;

  AuthProvider() {
    _init();
  }

  Future<void> _init() async {
    // Check if user is already signed in and restore session
    _isLoading = true;
    notifyListeners();

    try {
      final sessionData = await _authService.signInSilently();
      if (sessionData != null) {
        _appUser = sessionData['user'] as AppUser;
        await _cacheUserData(_appUser!);
        _loadPermissions();

        // Initialize authenticated WebSocket connection for real-time updates
        WebSocketService().connect(authToken: ApiService().token);
      }
    } catch (e) {
      debugPrint('Error during auth init: $e');
      // Try to load from cache
      _appUser = await _loadCachedUserData();
      _loadPermissions();
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> _loadUserData() async {
    try {
      final user = await _authService.getCurrentUser();
      _appUser = user;
      await _cacheUserData(user);
      _loadPermissions();
      _error = null;

      // Initialize authenticated WebSocket connection for real-time updates
      WebSocketService().connect(authToken: ApiService().token);
    } catch (e) {
      debugPrint('Error loading user data: $e');
      // Try to load from cache
      _appUser = await _loadCachedUserData();
      _loadPermissions();
      _error = e.toString();
    }
    notifyListeners();
  }

  Future<void> _cacheUserData(AppUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cached_user', jsonEncode(user.toJson()));
  }

  Future<AppUser?> _loadCachedUserData() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('cached_user');
    if (cached != null) {
      return AppUser.fromJson(jsonDecode(cached));
    }
    return null;
  }

  void _loadPermissions() {
    if (_appUser == null) {
      _permissions = AdminPermissions.none();
      return;
    }

    switch (_appUser!.role) {
      case UserRole.superAdmin:
        _permissions = AdminPermissions.superAdmin();
        break;
      case UserRole.admin:
        _permissions = AdminPermissions.admin();
        break;
      case UserRole.user:
        _permissions = AdminPermissions.none();
        break;
    }
  }

  // =========================================================================
  // INITIAL SETUP
  // =========================================================================

  /// Check if initial admin setup is needed
  Future<bool> checkNeedsSetup() async {
    try {
      return await _authService.checkNeedsSetup();
    } catch (e) {
      debugPrint('Error checking setup status: $e');
      return false;
    }
  }

  /// Setup initial admin user (no authentication required)
  Future<void> setupAdmin({
    required String email,
    required String displayName,
    String? password,
    String? department,
    String? phone,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final result = await _authService.setupAdmin(
        email: email,
        displayName: displayName,
        password: password,
        department: department,
        phone: phone,
      );
      _appUser = result['user'] as AppUser;
      await _cacheUserData(_appUser!);
      _loadPermissions();
      _error = null;

      // Initialize authenticated WebSocket connection for real-time updates
      WebSocketService().connect(authToken: ApiService().token);

      // Register FCM token after successful setup
      await _registerFcmToken();
    } catch (e) {
      _error = e.toString();
      _appUser = null;
      _permissions = null;
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // =========================================================================
  // AUTHENTICATION
  // =========================================================================

  Future<void> signInWithMicrosoft() async {
    // Microsoft sign-in not supported - use email/password login
    throw Exception(
      'Microsoft sign-in is not supported. '
      'Please register/login with email and password.',
    );
  }

  // New login method for email/password authentication
  Future<void> login({
    required String email,
    required String password,
    bool terminateExistingSessions = false,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final result = await _authService.login(
        email: email,
        password: password,
        terminateExistingSessions: terminateExistingSessions,
        platform: 'flutter',
      );
      _appUser = result['user'] as AppUser;
      await _cacheUserData(_appUser!);
      _loadPermissions();
      _error = null;

      // Initialize authenticated WebSocket connection for real-time updates
      await WebSocketService().connect(authToken: ApiService().token);

      // Register FCM token after successful sign-in
      await _registerFcmToken();
    } catch (e) {
      _error = e.toString();
      _appUser = null;
      _permissions = null;
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Preview active sessions for this account before forced takeover login.
  Future<List<Map<String, dynamic>>> checkLoginSessions({
    required String email,
    required String password,
  }) {
    return _authService.checkLoginSessions(email: email, password: password);
  }

  /// List sessions for current authenticated user.
  Future<List<Map<String, dynamic>>> getSessions() {
    return _authService.getSessions();
  }

  /// List sessions plus current session id metadata.
  Future<Map<String, dynamic>> getSessionsOverview() {
    return _authService.getSessionsOverview();
  }

  /// Revoke an individual session (remote logout support).
  Future<void> revokeSession(String sessionId) {
    return _authService.revokeSession(sessionId);
  }

  // Registration method
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
    String? department,
    String? phone,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final result = await _authService.register(
        email: email,
        password: password,
        displayName: displayName,
        department: department,
        phone: phone,
      );
      _appUser = result['user'] as AppUser;
      await _cacheUserData(_appUser!);
      _loadPermissions();
      _error = null;

      // Initialize authenticated WebSocket connection for real-time updates
      await WebSocketService().connect(authToken: ApiService().token);

      // Register FCM token after successful registration
      await _registerFcmToken();
    } catch (e) {
      _error = e.toString();
      _appUser = null;
      _permissions = null;
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Register FCM token with backend
  Future<void> _registerFcmToken() async {
    try {
      final fcmToken = await NotificationService().getToken();
      if (fcmToken.isNotEmpty) {
        debugPrint('📱 Registering FCM token with backend');
        await _authService.updateFcmToken(fcmToken);
        debugPrint('✅ FCM token registered successfully');
      }
    } catch (e) {
      debugPrint('❌ Error registering FCM token: $e');
      // Don't throw - this is non-critical
    }
  }

  Future<void> signOut() async {
    _isLoading = true;
    notifyListeners();

    try {
      await _authService.signOut();
      _appUser = null;
      _permissions = null;
      _error = null;

      // Disconnect WebSocket
      WebSocketService().disconnect();

      // Clear cached data
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('cached_user');
    } catch (e) {
      _error = e.toString();
      debugPrint('Error during sign out: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateProfile({String? displayName, String? photoUrl}) async {
    if (_appUser == null) return;

    try {
      final updatedUser = await _authService.updateProfile(
        displayName: displayName,
        photoUrl: photoUrl,
      );
      _appUser = updatedUser;
      await _cacheUserData(_appUser!);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating profile: $e');
      rethrow;
    }
  }

  Future<void> updateDepartment(String department) async {
    if (_appUser == null) return;

    try {
      await _authService.updateProfile(
        displayName: _appUser!.displayName,
        department: department,
        phone: _appUser!.phone,
      );
      // Update local user object
      _appUser = _appUser!.copyWith(department: department);
      await _cacheUserData(_appUser!);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating department: $e');
      rethrow;
    }
  }

  /// Update user department (alias for updateDepartment)
  Future<void> updateUserDepartment(String department) async {
    await updateDepartment(department);
  }

  Future<void> updateNotificationSettings({
    bool? enabled,
    bool? meetingReminders,
    bool? announcements,
    int? reminderMinutesBefore,
  }) async {
    if (_appUser == null) return;

    try {
      final updatedSettings = await _authService.updateNotificationSettings(
        enabled: enabled,
        meetingReminders: meetingReminders,
        announcements: announcements,
        reminderMinutesBefore: reminderMinutesBefore,
      );

      // Preserve all existing user fields (e.g. phone, m365 flags, role) via copyWith.
      _appUser = _appUser!.copyWith(notificationSettings: updatedSettings);
      await _cacheUserData(_appUser!);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating notification settings: $e');
      rethrow;
    }
  }

  Future<void> refreshUserData() async {
    await _loadUserData();
  }

  /// Change user password
  Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    if (_appUser == null) {
      throw Exception('User not authenticated');
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _authService.changePassword(
        currentPassword: oldPassword,
        newPassword: newPassword,
      );

      // Reload user data to get updated flags
      await _loadUserData();

      _error = null;
    } catch (e) {
      _error = e.toString();
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
