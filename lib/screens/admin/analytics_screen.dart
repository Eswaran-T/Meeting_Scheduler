import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../providers/admin_provider.dart';

/// Tabbed analytics screen visualizing user, meeting, and room usage statistics.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AdminProvider>().loadAnalytics();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Analytics'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => context.read<AdminProvider>().loadAnalytics(),
            tooltip: 'Refresh',
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Users'),
            Tab(text: 'Meetings'),
            Tab(text: 'Rooms'),
          ],
        ),
      ),
      body: Consumer<AdminProvider>(
        builder: (context, adminProvider, _) {
          if (adminProvider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          return TabBarView(
            controller: _tabController,
            children: [
              _buildUserAnalytics(context, adminProvider),
              _buildMeetingAnalytics(context, adminProvider),
              _buildRoomAnalytics(context, adminProvider),
            ],
          );
        },
      ),
    );
  }

  Widget _buildUserAnalytics(
    BuildContext context,
    AdminProvider adminProvider,
  ) {
    final rawStats = adminProvider.userStats;
    final stats = <String, int>{};

    // Safely convert values to integers
    rawStats.forEach((key, value) {
      if (value is int) {
        stats[key] = value;
      } else if (value is num) {
        stats[key] = value.toInt();
      } else {
        stats[key] = 0;
      }
    });

    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 900;
    final isSmallScreen = size.width < 360;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isSmallScreen ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // User Stats Cards
          _buildSectionTitle(context, 'User Overview'),
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: isDesktop ? 4 : 2,
            mainAxisSpacing: isSmallScreen ? 8 : 12,
            crossAxisSpacing: isSmallScreen ? 8 : 12,
            childAspectRatio: isDesktop ? 2.0 : (isSmallScreen ? 1.1 : 1.4),
            children: [
              _buildStatCard(
                'Total Users',
                stats['total'] ?? 0,
                Icons.people,
                Theme.of(context).colorScheme.primary,
              ),
              _buildStatCard(
                'Active',
                stats['active'] ?? 0,
                Icons.check_circle,
                Theme.of(context).colorScheme.tertiary,
              ),
              _buildStatCard(
                'Inactive',
                stats['inactive'] ?? 0,
                Icons.cancel,
                Theme.of(context).colorScheme.error,
              ),
              _buildStatCard(
                'Admins',
                stats['admins'] ?? 0,
                Icons.admin_panel_settings,
                Theme.of(context).colorScheme.secondary,
              ),
            ],
          ),
          const SizedBox(height: 24),

          // User Growth
          _buildSectionTitle(context, 'User Activity'),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _buildActivityRow(
                    'New users this week',
                    stats['newThisWeek'] ?? 0,
                    Icons.person_add,
                    Theme.of(context).colorScheme.tertiary,
                  ),
                  const Divider(),
                  _buildActivityRow(
                    'New users this month',
                    stats['newThisMonth'] ?? 0,
                    Icons.group_add,
                    Theme.of(context).colorScheme.primary,
                  ),
                  const Divider(),
                  _buildActivityRow(
                    'Active this week',
                    stats['activeThisWeek'] ?? 0,
                    Icons.trending_up,
                    Theme.of(context).colorScheme.secondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // User Distribution Chart
          _buildSectionTitle(context, 'User Distribution'),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(height: 200, child: _buildUserPieChart(stats)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMeetingAnalytics(
    BuildContext context,
    AdminProvider adminProvider,
  ) {
    final rawStats = adminProvider.meetingStats;
    final stats = <String, int>{};

    // Safely convert values to integers
    rawStats.forEach((key, value) {
      if (value is int) {
        stats[key] = value;
      } else if (value is num) {
        stats[key] = value.toInt();
      } else {
        stats[key] = 0;
      }
    });

    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 900;
    final isSmallScreen = size.width < 360;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isSmallScreen ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Meeting Stats Cards
          _buildSectionTitle(context, 'Meeting Overview'),
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: isDesktop ? 4 : 2,
            mainAxisSpacing: isSmallScreen ? 8 : 12,
            crossAxisSpacing: isSmallScreen ? 8 : 12,
            childAspectRatio: isDesktop ? 2.0 : (isSmallScreen ? 1.1 : 1.4),
            children: [
              _buildStatCard(
                'Total Meetings',
                stats['total'] ?? 0,
                Icons.event,
                Theme.of(context).colorScheme.primary,
              ),
              _buildStatCard(
                'Today',
                stats['today'] ?? 0,
                Icons.today,
                Theme.of(context).colorScheme.tertiary,
              ),
              _buildStatCard(
                'This Week',
                stats['thisWeek'] ?? 0,
                Icons.date_range,
                Theme.of(context).colorScheme.secondary,
              ),
              _buildStatCard(
                'This Month',
                stats['thisMonth'] ?? 0,
                Icons.calendar_month,
                Theme.of(context).colorScheme.error,
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Meeting Status
          _buildSectionTitle(context, 'Meeting Status'),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _buildActivityRow(
                    'Scheduled',
                    stats['scheduled'] ?? 0,
                    Icons.schedule,
                    Theme.of(context).colorScheme.primary,
                  ),
                  const Divider(),
                  _buildActivityRow(
                    'Completed',
                    stats['completed'] ?? 0,
                    Icons.check_circle,
                    Theme.of(context).colorScheme.tertiary,
                  ),
                  const Divider(),
                  _buildActivityRow(
                    'Cancelled',
                    stats['cancelled'] ?? 0,
                    Icons.cancel,
                    Theme.of(context).colorScheme.error,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Meeting Status Chart
          _buildSectionTitle(context, 'Status Distribution'),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(height: 200, child: _buildMeetingPieChart(stats)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomAnalytics(
    BuildContext context,
    AdminProvider adminProvider,
  ) {
    final stats = adminProvider.roomStats;
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 900;
    final isSmallScreen = size.width < 360;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isSmallScreen ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Room Stats Cards
          _buildSectionTitle(context, 'Room Overview'),
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: isDesktop ? 3 : 2,
            mainAxisSpacing: isSmallScreen ? 8 : 12,
            crossAxisSpacing: isSmallScreen ? 8 : 12,
            childAspectRatio: isDesktop ? 2.0 : (isSmallScreen ? 1.1 : 1.4),
            children: [
              _buildStatCard(
                'Total Rooms',
                stats['total'] ?? 0,
                Icons.meeting_room,
                Theme.of(context).colorScheme.primary,
              ),
              _buildStatCard(
                'Active Rooms',
                stats['active'] ?? 0,
                Icons.check_circle,
                Theme.of(context).colorScheme.tertiary,
              ),
              _buildStatCard(
                'Most Used Room Bookings',
                stats['mostUsedMeetings'] ?? 0,
                Icons.star,
                Theme.of(context).colorScheme.secondary,
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Room Usage Info
          _buildSectionTitle(context, 'Room Usage'),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.analytics,
                      size: 48,
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Room usage analytics',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Detailed room usage charts will be available\nas more data is collected.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
    );
  }

  Widget _buildStatCard(String title, int value, IconData icon, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;
    final isSmallScreen = screenWidth < 360;

    return Card(
      elevation: 2,
      margin: EdgeInsets.zero,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color.withValues(alpha: isDark ? 0.25 : 0.12),
              color.withValues(alpha: isDark ? 0.1 : 0.04),
            ],
          ),
        ),
        padding: EdgeInsets.all(isSmallScreen ? 10 : 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.all(isSmallScreen ? 5 : 7),
              decoration: BoxDecoration(
                color: color.withValues(alpha: isDark ? 0.3 : 0.2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(icon, color: color, size: isSmallScreen ? 16 : 18),
            ),
            const Spacer(),
            Text(
              value.toString(),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: isSmallScreen ? 18 : 22,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: TextStyle(
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.7),
                fontSize: isSmallScreen ? 10 : 12,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityRow(
    String label,
    int value,
    IconData icon,
    Color color,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: isDark ? 0.25 : 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          Text(
            value.toString(),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserPieChart(Map<String, int> stats) {
    final active = stats['active'] ?? 0;
    final inactive = stats['inactive'] ?? 0;
    final total = active + inactive;

    if (total == 0) {
      return const Center(child: Text('No data available'));
    }

    return Row(
      children: [
        Expanded(
          child: PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 40,
              sections: [
                PieChartSectionData(
                  color: Colors.green,
                  value: active.toDouble(),
                  title: '${((active / total) * 100).toStringAsFixed(0)}%',
                  radius: 50,
                  titleStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                PieChartSectionData(
                  color: Colors.red,
                  value: inactive.toDouble(),
                  title: '${((inactive / total) * 100).toStringAsFixed(0)}%',
                  radius: 50,
                  titleStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 16),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildLegendItem('Active', active, Colors.green),
            const SizedBox(height: 8),
            _buildLegendItem('Inactive', inactive, Colors.red),
          ],
        ),
      ],
    );
  }

  Widget _buildMeetingPieChart(Map<String, int> stats) {
    final scheduled = stats['scheduled'] ?? 0;
    final completed = stats['completed'] ?? 0;
    final cancelled = stats['cancelled'] ?? 0;
    final total = scheduled + completed + cancelled;

    if (total == 0) {
      return const Center(child: Text('No data available'));
    }

    return Row(
      children: [
        Expanded(
          child: PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 40,
              sections: [
                if (scheduled > 0)
                  PieChartSectionData(
                    color: Colors.blue,
                    value: scheduled.toDouble(),
                    title: '${((scheduled / total) * 100).toStringAsFixed(0)}%',
                    radius: 50,
                    titleStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                if (completed > 0)
                  PieChartSectionData(
                    color: Colors.green,
                    value: completed.toDouble(),
                    title: '${((completed / total) * 100).toStringAsFixed(0)}%',
                    radius: 50,
                    titleStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                if (cancelled > 0)
                  PieChartSectionData(
                    color: Colors.red,
                    value: cancelled.toDouble(),
                    title: '${((cancelled / total) * 100).toStringAsFixed(0)}%',
                    radius: 50,
                    titleStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 16),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildLegendItem('Scheduled', scheduled, Colors.blue),
            const SizedBox(height: 8),
            _buildLegendItem('Completed', completed, Colors.green),
            const SizedBox(height: 8),
            _buildLegendItem('Cancelled', cancelled, Colors.red),
          ],
        ),
      ],
    );
  }

  Widget _buildLegendItem(String label, int value, Color color) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 8),
        Text('$label ($value)', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
