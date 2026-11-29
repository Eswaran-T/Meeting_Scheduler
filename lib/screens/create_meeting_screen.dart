import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'dart:async';
import '../providers/meeting_provider.dart';
import '../providers/room_provider.dart';
import '../providers/auth_provider.dart';
import '../models/meeting.dart';
import '../models/room.dart';
import '../services/api_service.dart';

/// Screen for creating a new meeting or editing an existing meeting.
class CreateMeetingScreen extends StatefulWidget {
  final Meeting? meeting;
  final DateTime? initialDate;

  const CreateMeetingScreen({super.key, this.meeting, this.initialDate});

  @override
  State<CreateMeetingScreen> createState() => _CreateMeetingScreenState();
}

class _CreateMeetingScreenState extends State<CreateMeetingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _agendaController = TextEditingController();
  final _participantController = TextEditingController();
  TextEditingController? _autocompleteController;

  late DateTime _selectedDate;
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 10, minute: 0);
  Room? _selectedRoom;
  MeetingPriority _priority = MeetingPriority.medium;
  List<String> _participants = [];
  bool _isLoading = false;
  bool _syncToCalendar = true;
  Timer? _debounceTimer;
  bool _isInstantMeeting = false;
  final bool _showScheduleForm = true; // Scheduling form is always shown

  bool get isEditing => widget.meeting != null;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate ?? DateTime.now();

    if (isEditing) {
      _titleController.text = widget.meeting!.title;
      _descriptionController.text = widget.meeting!.description;
      _agendaController.text = widget.meeting!.agenda ?? '';
      _selectedDate = widget.meeting!.startTime;
      _startTime = TimeOfDay.fromDateTime(widget.meeting!.startTime);
      _endTime = TimeOfDay.fromDateTime(widget.meeting!.endTime);
      _priority = widget.meeting!.priority;
      _participants = List.from(widget.meeting!.participantEmails);
      _syncToCalendar = widget.meeting!.syncToCalendar;

      // Load room after build
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final roomProvider = context.read<RoomProvider>();
        final room = roomProvider.getRoomById(widget.meeting!.roomId);
        if (room != null) {
          setState(() {
            _selectedRoom = room;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _agendaController.dispose();
    _participantController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 800;

    return Scaffold(
      appBar: AppBar(title: Text(isEditing ? 'Edit Meeting' : 'New Meeting')),
      body: Consumer<MeetingProvider>(
        builder: (context, meetings, _) {
          return SingleChildScrollView(
            padding: EdgeInsets.all(isDesktop ? 32 : 16),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title and Description Section
                      _buildSectionCard(
                        context,
                        'Meeting Details',
                        Icons.event,
                        Column(
                          children: [
                            TextFormField(
                              controller: _titleController,
                              decoration: const InputDecoration(
                                labelText: 'Meeting Title *',
                                hintText: 'Enter meeting title',
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please enter a title';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _descriptionController,
                              decoration: const InputDecoration(
                                labelText: 'Description *',
                                hintText: 'Brief description of the meeting',
                              ),
                              maxLines: 3,
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please enter a description';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _agendaController,
                              decoration: const InputDecoration(
                                labelText: 'Agenda (Optional)',
                                hintText: 'Meeting agenda items',
                              ),
                              maxLines: 3,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Date and Time Section
                      // Only show Date & Time section if editing OR if user selected Schedule Meeting
                      if (isEditing || _showScheduleForm)
                        _buildSectionCard(
                          context,
                          'Date & Time',
                          Icons.schedule,
                          Column(
                            children: [
                              // Date Picker
                              InkWell(
                                onTap: _selectDate,
                                borderRadius: BorderRadius.circular(12),
                                child: InputDecorator(
                                  decoration: const InputDecoration(
                                    labelText: 'Date',
                                    prefixIcon: Icon(Icons.calendar_today),
                                  ),
                                  child: Text(
                                    DateFormat(
                                      'EEEE, MMMM d, yyyy',
                                    ).format(_selectedDate),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      onTap: () => _selectTime(true),
                                      borderRadius: BorderRadius.circular(12),
                                      child: InputDecorator(
                                        decoration: const InputDecoration(
                                          labelText: 'Start Time',
                                          prefixIcon: Icon(Icons.access_time),
                                        ),
                                        child: Text(_startTime.format(context)),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: InkWell(
                                      onTap: () => _selectTime(false),
                                      borderRadius: BorderRadius.circular(12),
                                      child: InputDecorator(
                                        decoration: const InputDecoration(
                                          labelText: 'End Time',
                                          prefixIcon: Icon(Icons.access_time),
                                        ),
                                        child: Text(_endTime.format(context)),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Duration: ${_calculateDuration()}',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),

                      // Room Selection Section
                      _buildSectionCard(
                        context,
                        'Meeting Room',
                        Icons.meeting_room,
                        Consumer<RoomProvider>(
                          builder: (context, roomProvider, _) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                DropdownButtonFormField<Room>(
                                  isExpanded: true,
                                  initialValue: _selectedRoom,
                                  decoration: const InputDecoration(
                                    labelText: 'Select Room *',
                                    prefixIcon: Icon(Icons.room),
                                  ),
                                  items: roomProvider.activeRooms.map((room) {
                                    return DropdownMenuItem(
                                      value: room,
                                      child: Text(
                                        '${room.name} (${room.capacity} seats)',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }).toList(),
                                  onChanged: (room) {
                                    setState(() {
                                      _selectedRoom = room;
                                    });
                                  },
                                  validator: (value) {
                                    if (value == null) {
                                      return 'Please select a room';
                                    }
                                    return null;
                                  },
                                ),
                                if (_selectedRoom != null) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.location_on,
                                              size: 16,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(_selectedRoom!.fullLocation),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          children: _selectedRoom!.amenities
                                              .map(
                                                (a) => Chip(
                                                  label: Text(
                                                    a,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: Theme.of(
                                                        context,
                                                      ).colorScheme.primary,
                                                    ),
                                                  ),
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  backgroundColor:
                                                      Theme.of(context)
                                                          .colorScheme
                                                          .primary
                                                          .withValues(
                                                            alpha: 0.1,
                                                          ),
                                                  side: BorderSide(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .primary
                                                        .withValues(alpha: 0.3),
                                                  ),
                                                ),
                                              )
                                              .toList(),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Priority Section
                      _buildSectionCard(
                        context,
                        'Priority',
                        Icons.flag,
                        Row(
                          children: [
                            Expanded(
                              child: SegmentedButton<MeetingPriority>(
                                segments: const [
                                  ButtonSegment(
                                    value: MeetingPriority.low,
                                    label: Text('Low'),
                                  ),
                                  ButtonSegment(
                                    value: MeetingPriority.medium,
                                    label: Text('Medium'),
                                  ),
                                  ButtonSegment(
                                    value: MeetingPriority.high,
                                    label: Text('High'),
                                  ),
                                ],
                                selected: {_priority},
                                onSelectionChanged: (selected) {
                                  setState(() {
                                    _priority = selected.first;
                                  });
                                },
                                showSelectedIcon: false,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Participants Section
                      _buildSectionCard(
                        context,
                        'Participants',
                        Icons.people,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Autocomplete<Map<String, dynamic>>(
                                    optionsBuilder:
                                        (
                                          TextEditingValue textEditingValue,
                                        ) async {
                                          final query = textEditingValue.text
                                              .trim();
                                          if (query.isEmpty ||
                                              query.length < 2) {
                                            return const Iterable<
                                              Map<String, dynamic>
                                            >.empty();
                                          }

                                          final users = await searchUsers(
                                            query,
                                          );
                                          return users;
                                        },
                                    displayStringForOption:
                                        (Map<String, dynamic> option) =>
                                            option['email'] as String,
                                    fieldViewBuilder:
                                        (
                                          context,
                                          controller,
                                          focusNode,
                                          onFieldSubmitted,
                                        ) {
                                          _autocompleteController = controller;
                                          return TextField(
                                            controller: controller,
                                            focusNode: focusNode,
                                            decoration: const InputDecoration(
                                              labelText:
                                                  'Add Participant Email',
                                              hintText:
                                                  'Start typing email or name...',
                                              prefixIcon: Icon(Icons.search),
                                            ),
                                            keyboardType:
                                                TextInputType.emailAddress,
                                            onSubmitted: (value) {
                                              _participantController.text =
                                                  value;
                                              _addParticipant();
                                            },
                                          );
                                        },
                                    optionsViewBuilder: (context, onSelected, options) {
                                      return Align(
                                        alignment: Alignment.topLeft,
                                        child: Material(
                                          elevation: 8.0,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          child: Container(
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .outline
                                                    .withValues(alpha: 0.2),
                                              ),
                                            ),
                                            constraints: const BoxConstraints(
                                              maxHeight: 300,
                                              maxWidth: 450,
                                            ),
                                            child: ListView.separated(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 8,
                                                  ),
                                              shrinkWrap: true,
                                              itemCount: options.length,
                                              separatorBuilder:
                                                  (context, index) => Divider(
                                                    height: 1,
                                                    indent: 72,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .outline
                                                        .withValues(alpha: 0.1),
                                                  ),
                                              itemBuilder: (context, index) {
                                                final option = options
                                                    .elementAt(index);
                                                return InkWell(
                                                  onTap: () {
                                                    _participantController
                                                            .text =
                                                        option['email'];
                                                    _addParticipant();
                                                  },
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 16,
                                                          vertical: 12,
                                                        ),
                                                    child: Row(
                                                      children: [
                                                        // Avatar
                                                        Container(
                                                          width: 48,
                                                          height: 48,
                                                          decoration: BoxDecoration(
                                                            shape:
                                                                BoxShape.circle,
                                                            border: Border.all(
                                                              color:
                                                                  Theme.of(
                                                                        context,
                                                                      )
                                                                      .colorScheme
                                                                      .primary
                                                                      .withValues(
                                                                        alpha:
                                                                            0.2,
                                                                      ),
                                                              width: 2,
                                                            ),
                                                          ),
                                                          child: CircleAvatar(
                                                            radius: 22,
                                                            backgroundImage:
                                                                option['photoUrl'] !=
                                                                    null
                                                                ? NetworkImage(
                                                                    option['photoUrl'],
                                                                  )
                                                                : null,
                                                            backgroundColor:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .primaryContainer,
                                                            child:
                                                                option['photoUrl'] ==
                                                                    null
                                                                ? Icon(
                                                                    Icons
                                                                        .person,
                                                                    color: Theme.of(
                                                                      context,
                                                                    ).colorScheme.primary,
                                                                    size: 24,
                                                                  )
                                                                : null,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 16,
                                                        ),
                                                        // User info
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              // Display name (if available)
                                                              if (option['displayName'] !=
                                                                  null)
                                                                Text(
                                                                  option['displayName'],
                                                                  style: Theme.of(context)
                                                                      .textTheme
                                                                      .titleMedium
                                                                      ?.copyWith(
                                                                        fontWeight:
                                                                            FontWeight.w600,
                                                                      ),
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                ),
                                                              const SizedBox(
                                                                height: 2,
                                                              ),
                                                              // Email
                                                              Text(
                                                                option['email'],
                                                                style: Theme.of(context)
                                                                    .textTheme
                                                                    .bodyMedium
                                                                    ?.copyWith(
                                                                      color: Theme.of(context)
                                                                          .textTheme
                                                                          .bodySmall
                                                                          ?.color,
                                                                    ),
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                              ),
                                                              // Department (if available)
                                                              if (option['department'] !=
                                                                  null)
                                                                Padding(
                                                                  padding:
                                                                      const EdgeInsets.only(
                                                                        top: 2,
                                                                      ),
                                                                  child: Row(
                                                                    children: [
                                                                      Icon(
                                                                        Icons
                                                                            .business,
                                                                        size:
                                                                            12,
                                                                        color:
                                                                            Theme.of(
                                                                              context,
                                                                            ).textTheme.bodySmall?.color?.withValues(
                                                                              alpha: 0.6,
                                                                            ),
                                                                      ),
                                                                      const SizedBox(
                                                                        width:
                                                                            4,
                                                                      ),
                                                                      Expanded(
                                                                        child: Text(
                                                                          option['department'],
                                                                          style:
                                                                              Theme.of(
                                                                                context,
                                                                              ).textTheme.bodySmall?.copyWith(
                                                                                color:
                                                                                    Theme.of(
                                                                                      context,
                                                                                    ).textTheme.bodySmall?.color?.withValues(
                                                                                      alpha: 0.6,
                                                                                    ),
                                                                              ),
                                                                          overflow:
                                                                              TextOverflow.ellipsis,
                                                                        ),
                                                                      ),
                                                                    ],
                                                                  ),
                                                                ),
                                                            ],
                                                          ),
                                                        ),
                                                        // Checkmark icon
                                                        Icon(
                                                          Icons
                                                              .add_circle_outline,
                                                          color: Theme.of(
                                                            context,
                                                          ).colorScheme.primary,
                                                          size: 20,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                    onSelected: (Map<String, dynamic> selection) {
                                      // Add participant and clear search field
                                      final email =
                                          (selection['email'] as String)
                                              .trim()
                                              .toLowerCase();

                                      if (email.isEmpty) return;

                                      // Check if already added
                                      if (_participants.contains(email)) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Participant already added',
                                            ),
                                            behavior: SnackBarBehavior.floating,
                                            duration: Duration(seconds: 4),
                                          ),
                                        );
                                        _participantController.clear();
                                        return;
                                      }

                                      // Check if adding self
                                      final auth = context.read<AuthProvider>();
                                      if (auth.currentUser?.email != null &&
                                          email ==
                                              auth.currentUser!.email
                                                  .toLowerCase()) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'You are automatically added as organizer',
                                            ),
                                            behavior: SnackBarBehavior.floating,
                                            duration: Duration(seconds: 4),
                                          ),
                                        );
                                        _participantController.clear();
                                        return;
                                      }

                                      // Add participant
                                      setState(() {
                                        _participants.add(email);
                                      });

                                      // Clear search field for next entry
                                      _participantController.clear();
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton.filled(
                                  onPressed: _addParticipant,
                                  icon: const Icon(Icons.add),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            if (_participants.isEmpty)
                              Text(
                                'No participants added yet',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.color
                                          ?.withValues(alpha: 0.5),
                                    ),
                              )
                            else
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: _participants.map((email) {
                                  return Chip(
                                    avatar: const CircleAvatar(
                                      child: Icon(Icons.person, size: 16),
                                    ),
                                    label: Text(email),
                                    onDeleted: () {
                                      setState(() {
                                        _participants.remove(email);
                                      });
                                    },
                                  );
                                }).toList(),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 32),

                      // Submit Buttons
                      if (isEditing)
                        // Edit mode - single update button
                        SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: ElevatedButton(
                            onPressed: _isLoading ? null : _submitForm,
                            child: _isLoading
                                ? const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    'Update Meeting',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        )
                      else
                        // Create mode - direct confirm schedule button
                        SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: ElevatedButton(
                            onPressed: _isLoading
                                ? null
                                : () {
                                    setState(() {
                                      _isInstantMeeting = false;
                                    });
                                    _submitForm();
                                  },
                            child: _isLoading
                                ? const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    'Confirm Schedule',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSectionCard(
    BuildContext context,
    String title,
    IconData icon,
    Widget child,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  color: Theme.of(context).colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }

  Future<void> _selectDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(today) ? today : _selectedDate,
      firstDate: today,
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date != null) {
      setState(() {
        _selectedDate = date;
      });
    }
  }

  Future<void> _selectTime(bool isStart) async {
    final time = await showTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
    );
    if (time != null) {
      setState(() {
        if (isStart) {
          _startTime = time;
          // Auto-adjust end time if it's before start time
          if (_timeToMinutes(_endTime) <= _timeToMinutes(_startTime)) {
            _endTime = TimeOfDay(
              hour: (_startTime.hour + 1) % 24,
              minute: _startTime.minute,
            );
          }
        } else {
          if (_timeToMinutes(time) <= _timeToMinutes(_startTime)) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('End time must be after start time'),
                behavior: SnackBarBehavior.floating,
                duration: Duration(seconds: 4),
              ),
            );
            return;
          }
          _endTime = time;
        }
      });
    }
  }

  int _timeToMinutes(TimeOfDay time) {
    return time.hour * 60 + time.minute;
  }

  String _calculateDuration() {
    final startMinutes = _timeToMinutes(_startTime);
    final endMinutes = _timeToMinutes(_endTime);
    final diff = endMinutes - startMinutes;

    if (diff <= 0) return 'Invalid';

    final hours = diff ~/ 60;
    final minutes = diff % 60;

    if (hours > 0 && minutes > 0) {
      return '$hours hr $minutes min';
    } else if (hours > 0) {
      return '$hours hr';
    } else {
      return '$minutes min';
    }
  }

  void _addParticipant() {
    final email = _participantController.text.trim().toLowerCase();

    if (email.isEmpty) return;

    // Domain restriction handled by backend system settings
    // Allowed domains are configured by Super Admin in System Settings
    // if (!email.endsWith('@yourdomain.com')) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(
    //       content: Text('Only allowed domain emails are permitted'),
    //       behavior: SnackBarBehavior.floating,
    //       backgroundColor: Colors.red,
    //     ),
    //   );
    //   return;
    // }

    // Basic email validation
    if (!email.contains('@') || !email.contains('.')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid email address'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_participants.contains(email)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Participant already added'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    if (auth.currentUser?.email == null) return;
    if (email == auth.currentUser!.email.toLowerCase()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You are automatically added as organizer'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _participants.add(email);
      _participantController.clear();
      _autocompleteController?.clear();
    });
  }

  Future<void> _submitForm() async {
    // Prevent multiple submissions
    if (_isLoading) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedRoom == null) return;

    setState(() {
      _isLoading = true;
    });

    DateTime startDateTime;
    DateTime endDateTime;

    if (_isInstantMeeting) {
      // For instant meetings, use current time
      final now = DateTime.now();
      startDateTime = DateTime(
        now.year,
        now.month,
        now.day,
        now.hour,
        now.minute,
      );
      // Default 1 hour duration for instant meetings
      endDateTime = startDateTime.add(const Duration(hours: 1));
    } else {
      // For scheduled meetings, use selected date and time
      startDateTime = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _startTime.hour,
        _startTime.minute,
      );

      endDateTime = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _endTime.hour,
        _endTime.minute,
      );

      // Prevent scheduling meetings in the past
      if (!isEditing && startDateTime.isBefore(DateTime.now())) {
        setState(() {
          _isLoading = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Cannot schedule meetings in the past'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
    }

    final meetingProvider = context.read<MeetingProvider>();

    try {
      if (isEditing) {
        await meetingProvider.updateMeeting(
          widget.meeting!.id,
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          roomId: _selectedRoom!.id,
          roomName: _selectedRoom!.name,
          startTime: startDateTime,
          endTime: endDateTime,
          participantEmails: _participants,
          priority: _priority,
          agenda: _agendaController.text.trim().isEmpty
              ? null
              : _agendaController.text.trim(),
        );
      } else {
        await meetingProvider.createMeeting(
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          roomId: _selectedRoom!.id,
          roomName: _selectedRoom!.name,
          startTime: startDateTime,
          endTime: endDateTime,
          participantEmails: _participants,
          priority: _priority,
          status: _isInstantMeeting
              ? MeetingStatus.ongoing
              : MeetingStatus.scheduled,
          agenda: _agendaController.text.trim().isEmpty
              ? null
              : _agendaController.text.trim(),
          syncToCalendar: _syncToCalendar,
        );
      }

      setState(() {
        _isLoading = false;
      });

      if (mounted) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEditing
                  ? 'Meeting updated'
                  : _isInstantMeeting
                  ? 'Instant meeting started!'
                  : 'Meeting scheduled successfully',
            ),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });

      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(meetingProvider.error ?? 'Failed to save meeting'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
        meetingProvider.clearError();
      }
    }
  }
}
