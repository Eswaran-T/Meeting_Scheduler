import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/meeting.dart';

class MeetingCard extends StatelessWidget {
  final Meeting meeting;
  final bool showDate;
  final VoidCallback? onTap;

  const MeetingCard({
    super.key,
    required this.meeting,
    this.showDate = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = MediaQuery.of(context).size.width;
        final isExtraSmall = screenWidth < 320;
        final isSmallScreen = screenWidth < 360;
        final isMediumScreen = screenWidth >= 360 && screenWidth < 400;

        // Responsive sizing
        final cardPadding = isExtraSmall ? 10.0 : (isSmallScreen ? 12.0 : 16.0);
        final titleFontSize = isExtraSmall
            ? 13.0
            : (isSmallScreen ? 14.0 : 16.0);
        final descFontSize = isExtraSmall
            ? 11.0
            : (isSmallScreen ? 12.0 : 13.0);
        final chipFontSize = isExtraSmall ? 9.0 : (isSmallScreen ? 10.0 : 12.0);
        final iconSize = isExtraSmall ? 11.0 : (isSmallScreen ? 12.0 : 14.0);
        final spacing = isExtraSmall ? 6.0 : (isSmallScreen ? 8.0 : 12.0);

        return Card(
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(isSmallScreen ? 12 : 14),
          ),
          child: InkWell(
            onTap: onTap,
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    color: _getPriorityColor(meeting.priority),
                    width: isSmallScreen ? 3 : 4,
                  ),
                ),
              ),
              child: Padding(
                padding: EdgeInsets.all(cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            meeting.title,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: titleFontSize,
                                ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildSourceBadge(context, isSmallScreen, chipFontSize),
                        const SizedBox(width: 4),
                        _buildStatusChip(context, isSmallScreen, chipFontSize),
                      ],
                    ),
                    SizedBox(height: spacing),
                    Text(
                      meeting.description,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(
                          context,
                        ).textTheme.bodyMedium?.color?.withValues(alpha: 0.8),
                        height: 1.4,
                        fontSize: descFontSize,
                      ),
                      maxLines: isExtraSmall ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: spacing),
                    _buildInfoRow(
                      context,
                      isSmallScreen,
                      isExtraSmall,
                      isMediumScreen,
                      chipFontSize,
                      iconSize,
                    ),
                    SizedBox(height: spacing * 0.66),
                    _buildBottomRow(
                      context,
                      isSmallScreen,
                      isExtraSmall,
                      chipFontSize,
                      iconSize,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoRow(
    BuildContext context,
    bool isSmallScreen,
    bool isExtraSmall,
    bool isMediumScreen,
    double chipFontSize,
    double iconSize,
  ) {
    // On very small screens, stack time and date vertically
    if (isExtraSmall) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoChip(
            context,
            Icons.access_time,
            '${DateFormat('h:mm a').format(meeting.startTime)} - ${DateFormat('h:mm a').format(meeting.endTime)}',
            isSmallScreen,
            chipFontSize,
            iconSize,
          ),
          if (showDate) ...[
            const SizedBox(height: 4),
            _buildInfoChip(
              context,
              Icons.calendar_today,
              DateFormat('MMM d').format(meeting.startTime),
              isSmallScreen,
              chipFontSize,
              iconSize,
            ),
          ],
        ],
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        _buildInfoChip(
          context,
          Icons.access_time,
          '${DateFormat('h:mm a').format(meeting.startTime)} - ${DateFormat('h:mm a').format(meeting.endTime)}',
          isSmallScreen,
          chipFontSize,
          iconSize,
        ),
        if (showDate)
          _buildInfoChip(
            context,
            Icons.calendar_today,
            DateFormat('MMM d').format(meeting.startTime),
            isSmallScreen,
            chipFontSize,
            iconSize,
          ),
      ],
    );
  }

  Widget _buildBottomRow(
    BuildContext context,
    bool isSmallScreen,
    bool isExtraSmall,
    double chipFontSize,
    double iconSize,
  ) {
    return Row(
      children: [
        Flexible(
          child: _buildInfoChip(
            context,
            Icons.meeting_room,
            meeting.roomName,
            isSmallScreen,
            chipFontSize,
            iconSize,
          ),
        ),
        const Spacer(),
        if (!meeting.isSynced)
          _buildOfflineIndicator(isExtraSmall)
        else if (meeting.participantEmails.isNotEmpty)
          _buildParticipantsIndicator(context, isSmallScreen),
      ],
    );
  }

  Widget _buildOfflineIndicator(bool isExtraSmall) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isExtraSmall ? 6 : 8,
        vertical: isExtraSmall ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.sync, size: isExtraSmall ? 12 : 14, color: Colors.orange),
          const SizedBox(width: 4),
          Text(
            'Offline',
            style: TextStyle(
              fontSize: isExtraSmall ? 9 : 11,
              color: Colors.orange,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParticipantsIndicator(BuildContext context, bool isSmallScreen) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.people, size: isSmallScreen ? 14 : 16),
        const SizedBox(width: 4),
        Text(
          '${meeting.participantEmails.length + 1}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildStatusChip(BuildContext context, bool isSmall, double fontSize) {
    final color = _getStatusColor(meeting.status);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isSmall ? 6 : 8,
        vertical: isSmall ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        meeting.status.name,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildInfoChip(
    BuildContext context,
    IconData icon,
    String text,
    bool isSmall,
    double fontSize,
    double iconSize,
  ) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isSmall ? 6 : 8,
        vertical: isSmall ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: iconSize,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: fontSize,
                color: Theme.of(context).colorScheme.primary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Color _getPriorityColor(MeetingPriority priority) {
    switch (priority) {
      case MeetingPriority.high:
        return Colors.red;
      case MeetingPriority.medium:
        return Colors.orange;
      case MeetingPriority.low:
        return Colors.green;
    }
  }

  Color _getStatusColor(MeetingStatus status) {
    switch (status) {
      case MeetingStatus.scheduled:
        return Colors.blue;
      case MeetingStatus.ongoing:
        return Colors.green;
      case MeetingStatus.completed:
        return Colors.grey;
      case MeetingStatus.cancelled:
        return Colors.red;
    }
  }

  Widget _buildSourceBadge(
    BuildContext context,
    bool isSmall,
    double fontSize,
  ) {
    final sourceData = _getSourceData();

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isSmall ? 5 : 6,
        vertical: isSmall ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: sourceData['color'].withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: sourceData['color'].withValues(alpha: 0.3),
          width: 0.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            sourceData['icon'],
            size: fontSize - 1,
            color: sourceData['color'],
          ),
          const SizedBox(width: 3),
          Text(
            sourceData['label'],
            style: TextStyle(
              fontSize: fontSize - 1,
              fontWeight: FontWeight.w600,
              color: sourceData['color'],
            ),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _getSourceData() {
    switch (meeting.source) {
      case MeetingSource.local:
        return {
          'label': 'LOCAL',
          'color': Colors.green,
          'icon': Icons.computer,
        };
      case MeetingSource.microsoft_365:
        return {'label': 'M365', 'color': Colors.blue, 'icon': Icons.cloud};
      case MeetingSource.email:
        return {'label': 'EMAIL', 'color': Colors.orange, 'icon': Icons.email};
    }
  }
}
