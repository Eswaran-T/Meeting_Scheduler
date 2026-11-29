import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/admin_provider.dart';
import '../../models/user.dart';
import 'user_management_screen.dart';
import 'room_management_screen.dart';
import 'activity_logs_screen.dart';
import 'system_settings_screen.dart';
import 'download_reports_screen.dart';

/// Entry dashboard for administrative tools and recent audit log summaries.
class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAdminData();
    });
  }

  Future<void> _loadAdminData() async {
    final adminProvider = context.read<AdminProvider>();
    await Future.wait([
      adminProvider.loadUsers(),
      adminProvider.loadSystemSettings(),
      adminProvider.loadActivityLogs(limit: 5),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.appUser;

    // Check if user is admin
    if (user == null || !user.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Access Denied')),
        body: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock, size: 64, color: Colors.red),
              SizedBox(height: 16),
              Text(
                'You do not have admin privileges',
                style: TextStyle(fontSize: 18),
              ),
            ],
          ),
        ),
      );
    }

    final isSuperAdmin = user.role == UserRole.superAdmin;
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 900;
    final isTablet = size.width > 600;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Panel'),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: isSuperAdmin
                  ? Colors.purple.withValues(alpha: 0.15)
                  : Colors.blue.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isSuperAdmin ? Icons.shield : Icons.admin_panel_settings,
                  size: 16,
                  color: isSuperAdmin ? Colors.purple : Colors.blue,
                ),
                const SizedBox(width: 4),
                Text(
                  isSuperAdmin ? 'Super Admin' : 'Admin',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isSuperAdmin ? Colors.purple : Colors.blue,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadAdminData,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Consumer<AdminProvider>(
        builder: (context, adminProvider, _) {
          if (adminProvider.isLoading && adminProvider.users.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          return RefreshIndicator(
            onRefresh: _loadAdminData,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.all(isDesktop ? 24 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Admin Options Grid
                  _buildAdminOptionsGrid(
                    context,
                    isSuperAdmin,
                    isDesktop,
                    isTablet,
                  ),
                  const SizedBox(height: 24),

                  // Recent Activity Preview
                  _buildRecentActivitySection(context, adminProvider),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAdminOptionsGrid(
    BuildContext context,
    bool isSuperAdmin,
    bool isDesktop,
    bool isTablet,
  ) {
    final options = [
      _AdminOption(
        title: 'User Management',
        subtitle: 'Manage users, roles & permissions',
        icon: Icons.manage_accounts,
        color: Theme.of(context).colorScheme.primary,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const UserManagementScreen()),
        ),
      ),
      _AdminOption(
        title: 'Room Management',
        subtitle: 'Add, edit & manage rooms',
        icon: Icons.meeting_room,
        color: Colors.teal,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const RoomManagementScreen()),
        ),
      ),
      _AdminOption(
        title: 'Activity Logs',
        subtitle: 'View admin activity history',
        icon: Icons.history,
        color: Theme.of(context).colorScheme.secondary,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ActivityLogsScreen()),
        ),
      ),
      if (isSuperAdmin) ...[
        _AdminOption(
          title: 'Download Reports',
          subtitle: 'Export meeting reports by period',
          icon: Icons.download,
          color: Colors.orange,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DownloadReportsScreen()),
          ),
        ),
        _AdminOption(
          title: 'System Settings',
          subtitle: 'Configure app settings',
          icon: Icons.settings,
          color: Theme.of(context).colorScheme.error,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SystemSettingsScreen()),
          ),
        ),
      ],
    ];

    final crossAxisCount = isDesktop ? 3 : (isTablet ? 2 : 1);
    // Fixed height for option cards to prevent overflow
    final cardHeight = isDesktop ? 80.0 : (isTablet ? 75.0 : 70.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Admin Tools',
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: cardHeight,
          ),
          itemCount: options.length,
          itemBuilder: (context, index) {
            final option = options[index];
            return _buildOptionCard(context, option);
          },
        ),
      ],
    );
  }

  Widget _buildOptionCard(BuildContext context, _AdminOption option) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;
    final isSmallScreen = screenWidth < 360;

    return Card(
      elevation: 2,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: option.onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: option.color.withValues(alpha: 0.2),
              width: 1,
            ),
          ),
          padding: EdgeInsets.all(isSmallScreen ? 10 : 12),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(isSmallScreen ? 8 : 10),
                decoration: BoxDecoration(
                  color: option.color.withValues(alpha: isDark ? 0.25 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  option.icon,
                  color: option.color,
                  size: isSmallScreen ? 20 : 24,
                ),
              ),
              SizedBox(width: isSmallScreen ? 10 : 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      option.title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: isSmallScreen ? 13 : 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      option.subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.65),
                        fontSize: isSmallScreen ? 10 : 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios,
                size: isSmallScreen ? 12 : 14,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.4),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentActivitySection(
    BuildContext context,
    AdminProvider adminProvider,
  ) {
    final recentLogs = adminProvider.activityLogs.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Recent Activity',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ActivityLogsScreen()),
              ),
              icon: const Icon(Icons.arrow_forward, size: 16),
              label: const Text('View All'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: recentLogs.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('No recent activity')),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: recentLogs.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final log = recentLogs[index];
                    return ListTile(
                      leading: _getActivityIcon(log.action),
                      title: Text(log.description),
                      subtitle: Text(
                        '${log.userEmail} • ${_formatTimestamp(log.timestamp)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    );
                  },
                ),
        ),
      ],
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
      default:
        icon = Icons.info;
        color = Colors.grey;
    }

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: color, size: 20),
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
      return '${timestamp.day}/${timestamp.month}/${timestamp.year}';
    }
  }
}

class _AdminOption {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  _AdminOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}
