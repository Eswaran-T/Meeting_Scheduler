// Removed Firestore dependency - using JSON serialization instead

enum UserRole { user, admin, superAdmin }

class NotificationSettings {
  final bool enabled;
  final bool meetingReminders;
  final bool announcements;
  final int reminderMinutesBefore; // Minutes before meeting to send reminder

  NotificationSettings({
    this.enabled = true,
    this.meetingReminders = true,
    this.announcements = true,
    this.reminderMinutesBefore = 15,
  });

  static bool _asBool(dynamic value, {required bool fallback}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      if (normalized == 'true' || normalized == '1') return true;
      if (normalized == 'false' || normalized == '0') return false;
    }
    return fallback;
  }

  static int _asInt(dynamic value, {required int fallback}) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      return int.tryParse(value.trim()) ?? fallback;
    }
    return fallback;
  }

  factory NotificationSettings.fromMap(Map<String, dynamic>? map) {
    if (map == null) return NotificationSettings();
    return NotificationSettings(
      enabled: _asBool(
        map['enabled'] ?? map['notification_enabled'],
        fallback: true,
      ),
      meetingReminders: _asBool(
        map['meetingReminders'] ?? map['notification_meeting_reminders'],
        fallback: true,
      ),
      announcements: _asBool(
        map['announcements'] ?? map['notification_announcements'],
        fallback: true,
      ),
      reminderMinutesBefore: _asInt(
        map['reminderMinutesBefore'] ?? map['notification_reminder_minutes'],
        fallback: 15,
      ),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'enabled': enabled,
      'meetingReminders': meetingReminders,
      'announcements': announcements,
      'reminderMinutesBefore': reminderMinutesBefore,
    };
  }

  NotificationSettings copyWith({
    bool? enabled,
    bool? meetingReminders,
    bool? announcements,
    int? reminderMinutesBefore,
  }) {
    return NotificationSettings(
      enabled: enabled ?? this.enabled,
      meetingReminders: meetingReminders ?? this.meetingReminders,
      announcements: announcements ?? this.announcements,
      reminderMinutesBefore:
          reminderMinutesBefore ?? this.reminderMinutesBefore,
    );
  }
}

class AppUser {
  final String uid;
  final String email;
  final String displayName;
  final String? photoUrl;
  final String department;
  final String? phone;
  final UserRole role;
  final DateTime createdAt;
  final DateTime lastLogin;
  final bool isActive;
  final String? fcmToken;
  final NotificationSettings notificationSettings;

  // Password change flags
  final bool firstLogin;
  final bool mustChangePassword;

  // Microsoft 365 linking
  final bool m365Linked;
  final String? m365Email;
  final bool m365CalendarSyncEnabled;
  final bool m365EmailSyncEnabled;
  final DateTime? m365LastSync;

  AppUser({
    required this.uid,
    required this.email,
    required this.displayName,
    this.photoUrl,
    required this.department,
    this.phone,
    this.role = UserRole.user,
    required this.createdAt,
    required this.lastLogin,
    this.isActive = true,
    this.fcmToken,
    NotificationSettings? notificationSettings,
    this.firstLogin = false,
    this.mustChangePassword = false,
    this.m365Linked = false,
    this.m365Email,
    this.m365CalendarSyncEnabled = true,
    this.m365EmailSyncEnabled = true,
    this.m365LastSync,
  }) : notificationSettings = notificationSettings ?? NotificationSettings();

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      uid: json['uid'] ?? '',
      email: json['email'] ?? '',
      displayName: json['displayName'] ?? '',
      photoUrl: json['photoUrl'],
      department: json['department'] ?? '',
      phone: json['phone'],
      role: UserRole.values.firstWhere(
        (e) => e.name == json['role'],
        orElse: () => UserRole.user,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] ?? 0) * 1000,
      ),
      lastLogin: DateTime.fromMillisecondsSinceEpoch(
        (json['lastLogin'] ?? 0) * 1000,
      ),
      isActive: json['isActive'] ?? true,
      fcmToken: json['fcmToken'],
      notificationSettings: NotificationSettings.fromMap(
        json['notificationSettings'],
      ),
      firstLogin: json['firstLogin'] ?? false,
      mustChangePassword: json['mustChangePassword'] ?? false,
      m365Linked: json['m365Linked'] ?? false,
      m365Email: json['m365Email'],
      m365CalendarSyncEnabled: json['m365CalendarSyncEnabled'] ?? true,
      m365EmailSyncEnabled: json['m365EmailSyncEnabled'] ?? true,
      m365LastSync: json['m365LastSync'] != null
          ? DateTime.fromMillisecondsSinceEpoch((json['m365LastSync']) * 1000)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'uid': uid,
      'email': email,
      'displayName': displayName,
      'photoUrl': photoUrl,
      'department': department,
      'phone': phone,
      'role': role.name,
      'createdAt': createdAt.millisecondsSinceEpoch ~/ 1000,
      'lastLogin': lastLogin.millisecondsSinceEpoch ~/ 1000,
      'isActive': isActive,
      'fcmToken': fcmToken,
      'notificationSettings': notificationSettings.toMap(),
      'firstLogin': firstLogin,
      'mustChangePassword': mustChangePassword,
      'm365Linked': m365Linked,
      'm365Email': m365Email,
      'm365CalendarSyncEnabled': m365CalendarSyncEnabled,
      'm365EmailSyncEnabled': m365EmailSyncEnabled,
      'm365LastSync': m365LastSync != null
          ? m365LastSync!.millisecondsSinceEpoch ~/ 1000
          : null,
    };
  }

  AppUser copyWith({
    String? uid,
    String? email,
    String? displayName,
    String? photoUrl,
    String? department,
    String? phone,
    UserRole? role,
    DateTime? createdAt,
    DateTime? lastLogin,
    bool? isActive,
    String? fcmToken,
    NotificationSettings? notificationSettings,
    bool? firstLogin,
    bool? mustChangePassword,
    bool? m365Linked,
    String? m365Email,
    bool? m365CalendarSyncEnabled,
    bool? m365EmailSyncEnabled,
    DateTime? m365LastSync,
  }) {
    return AppUser(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      photoUrl: photoUrl ?? this.photoUrl,
      department: department ?? this.department,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      createdAt: createdAt ?? this.createdAt,
      lastLogin: lastLogin ?? this.lastLogin,
      isActive: isActive ?? this.isActive,
      fcmToken: fcmToken ?? this.fcmToken,
      notificationSettings: notificationSettings ?? this.notificationSettings,
      firstLogin: firstLogin ?? this.firstLogin,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      m365Linked: m365Linked ?? this.m365Linked,
      m365Email: m365Email ?? this.m365Email,
      m365CalendarSyncEnabled:
          m365CalendarSyncEnabled ?? this.m365CalendarSyncEnabled,
      m365EmailSyncEnabled: m365EmailSyncEnabled ?? this.m365EmailSyncEnabled,
      m365LastSync: m365LastSync ?? this.m365LastSync,
    );
  }

  bool get isAdmin => role == UserRole.admin || role == UserRole.superAdmin;
}
