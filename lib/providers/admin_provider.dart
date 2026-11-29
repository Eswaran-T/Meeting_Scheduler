import 'package:flutter/material.dart';
import '../models/user.dart';
import '../models/room.dart';
import '../models/admin_permissions.dart';
import '../services/api_service.dart';
import '../config/api_config.dart';

/// Manages admin-only data including users, rooms, activity logs, analytics,
/// announcements, and organization-wide system settings.
class AdminProvider extends ChangeNotifier {
  final ApiService _apiService = ApiService();

  List<AppUser> _users = [];
  List<Room> _managedRooms = [];
  List<ActivityLog> _activityLogs = [];
  SystemSettings _systemSettings = SystemSettings();
  bool _isLoading = false;
  String? _error;

  // Analytics data
  Map<String, dynamic> _userAnalytics = {};
  Map<String, dynamic> _meetingAnalytics = {};
  Map<String, dynamic> _roomAnalytics = {};

  List<AppUser> get users => _users;
  List<Room> get managedRooms => _managedRooms;
  List<ActivityLog> get activityLogs => _activityLogs;
  SystemSettings get systemSettings => _systemSettings;
  bool get isLoading => _isLoading;
  String? get error => _error;
  Map<String, dynamic> get userAnalytics => _userAnalytics;
  Map<String, dynamic> get meetingAnalytics => _meetingAnalytics;
  Map<String, dynamic> get roomAnalytics => _roomAnalytics;
  Map<String, dynamic> get userStats => _userAnalytics;
  Map<String, dynamic> get meetingStats => _meetingAnalytics;
  Map<String, dynamic> get roomStats => _roomAnalytics;

  // Filtered user lists
  List<AppUser> get activeUsers => _users.where((u) => u.isActive).toList();
  List<AppUser> get inactiveUsers => _users.where((u) => !u.isActive).toList();
  List<AppUser> get adminUsers => _users
      .where((u) => u.role == UserRole.admin || u.role == UserRole.superAdmin)
      .toList();
  List<AppUser> get regularUsers =>
      _users.where((u) => u.role == UserRole.user).toList();

