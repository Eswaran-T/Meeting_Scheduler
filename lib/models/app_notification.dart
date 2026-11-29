/// Represents an in-app or push notification delivered to a user.
class AppNotification {
  /// Unique identifier for the notification (coerced to string from backend IDs).
  final String id;

  /// Recipient user identifier.
  final String userId;

  /// Category/type of notification (e.g. `meeting_reminder`, `announcement`).
  final String type;

  /// Short notification title shown in lists and banners.
  final String title;

  /// Detailed message body.
  final String body;

  /// Optional structured metadata associated with the notification.
  final Map<String, dynamic>? data;

  /// Whether the user has read/acknowledged this notification.
  final bool isRead;

  /// Timestamp when the notification was created.
  final DateTime createdAt;

  /// Creates an [AppNotification] instance.
  AppNotification({
    required this.id,
    required this.userId,
    required this.type,
    required this.title,
    required this.body,
    this.data,
    required this.isRead,
    required this.createdAt,
  });

  /// Deserializes an [AppNotification] from a JSON map.
  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['createdAt'];
    final int epochSeconds = rawCreatedAt is num
        ? rawCreatedAt.toInt()
        : int.tryParse(rawCreatedAt?.toString() ?? '') ?? 0;

    return AppNotification(
      id: json['id']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      data: json['data'] is Map<String, dynamic>
          ? json['data'] as Map<String, dynamic>
          : (json['data'] is Map
                ? Map<String, dynamic>.from(json['data'] as Map)
                : null),
      isRead: json['isRead'] == true,
      createdAt: DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'userId': userId,
      'type': type,
      'title': title,
      'body': body,
      'data': data,
      'isRead': isRead,
      'createdAt': createdAt.millisecondsSinceEpoch ~/ 1000,
    };
  }

  AppNotification copyWith({
    String? id,
    String? userId,
    String? type,
    String? title,
    String? body,
    Map<String, dynamic>? data,
    bool? isRead,
    DateTime? createdAt,
  }) {
    return AppNotification(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      type: type ?? this.type,
      title: title ?? this.title,
      body: body ?? this.body,
      data: data ?? this.data,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
