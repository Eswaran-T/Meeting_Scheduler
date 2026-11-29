// Removed Firestore dependency - using JSON serialization instead

enum MeetingStatus { scheduled, ongoing, completed, cancelled }

enum MeetingPriority { low, medium, high }

enum MeetingSource { local, microsoft_365, email }

class Meeting {
  final String id;
  final String title;
  final String description;
  final String roomId;
  final String roomName;
  final String organizerId;
  final String organizerName;
  final String organizerEmail;
  final DateTime startTime;
  final DateTime endTime;
  final List<String> participantEmails;
  final MeetingStatus status;
  final MeetingPriority priority;
  final String? agenda;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isRecurring;
  final String? recurrenceRule;
  final bool isSynced;

  // Meeting source tracking
  final MeetingSource source;
  final String? sourceUserId;
  final bool isReadOnly; // True for M365 synced meetings

  // Google Calendar integration fields
  final String? googleCalendarEventId;
  final bool syncToCalendar;
  final DateTime? lastCalendarSync;
  final String? calendarSyncError;

  // Outlook Calendar integration fields
  final String? outlookCalendarEventId;
  final DateTime? lastOutlookSync;
  final String? outlookSyncError;

  // Microsoft 365 integration
  final String? m365EventId;
  final String? m365CalendarId;
  final DateTime? lastM365Sync;

  Meeting({
    required this.id,
    required this.title,
    required this.description,
    required this.roomId,
    required this.roomName,
    required this.organizerId,
    required this.organizerName,
    required this.organizerEmail,
    required this.startTime,
    required this.endTime,
    required this.participantEmails,
    this.status = MeetingStatus.scheduled,
    this.priority = MeetingPriority.medium,
    this.agenda,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.isRecurring = false,
    this.recurrenceRule,
    this.isSynced = true,
    this.source = MeetingSource.local,
    this.sourceUserId,
    this.isReadOnly = false,
    this.googleCalendarEventId,
    this.syncToCalendar = true,
    this.lastCalendarSync,
    this.calendarSyncError,
    this.outlookCalendarEventId,
    this.lastOutlookSync,
    this.outlookSyncError,
    this.m365EventId,
    this.m365CalendarId,
    this.lastM365Sync,
  });