  /// Load all users
  Future<void> loadUsers() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final response = await _apiService.get(ApiConfig.adminUsers);
      _users = (response as List)
          .map((json) => AppUser.fromJson(json))
          .toList();
      _error = null;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error loading users: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Update user role
  Future<void> updateUserRole(String userId, UserRole role) async {
    try {
      await _apiService.patch(
        ApiConfig.adminUserRole(userId),
        body: {'role': role.name},
      );

      final index = _users.indexWhere((u) => u.uid == userId);
      if (index != -1) {
        _users[index] = _users[index].copyWith(role: role);
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating user role: $e');
      rethrow;
    }
  }

  /// Activate/deactivate user
  Future<void> toggleUserStatus(String userId, bool isActive) async {
    try {
      await _apiService.patch(
        ApiConfig.adminUserStatus(userId),
        body: {'isActive': isActive},
      );

      final index = _users.indexWhere((u) => u.uid == userId);
      if (index != -1) {
        _users[index] = _users[index].copyWith(isActive: isActive);
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error toggling user status: $e');
      rethrow;
    }
  }

  /// Create new user (admin only)
  Future<AppUser> createUser({
    required String email,
    required String displayName,
    required String defaultPassword,
    String? department,
    String? phone,
    UserRole role = UserRole.user,
  }) async {
    try {
      final response = await _apiService.post(
        '/auth/admin/create-user',
        body: {
          'email': email,
          'display_name': displayName,
          'default_password': defaultPassword,
          'department': department ?? '',
          'phone': phone ?? '',
          'role': role.name,
        },
      );

      if (response['success'] == true && response['data'] != null) {
        // Reload users to get the fresh list
        await loadUsers();

        // Find and return the newly created user
        final newUser = _users.firstWhere(
          (u) => u.uid == response['data']['uid'],
        );
        return newUser;
      } else {
        throw Exception(response['message'] ?? 'Failed to create user');
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error creating user: $e');
      rethrow;
    }
  }

  /// Reset user password (admin only)
  Future<void> resetUserPassword({
    required String userId,
    required String newPassword,
  }) async {
    try {
      final response = await _apiService.post(
        '/auth/admin/reset-password',
        body: {'user_id': userId, 'new_password': newPassword},
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Failed to reset password');
      }

      // Optionally reload users to get updated data
      await loadUsers();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error resetting password: $e');
      rethrow;
    }
  }

  /// Update user department
  Future<void> updateUserDepartment(String userId, String department) async {
    try {
      await _apiService.patch(
        ApiConfig.adminUserDepartment(userId),
        body: {'department': department},
      );

      final index = _users.indexWhere((u) => u.uid == userId);
      if (index != -1) {
        _users[index] = _users[index].copyWith(department: department);
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating user department: $e');
      rethrow;
    }
  }

  /// Update user details
  Future<void> updateUserDetails({
    required String userId,
    required String email,
    required String displayName,
    required String department,
    String? phone,
  }) async {
    try {
      final response = await _apiService.patch(
        ApiConfig.adminUserDetails(userId),
        body: {
          'email': email,
          'displayName': displayName,
          'department': department,
          'phone': phone ?? '',
        },
      );

      final updated = response is Map<String, dynamic>
          ? response['user'] as Map<String, dynamic>?
          : null;

      final index = _users.indexWhere((u) => u.uid == userId);
      if (index != -1) {
        final current = _users[index];
        if (updated != null) {
          _users[index] = current.copyWith(
            email: (updated['email'] as String?) ?? current.email,
            displayName:
                (updated['displayName'] as String?) ?? current.displayName,
            department:
                (updated['department'] as String?) ?? current.department,
            phone: updated['phone'] as String?,
          );
        } else {
          _users[index] = current.copyWith(
            email: email,
            displayName: displayName,
            department: department,
            phone: phone,
          );
        }
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating user details: $e');
      rethrow;
    }
  }

  /// Load analytics
  Future<void> loadAnalytics() async {
    try {
      final userResponse = await _apiService.get(ApiConfig.adminAnalyticsUsers);
      _userAnalytics = userResponse as Map<String, dynamic>;

      final meetingResponse = await _apiService.get(
        ApiConfig.adminAnalyticsMeetings,
      );
      _meetingAnalytics = meetingResponse as Map<String, dynamic>;

      final roomResponse = await _apiService.get(ApiConfig.adminAnalyticsRooms);
      _roomAnalytics = roomResponse as Map<String, dynamic>;

      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error loading analytics: $e');
    }
  }

  /// Load activity logs
  Future<void> loadActivityLogs({int limit = 50, int offset = 0}) async {
    try {
      final response = await _apiService.get(
        ApiConfig.adminLogs,
        queryParams: {'limit': limit.toString(), 'offset': offset.toString()},
      );

      if (response is List) {
        _activityLogs = response
            .map((json) => ActivityLog.fromJson(json))
            .toList();
        notifyListeners();
      } else {
        _activityLogs = [];
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error loading activity logs: $e');
      _activityLogs = []; // Set empty list on error
      notifyListeners();
    }
  }

  /// Load system settings
  Future<void> loadSettings() async {
    try {
      final response = await _apiService.get(ApiConfig.adminSettings);
      _systemSettings = SystemSettings.fromJson(response);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error loading settings: $e');
    }
  }

  /// Load system settings (alias for loadSettings)
  Future<void> loadSystemSettings() => loadSettings();

  /// Update system settings
  Future<void> updateSettings({
    String? organizationName,
    List<String>? allowedDomains,
    bool? requireApproval,
    int? maxMeetingDuration,
    int? advanceBookingDays,
    bool? allowRecurringMeetings,
    Map<String, String>? workingHours,
  }) async {
    try {
      final updates = <String, dynamic>{};
      if (organizationName != null) {
        updates['organizationName'] = organizationName;
      }
      if (allowedDomains != null) {
        updates['allowedDomains'] = allowedDomains;
      }
      if (requireApproval != null) {
        updates['requireApproval'] = requireApproval;
      }
      if (maxMeetingDuration != null) {
        updates['maxMeetingDuration'] = maxMeetingDuration;
      }
      if (advanceBookingDays != null) {
        updates['advanceBookingDays'] = advanceBookingDays;
      }
      if (allowRecurringMeetings != null) {
        updates['allowRecurringMeetings'] = allowRecurringMeetings;
      }
      if (workingHours != null) {
        updates['workingHours'] = workingHours;
      }

      final response = await _apiService.put(
        ApiConfig.adminSettings,
        body: updates,
      );

      _systemSettings = SystemSettings.fromJson(response);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating settings: $e');
      rethrow;
    }
  }

  /// Adds an allowed email domain via the backend admin settings API.
  Future<void> addAllowedDomain(String domain) async {
    try {
      await _apiService.post(
        '${ApiConfig.adminSettings}/domains/add',
        body: {'domain': domain},
      );
      await loadSystemSettings();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error adding domain: $e');
      rethrow;
    }
  }

  /// Removes an allowed email domain via the backend admin settings API.
  Future<void> removeAllowedDomain(String domain) async {
    try {
      await _apiService.delete(
        '${ApiConfig.adminSettings}/domains/${Uri.encodeComponent(domain)}',
      );
      await loadSystemSettings();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error removing domain: $e');
      rethrow;
    }
  }

  /// Create announcement
  Future<void> createAnnouncement(
    String message, {
    DateTime? expiryDate,
  }) async {
    try {
      await _apiService.post(
        ApiConfig.adminAnnouncement,
        body: {
          'message': message,
          if (expiryDate != null) 'expiryDate': expiryDate.toIso8601String(),
        },
      );

      await loadSettings(); // Reload to get updated announcement
    } catch (e) {
      _error = e.toString();
      debugPrint('Error creating announcement: $e');
      rethrow;
    }
  }

  /// Clear announcement
  Future<void> clearAnnouncement() async {
    try {
      await _apiService.delete(ApiConfig.adminAnnouncement);
      await loadSettings(); // Reload to get updated settings
    } catch (e) {
      _error = e.toString();
      debugPrint('Error clearing announcement: $e');
      rethrow;
    }
  }

  /// Block email
  Future<void> blockEmail(String email) async {
    try {
      await _apiService.post(ApiConfig.adminBlockEmail, body: {'email': email});

      await loadSettings(); // Reload to get updated blocked emails
    } catch (e) {
      _error = e.toString();
      debugPrint('Error blocking email: $e');
      rethrow;
    }
  }

  /// Unblock email
  Future<void> unblockEmail(String email) async {
    try {
      await _apiService.delete(ApiConfig.adminUnblockEmail(email));
      await loadSettings(); // Reload to get updated blocked emails
    } catch (e) {
      _error = e.toString();
      debugPrint('Error unblocking email: $e');
      rethrow;
    }
  }

  /// Send announcement (alias for createAnnouncement)
  Future<void> sendAnnouncement(String message, DateTime? expiryDate) async {
    await createAnnouncement(message, expiryDate: expiryDate);
  }

  /// Block user email (alias for blockEmail with extra parameters)
  Future<void> blockUserEmail(
    String email,
    String userId,
    String userEmail,
  ) async {
    await blockEmail(email);
  }

  /// Unblock user email (alias for unblockEmail)
  Future<void> unblockUserEmail(String email) async {
    await unblockEmail(email);
  }

  /// Update system settings (alias for updateSettings)
  Future<void> updateSystemSettings({
    String? organizationName,
    List<String>? allowedDomains,
    bool? requireApproval,
    int? maxMeetingDuration,
    int? advanceBookingDays,
    bool? allowRecurringMeetings,
    Map<String, String>? workingHours,
  }) async {
    await updateSettings(
      organizationName: organizationName,
      allowedDomains: allowedDomains,
      requireApproval: requireApproval,
      maxMeetingDuration: maxMeetingDuration,
      advanceBookingDays: advanceBookingDays,
      allowRecurringMeetings: allowRecurringMeetings,
      workingHours: workingHours,
    );
  }

  /// Load rooms for management
  Future<void> loadRooms() async {
    try {
      final response = await _apiService.get(ApiConfig.rooms);
      _managedRooms = (response as List)
          .map((json) => Room.fromJson(json))
          .toList();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error loading rooms: $e');
    }
  }

  /// Update room
  Future<bool> updateRoom(Room room) async {
    try {
      await _apiService.put(ApiConfig.roomById(room.id), body: room.toJson());

      final index = _managedRooms.indexWhere((r) => r.id == room.id);
      if (index != -1) {
        _managedRooms[index] = room;
        notifyListeners();
      }
      return true;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating room: $e');
      return false;
    }
  }

  /// Add room
  Future<bool> addRoom(Room room) async {
    try {
      final response = await _apiService.post(
        ApiConfig.rooms,
        body: room.toJson(),
      );

      final newRoom = Room.fromJson(response);
      _managedRooms.add(newRoom);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error adding room: $e');
      return false;
    }
  }

  /// Toggle room status
  Future<bool> toggleRoomStatus(String roomId, bool isActive) async {
    try {
      await _apiService.patch(
        ApiConfig.roomStatus(roomId),
        body: {'isActive': isActive},
      );

      final index = _managedRooms.indexWhere((r) => r.id == roomId);
      if (index != -1) {
        _managedRooms[index] = _managedRooms[index].copyWith(
          isActive: isActive,
        );
        notifyListeners();
      }
      return true;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error toggling room status: $e');
      return false;
    }
  }

  /// Delete room
  Future<bool> deleteRoom(String roomId) async {
    try {
      await _apiService.delete(ApiConfig.roomById(roomId));
      _managedRooms.removeWhere((r) => r.id == roomId);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error deleting room: $e');
      return false;
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Download meeting report
  Future<String> downloadMeetingReport({
    required DateTime startDate,
    required DateTime endDate,
    required String reportType,
  }) async {
    try {
      final queryParams = {
        'startDate': startDate.toIso8601String(),
        'endDate': endDate.toIso8601String(),
        'type': reportType,
      };

      // Call the API to download the report as raw CSV text
      final csvContent = await _apiService.getRaw(
        '${ApiConfig.admin}/reports/meetings',
        queryParams: queryParams,
      );

      debugPrint('Report downloaded successfully, ${csvContent.length} bytes');

      // Return the CSV content so the UI can handle saving/sharing
      return csvContent;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error downloading report: $e');
      rethrow;
    }
  }
}
