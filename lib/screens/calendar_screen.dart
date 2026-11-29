import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:intl/intl.dart';
import '../providers/meeting_provider.dart';
import '../models/meeting.dart';
import '../widgets/meeting_card.dart';
import 'create_meeting_screen.dart';
import 'meeting_detail_screen.dart';

/// Interactive monthly/weekly calendar screen displaying meetings for the selected day.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  CalendarFormat _calendarFormat = CalendarFormat.month;
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;

  void _viewMeetingDetails(Meeting meeting) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MeetingDetailScreen(meeting: meeting)),
    );
  }

  @override
  void initState() {
    super.initState();
    _selectedDay = DateTime.now();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 1000;
    final isExtraSmall = size.width < 320;
    final isSmall = size.width < 360;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Calendar',
          style: TextStyle(fontSize: isExtraSmall ? 18 : 20),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.today),
            iconSize: isExtraSmall ? 22 : 24,
            onPressed: () {
              setState(() {
                _focusedDay = DateTime.now();
                _selectedDay = DateTime.now();
              });
            },
            tooltip: 'Go to Today',
          ),
        ],
      ),
      body: Consumer<MeetingProvider>(
        builder: (context, meetings, _) {
          final meetingsByDate = meetings.meetingsByDate;

          if (isDesktop) {
            return Row(
              children: [
                Expanded(
                  flex: 2,
                  child: _buildCalendar(meetingsByDate, isSmall, isExtraSmall),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  flex: 1,
                  child: _buildSelectedDayMeetings(
                    meetings,
                    isSmall,
                    isExtraSmall,
                  ),
                ),
              ],
            );
          }

          return Column(
            children: [
              Flexible(
                flex: 0,
                child: SingleChildScrollView(
                  child: _buildCalendar(meetingsByDate, isSmall, isExtraSmall),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _buildSelectedDayMeetings(
                  meetings,
                  isSmall,
                  isExtraSmall,
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: isSmall
          ? FloatingActionButton.small(
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        CreateMeetingScreen(initialDate: _selectedDay),
                  ),
                );
              },
              child: const Icon(Icons.add),
            )
          : FloatingActionButton(
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        CreateMeetingScreen(initialDate: _selectedDay),
                  ),
                );
              },
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _buildCalendar(
    Map<DateTime, List<Meeting>> meetingsByDate,
    bool isSmall,
    bool isExtraSmall,
  ) {
    final cardMargin = isExtraSmall ? 8.0 : (isSmall ? 12.0 : 16.0);

    return Card(
      margin: EdgeInsets.all(cardMargin),
      child: TableCalendar<Meeting>(
        firstDay: DateTime.utc(2020, 1, 1),
        lastDay: DateTime.utc(2030, 12, 31),
        focusedDay: _focusedDay,
        calendarFormat: _calendarFormat,
        selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
        eventLoader: (day) {
          final date = DateTime(day.year, day.month, day.day);
          return meetingsByDate[date] ?? [];
        },
        onDaySelected: (selectedDay, focusedDay) {
          setState(() {
            _selectedDay = selectedDay;
            _focusedDay = focusedDay;
          });
        },
        onFormatChanged: (format) {
          setState(() {
            _calendarFormat = format;
          });
        },
        onPageChanged: (focusedDay) {
          _focusedDay = focusedDay;
        },
        rowHeight: isExtraSmall ? 40 : (isSmall ? 44 : 52),
        daysOfWeekHeight: isExtraSmall ? 16 : 20,
        calendarStyle: CalendarStyle(
          cellMargin: EdgeInsets.all(isExtraSmall ? 1 : 2),
          markerDecoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            shape: BoxShape.circle,
          ),
          selectedDecoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            shape: BoxShape.circle,
          ),
          todayDecoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
            shape: BoxShape.circle,
          ),
          weekendTextStyle: TextStyle(
            color: Theme.of(context).colorScheme.error,
            fontSize: isExtraSmall ? 12 : 14,
          ),
          defaultTextStyle: TextStyle(fontSize: isExtraSmall ? 12 : 14),
          outsideDaysVisible: false,
        ),
        headerStyle: HeaderStyle(
          formatButtonVisible: !isExtraSmall,
          formatButtonShowsNext: false,
          titleCentered: true,
          titleTextStyle: TextStyle(
            fontSize: isExtraSmall ? 14 : 17,
            fontWeight: FontWeight.bold,
          ),
          leftChevronIcon: Icon(
            Icons.chevron_left,
            size: isExtraSmall ? 20 : 24,
          ),
          rightChevronIcon: Icon(
            Icons.chevron_right,
            size: isExtraSmall ? 20 : 24,
          ),
          formatButtonDecoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).colorScheme.primary),
            borderRadius: BorderRadius.circular(8),
          ),
          formatButtonTextStyle: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontSize: isSmall ? 11 : 12,
          ),
          formatButtonPadding: EdgeInsets.symmetric(
            horizontal: isSmall ? 8 : 12,
            vertical: isSmall ? 4 : 6,
          ),
        ),
        daysOfWeekStyle: DaysOfWeekStyle(
          weekdayStyle: TextStyle(
            fontSize: isExtraSmall ? 10 : 12,
            fontWeight: FontWeight.w600,
          ),
          weekendStyle: TextStyle(
            fontSize: isExtraSmall ? 10 : 12,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
        calendarBuilders: CalendarBuilders(
          markerBuilder: (context, date, events) {
            if (events.isEmpty) return null;

            final markerSize = isExtraSmall ? 4.0 : 6.0;
            return Positioned(
              bottom: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: events.take(isExtraSmall ? 2 : 3).map((event) {
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    width: markerSize,
                    height: markerSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _getPriorityColor(event.priority),
                    ),
                  );
                }).toList(),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSelectedDayMeetings(
    MeetingProvider meetings,
    bool isSmall,
    bool isExtraSmall,
  ) {
    final selectedMeetings = _selectedDay != null
        ? meetings.getMeetingsForDate(_selectedDay!)
        : <Meeting>[];

    final headerPadding = isExtraSmall ? 10.0 : (isSmall ? 12.0 : 16.0);
    final iconContainerPadding = isExtraSmall ? 8.0 : 12.0;
    final iconSize = isExtraSmall ? 20.0 : 24.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.all(headerPadding),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(iconContainerPadding),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(isSmall ? 10 : 12),
                ),
                child: Icon(
                  Icons.event,
                  color: Theme.of(context).colorScheme.primary,
                  size: iconSize,
                ),
              ),
              SizedBox(width: isExtraSmall ? 8 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _selectedDay != null
                          ? (isExtraSmall
                                ? DateFormat('EEE').format(_selectedDay!)
                                : DateFormat('EEEE').format(_selectedDay!))
                          : 'Select a day',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: isExtraSmall ? 14 : 16,
                      ),
                    ),
                    if (_selectedDay != null)
                      Text(
                        isExtraSmall
                            ? DateFormat('MMM d').format(_selectedDay!)
                            : DateFormat('MMMM d, yyyy').format(_selectedDay!),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).textTheme.bodyMedium?.color
                              ?.withValues(alpha: 0.75),
                          fontSize: isExtraSmall ? 11 : 12,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isExtraSmall ? 8 : 12,
                  vertical: isExtraSmall ? 4 : 6,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isExtraSmall
                      ? '${selectedMeetings.length}'
                      : '${selectedMeetings.length} meetings',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: isExtraSmall ? 10 : 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () =>
                context.read<MeetingProvider>().syncPendingMeetings(),
            child: selectedMeetings.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.45,
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.all(isExtraSmall ? 12 : 16),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.event_available,
                                  size: isExtraSmall ? 48 : 64,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.primary.withValues(alpha: 0.5),
                                ),
                                SizedBox(height: isExtraSmall ? 12 : 16),
                                Text(
                                  'No meetings scheduled',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .textTheme
                                            .bodyLarge
                                            ?.color
                                            ?.withValues(alpha: 0.7),
                                        fontWeight: FontWeight.w500,
                                        fontSize: isExtraSmall ? 14 : 16,
                                      ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                TextButton.icon(
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => CreateMeetingScreen(
                                          initialDate: _selectedDay,
                                        ),
                                      ),
                                    );
                                  },
                                  icon: Icon(
                                    Icons.add,
                                    size: isExtraSmall ? 18 : 20,
                                  ),
                                  label: Text(
                                    isExtraSmall
                                        ? 'Schedule'
                                        : 'Schedule a meeting',
                                    style: TextStyle(
                                      fontSize: isExtraSmall ? 12 : 14,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.all(
                      isExtraSmall ? 10 : (isSmall ? 12 : 16),
                    ),
                    itemCount: selectedMeetings.length,
                    itemBuilder: (context, index) {
                      final meeting = selectedMeetings[index];
                      return Padding(
                        padding: EdgeInsets.only(bottom: isExtraSmall ? 8 : 12),
                        child: MeetingCard(
                          meeting: meeting,
                          showDate: false,
                          onTap: () => _viewMeetingDetails(meeting),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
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
}
