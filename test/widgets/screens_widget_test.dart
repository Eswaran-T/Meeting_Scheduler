import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meeting_sheduler_v2/models/meeting.dart';
import 'package:meeting_sheduler_v2/models/user.dart';
import 'package:meeting_sheduler_v2/providers/admin_provider.dart';
import 'package:meeting_sheduler_v2/providers/auth_provider.dart';
import 'package:meeting_sheduler_v2/screens/admin/download_reports_screen.dart';
import 'package:meeting_sheduler_v2/screens/login_screen.dart';
import 'package:meeting_sheduler_v2/widgets/empty_state.dart';
import 'package:meeting_sheduler_v2/widgets/meeting_card.dart';
import 'package:meeting_sheduler_v2/widgets/stat_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  AppUser? get appUser => null;
  @override
  AppUser? get currentUser => null;
  @override
  String? get error => null;
  @override
  bool get isAdmin => false;
  @override
  bool get isAuthenticated => false;
  @override
  bool get isLoading => false;
  @override
  bool get isSuperAdmin => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('EmptyStateWidget and StatCard render text, icons, and actions', (
    tester,
  ) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const StatCard(
                title: 'Upcoming',
                value: '5',
                icon: Icons.event,
                color: Colors.blue,
              ),
              Expanded(
                child: EmptyStateWidget(
                  icon: Icons.event_busy,
                  title: 'No meetings',
                  message: 'Nothing scheduled yet',
                  actionLabel: 'Create',
                  onAction: () => tapped = true,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('No meetings'), findsOneWidget);

    await tester.tap(find.text('Create'));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('MeetingCard renders meeting metadata and invokes onTap', (
    tester,
  ) async {
    var opened = false;
    final meeting = Meeting(
      id: 'm-1',
      title: 'Team Standup',
      description: 'Daily sync',
      roomId: 'r-1',
      roomName: 'Huddle Room',
      organizerId: 'u-1',
      organizerName: 'Alice',
      organizerEmail: 'alice@example.com',
      startTime: DateTime(2026, 12, 1, 9, 0),
      endTime: DateTime(2026, 12, 1, 9, 30),
      participantEmails: const ['bob@example.com'],
      createdAt: DateTime(2026, 11, 29),
      updatedAt: DateTime(2026, 11, 29),
      isSynced: false,
      source: MeetingSource.email,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MeetingCard(meeting: meeting, onTap: () => opened = true),
        ),
      ),
    );

    expect(find.text('Team Standup'), findsOneWidget);
    expect(find.text('Huddle Room'), findsOneWidget);

    await tester.tap(find.text('Team Standup'));
    await tester.pump();
    expect(opened, isTrue);
  });

  testWidgets('LoginScreen validates empty credentials cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>(
        create: (_) => _FakeAuthProvider(),
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    await tester.tap(find.text('Sign In'));
    await tester.pump();

    expect(find.text('Please enter your email'), findsOneWidget);
    expect(find.text('Please enter your password'), findsOneWidget);
  });

  testWidgets('DownloadReportsScreen updates RadioGroup selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AdminProvider>(
        create: (_) => AdminProvider(),
        child: const MaterialApp(home: DownloadReportsScreen()),
      ),
    );

    expect(find.text('Meeting Reports'), findsOneWidget);
    await tester.ensureVisible(find.text('Completed Meetings'));
    await tester.tap(find.text('Completed Meetings'));
    await tester.pump();

    final radioGroup = tester.widget<RadioGroup<String>>(
      find.byType(RadioGroup<String>),
    );
    expect(radioGroup.groupValue, 'completed');
  });
}
