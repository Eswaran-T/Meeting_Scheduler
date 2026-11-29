import 'package:flutter_test/flutter_test.dart';
import 'package:meeting_sheduler_v2/models/admin_permissions.dart';
import 'package:meeting_sheduler_v2/models/app_notification.dart';
import 'package:meeting_sheduler_v2/models/meeting.dart';
import 'package:meeting_sheduler_v2/models/room.dart';
import 'package:meeting_sheduler_v2/models/user.dart';

void main() {
  group('Meeting model', () {
    test('serializes, deserializes, and preserves fields via copyWith', () {
      final json = {
        'id': 'mtg-1',
        'title': 'Sprint Sync',
        'description': 'Review milestones',
        'roomId': 'room-1',
        'roomName': 'Room A',
        'organizerId': 'u-1',
        'organizerName': 'Alice',
        'organizerEmail': 'alice@example.com',
        'startTime': 1735732800,
        'endTime': 1735736400,
        'participantEmails': ['bob@example.com'],
        'status': 'scheduled',
        'priority': 'high',
        'agenda': 'Roadmap',
        'createdAt': 1735700000,
        'updatedAt': 1735700000,
        'source': 'email',
        'isReadOnly': true,
        'syncToCalendar': false,
      };

      final meeting = Meeting.fromJson(json);
      expect(meeting.id, 'mtg-1');
      expect(meeting.status, MeetingStatus.scheduled);
      expect(meeting.priority, MeetingPriority.high);
      expect(meeting.source, MeetingSource.email);
      expect(meeting.isReadOnly, isTrue);
      expect(meeting.duration, const Duration(hours: 1));

      final updated = meeting.copyWith(status: MeetingStatus.cancelled);
      expect(updated.status, MeetingStatus.cancelled);
      expect(updated.source, MeetingSource.email);
      expect(updated.isReadOnly, isTrue);
      expect(updated.toJson()['startTime'], 1735732800);
    });
  });

  group('AppUser & NotificationSettings models', () {
    test('handles mixed bool/int/string notification setting encodings', () {
      final settings = NotificationSettings.fromMap({
        'notification_enabled': 1,
        'notification_meeting_reminders': 'false',
        'announcements': true,
        'notification_reminder_minutes': '30',
      });

      expect(settings.enabled, isTrue);
      expect(settings.meetingReminders, isFalse);
      expect(settings.announcements, isTrue);
      expect(settings.reminderMinutesBefore, 30);
    });

    test(
      'round-trips AppUser JSON and preserves optional flags on copyWith',
      () {
        final user = AppUser.fromJson({
          'uid': 'u-99',
          'email': 'lead@example.com',
          'displayName': 'Team Lead',
          'department': 'Engineering',
          'phone': '+15550199',
          'role': 'superAdmin',
          'isActive': true,
          'mustChangePassword': true,
          'createdAt': 1735700000,
          'lastLogin': 1735701000,
          'm365Linked': true,
          'm365Email': 'lead@m365.example.com',
        });

        expect(user.role, UserRole.superAdmin);
        expect(user.isAdmin, isTrue);
        expect(user.mustChangePassword, isTrue);
        expect(user.m365Linked, isTrue);

        final updated = user.copyWith(department: 'Platform');
        expect(updated.department, 'Platform');
        expect(updated.phone, '+15550199');
        expect(updated.mustChangePassword, isTrue);
        expect(updated.m365Email, 'lead@m365.example.com');
      },
    );
  });

  group('Room & AppNotification models', () {
    test('Room supports copyWith and case-insensitive amenity checks', () {
      final room = Room.fromJson({
        'id': 'r-1',
        'name': 'Room 101',
        'building': 'Main',
        'floor': '1',
        'capacity': 8,
        'amenities': ['Projector', 'WiFi'],
        'isActive': true,
      });

      expect(room.fullLocation, 'Main, Floor 1');
      expect(room.hasAmenity('wifi'), isTrue);
      expect(room.hasAmenity('whiteboard'), isFalse);

      final deactivated = room.copyWith(isActive: false);
      expect(deactivated.isActive, isFalse);
      expect(deactivated.name, 'Room 101');
    });

    test('AppNotification safely coerces integer SQLite IDs to String', () {
      final notification = AppNotification.fromJson({
        'id': 42,
        'userId': 7,
        'type': 'meeting_reminder',
        'title': 'Starting soon',
        'body': 'Starts in 15m',
        'isRead': true,
        'createdAt': 1735732800,
      });

      expect(notification.id, '42');
      expect(notification.userId, '7');
      expect(notification.isRead, isTrue);
      expect(notification.toJson()['createdAt'], 1735732800);
    });
  });

  group('AdminPermissions & SystemSettings models', () {
    test('factory constructors grant expected role capabilities', () {
      final admin = AdminPermissions.admin();
      final superAdmin = AdminPermissions.superAdmin();
      final none = AdminPermissions.none();

      expect(admin.canManageUsers, isTrue);
      expect(admin.canManageSettings, isFalse);
      expect(superAdmin.canManageSettings, isTrue);
      expect(superAdmin.canExportData, isTrue);
      expect(none.hasAnyPermission, isFalse);
    });

    test('SystemSettings defaults are neutral and safe', () {
      final settings = SystemSettings();
      expect(settings.organizationName, 'Your Organization');
      expect(settings.allowedDomains, isEmpty);
      expect(settings.maxMeetingDuration, 240);
    });
  });
}
