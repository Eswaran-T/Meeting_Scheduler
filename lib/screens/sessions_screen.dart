import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'login_screen.dart';

/// Displays active and historical device sessions with remote revocation support.
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  bool _isLoading = true;
  String? _error;
  String? _revokingSessionId;
  String? _currentSessionId;
  List<Map<String, dynamic>> _sessions = [];

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  Future<void> _loadSessions() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final overview = await context.read<AuthProvider>().getSessionsOverview();
      final sessions = overview['sessions'];

      if (!mounted) return;
      setState(() {
        _sessions = sessions is List<Map<String, dynamic>>
            ? sessions
            : (sessions as List?)
                      ?.map((s) => Map<String, dynamic>.from(s as Map))
                      .toList() ??
                  [];
        _currentSessionId = overview['currentSessionId']?.toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  DateTime? _fromUnixTs(dynamic value) {
    final int? ts = value is int
        ? value
        : int.tryParse(value?.toString() ?? '');
    if (ts == null || ts <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      ts * 1000,
      isUtc: true,
    ).toLocal();
  }

  String _formatTimestamp(dynamic ts) {
    final dt = _fromUnixTs(ts);
    if (dt == null) return 'Unknown';
    return DateFormat('MMM d, yyyy • h:mm a').format(dt);
  }

  bool _isSessionActive(Map<String, dynamic> session) {
    return session['isActive'] == true;
  }

  String _statusLabel(Map<String, dynamic> session) {
    if (_isSessionActive(session)) {
      return 'Active';
    }

    if (session['revokeReason'] != null) {
      return 'Revoked';
    }

    return 'Inactive';
  }

  Color _statusColor(BuildContext context, Map<String, dynamic> session) {
    if (_isSessionActive(session)) {
      return Colors.green;
    }

    return Theme.of(context).colorScheme.outline;
  }

  Future<void> _revokeSession(Map<String, dynamic> session) async {
    final sessionId = session['sessionId']?.toString();
    if (sessionId == null || sessionId.isEmpty) return;

    final isCurrent = sessionId == _currentSessionId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isCurrent ? 'Logout This Device?' : 'Revoke Session?'),
        content: Text(
          isCurrent
              ? 'This will sign out your current device immediately.'
              : 'This will remotely log out the selected device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(isCurrent ? 'Logout' : 'Revoke'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _revokingSessionId = sessionId;
    });

    try {
      await context.read<AuthProvider>().revokeSession(sessionId);

      if (!mounted) return;

      if (isCurrent) {
        await context.read<AuthProvider>().signOut();
        if (!mounted) return;

        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session revoked successfully'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 4),
        ),
      );

      await _loadSessions();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _revokingSessionId = null;
        });
      }
    }
  }

  Widget _buildSessionCard(BuildContext context, Map<String, dynamic> session) {
    final sessionId = session['sessionId']?.toString() ?? '';
    final isCurrent = sessionId == _currentSessionId;
    final isRevoking = _revokingSessionId == sessionId;

    final deviceName = session['deviceName']?.toString().trim();
    final platform = session['platform']?.toString().trim();
    final appVersion = session['appVersion']?.toString().trim();
    final ipAddress = session['ipAddress']?.toString().trim();

    final subtitleParts = <String>[];
    if (platform != null && platform.isNotEmpty) {
      subtitleParts.add(platform);
    }
    if (appVersion != null && appVersion.isNotEmpty) {
      subtitleParts.add('v$appVersion');
    }
    if (ipAddress != null && ipAddress.isNotEmpty) {
      subtitleParts.add(ipAddress);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isCurrent ? Icons.smartphone : Icons.devices,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    (deviceName != null && deviceName.isNotEmpty)
                        ? deviceName
                        : 'Unknown Device',
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isCurrent)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Current',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (subtitleParts.isNotEmpty)
              Text(
                subtitleParts.join(' • '),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            const SizedBox(height: 8),
            Text(
              'Last seen: ${_formatTimestamp(session['lastSeenAt'])}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              'Issued: ${_formatTimestamp(session['issuedAt'])}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _statusColor(
                      context,
                      session,
                    ).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    _statusLabel(session),
                    style: TextStyle(
                      color: _statusColor(context, session),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Spacer(),
                if (_isSessionActive(session))
                  TextButton.icon(
                    onPressed: isRevoking
                        ? null
                        : () => _revokeSession(session),
                    icon: isRevoking
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            isCurrent
                                ? Icons.logout
                                : Icons.person_remove_alt_1,
                          ),
                    label: Text(isCurrent ? 'Logout' : 'Revoke'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sessions'),
        actions: [
          IconButton(
            tooltip: 'Refresh sessions',
            onPressed: _isLoading ? null : _loadSessions,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadSessions,
        child: Builder(
          builder: (context) {
            if (_isLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            if (_error != null) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.error_outline, size: 40),
                        const SizedBox(height: 12),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _loadSessions,
                          child: const Text('Try Again'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }

            if (_sessions.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text('No sessions found for this account.'),
                    ),
                  ),
                ],
              );
            }

            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: _sessions.length,
              itemBuilder: (context, index) {
                final session = _sessions[index];
                return _buildSessionCard(context, session);
              },
            );
          },
        ),
      ),
    );
  }
}
