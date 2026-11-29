/// Defines granular permissions for admin users
class AdminPermissions {
  final bool canManageUsers;
  final bool canManageRooms;
  final bool canManageMeetings;
  final bool canViewAnalytics;
  final bool canExportData;
  final bool canManageSettings;
  final bool canSendAnnouncements;
  final bool canApproveRegistrations;

  const AdminPermissions({
    this.canManageUsers = false,
    this.canManageRooms = false,
    this.canManageMeetings = false,
    this.canViewAnalytics = false,
    this.canExportData = false,
    this.canManageSettings = false,
    this.canSendAnnouncements = false,
    this.canApproveRegistrations = false,
  });

  /// Default permissions for regular admin
  factory AdminPermissions.admin() {
    return const AdminPermissions(
      canManageUsers: true,
      canManageRooms: true,
      canManageMeetings: true,
      canViewAnalytics: true,
      canExportData: false,
      canManageSettings: false,
      canSendAnnouncements: true,
      canApproveRegistrations: true,
    );
  }

  /// Full permissions for super admin
  factory AdminPermissions.superAdmin() {
    return const AdminPermissions(
      canManageUsers: true,
      canManageRooms: true,
      canManageMeetings: true,
      canViewAnalytics: true,
      canExportData: true,
      canManageSettings: true,
      canSendAnnouncements: true,
      canApproveRegistrations: true,
    );
  }

  /// No permissions for regular users
  factory AdminPermissions.none() {
    return const AdminPermissions();
  }

  factory AdminPermissions.fromMap(Map<String, dynamic>? data) {
    if (data == null) return AdminPermissions.none();
    return AdminPermissions(
      canManageUsers: data['canManageUsers'] ?? false,
      canManageRooms: data['canManageRooms'] ?? false,
      canManageMeetings: data['canManageMeetings'] ?? false,
      canViewAnalytics: data['canViewAnalytics'] ?? false,
      canExportData: data['canExportData'] ?? false,
      canManageSettings: data['canManageSettings'] ?? false,
      canSendAnnouncements: data['canSendAnnouncements'] ?? false,
      canApproveRegistrations: data['canApproveRegistrations'] ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'canManageUsers': canManageUsers,
      'canManageRooms': canManageRooms,
      'canManageMeetings': canManageMeetings,
      'canViewAnalytics': canViewAnalytics,
      'canExportData': canExportData,
      'canManageSettings': canManageSettings,
      'canSendAnnouncements': canSendAnnouncements,
      'canApproveRegistrations': canApproveRegistrations,
    };
  }

  AdminPermissions copyWith({
    bool? canManageUsers,
    bool? canManageRooms,
    bool? canManageMeetings,
    bool? canViewAnalytics,
    bool? canExportData,
    bool? canManageSettings,
    bool? canSendAnnouncements,
    bool? canApproveRegistrations,
  }) {
    return AdminPermissions(
      canManageUsers: canManageUsers ?? this.canManageUsers,
      canManageRooms: canManageRooms ?? this.canManageRooms,
      canManageMeetings: canManageMeetings ?? this.canManageMeetings,
      canViewAnalytics: canViewAnalytics ?? this.canViewAnalytics,
      canExportData: canExportData ?? this.canExportData,
      canManageSettings: canManageSettings ?? this.canManageSettings,
      canSendAnnouncements: canSendAnnouncements ?? this.canSendAnnouncements,
      canApproveRegistrations:
          canApproveRegistrations ?? this.canApproveRegistrations,
    );
  }

  bool get hasAnyPermission =>
      canManageUsers ||
      canManageRooms ||
      canManageMeetings ||
      canViewAnalytics ||
      canExportData ||
      canManageSettings ||
      canSendAnnouncements ||
      canApproveRegistrations;

  List<String> get permissionsList {
    final list = <String>[];
    if (canManageUsers) list.add('Manage Users');
    if (canManageRooms) list.add('Manage Rooms');
    if (canManageMeetings) list.add('Manage Meetings');
    if (canViewAnalytics) list.add('View Analytics');
    if (canExportData) list.add('Export Data');
    if (canManageSettings) list.add('Manage Settings');
    if (canSendAnnouncements) list.add('Send Announcements');
    if (canApproveRegistrations) list.add('Approve Registrations');
    return list;
  }
}

/// System-wide settings managed by super admin
class SystemSettings {
  final String organizationName;
  final List<String> allowedDomains; // Changed from single domain to list
  final bool requireApproval;
  final int maxMeetingDuration; // in minutes
  final int advanceBookingDays;
  final bool allowRecurringMeetings;
  final String? announcementMessage;
  final DateTime? announcementExpiry;
  final List<String> blockedEmails;
  final Map<String, dynamic> workingHours;

  SystemSettings({
    this.organizationName = 'Your Organization',
    this.allowedDomains =
        const [], // Empty by default, first user can configure
    this.requireApproval = false,
    this.maxMeetingDuration = 240,
    this.advanceBookingDays = 30,
    this.allowRecurringMeetings = true,
    this.announcementMessage,
    this.announcementExpiry,
    this.blockedEmails = const [],
    this.workingHours = const {'start': '08:00', 'end': '20:00'},
  });

