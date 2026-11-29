import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import '../providers/meeting_provider.dart';
import '../models/meeting.dart';
import '../widgets/meeting_card.dart';
import 'create_meeting_screen.dart';
import 'meeting_detail_screen.dart';

/// Searchable, filterable, and sortable list of upcoming, today's, and past meetings.
class MeetingsScreen extends StatefulWidget {
  final int initialTabIndex;

  const MeetingsScreen({super.key, this.initialTabIndex = 0});

  @override
  State<MeetingsScreen> createState() => _MeetingsScreenState();
}

class _MeetingsScreenState extends State<MeetingsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _searchQuery = '';
  MeetingPriority? _priorityFilter;
  MeetingSource? _sourceFilter;
  MeetingStatus? _pastStatusFilter;

  final Map<int, int> _visibleCountByTab = {0: 20, 1: 20, 2: 20};

  MeetingSortOption _upcomingSort = MeetingSortOption.defaultOrder;
  MeetingSortOption _todaySort = MeetingSortOption.defaultOrder;
  MeetingSortOption _pastSort = MeetingSortOption.defaultOrder;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isExtraSmall = size.width < 320;
    final isSmall = size.width < 360;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Meetings',
          style: TextStyle(fontSize: isExtraSmall ? 18 : 20),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelStyle: TextStyle(
            fontSize: isExtraSmall ? 12 : 14,
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelStyle: TextStyle(fontSize: isExtraSmall ? 12 : 14),
          tabs: [
            Tab(text: isExtraSmall ? 'Soon' : 'Upcoming'),
            Tab(text: 'Today'),
            Tab(text: 'Past'),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.filter_list),
            iconSize: isExtraSmall ? 22 : 24,
            onPressed: _showFilterSortDialog,
            tooltip: 'Filter and sort',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(isExtraSmall ? 10 : (isSmall ? 12 : 16)),
            child: TextField(
              style: TextStyle(fontSize: isSmall ? 14 : 16),
              decoration: InputDecoration(
                hintText: isExtraSmall ? 'Search...' : 'Search meetings...',
                hintStyle: TextStyle(fontSize: isSmall ? 14 : 16),
                prefixIcon: Icon(Icons.search, size: isExtraSmall ? 20 : 24),
                contentPadding: EdgeInsets.symmetric(
                  vertical: isExtraSmall ? 12 : 16,
                  horizontal: isExtraSmall ? 12 : 16,
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: isExtraSmall ? 20 : 24),
                        onPressed: () {
                          setState(() {
                            _searchQuery = '';
                          });
                        },
                      )
                    : null,
              ),
              onChanged: (value) {
                setState(() {
                  _searchQuery = value;
                  _resetVisibleCount(_tabController.index);
                });
              },
            ),
          ),
          if (_hasActiveFiltersForTab(_tabController.index))
            Padding(
              padding: EdgeInsets.symmetric(horizontal: isSmall ? 12 : 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_priorityFilter != null)
                    Chip(
                      label: Text(
                        'Priority: ${_priorityFilter!.name}',
                        style: TextStyle(fontSize: isSmall ? 12 : 14),
                      ),
                      onDeleted: () {
                        setState(() {
                          _priorityFilter = null;
                          _resetVisibleCount(_tabController.index);
                        });
                      },
                    ),
                  if (_sourceFilter != null)
                    Chip(
                      label: Text(
                        'Source: ${_sourceFilter!.name.toUpperCase()}',
                        style: TextStyle(fontSize: isSmall ? 12 : 14),
                      ),
                      onDeleted: () {
                        setState(() {
                          _sourceFilter = null;
                          _resetVisibleCount(_tabController.index);
                        });
                      },
                    ),
                  if (_tabController.index == 2 && _pastStatusFilter != null)
                    Chip(
                      label: Text(
                        'Status: ${_pastStatusFilter!.name}',
                        style: TextStyle(fontSize: isSmall ? 12 : 14),
                      ),
                      onDeleted: () {
                        setState(() {
                          _pastStatusFilter = null;
                          _resetVisibleCount(2);
                        });
                      },
                    ),
                  ActionChip(
                    label: Text(
                      'Sort: ${_sortLabelForTab(_tabController.index)}',
                      style: TextStyle(fontSize: isSmall ? 12 : 14),
                    ),
                    onPressed: _showFilterSortDialog,
                  ),
                ],
              ),
            ),
          Expanded(
            child: Consumer<MeetingProvider>(
              builder: (context, meetings, _) {
                final upcoming = _getProcessedMeetingsForTab(meetings, 0);
                final today = _getProcessedMeetingsForTab(meetings, 1);
                final past = _getProcessedMeetingsForTab(meetings, 2);

                return TabBarView(
                  controller: _tabController,
                  children: [
                    _buildMeetingsList(
                      upcoming,
                      'No upcoming meetings',
                      isSmall,
                      isExtraSmall,
                      0,
                    ),
                    _buildMeetingsList(
                      today,
                      'No meetings today',
                      isSmall,
                      isExtraSmall,
                      1,
                    ),
                    _buildMeetingsList(
                      past,
                      'No past meetings',
                      isSmall,
                      isExtraSmall,
                      2,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: isSmall
          ? FloatingActionButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const CreateMeetingScreen(),
                  ),
                );
              },
              child: const Icon(Icons.add),
            )
          : FloatingActionButton.extended(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const CreateMeetingScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.add),
              label: const Text('New Meeting'),
            ),
    );
  }

  List<Meeting> _getProcessedMeetingsForTab(MeetingProvider provider, int tab) {
    final baseMeetings = _getBaseMeetingsForTab(provider, tab);
    final filteredMeetings = _filterMeetings(baseMeetings, tab);
    return _sortMeetings(filteredMeetings, tab);
  }

  List<Meeting> _getBaseMeetingsForTab(MeetingProvider provider, int tab) {
    final now = DateTime.now();

    switch (tab) {
      case 0:
        return provider.meetings
            .where((m) => m.isUpcoming && !m.isToday)
            .toList();
      case 1:
        return provider.todaysMeetings.toList();
      case 2:
        return provider.meetings
            .where(
              (m) =>
                  m.status == MeetingStatus.completed ||
                  m.status == MeetingStatus.cancelled ||
                  m.endTime.isBefore(now),
            )
            .toList();
      default:
        return provider.meetings.toList();
    }
  }

  List<Meeting> _filterMeetings(List<Meeting> meetings, int tab) {
    var filtered = meetings;

    if (_searchQuery.isNotEmpty) {
      filtered = filtered.where((m) {
        return m.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
            m.description.toLowerCase().contains(_searchQuery.toLowerCase()) ||
            m.roomName.toLowerCase().contains(_searchQuery.toLowerCase());
      }).toList();
    }

    if (_priorityFilter != null) {
      filtered = filtered.where((m) => m.priority == _priorityFilter).toList();
    }

    if (_sourceFilter != null) {
      filtered = filtered.where((m) => m.source == _sourceFilter).toList();
    }

    if (tab == 2 && _pastStatusFilter != null) {
      filtered = filtered.where((m) => m.status == _pastStatusFilter).toList();
    }

    return filtered;
  }

  List<Meeting> _sortMeetings(List<Meeting> meetings, int tab) {
    switch (tab) {
      case 0:
        return _sortUpcomingMeetings(meetings);
      case 1:
        return _sortTodayMeetings(meetings);
      case 2:
        return _sortPastMeetings(meetings);
      default:
        return meetings;
    }
  }

  List<Meeting> _sortUpcomingMeetings(List<Meeting> meetings) {
    final sorted = List<Meeting>.from(meetings);
    final sortOption = _upcomingSort;

    if (sortOption == MeetingSortOption.defaultOrder) {
      return _sortActiveLikeHome(sorted);
    }

    _applySortOption(sorted, sortOption);
    return sorted;
  }

  List<Meeting> _sortTodayMeetings(List<Meeting> meetings) {
    final sorted = List<Meeting>.from(meetings);
    final sortOption = _todaySort;

    if (sortOption == MeetingSortOption.defaultOrder) {
      return _sortActiveLikeHome(sorted);
    }

    _applySortOption(sorted, sortOption);
    return sorted;
  }

  List<Meeting> _sortPastMeetings(List<Meeting> meetings) {
    final sorted = List<Meeting>.from(meetings);
    final sortOption = _pastSort;

    if (sortOption != MeetingSortOption.defaultOrder) {
      _applySortOption(sorted, sortOption);
      return sorted;
    }

    sorted.sort((a, b) {
      final aCancelled = a.status == MeetingStatus.cancelled;
      final bCancelled = b.status == MeetingStatus.cancelled;

      // Keep cancelled items at the end of the past list.
      if (aCancelled != bCancelled) {
        return aCancelled ? 1 : -1;
      }

      final priorityCompare = _getPriorityWeight(
        a.priority,
      ).compareTo(_getPriorityWeight(b.priority));
      if (priorityCompare != 0) {
        return priorityCompare;
      }

      return a.startTime.compareTo(b.startTime);
    });

    return sorted;
  }

  List<Meeting> _sortActiveLikeHome(List<Meeting> meetings) {
    final sorted = meetings
        .where(
          (m) =>
              m.status != MeetingStatus.cancelled &&
              m.status != MeetingStatus.completed,
        )
        .toList();

    sorted.sort((a, b) {
      final priorityCompare = _getPriorityWeight(
        a.priority,
      ).compareTo(_getPriorityWeight(b.priority));
      if (priorityCompare != 0) {
        return priorityCompare;
      }

      return a.startTime.compareTo(b.startTime);
    });

    return sorted;
  }

  void _applySortOption(List<Meeting> meetings, MeetingSortOption sortOption) {
    meetings.sort((a, b) {
      switch (sortOption) {
        case MeetingSortOption.defaultOrder:
          return 0;
        case MeetingSortOption.startTimeAsc:
          return a.startTime.compareTo(b.startTime);
        case MeetingSortOption.startTimeDesc:
          return b.startTime.compareTo(a.startTime);
        case MeetingSortOption.priorityHighLow:
          return _getPriorityWeight(
            a.priority,
          ).compareTo(_getPriorityWeight(b.priority));
        case MeetingSortOption.priorityLowHigh:
          return _getPriorityWeight(
            b.priority,
          ).compareTo(_getPriorityWeight(a.priority));
        case MeetingSortOption.titleAZ:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case MeetingSortOption.titleZA:
          return b.title.toLowerCase().compareTo(a.title.toLowerCase());
      }
    });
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

  Widget _buildMeetingsList(
    List<Meeting> meetings,
    String emptyMessage,
    bool isSmall,
    bool isExtraSmall,
    int tabIndex,
  ) {
    if (meetings.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => context.read<MeetingProvider>().syncPendingMeetings(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.6,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(isExtraSmall ? 16 : 24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.event_busy,
                        size: isExtraSmall ? 48 : 64,
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.3),
                      ),
                      SizedBox(height: isExtraSmall ? 12 : 16),
                      Text(
                        emptyMessage,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(
                            context,
                          ).textTheme.bodyLarge?.color?.withValues(alpha: 0.5),
                          fontSize: isExtraSmall ? 14 : 16,
                        ),
                        textAlign: TextAlign.center,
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

    final visibleCount = _visibleCountByTab[tabIndex] ?? 20;
    final visibleMeetings = meetings.take(visibleCount).toList();
    final hasMore = meetings.length > visibleMeetings.length;

    return RefreshIndicator(
      onRefresh: () => context.read<MeetingProvider>().syncPendingMeetings(),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(isExtraSmall ? 10 : (isSmall ? 12 : 16)),
        itemCount: visibleMeetings.length + (hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (hasMore && index == visibleMeetings.length) {
            final remaining = meetings.length - visibleMeetings.length;
            final increment = remaining >= 20 ? 20 : remaining;

            return Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 12),
              child: Center(
                child: OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _visibleCountByTab[tabIndex] =
                          visibleMeetings.length + 20;
                    });
                  },
                  icon: const Icon(Icons.expand_more),
                  label: Text('Show $increment more'),
                ),
              ),
            );
          }

          final meeting = visibleMeetings[index];
          return Padding(
            padding: EdgeInsets.only(bottom: isExtraSmall ? 8 : 12),
            child: Slidable(
              endActionPane: ActionPane(
                motion: const ScrollMotion(),
                children: [
                  SlidableAction(
                    onPressed: (_) => _editMeeting(meeting),
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    icon: Icons.edit,
                    label: isExtraSmall ? null : 'Edit',
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(12),
                    ),
                  ),
                  SlidableAction(
                    onPressed: (_) => _cancelMeeting(meeting),
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                    icon: Icons.cancel,
                    label: isExtraSmall ? null : 'Cancel',
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(12),
                    ),
                  ),
                ],
              ),
              child: MeetingCard(
                meeting: meeting,
                onTap: () => _viewMeetingDetails(meeting),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showFilterSortDialog() {
    final tabIndex = _tabController.index;

    var tempPriority = _priorityFilter;
    var tempSource = _sourceFilter;
    var tempPastStatus = _pastStatusFilter;
    var tempSort = _sortForTab(tabIndex);

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              title: Text(
                tabIndex == 2 ? 'Past: Filter & Sort' : 'Filter & Sort',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Sort By'),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<MeetingSortOption>(
                      initialValue: tempSort,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      items: _sortOptionsForTab(tabIndex).map((option) {
                        return DropdownMenuItem(
                          value: option,
                          child: Text(_sortLabel(option)),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setModalState(() {
                          tempSort = value;
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    const Text('Priority'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: MeetingPriority.values.map((priority) {
                        return FilterChip(
                          label: Text(priority.name),
                          selected: tempPriority == priority,
                          onSelected: (selected) {
                            setModalState(() {
                              tempPriority = selected ? priority : null;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    const Text('Source'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: MeetingSource.values.map((source) {
                        return FilterChip(
                          label: Text(source.name.toUpperCase()),
                          selected: tempSource == source,
                          onSelected: (selected) {
                            setModalState(() {
                              tempSource = selected ? source : null;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    if (tabIndex == 2) ...[
                      const SizedBox(height: 16),
                      const Text('Past Status'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilterChip(
                            label: const Text('Completed'),
                            selected: tempPastStatus == MeetingStatus.completed,
                            onSelected: (selected) {
                              setModalState(() {
                                tempPastStatus = selected
                                    ? MeetingStatus.completed
                                    : null;
                              });
                            },
                          ),
                          FilterChip(
                            label: const Text('Cancelled'),
                            selected: tempPastStatus == MeetingStatus.cancelled,
                            onSelected: (selected) {
                              setModalState(() {
                                tempPastStatus = selected
                                    ? MeetingStatus.cancelled
                                    : null;
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    setModalState(() {
                      tempPriority = null;
                      tempSource = null;
                      tempPastStatus = null;
                      tempSort = MeetingSortOption.defaultOrder;
                    });
                  },
                  child: const Text('Clear All'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      _priorityFilter = tempPriority;
                      _sourceFilter = tempSource;
                      _pastStatusFilter = tempPastStatus;
                      _setSortForTab(tabIndex, tempSort);
                      _resetVisibleCount(tabIndex);
                    });
                    Navigator.pop(context);
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  bool _hasActiveFiltersForTab(int tabIndex) {
    return _priorityFilter != null ||
        _sourceFilter != null ||
        (tabIndex == 2 && _pastStatusFilter != null) ||
        _sortForTab(tabIndex) != MeetingSortOption.defaultOrder;
  }

  MeetingSortOption _sortForTab(int tabIndex) {
    switch (tabIndex) {
      case 0:
        return _upcomingSort;
      case 1:
        return _todaySort;
      case 2:
        return _pastSort;
      default:
        return MeetingSortOption.defaultOrder;
    }
  }

  void _setSortForTab(int tabIndex, MeetingSortOption value) {
    switch (tabIndex) {
      case 0:
        _upcomingSort = value;
        break;
      case 1:
        _todaySort = value;
        break;
      case 2:
        _pastSort = value;
        break;
    }
  }

  String _sortLabelForTab(int tabIndex) {
    return _sortLabel(_sortForTab(tabIndex));
  }

  List<MeetingSortOption> _sortOptionsForTab(int tabIndex) {
    final commonOptions = [
      MeetingSortOption.defaultOrder,
      MeetingSortOption.startTimeAsc,
      MeetingSortOption.startTimeDesc,
      MeetingSortOption.priorityHighLow,
      MeetingSortOption.priorityLowHigh,
      MeetingSortOption.titleAZ,
      MeetingSortOption.titleZA,
    ];

    if (tabIndex == 2) {
      return commonOptions;
    }

    return commonOptions;
  }

  String _sortLabel(MeetingSortOption option) {
    switch (option) {
      case MeetingSortOption.defaultOrder:
        return 'Default';
      case MeetingSortOption.startTimeAsc:
        return 'Start Time (Earliest)';
      case MeetingSortOption.startTimeDesc:
        return 'Start Time (Latest)';
      case MeetingSortOption.priorityHighLow:
        return 'Priority (High to Low)';
      case MeetingSortOption.priorityLowHigh:
        return 'Priority (Low to High)';
      case MeetingSortOption.titleAZ:
        return 'Title (A to Z)';
      case MeetingSortOption.titleZA:
        return 'Title (Z to A)';
    }
  }

  void _resetVisibleCount(int tabIndex) {
    _visibleCountByTab[tabIndex] = 20;
  }

  void _viewMeetingDetails(Meeting meeting) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MeetingDetailScreen(meeting: meeting)),
    );
  }

  void _editMeeting(Meeting meeting) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CreateMeetingScreen(meeting: meeting)),
    );
  }

  void _cancelMeeting(Meeting meeting) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Cancel Meeting'),
          content: Text('Are you sure you want to cancel "${meeting.title}"?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('No'),
            ),
            TextButton(
              onPressed: () async {
                final scaffoldMessenger = ScaffoldMessenger.of(context);
                final meetingProvider = context.read<MeetingProvider>();
                Navigator.pop(context);

                try {
                  await meetingProvider.cancelMeeting(meeting.id);
                  if (mounted) {
                    scaffoldMessenger.showSnackBar(
                      const SnackBar(
                        content: Text('Meeting cancelled'),
                        behavior: SnackBarBehavior.floating,
                        duration: Duration(seconds: 4),
                      ),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    scaffoldMessenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          meetingProvider.error ?? 'Failed to cancel meeting',
                        ),
                        behavior: SnackBarBehavior.floating,
                        backgroundColor: Colors.red,
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  }
                }
              },
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Yes, Cancel'),
            ),
          ],
        );
      },
    );
  }
}

enum MeetingSortOption {
  defaultOrder,
  startTimeAsc,
  startTimeDesc,
  priorityHighLow,
  priorityLowHigh,
  titleAZ,
  titleZA,
}
