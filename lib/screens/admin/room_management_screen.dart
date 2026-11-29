import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';
import '../../providers/auth_provider.dart';
import '../../models/room.dart';

/// Admin screen to create, edit, hide/show, and delete meeting rooms.
class RoomManagementScreen extends StatefulWidget {
  const RoomManagementScreen({super.key});

  @override
  State<RoomManagementScreen> createState() => _RoomManagementScreenState();
}

class _RoomManagementScreenState extends State<RoomManagementScreen> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String _filterBuilding = 'all';
  bool _showInactive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AdminProvider>().loadRooms();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Room> _getFilteredRooms(List<Room> rooms) {
    var filtered = rooms;

    // Filter by active status
    if (!_showInactive) {
      filtered = filtered.where((r) => r.isActive).toList();
    }

    // Filter by search query
    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      filtered = filtered.where((room) {
        return room.name.toLowerCase().contains(query) ||
            room.building.toLowerCase().contains(query) ||
            room.floor.toLowerCase().contains(query);
      }).toList();
    }

    // Filter by building
    if (_filterBuilding != 'all') {
      filtered = filtered.where((r) => r.building == _filterBuilding).toList();
    }

    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Room Management'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => context.read<AdminProvider>().loadRooms(),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Consumer<AdminProvider>(
        builder: (context, adminProvider, _) {
          if (adminProvider.isLoading && adminProvider.managedRooms.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          final filteredRooms = _getFilteredRooms(adminProvider.managedRooms);
          final buildings =
              adminProvider.managedRooms.map((r) => r.building).toSet().toList()
                ..sort();

          return Column(
            children: [
              // Search and Filter Bar
              _buildSearchAndFilterBar(buildings),
              // Room List
              Expanded(
                child: filteredRooms.isEmpty
                    ? _buildEmptyState()
                    : RefreshIndicator(
                        onRefresh: () => adminProvider.loadRooms(),
                        child: ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: filteredRooms.length,
                          itemBuilder: (context, index) {
                            return _buildRoomCard(
                              filteredRooms[index],
                              adminProvider,
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddEditRoomDialog(null),
        icon: const Icon(Icons.add),
        label: const Text('Add Room'),
      ),
    );
  }

  Widget _buildSearchAndFilterBar(List<String> buildings) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isSmallScreen = screenWidth < 400;

    return Container(
      padding: EdgeInsets.all(isSmallScreen ? 12 : 16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          isSmallScreen
              ? Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'Search rooms...',
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      style: const TextStyle(fontSize: 14),
                      onChanged: (value) =>
                          setState(() => _searchQuery = value),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).dividerColor,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _filterBuilding,
                            isExpanded: true,
                            isDense: true,
                            style: TextStyle(
                              fontSize: 14,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: 'all',
                                child: Text('All Buildings'),
                              ),
                              ...buildings.map(
                                (b) =>
                                    DropdownMenuItem(value: b, child: Text(b)),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _filterBuilding = value!),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: 'Search rooms...',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onChanged: (value) =>
                            setState(() => _searchQuery = value),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).dividerColor,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _filterBuilding,
                          items: [
                            const DropdownMenuItem(
                              value: 'all',
                              child: Text('All Buildings'),
                            ),
                            ...buildings.map(
                              (b) => DropdownMenuItem(value: b, child: Text(b)),
                            ),
                          ],
                          onChanged: (value) =>
                              setState(() => _filterBuilding = value!),
                        ),
                      ),
                    ),
                  ],
                ),
          SizedBox(height: isSmallScreen ? 10 : 12),
          Row(
            children: [
              FilterChip(
                label: const Text('Show Inactive'),
                selected: _showInactive,
                onSelected: (value) => setState(() => _showInactive = value),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.meeting_room_outlined,
            size: 64,
            color: Theme.of(context).disabledColor,
          ),
          const SizedBox(height: 16),
          Text(
            'No rooms found',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => _showAddEditRoomDialog(null),
            icon: const Icon(Icons.add),
            label: const Text('Add a room'),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomCard(Room room, AdminProvider adminProvider) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Room Icon
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(
                      alpha: isDark ? 0.25 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.meeting_room,
                    color: colorScheme.primary,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                // Room Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              room.name,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          _buildStatusBadge(room.isActive),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        room.fullLocation,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Room Details
            Row(
              children: [
                _buildDetailChip(Icons.people, '${room.capacity} seats'),
                const SizedBox(width: 8),
                if (room.amenities.isNotEmpty)
                  Expanded(
                    child: Text(
                      room.amenities.take(3).join(', ') +
                          (room.amenities.length > 3
                              ? ' +${room.amenities.length - 3}'
                              : ''),
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
            if (room.description != null && room.description!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                room.description!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.7),
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const Divider(height: 24),
            // Action Buttons
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showAddEditRoomDialog(room),
                  icon: const Icon(Icons.edit, size: 18),
                  label: const Text('Edit'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ),
                room.isActive
                    ? OutlinedButton.icon(
                        onPressed: () =>
                            _showToggleStatusDialog(room, adminProvider),
                        icon: const Icon(Icons.visibility_off, size: 18),
                        label: const Text('Hide'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colorScheme.error,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                      )
                    : ElevatedButton.icon(
                        onPressed: () =>
                            _showToggleStatusDialog(room, adminProvider),
                        icon: const Icon(Icons.visibility, size: 18),
                        label: const Text('Show'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colorScheme.tertiary,
                          foregroundColor: colorScheme.onTertiary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                      ),
                IconButton(
                  onPressed: () => _showDeleteDialog(room, adminProvider),
                  icon: Icon(Icons.delete_outline, color: colorScheme.error),
                  tooltip: 'Delete Room',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge(bool isActive) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = isActive ? colorScheme.tertiary : colorScheme.error;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.25 : 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isActive ? Icons.check_circle : Icons.cancel,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            isActive ? 'Active' : 'Inactive',
            style: TextStyle(
              fontSize: 12,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14),
          const SizedBox(width: 4),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  void _showAddEditRoomDialog(Room? room) {
    final isEditing = room != null;
    final editingRoom = room; // Capture for null-safety in closure
    final nameController = TextEditingController(text: room?.name ?? '');
    final buildingController = TextEditingController(
      text: room?.building ?? '',
    );
    final floorController = TextEditingController(text: room?.floor ?? '');
    final capacityController = TextEditingController(
      text: room?.capacity.toString() ?? '',
    );
    final descriptionController = TextEditingController(
      text: room?.description ?? '',
    );

    List<String> selectedAmenities = List.from(room?.amenities ?? []);

    final availableAmenities = [
      'Projector',
      'Whiteboard',
      'Video Conferencing',
      'AC',
      'WiFi',
      'Power Outlets',
      'TV Screen',
      'Audio System',
      'Webcam',
      'Phone',
    ];

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isEditing ? 'Edit Room' : 'Add New Room'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Room Name *',
                      hintText: 'e.g., Conference Room A',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: buildingController,
                          decoration: const InputDecoration(
                            labelText: 'Building *',
                            hintText: 'e.g., Main Block',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: floorController,
                          decoration: const InputDecoration(
                            labelText: 'Floor *',
                            hintText: 'e.g., 2',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: capacityController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Capacity *',
                      hintText: 'Number of seats',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: descriptionController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      hintText: 'Optional description',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Amenities',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: availableAmenities.map((amenity) {
                      final isSelected = selectedAmenities.contains(amenity);
                      return FilterChip(
                        label: Text(amenity),
                        selected: isSelected,
                        onSelected: (selected) {
                          setDialogState(() {
                            if (selected) {
                              selectedAmenities.add(amenity);
                            } else {
                              selectedAmenities.remove(amenity);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                // Validate
                if (nameController.text.trim().isEmpty ||
                    buildingController.text.trim().isEmpty ||
                    floorController.text.trim().isEmpty ||
                    capacityController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Please fill in all required fields'),
                      backgroundColor: Colors.red,
                      duration: Duration(seconds: 4),
                    ),
                  );
                  return;
                }

                final capacity = int.tryParse(capacityController.text.trim());
                if (capacity == null || capacity <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Please enter a valid capacity'),
                      backgroundColor: Colors.red,
                      duration: Duration(seconds: 4),
                    ),
                  );
                  return;
                }

                Navigator.pop(context);

                final adminProvider = this.context.read<AdminProvider>();
                final currentUser = this.context.read<AuthProvider>().appUser;

                if (currentUser == null) return;

                bool success;
                if (isEditing && editingRoom != null) {
                  final updatedRoom = Room(
                    id: editingRoom.id,
                    name: nameController.text.trim(),
                    building: buildingController.text.trim(),
                    floor: floorController.text.trim(),
                    capacity: capacity,
                    amenities: selectedAmenities,
                    description: descriptionController.text.trim().isEmpty
                        ? null
                        : descriptionController.text.trim(),
                    isActive: editingRoom.isActive,
                  );
                  success = await adminProvider.updateRoom(updatedRoom);
                } else {
                  final newRoom = Room(
                    id: '', // Will be assigned by backend
                    name: nameController.text.trim(),
                    building: buildingController.text.trim(),
                    floor: floorController.text.trim(),
                    capacity: capacity,
                    amenities: selectedAmenities,
                    description: descriptionController.text.trim().isEmpty
                        ? null
                        : descriptionController.text.trim(),
                    isActive: true,
                  );
                  success = await adminProvider.addRoom(newRoom);
                }

                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        success
                            ? (isEditing
                                  ? 'Room updated successfully'
                                  : 'Room added successfully')
                            : (adminProvider.error ?? 'Operation failed'),
                      ),
                      backgroundColor: success ? Colors.green : Colors.red,
                      duration: const Duration(seconds: 4),
                    ),
                  );
                }
              },
              child: Text(isEditing ? 'Update' : 'Add'),
            ),
          ],
        ),
      ),
    );
  }

  void _showToggleStatusDialog(Room room, AdminProvider adminProvider) {
    final newStatus = !room.isActive;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(newStatus ? 'Activate Room?' : 'Deactivate Room?'),
        content: Text(
          newStatus
              ? 'This will make "${room.name}" available for booking again.'
              : 'This will hide "${room.name}" from users and prevent new bookings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              final currentUser = this.context.read<AuthProvider>().appUser;
              if (currentUser == null) return;

              final success = await adminProvider.toggleRoomStatus(
                room.id,
                newStatus,
              );

              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      success
                          ? 'Room ${newStatus ? 'activated' : 'deactivated'} successfully'
                          : (adminProvider.error ?? 'Operation failed'),
                    ),
                    backgroundColor: success ? Colors.green : Colors.red,
                    duration: const Duration(seconds: 4),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: newStatus
                  ? Theme.of(context).colorScheme.tertiary
                  : Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            child: Text(newStatus ? 'Activate' : 'Deactivate'),
          ),
        ],
      ),
    );
  }

  void _showDeleteDialog(Room room, AdminProvider adminProvider) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Room?'),
        content: Text(
          'Are you sure you want to permanently delete "${room.name}"? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              final currentUser = this.context.read<AuthProvider>().appUser;
              if (currentUser == null) return;

              final success = await adminProvider.deleteRoom(room.id);

              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      success
                          ? 'Room deleted successfully'
                          : (adminProvider.error ?? 'Failed to delete room'),
                    ),
                    backgroundColor: success ? Colors.green : Colors.red,
                    duration: const Duration(seconds: 4),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
