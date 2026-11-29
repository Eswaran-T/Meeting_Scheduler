import 'app_config.dart';

class ApiConfig {
  // Load API base URL from --dart-define / .env, falling back to neutral localhost defaults.
  static String get baseUrl => '${AppConfig.defaultServerOrigin}/api';

  // Timeout duration for API requests
  static Duration get timeout => Duration(seconds: AppConfig.apiTimeoutSeconds);

  // API Endpoints
  static const String auth = '/auth';
  static const String meetings = '/meetings';
  static const String rooms = '/rooms';
  static const String admin = '/admin';
  static const String calendar = '/calendar';
  static const String notifications = '/notifications';

  // Auth endpoints
  static const String authGoogle =
      '$auth/google'; // Deprecated - keeping for reference
  static const String authMicrosoft =
      '$auth/microsoft'; // New Microsoft auth endpoint
  static const String authMe = '$auth/me';
  static const String authProfile = '$auth/profile';
  static const String authDepartment = '$auth/department';
  static const String authFcmToken = '$auth/fcm-token';
  static const String authNotificationSettings = '$auth/notification-settings';
  static const String authLogout = '$auth/logout';

  // Meeting endpoints
  static const String meetingsUpcoming = '$meetings/upcoming';
  static const String meetingsToday = '$meetings/today';
  static String meetingsDate(String date) => '$meetings/date/$date';
  static String meetingById(String id) => '$meetings/$id';
  static String meetingStatus(String id) => '$meetings/$id/status';
  static String meetingCalendarSync(String id) => '$meetings/$id/calendar-sync';

  // Room endpoints
  static const String roomsAll = '$rooms/all';
  static const String roomsBuildings = '$rooms/buildings';
  static const String roomsAmenities = '$rooms/amenities';
  static String roomById(String id) => '$rooms/$id';
  static String roomAvailability(String id) => '$rooms/$id/availability';
  static String roomStatus(String id) => '$rooms/$id/status';

  // Admin endpoints
  static const String adminUsers = '$admin/users';
  static String adminUserDetails(String uid) => '$admin/users/$uid';
  static String adminUserRole(String uid) => '$admin/users/$uid/role';
  static String adminUserStatus(String uid) => '$admin/users/$uid/status';
  static String adminUserDepartment(String uid) =>
      '$admin/users/$uid/department';
  static const String adminAnalyticsUsers = '$admin/analytics/users';
  static const String adminAnalyticsMeetings = '$admin/analytics/meetings';
  static const String adminAnalyticsRooms = '$admin/analytics/rooms';
  static const String adminLogs = '$admin/logs';
  static const String adminSettings = '$admin/settings';
  static const String adminAnnouncement = '$admin/settings/announcement';
  static const String adminBlockEmail = '$admin/settings/block-email';
  static String adminUnblockEmail(String email) =>
      '$admin/settings/unblock-email/$email';

  // Calendar endpoints
  static const String calendarStatus = '$calendar/status';
  static const String calendarGoogleConnect = '$calendar/google/connect';
  static const String calendarGoogleDisconnect = '$calendar/google/disconnect';
  static const String calendarOutlookConnect = '$calendar/outlook/connect';
  static const String calendarOutlookDisconnect =
      '$calendar/outlook/disconnect';

  // Notification endpoints
  static String notificationRead(String id) => '$notifications/$id/read';
  static const String notificationMeetingCreated =
      '$notifications/meeting-created';
  static const String notificationMeetingUpdated =
      '$notifications/meeting-updated';
  static const String notificationMeetingCancelled =
      '$notifications/meeting-cancelled';
}