  factory SystemSettings.fromJson(Map<String, dynamic> data) {
    return SystemSettings(
      organizationName: data['organizationName'] ?? 'Your Organization',
      allowedDomains: List<String>.from(data['allowedDomains'] ?? []),
      requireApproval: data['requireApproval'] ?? false,
      maxMeetingDuration: data['maxMeetingDuration'] ?? 240,
      advanceBookingDays: data['advanceBookingDays'] ?? 30,
      allowRecurringMeetings: data['allowRecurringMeetings'] ?? true,
      announcementMessage: data['announcementMessage'],
      announcementExpiry: data['announcementExpiry'] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              data['announcementExpiry'] * 1000,
            )
          : null,
      blockedEmails: List<String>.from(data['blockedEmails'] ?? []),
      workingHours: Map<String, dynamic>.from(
        data['workingHours'] ?? {'start': '08:00', 'end': '20:00'},
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'organizationName': organizationName,
      'allowedDomains': allowedDomains,
      'requireApproval': requireApproval,
      'maxMeetingDuration': maxMeetingDuration,
      'advanceBookingDays': advanceBookingDays,
      'allowRecurringMeetings': allowRecurringMeetings,
      'announcementMessage': announcementMessage,
      'announcementExpiry': announcementExpiry != null
          ? announcementExpiry!.millisecondsSinceEpoch ~/ 1000
          : null,
      'blockedEmails': blockedEmails,
      'workingHours': workingHours,
    };
  }

  SystemSettings copyWith({
    String? organizationName,
    List<String>? allowedDomains,
    bool? requireApproval,
    int? maxMeetingDuration,
    int? advanceBookingDays,
    bool? allowRecurringMeetings,
    String? announcementMessage,
    DateTime? announcementExpiry,
    List<String>? blockedEmails,
    Map<String, dynamic>? workingHours,
  }) {
    return SystemSettings(
      organizationName: organizationName ?? this.organizationName,
      allowedDomains: allowedDomains ?? this.allowedDomains,
      requireApproval: requireApproval ?? this.requireApproval,
      maxMeetingDuration: maxMeetingDuration ?? this.maxMeetingDuration,
      advanceBookingDays: advanceBookingDays ?? this.advanceBookingDays,
      allowRecurringMeetings:
          allowRecurringMeetings ?? this.allowRecurringMeetings,
      announcementMessage: announcementMessage ?? this.announcementMessage,
      announcementExpiry: announcementExpiry ?? this.announcementExpiry,
      blockedEmails: blockedEmails ?? this.blockedEmails,
      workingHours: workingHours ?? this.workingHours,
    );
  }

  // Helper getter for backward compatibility
  String get allowedDomain =>
      allowedDomains.isEmpty ? '' : allowedDomains.first;
}

/// Activity log entry for audit trail
class ActivityLog {
  final String id;
  final String userId;
  final String userEmail;
  final String action;
  final String targetType; // user, meeting, room, setting
  final String? targetId;
  final String description;
  final Map<String, dynamic>? oldValue;
  final Map<String, dynamic>? newValue;
  final DateTime timestamp;

  ActivityLog({
    required this.id,
    required this.userId,
    required this.userEmail,
    required this.action,
    required this.targetType,
    this.targetId,
    required this.description,
    this.oldValue,
    this.newValue,
    required this.timestamp,
  });

  factory ActivityLog.fromJson(Map<String, dynamic> data) {
    // Safely parse timestamp - handle both int and string
    int timestampValue = 0;
    if (data['timestamp'] != null) {
      if (data['timestamp'] is int) {
        timestampValue = data['timestamp'];
      } else if (data['timestamp'] is String) {
        timestampValue = int.tryParse(data['timestamp']) ?? 0;
      }
    }

    return ActivityLog(
      id: data['id']?.toString() ?? '',
      userId: data['userId']?.toString() ?? data['user_id']?.toString() ?? '',
      userEmail:
          data['userEmail']?.toString() ?? data['user_email']?.toString() ?? '',
      action: data['action']?.toString() ?? '',
      targetType:
          data['targetType']?.toString() ??
          data['target_type']?.toString() ??
          '',
      targetId: data['targetId']?.toString() ?? data['target_id']?.toString(),
      description: data['description']?.toString() ?? '',
      oldValue: data['oldValue'] ?? data['old_value'],
      newValue: data['newValue'] ?? data['new_value'],
      timestamp: DateTime.fromMillisecondsSinceEpoch(timestampValue * 1000),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'userId': userId,
      'userEmail': userEmail,
      'action': action,
      'targetType': targetType,
      'targetId': targetId,
      'description': description,
      'oldValue': oldValue,
      'newValue': newValue,
      'timestamp': timestamp.millisecondsSinceEpoch ~/ 1000,
    };
  }
}
