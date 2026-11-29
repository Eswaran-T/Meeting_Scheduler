import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class LoginSessionsScreen extends StatelessWidget {
  const LoginSessionsScreen({required this.sessions, super.key});

  final List<Map<String, dynamic>> sessions;

  DateTime? _fromUnixTs(dynamic value) {
    final ts = value is int ? value : int.tryParse(value?.toString() ?? '');
    if (ts == null || ts <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      ts * 1000,
      isUtc: true,
    ).toLocal();
  }

  String _formatTime(dynamic value) {
    final dt = _fromUnixTs(value);
    if (dt == null) return 'Unknown';
    return DateFormat('MMM d, h:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Active Session Found')),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Your account is already active on another device. '
              'End previous sessions to continue signing in here.',
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              itemCount: sessions.length,
              itemBuilder: (context, index) {
                final s = sessions[index];
                final device =
                    (s['deviceName']?.toString().trim().isNotEmpty ?? false)
                    ? s['deviceName'].toString().trim()
                    : 'Unknown Device';
                final platform =
                    s['platform']?.toString() ?? 'Unknown platform';
                final appVersion = s['appVersion']?.toString();
                final ip = s['ipAddress']?.toString();
                final isActive = s['isActive'] == true;

                final details = <String>[platform];
                if (appVersion != null && appVersion.isNotEmpty) {
                  details.add('v$appVersion');
                }
                if (ip != null && ip.isNotEmpty) {
                  details.add(ip);
                }

                return Card(
                  child: ListTile(
                    leading: Icon(
                      isActive ? Icons.smartphone : Icons.device_unknown,
                    ),
                    title: Text(
                      device,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${details.join(' • ')}\nLast seen ${_formatTime(s['lastSeenAt'])}',
                    ),
                    isThreeLine: true,
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isActive
                            ? Colors.orange.shade100
                            : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        isActive ? 'Active' : 'Inactive',
                        style: TextStyle(
                          color: isActive
                              ? Colors.orange.shade900
                              : Colors.black54,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('Logout Others & Continue'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
