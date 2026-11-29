import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/auth_provider.dart';
import '../providers/meeting_provider.dart';
import '../models/meeting.dart';
import '../widgets/meeting_card.dart';
import 'create_meeting_screen.dart';
import 'meetings_screen.dart';
import 'meeting_detail_screen.dart';

/// Main overview screen showing greeting header, stats, today's schedule, and quick actions.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 1000;
    final isExtraSmall = size.width < 320;
    final isSmall = size.width < 360;

    // Calculate responsive padding
    final horizontalPadding = isDesktop ? 24.0 : (isSmall ? 12.0 : 16.0);
    final verticalPadding = isSmall ? 12.0 : 16.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Dashboard',
          style: TextStyle(fontSize: isExtraSmall ? 18 : 20),
        ),
      ),
      body: Consumer2<AuthProvider, MeetingProvider>(
        builder: (context, auth, meetings, _) {
          return RefreshIndicator(
            onRefresh: () async {
              await meetings.syncPendingMeetings();
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: verticalPadding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Greeting Section
                  _buildGreetingSection(context, auth),
                  SizedBox(height: isSmall ? 16 : 24),

                  // Status Cards
                  _buildStatusCards(context, meetings, isDesktop, isSmall),
                  SizedBox(height: isSmall ? 16 : 24),

                  // Today's Meetings
                  _buildTodaysMeetingsSection(context, meetings, isDesktop),
                  // Add bottom padding for FAB
                  const SizedBox(height: 80),
                ],
              ),
            ),
          );
        },
      ),
      floatingActionButton: _buildFAB(context, isSmall),
    );
  }

  Widget _buildFAB(BuildContext context, bool isSmall) {
    if (isSmall) {
      return FloatingActionButton(
        onPressed: () {
          HapticFeedback.lightImpact();
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CreateMeetingScreen()),
          );
        },
        child: const Icon(Icons.add),
      );
    }
    return FloatingActionButton.extended(
      onPressed: () {
        HapticFeedback.lightImpact();
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const CreateMeetingScreen()));
      },
      icon: const Icon(Icons.add),
      label: const Text('New Meeting'),
    );
  }

  Widget _buildGreetingSection(BuildContext context, AuthProvider auth) {
    final hour = DateTime.now().hour;
    final screenWidth = MediaQuery.of(context).size.width;
    final isExtraSmall = screenWidth < 320;
    final isSmallScreen = screenWidth < 360;
    String greeting;
    IconData icon;

    if (hour < 12) {
      greeting = 'Good Morning';
      icon = Icons.wb_sunny;
    } else if (hour < 17) {
      greeting = 'Good Afternoon';
      icon = Icons.wb_cloudy;
    } else {
      greeting = 'Good Evening';
      icon = Icons.nights_stay;
    }

    // Responsive sizing
    final containerPadding = isExtraSmall
        ? 12.0
        : (isSmallScreen ? 16.0 : 20.0);
    final avatarRadius = isExtraSmall ? 24.0 : (isSmallScreen ? 28.0 : 32.0);
    final greetingFontSize = isExtraSmall ? 12.0 : 14.0;
    final nameFontSize = isExtraSmall ? 16.0 : (isSmallScreen ? 18.0 : 22.0);
    final dateFontSize = isExtraSmall ? 11.0 : (isSmallScreen ? 12.0 : 14.0);
    final iconSizeSmall = isExtraSmall ? 16.0 : 20.0;

    return Container(
      padding: EdgeInsets.all(containerPadding),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.secondary,
          ],
        ),
        borderRadius: BorderRadius.circular(isSmallScreen ? 16 : 20),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      icon,
                      color: Colors.white.withValues(alpha: 0.9),
                      size: iconSizeSmall,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        greeting,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: greetingFontSize,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: isExtraSmall ? 4 : 8),
                Text(
                  auth.appUser?.displayName ?? 'User',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: nameFontSize,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  DateFormat(
                    isExtraSmall ? 'EEE, MMM d' : 'EEEE, MMM d, yyyy',
                  ).format(DateTime.now()),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: dateFontSize,
                    fontWeight: FontWeight.w400,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: isExtraSmall ? 8 : 12),
          CircleAvatar(
            radius: avatarRadius,
            backgroundColor: Colors.white.withValues(alpha: 0.2),
            backgroundImage: auth.appUser?.photoUrl != null
                ? NetworkImage(auth.appUser!.photoUrl!)
                : null,
            child: auth.appUser?.photoUrl == null
                ? Icon(Icons.person, color: Colors.white, size: avatarRadius)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCards(
    BuildContext context,
    MeetingProvider meetings,
    bool isDesktop,
    bool isSmall,
  ) {
    final todaysCount = meetings.todaysMeetings
        .where(
          (m) =>
              m.status != MeetingStatus.cancelled &&
              m.status != MeetingStatus.completed,
        )
        .length;
    final upcomingCount = meetings.upcomingMeetings
        .where((m) => !m.isToday)
        .length;

    return Row(
      children: [
        Expanded(
          child: _buildStatusCard(
            context,
            'Today\'s Meetings',
            todaysCount.toString(),
            Icons.today,
            Colors.blue,
            isSmall,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatusCard(
            context,
            'Upcoming Meetings',
            upcomingCount.toString(),
            Icons.upcoming,
            Colors.purple,
            isSmall,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusCard(
    BuildContext context,
    String title,
    String count,
    IconData icon,
    Color color,
    bool isSmall,
  ) {
    return Container(
      padding: EdgeInsets.all(isSmall ? 12 : 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.1), color.withValues(alpha: 0.05)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: isSmall ? 20 : 24),
              const Spacer(),
              Text(
                count,
                style: TextStyle(
                  fontSize: isSmall ? 24 : 32,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
          SizedBox(height: isSmall ? 4 : 8),
          Text(
            title,
            style: TextStyle(
              fontSize: isSmall ? 12 : 14,
              fontWeight: FontWeight.w600,
              color: Colors.grey[700],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildTodaysMeetingsSection(
    BuildContext context,
    MeetingProvider meetings,
    bool isDesktop,
  ) {
    final todaysMeetings =
        meetings.todaysMeetings
            .where(
              (m) =>
                  m.status != MeetingStatus.cancelled &&
                  m.status != MeetingStatus.completed,
            )
            .toList()
          ..sort((a, b) {
            final priorityCompare = _getPriorityWeight(
              a.priority,
            ).compareTo(_getPriorityWeight(b.priority));
            if (priorityCompare != 0) {
              return priorityCompare;
            }

            return a.startTime.compareTo(b.startTime);
          });

    final limitedMeetings = todaysMeetings.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              "Today's Schedule",
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const MeetingsScreen(initialTabIndex: 1),
                  ),
                );
              },
              child: const Text('View All'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (limitedMeetings.isEmpty)
          _buildEmptyState(
            context,
            'No active meetings scheduled for today',
            Icons.event_available,
          )
        else
          _buildMeetingsList(limitedMeetings, isDesktop),
      ],
    );
  }

  int _getPriorityWeight(MeetingPriority priority) {
    switch (priority) {
      case MeetingPriority.high:
        return 0;
      case MeetingPriority.medium:
        return 1;
      case MeetingPriority.low:
        return 2;
    }
  }

  Widget _buildMeetingsList(List<Meeting> meetings, bool isDesktop) {
    if (isDesktop) {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
          childAspectRatio: 2.5,
        ),
        itemCount: meetings.length,
        itemBuilder: (context, index) {
          return MeetingCard(
            meeting: meetings[index],
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MeetingDetailScreen(meeting: meetings[index]),
                ),
              );
            },
          );
        },
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: meetings.length,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: MeetingCard(
            meeting: meetings[index],
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MeetingDetailScreen(meeting: meetings[index]),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context, String message, IconData icon) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            size: 64,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Colors.grey.shade700,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Create a new meeting to get started',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () {
              HapticFeedback.lightImpact();
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CreateMeetingScreen()),
              );
            },
            icon: const Icon(Icons.add),
            label: const Text('Create Meeting'),
          ),
        ],
      ),
    );
  }
}
