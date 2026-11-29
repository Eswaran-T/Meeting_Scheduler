import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';
import '../../models/admin_permissions.dart';

/// Admin audit screen displaying filterable administrative activity logs.
class ActivityLogsScreen extends StatefulWidget {
  const ActivityLogsScreen({super.key});

  @override
  State<ActivityLogsScreen> createState() => _ActivityLogsScreenState();
}

class _ActivityLogsScreenState extends State<ActivityLogsScreen> {
  String _filterAction = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AdminProvider>().loadActivityLogs(limit: 100);
    });
  }

  List<ActivityLog> _getFilteredLogs(List<ActivityLog> logs) {
    if (_filterAction == 'all') {
      return logs;
    }

    return logs.where((log) => log.action == _filterAction).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity Logs'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () =>
                context.read<AdminProvider>().loadActivityLogs(limit: 100),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Column(
        children: [
          // Filter Bar
          _buildFilterBar(),
          // Logs List
          Expanded(
            key: ValueKey(_filterAction), // Force rebuild when filter changes
            child: Consumer<AdminProvider>(
              builder: (context, adminProvider, _) {
                if (adminProvider.isLoading &&
                    adminProvider.activityLogs.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }

                // Show error state if there's an error
                if (adminProvider.error != null &&
                    adminProvider.activityLogs.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 64,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Failed to load activity logs',
                          style: TextStyle(fontSize: 16),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Please try again',
                          style: TextStyle(color: Colors.grey[600]),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: () =>
                              adminProvider.loadActivityLogs(limit: 100),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  );
                }

                final filteredLogs = _getFilteredLogs(
                  adminProvider.activityLogs,
                );

                if (filteredLogs.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.history,
                          size: 64,
                          color: Theme.of(context).disabledColor,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _filterAction == 'all'
                              ? 'No activity logs found'
                              : 'No logs found for this filter',
                        ),
                        if (_filterAction != 'all') ...[
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _filterAction = 'all';
                              });
                            },
                            child: const Text('Clear Filter'),
                          ),
                        ],
                      ],
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () => adminProvider.loadActivityLogs(limit: 100),
                  child: Column(
                    children: [
                      // Show filter status
                      if (_filterAction != 'all')
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          color: Theme.of(
                            context,
                          ).colorScheme.primaryContainer.withValues(alpha: 0.3),
                          child: Row(
                            children: [
                              Icon(
                                Icons.filter_alt,
                                size: 16,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Showing ${filteredLogs.length} of ${adminProvider.activityLogs.length} logs',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              TextButton(
                                onPressed: () {
                                  setState(() {
                                    _filterAction = 'all';
                                  });
                                },
                                child: const Text(
                                  'Clear',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: filteredLogs.length,
                          itemBuilder: (context, index) {
                            final log = filteredLogs[index];
                            return _buildLogCard(log);
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.grey.shade900
            : primaryColor.withValues(alpha: 0.08),
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.grey.shade800
                : primaryColor.withValues(alpha: 0.2),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.filter_list,
            size: 20,
            color: isDark ? Colors.white70 : primaryColor,
          ),
          const SizedBox(width: 12),
          Text(
            'Filter:',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('all', 'All'),
                  _buildFilterChip('user_role_changed', 'Role Changes'),
                  _buildFilterChip('user_activated', 'Activations'),
                  _buildFilterChip('user_deactivated', 'Deactivations'),
                  _buildFilterChip('meeting_cancelled', 'Cancellations'),
                  _buildFilterChip('settings_updated', 'Settings'),
                  _buildFilterChip('room_created', 'Room Created'),
                  _buildFilterChip('room_updated', 'Room Updated'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String value, String label) {
    final isSelected = _filterAction == value;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(
          label,
          style: TextStyle(
            color: isSelected
                ? (isDark ? Colors.white : primaryColor)
                : (isDark ? Colors.white70 : Colors.black87),
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
            fontSize: 13,
          ),
        ),
        selected: isSelected,
        onSelected: (selected) {
          if (mounted) {
            setState(() {
              _filterAction = selected ? value : 'all';
            });
          }
        },
        selectedColor: isDark
            ? primaryColor.withValues(alpha: 0.35)
            : primaryColor.withValues(alpha: 0.2),
        backgroundColor: isDark ? Colors.grey.shade800 : Colors.white,
        checkmarkColor: isDark ? Colors.white : primaryColor,
        side: BorderSide(
          color: isSelected
              ? primaryColor
              : (isDark ? Colors.grey.shade600 : Colors.grey.shade400),
          width: isSelected ? 1.5 : 1,
        ),
      ),
    );
  }

  Widget _buildLogCard(ActivityLog log) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _getActivityIcon(log.action),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        log.description,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'By: ${log.userEmail}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Text(
                  _formatTimestamp(log.timestamp),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(
                      context,
                    ).textTheme.bodySmall?.color?.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
            if (log.targetId != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Target: ${log.targetType} (${log.targetId})',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _getActivityIcon(String action) {
    IconData icon;
    Color color;

    switch (action) {
      case 'role_change':
        icon = Icons.admin_panel_settings;
        color = Colors.purple;
        break;
      case 'user_activated':
        icon = Icons.check_circle;
        color = Colors.green;
        break;
      case 'user_deactivated':
        icon = Icons.cancel;
        color = Colors.red;
        break;
      case 'meeting_cancelled':
      case 'meeting_deleted':
        icon = Icons.event_busy;
        color = Colors.orange;
        break;
      case 'settings_updated':
        icon = Icons.settings;
        color = Colors.blue;
        break;
      case 'announcement_sent':
        icon = Icons.campaign;
        color = Colors.purple;
        break;
      case 'announcement_cleared':
        icon = Icons.notifications_off;
        color = Colors.grey;
        break;
      case 'email_blocked':
        icon = Icons.block;
        color = Colors.red;
        break;
      case 'email_unblocked':
        icon = Icons.check;
        color = Colors.green;
        break;
      case 'department_change':
        icon = Icons.business;
        color = Colors.teal;
        break;
      default:
        icon = Icons.info;
        color = Colors.grey;
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 24),
    );
  }

  String _formatTimestamp(DateTime timestamp) {
    final now = DateTime.now();
    final diff = now.difference(timestamp);

    if (diff.inMinutes < 1) {
      return 'Just now';
    } else if (diff.inHours < 1) {
      return '${diff.inMinutes}m ago';
    } else if (diff.inDays < 1) {
      return '${diff.inHours}h ago';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}d ago';
    } else {
      final hour = timestamp.hour.toString().padLeft(2, '0');
      final minute = timestamp.minute.toString().padLeft(2, '0');
      return '${timestamp.day}/${timestamp.month}/${timestamp.year} $hour:$minute';
    }
  }
}
