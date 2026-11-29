import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/notification_provider.dart';
import '../services/notification_service.dart';

/// Settings screen for notification channels, reminder timing, and Android exact alarms.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool _canScheduleExactAlarms = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final userId = context.read<AuthProvider>().appUser?.uid;
      if (userId != null) {
        context.read<NotificationProvider>().loadSettings(userId);
      }
      _checkAlarmPermission();
    });
  }

  Future<void> _checkAlarmPermission() async {
    if (Platform.isAndroid) {
      final canSchedule = await NotificationService().canScheduleExactAlarms();
      setState(() {
        _canScheduleExactAlarms = canSchedule;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final notificationProvider = context.watch<NotificationProvider>();
    final userId = authProvider.appUser?.uid;
    final settings = notificationProvider.settings;

    return Scaffold(
      appBar: AppBar(title: const Text('Notification Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Master toggle
          _buildSection(
            title: 'Notifications',
            children: [
              SwitchListTile(
                title: const Text('Enable Notifications'),
                subtitle: const Text('Turn on/off all notifications'),
                value: settings.enabled,
                onChanged: userId == null
                    ? null
                    : (value) async {
                        await notificationProvider.toggleNotifications(
                          userId,
                          value,
                        );
                      },
                secondary: Icon(
                  settings.enabled
                      ? Icons.notifications_active
                      : Icons.notifications_off,
                  color: settings.enabled
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Meeting Reminders
          _buildSection(
            title: 'Meeting Reminders',
            children: [
              SwitchListTile(
                title: const Text('Meeting Reminders'),
                subtitle: const Text('Get notified before your meetings start'),
                value: settings.meetingReminders,
                onChanged: !settings.enabled || userId == null
                    ? null
                    : (value) async {
                        await notificationProvider.toggleMeetingReminders(
                          userId,
                          value,
                        );
                      },
                secondary: const Icon(Icons.event),
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text('Reminder Time'),
                subtitle: Text(
                  'Notify ${settings.reminderMinutesBefore} minutes before meeting',
                ),
                trailing: const Icon(Icons.chevron_right),
                enabled: settings.enabled && settings.meetingReminders,
                onTap: () => _showReminderTimePicker(
                  userId!,
                  notificationProvider,
                  settings.reminderMinutesBefore,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Alarm Permission Section (Android only)
          if (Platform.isAndroid) ...[
            _buildSection(
              title: 'Reminder Permissions',
              children: [
                ListTile(
                  leading: Icon(
                    _canScheduleExactAlarms
                        ? Icons.check_circle
                        : Icons.warning,
                    color: _canScheduleExactAlarms
                        ? Colors.green
                        : Colors.orange,
                  ),
                  title: const Text('Exact Alarm Permission'),
                  subtitle: Text(
                    _canScheduleExactAlarms
                        ? 'Enabled - Reminders will work when app is closed'
                        : 'Not enabled - Reminders may not work when app is closed',
                  ),
                  trailing: _canScheduleExactAlarms
                      ? null
                      : ElevatedButton(
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(
                              this.context,
                            );
                            final granted = await NotificationService()
                                .requestExactAlarmPermission();
                            await _checkAlarmPermission();
                            if (!mounted) return;
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  granted
                                      ? 'Permission granted! Reminders will now work.'
                                      : 'Please enable the permission in settings.',
                                ),
                                behavior: SnackBarBehavior.floating,
                                duration: const Duration(seconds: 4),
                              ),
                            );
                          },
                          child: const Text('Enable'),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required List<Widget> children,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        Card(child: Column(children: children)),
      ],
    );
  }

  void _showReminderTimePicker(
    String userId,
    NotificationProvider provider,
    int currentMinutes,
  ) {
    final options = [5, 10, 15, 30, 60];

    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Reminder Time',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const Divider(height: 1),
            ...options.map((minutes) {
              final label = minutes >= 60
                  ? '${minutes ~/ 60} hour${minutes >= 120 ? 's' : ''} before'
                  : '$minutes minutes before';
              return ListTile(
                title: Text(label),
                trailing: currentMinutes == minutes
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  Navigator.pop(context);
                  await provider.updateReminderTime(userId, minutes);
                },
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