  // Removed fromFirestore - using fromJson instead

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'roomId': roomId,
      'roomName': roomName,
      'organizerId': organizerId,
      'organizerName': organizerName,
      'organizerEmail': organizerEmail,
      'startTime': startTime.millisecondsSinceEpoch ~/ 1000,
      'endTime': endTime.millisecondsSinceEpoch ~/ 1000,
      'participantEmails': participantEmails,
      'status': status.name,
      'priority': priority.name,
      'agenda': agenda,
      'notes': notes,
      'createdAt': createdAt.millisecondsSinceEpoch ~/ 1000,
      'updatedAt': updatedAt.millisecondsSinceEpoch ~/ 1000,
      'isRecurring': isRecurring,
      'recurrenceRule': recurrenceRule,
      'source': source.name,
      'sourceUserId': sourceUserId,
      'isReadOnly': isReadOnly,
      'googleCalendarEventId': googleCalendarEventId,
      'syncToCalendar': syncToCalendar,
      'lastCalendarSync': lastCalendarSync != null
          ? lastCalendarSync!.millisecondsSinceEpoch ~/ 1000
          : null,
      'calendarSyncError': calendarSyncError,
      'outlookCalendarEventId': outlookCalendarEventId,
      'lastOutlookSync': lastOutlookSync != null
          ? lastOutlookSync!.millisecondsSinceEpoch ~/ 1000
          : null,
      'outlookSyncError': outlookSyncError,
      'm365EventId': m365EventId,
      'm365CalendarId': m365CalendarId,
      'lastM365Sync': lastM365Sync != null
          ? lastM365Sync!.millisecondsSinceEpoch ~/ 1000
          : null,
    };
  }

  factory Meeting.fromJson(Map<String, dynamic> json) {
    return Meeting(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      description: json['description'] ?? '',
      roomId: json['roomId'] ?? '',
      roomName: json['roomName'] ?? '',
      organizerId: json['organizerId'] ?? '',
      organizerName: json['organizerName'] ?? '',
      organizerEmail: json['organizerEmail'] ?? '',
      startTime: DateTime.fromMillisecondsSinceEpoch(
        (json['startTime'] ?? 0) * 1000,
      ),
      endTime: DateTime.fromMillisecondsSinceEpoch(
        (json['endTime'] ?? 0) * 1000,
      ),
      participantEmails: List<String>.from(json['participantEmails'] ?? []),
      status: MeetingStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => MeetingStatus.scheduled,
      ),
      priority: MeetingPriority.values.firstWhere(
        (e) => e.name == json['priority'],
        orElse: () => MeetingPriority.medium,
      ),
      agenda: json['agenda'],
      notes: json['notes'],
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] ?? 0) * 1000,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['updatedAt'] ?? 0) * 1000,
      ),
      isRecurring: json['isRecurring'] ?? false,
      recurrenceRule: json['recurrenceRule'],
      isSynced: json['isSynced'] ?? true,
      source: MeetingSource.values.firstWhere(
        (e) => e.name == json['source'],
        orElse: () => MeetingSource.local,
      ),
      sourceUserId: json['sourceUserId'],
      isReadOnly: json['isReadOnly'] ?? false,
      googleCalendarEventId: json['googleCalendarEventId'],
      syncToCalendar: json['syncToCalendar'] ?? true,
      lastCalendarSync: json['lastCalendarSync'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['lastCalendarSync'] * 1000)
          : null,
      calendarSyncError: json['calendarSyncError'],
      outlookCalendarEventId: json['outlookCalendarEventId'],
      lastOutlookSync: json['lastOutlookSync'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['lastOutlookSync'] * 1000)
          : null,
      outlookSyncError: json['outlookSyncError'],
      m365EventId: json['m365EventId'],
      m365CalendarId: json['m365CalendarId'],
      lastM365Sync: json['lastM365Sync'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['lastM365Sync'] * 1000)
          : null,
    );
  }

  Meeting copyWith({
    String? id,
    String? title,
    String? description,
    String? roomId,
    String? roomName,
    String? organizerId,
    String? organizerName,
    String? organizerEmail,
    DateTime? startTime,
    DateTime? endTime,
    List<String>? participantEmails,
    MeetingStatus? status,
    MeetingPriority? priority,
    String? agenda,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isRecurring,
    String? recurrenceRule,
    bool? isSynced,
    MeetingSource? source,
    String? sourceUserId,
    bool? isReadOnly,
    String? googleCalendarEventId,
    bool? syncToCalendar,
    DateTime? lastCalendarSync,
    String? calendarSyncError,
    String? outlookCalendarEventId,
    DateTime? lastOutlookSync,
    String? outlookSyncError,
    String? m365EventId,
    String? m365CalendarId,
    DateTime? lastM365Sync,
  }) {
    return Meeting(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      roomId: roomId ?? this.roomId,
      roomName: roomName ?? this.roomName,
      organizerId: organizerId ?? this.organizerId,
      organizerName: organizerName ?? this.organizerName,
      organizerEmail: organizerEmail ?? this.organizerEmail,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      participantEmails: participantEmails ?? this.participantEmails,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      agenda: agenda ?? this.agenda,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isRecurring: isRecurring ?? this.isRecurring,
      recurrenceRule: recurrenceRule ?? this.recurrenceRule,
      isSynced: isSynced ?? this.isSynced,
      source: source ?? this.source,
      sourceUserId: sourceUserId ?? this.sourceUserId,
      isReadOnly: isReadOnly ?? this.isReadOnly,
      googleCalendarEventId:
          googleCalendarEventId ?? this.googleCalendarEventId,
      syncToCalendar: syncToCalendar ?? this.syncToCalendar,
      lastCalendarSync: lastCalendarSync ?? this.lastCalendarSync,
      calendarSyncError: calendarSyncError ?? this.calendarSyncError,
      outlookCalendarEventId:
          outlookCalendarEventId ?? this.outlookCalendarEventId,
      lastOutlookSync: lastOutlookSync ?? this.lastOutlookSync,
      outlookSyncError: outlookSyncError ?? this.outlookSyncError,
      m365EventId: m365EventId ?? this.m365EventId,
      m365CalendarId: m365CalendarId ?? this.m365CalendarId,
      lastM365Sync: lastM365Sync ?? this.lastM365Sync,
    );
  }

  Duration get duration => endTime.difference(startTime);

  bool get isUpcoming => startTime.isAfter(DateTime.now());

  bool get isPast => endTime.isBefore(DateTime.now());

  bool get isToday {
    final now = DateTime.now();
    return startTime.year == now.year &&
        startTime.month == now.month &&
        startTime.day == now.day;
  }
}
