import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meeting_sheduler_v2/models/meeting.dart';
import 'package:meeting_sheduler_v2/models/user.dart';
import 'package:meeting_sheduler_v2/providers/admin_provider.dart';
import 'package:meeting_sheduler_v2/providers/auth_provider.dart';
import 'package:meeting_sheduler_v2/providers/connectivity_provider.dart';
import 'package:meeting_sheduler_v2/providers/meeting_provider.dart';
import 'package:meeting_sheduler_v2/providers/room_provider.dart';
import 'package:meeting_sheduler_v2/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  final AppUser _user = AppUser(
    uid: 'u-org',
    email: 'organizer@example.com',
    displayName: 'Organizer',
    department: 'Engineering',
    role: UserRole.user,
    createdAt: DateTime(2026, 1, 1),
    lastLogin: DateTime(2026, 1, 1),
  );

  @override
  AppUser? get appUser => _user;

  @override
  AppUser? get currentUser => _user;

  @override
  bool get isAuthenticated => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ApiService apiService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    apiService = ApiService();
  });

  tearDown(() async {
    apiService.setHttpClient(null);
    await apiService.clearToken();
  });

  test(
    'RoomProvider loads, sorts, and computes distinct buildings and amenities',
    () async {
      apiService.setHttpClient(
        MockClient((request) async {
          return http.Response(
            jsonEncode([
              {
                'id': 'r-2',
                'name': 'Beta Room',
                'building': 'South Wing',
                'floor': '2',
                'capacity': 6,
                'amenities': ['WiFi'],
                'isActive': true,
              },
              {
                'id': 'r-1',
                'name': 'Alpha Room',
                'building': 'North Wing',
                'floor': '1',
                'capacity': 12,
                'amenities': ['Projector', 'WiFi'],
                'isActive': true,
              },
            ]),
            200,
          );
        }),
      );

      final roomProvider = RoomProvider();
      await roomProvider.loadRooms();

      expect(roomProvider.rooms.length, 2);
      expect(roomProvider.rooms.first.name, 'Alpha Room');
      expect(roomProvider.buildings, ['North Wing', 'South Wing']);
      expect(roomProvider.allAmenities, ['Projector', 'WiFi']);
      expect(roomProvider.getRoomById('r-2')?.building, 'South Wing');
    },
  );

  test(
    'AdminProvider uses single /api prefix for domains and preserves AppUser fields on copyWith updates',
    () async {
      final requestedPaths = <String>[];

      apiService.setHttpClient(
        MockClient((request) async {
          requestedPaths.add(request.url.path);
          if (request.url.path == '/api/admin/users' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode([
                {
                  'uid': 'u-1',
                  'email': 'member@example.com',
                  'displayName': 'Member',
                  'department': 'Sales',
                  'phone': '+15550100',
                  'role': 'user',
                  'isActive': true,
                  'mustChangePassword': true,
                  'createdAt': 1735700000,
                  'lastLogin': 1735700000,
                },
              ]),
              200,
            );
          }
          if (request.url.path == '/api/admin/settings' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'allowedDomains': ['example.com'],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'success': true}), 200);
        }),
      );

      final adminProvider = AdminProvider();
      await adminProvider.loadUsers();
      await adminProvider.updateUserRole('u-1', UserRole.admin);

      expect(adminProvider.users.first.role, UserRole.admin);
      expect(adminProvider.users.first.phone, '+15550100');
      expect(adminProvider.users.first.mustChangePassword, isTrue);

      await adminProvider.addAllowedDomain('partner.example.org');
      await adminProvider.removeAllowedDomain('partner.example.org');

      expect(requestedPaths, contains('/api/admin/settings/domains/add'));
      expect(
        requestedPaths,
        contains('/api/admin/settings/domains/partner.example.org'),
      );
      expect(requestedPaths.any((p) => p.contains('/api/api/')), isFalse);
    },
  );

  test(
    'MeetingProvider unwraps data.meeting envelope, syncs status via PATCH, and queues offline creates',
    () async {
      final start = DateTime(2026, 12, 1, 10, 0);
      final end = DateTime(2026, 12, 1, 11, 0);
      final recordedRequests = <String>[];

      apiService.setHttpClient(
        MockClient((request) async {
          recordedRequests.add('${request.method} ${request.url.path}');
          if (request.method == 'GET' && request.url.path == '/api/meetings') {
            return http.Response(jsonEncode([]), 200);
          }
          if (request.method == 'POST' && request.url.path == '/api/meetings') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'meeting': {
                    ...body,
                    'id': 'server-mtg-1',
                    'source': 'local',
                    'isReadOnly': false,
                  },
                },
              }),
              201,
            );
          }
          return http.Response(jsonEncode({'success': true}), 200);
        }),
      );

      final meetingProvider = MeetingProvider();
      meetingProvider.updateAuth(_FakeAuthProvider());
      final created = await meetingProvider.createMeeting(
        title: 'Planning',
        description: 'Q1 Roadmap',
        roomId: 'r-1',
        roomName: 'Room A',
        startTime: start,
        endTime: end,
        participantEmails: ['dev@example.com'],
        syncToCalendar: false,
      );

      expect(created.id, 'server-mtg-1');
      expect(meetingProvider.meetings.length, 1);

      await meetingProvider.updateMeetingStatus(
        'server-mtg-1',
        MeetingStatus.cancelled,
      );
      expect(meetingProvider.meetings.first.status, MeetingStatus.cancelled);
      expect(
        recordedRequests,
        contains('PATCH /api/meetings/server-mtg-1/status'),
      );

      // Offline failure should enqueue pending meeting and record clean error message.
      apiService.setHttpClient(
        MockClient((_) async => throw const SocketException('offline')),
      );
      await expectLater(
        meetingProvider.createMeeting(
          title: 'Offline Meeting',
          description: 'Created offline',
          roomId: 'r-1',
          roomName: 'Room A',
          startTime: start.add(const Duration(hours: 2)),
          endTime: end.add(const Duration(hours: 2)),
          participantEmails: [],
          syncToCalendar: false,
        ),
        throwsA(isA<ApiException>()),
      );
      expect(meetingProvider.pendingMeetings.length, 1);
      expect(meetingProvider.error, contains('No internet connection'));
      meetingProvider.dispose();
    },
  );

  test(
    'ConnectivityProvider disposes safely even before async initialization completes',
    () {
      final provider = ConnectivityProvider();
      expect(() => provider.dispose(), returnsNormally);
    },
  );
}
