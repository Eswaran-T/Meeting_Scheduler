import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meeting_sheduler_v2/services/api_service.dart';
import 'package:meeting_sheduler_v2/services/local_auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ApiService apiService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    apiService = ApiService();
  });

  tearDown(() async {
    apiService.setHttpClient(null);
    await apiService.clearToken();
  });

  group('ApiService', () {
    test(
      'attaches bearer token header and decodes JSON and raw responses',
      () async {
        await apiService.setToken('jwt-abc-123');
        String? capturedAuthHeader;

        apiService.setHttpClient(
          MockClient((request) async {
            capturedAuthHeader = request.headers['Authorization'];
            if (request.url.path.endsWith('/reports/meetings')) {
              return http.Response('id,title\n1,Sync', 200);
            }
            if (request.method == 'DELETE') {
              return http.Response('', 204);
            }
            return http.Response(
              jsonEncode({
                'ok': true,
                'query': request.url.queryParameters['q'],
              }),
              200,
            );
          }),
        );

        final res = await apiService.get('/items', queryParams: {'q': 'room'});
        expect(capturedAuthHeader, 'Bearer jwt-abc-123');
        expect(res['ok'], isTrue);
        expect(res['query'], 'room');

        final csv = await apiService.getRaw('/reports/meetings');
        expect(csv, contains('id,title'));

        final delRes = await apiService.delete('/items/1');
        expect(delRes, isNull);
      },
    );

    test(
      'throws structured ApiException on HTTP error, timeout, and socket error',
      () async {
        apiService.setHttpClient(
          MockClient(
            (_) async => http.Response(
              jsonEncode({
                'error': 'Room conflict',
                'message': 'Already booked',
              }),
              409,
            ),
          ),
        );

        await expectLater(
          apiService.post('/meetings', body: {'title': 'Sync'}),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 409)
                .having((e) => e.message, 'message', contains('Room conflict')),
          ),
        );

        apiService.setHttpClient(
          MockClient((_) async => throw TimeoutException('timed out')),
        );
        await expectLater(
          apiService.get('/meetings'),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 408),
          ),
        );

        apiService.setHttpClient(
          MockClient((_) async => throw const SocketException('unreachable')),
        );
        await expectLater(
          apiService.get('/meetings'),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 0),
          ),
        );
      },
    );
  });

  group('LocalAuthService', () {
    test(
      'sends camelCase displayName and photoUrl matching backend schema',
      () async {
        final recordedBodies = <String, Map<String, dynamic>>{};
        final sampleUser = {
          'uid': 'u-1',
          'email': 'user@example.com',
          'displayName': 'Sample User',
          'department': 'Eng',
          'role': 'user',
          'isActive': true,
          'createdAt': 1735700000,
          'lastLogin': 1735700000,
        };

        apiService.setHttpClient(
          MockClient((request) async {
            final path = request.url.path;
            if (request.body.isNotEmpty) {
              recordedBodies[path] =
                  jsonDecode(request.body) as Map<String, dynamic>;
            }
            if (path.endsWith('/auth/register')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {'token': 'reg-token', 'user': sampleUser},
                }),
                201,
              );
            }
            if (path.endsWith('/auth/profile')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {'user': sampleUser},
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {'needsSetup': true},
              }),
              200,
            );
          }),
        );

        final authService = LocalAuthService();
        expect(await authService.checkNeedsSetup(), isTrue);

        await authService.register(
          email: 'user@example.com',
          password: 'password123',
          displayName: 'Sample User',
          department: 'Eng',
        );
        expect(apiService.token, 'reg-token');
        expect(
          recordedBodies['/api/auth/register']?['displayName'],
          'Sample User',
        );

        await authService.updateProfile(
          displayName: 'Updated Name',
          photoUrl: 'https://example.com/avatar.png',
        );
        expect(
          recordedBodies['/api/auth/profile']?['displayName'],
          'Updated Name',
        );
        expect(
          recordedBodies['/api/auth/profile']?['photoUrl'],
          'https://example.com/avatar.png',
        );
      },
    );
  });
}
