import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/room.dart';
import '../services/api_service.dart';
import '../config/api_config.dart';
import '../services/websocket_service.dart';

/// Manages meeting room listings, offline caching, availability lookups, and
/// real-time room updates over WebSockets.
class RoomProvider extends ChangeNotifier {
  final ApiService _apiService = ApiService();
  final WebSocketService _wsService = WebSocketService();

  List<Room> _rooms = [];
  bool _isLoading = false;
  String? _error;
  bool _listenersSetup =
      false; // Track if WebSocket listeners are already setup

  RoomProvider() {
    _init();
  }

  /// Initialize by loading cached rooms
  Future<void> _init() async {
    await _loadCachedRooms();

    // Setup WebSocket listeners only once
    if (!_listenersSetup) {
      _setupWebSocketListeners();
      _listenersSetup = true;
    }

    notifyListeners();
  }

  List<Room> get rooms => _rooms;
  bool get isLoading => _isLoading;
  String? get error => _error;

  List<Room> get activeRooms => _rooms.where((r) => r.isActive).toList();

  /// Unique, sorted list of building names across active rooms.
  List<String> get buildings => getAllBuildings();

  /// Unique, sorted list of amenities across active rooms.
  List<String> get allAmenities => getAllAmenities();

  Room? getRoomById(String roomId) {
    try {
      return _rooms.firstWhere((r) => r.id == roomId);
    } catch (e) {
      return null;
    }
  }

  Future<void> loadRooms() async {
    try {
      _isLoading = true;
      notifyListeners();

      final response = await _apiService.get(ApiConfig.rooms);
      _rooms = (response as List).map((json) => Room.fromJson(json)).toList();

      // Sort by building and name
      _rooms.sort((a, b) {
        final buildingCompare = a.building.compareTo(b.building);
        if (buildingCompare != 0) return buildingCompare;
        return a.name.compareTo(b.name);
      });

      await _cacheRooms();
      _error = null;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error loading rooms: $e');
      // Load from cache on error
      await _loadCachedRooms();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _cacheRooms() async {
    final prefs = await SharedPreferences.getInstance();
    final roomsJson = _rooms.map((r) => r.toJson()).toList();
    await prefs.setString('cached_rooms', jsonEncode(roomsJson));
  }

  Future<void> _loadCachedRooms() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('cached_rooms');
    if (cached != null) {
      final List<dynamic> decoded = jsonDecode(cached);
      _rooms = decoded.map((json) => Room.fromJson(json)).toList();
    }
  }

  Future<Room> createRoom({
    required String name,
    required String building,
    required String floor,
    required int capacity,
    required List<String> amenities,
    String? description,
    String? imageUrl,
  }) async {
    try {
      final roomData = {
        'name': name,
        'building': building,
        'floor': floor,
        'capacity': capacity,
        'amenities': amenities,
        'description': description,
        'imageUrl': imageUrl,
      };

      final response = await _apiService.post(ApiConfig.rooms, body: roomData);

      final newRoom = Room.fromJson(response);
      _rooms.add(newRoom);

      // Sort after adding
      _rooms.sort((a, b) {
        final buildingCompare = a.building.compareTo(b.building);
        if (buildingCompare != 0) return buildingCompare;
        return a.name.compareTo(b.name);
      });

      await _cacheRooms();
      notifyListeners();
      return newRoom;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error creating room: $e');
      rethrow;
    }
  }

  Future<void> updateRoom(
    String roomId, {
    String? name,
    String? building,
    String? floor,
    int? capacity,
    List<String>? amenities,
    String? description,
    String? imageUrl,
  }) async {
    try {
      final updates = <String, dynamic>{};
      if (name != null) updates['name'] = name;
      if (building != null) updates['building'] = building;
      if (floor != null) updates['floor'] = floor;
      if (capacity != null) updates['capacity'] = capacity;
      if (amenities != null) updates['amenities'] = amenities;
      if (description != null) updates['description'] = description;
      if (imageUrl != null) updates['imageUrl'] = imageUrl;

      final response = await _apiService.put(
        ApiConfig.roomById(roomId),
        body: updates,
      );

      final updatedRoom = Room.fromJson(response);
      final index = _rooms.indexWhere((r) => r.id == roomId);
      if (index != -1) {
        _rooms[index] = updatedRoom;
        await _cacheRooms();
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating room: $e');
      rethrow;
    }
  }

  Future<void> toggleRoomStatus(String roomId, bool isActive) async {
    try {
      await _apiService.patch(
        ApiConfig.roomStatus(roomId),
        body: {'isActive': isActive},
      );

      final index = _rooms.indexWhere((r) => r.id == roomId);
      if (index != -1) {
        final room = _rooms[index];
        _rooms[index] = Room(
          id: room.id,
          name: room.name,
          building: room.building,
          floor: room.floor,
          capacity: room.capacity,
          amenities: room.amenities,
          description: room.description,
          isActive: isActive,
          imageUrl: room.imageUrl,
        );
        await _cacheRooms();
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      debugPrint('Error toggling room status: $e');
      rethrow;
    }
  }

  Future<void> deleteRoom(String roomId) async {
    try {
      await _apiService.delete(ApiConfig.roomById(roomId));

      _rooms.removeWhere((r) => r.id == roomId);
      await _cacheRooms();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      debugPrint('Error deleting room: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> checkAvailability(
    String roomId,
    DateTime startTime,
    DateTime endTime,
  ) async {
    try {
      final response = await _apiService.get(
        ApiConfig.roomAvailability(roomId),
        queryParams: {
          'startTime': (startTime.millisecondsSinceEpoch ~/ 1000).toString(),
          'endTime': (endTime.millisecondsSinceEpoch ~/ 1000).toString(),
        },
      );
      return response as Map<String, dynamic>;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error checking availability: $e');
      rethrow;
    }
  }

  List<Room> getRoomsByBuilding(String building) {
    return _rooms.where((r) => r.building == building && r.isActive).toList();
  }

  List<Room> getRoomsByCapacity(int minCapacity) {
    return _rooms
        .where((r) => r.capacity >= minCapacity && r.isActive)
        .toList();
  }

  List<Room> getRoomsByAmenity(String amenity) {
    return _rooms
        .where((r) => r.amenities.contains(amenity) && r.isActive)
        .toList();
  }

  List<String> getAllBuildings() {
    return _rooms
        .where((r) => r.isActive)
        .map((r) => r.building)
        .toSet()
        .toList()
      ..sort();
  }

  List<String> getAllAmenities() {
    final amenities = <String>{};
    for (final room in _rooms.where((r) => r.isActive)) {
      amenities.addAll(room.amenities);
    }
    return amenities.toList()..sort();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Setup WebSocket listeners for real-time room updates
  void _setupWebSocketListeners() {
    // Listen for new room created
    _wsService.on('room:created', (data) {
      try {
        final room = Room.fromJson(data);
        // Add to list if not already present
        if (!_rooms.any((r) => r.id == room.id)) {
          _rooms.add(room);
          _cacheRooms();
          notifyListeners();
        }
      } catch (e) {
        debugPrint('Error handling room:created event: $e');
      }
    });

    // Listen for room updated
    _wsService.on('room:updated', (data) {
      try {
        final updatedRoom = Room.fromJson(data);
        final index = _rooms.indexWhere((r) => r.id == updatedRoom.id);
        if (index != -1) {
          _rooms[index] = updatedRoom;
          _cacheRooms();
          notifyListeners();
        }
      } catch (e) {
        debugPrint('Error handling room:updated event: $e');
      }
    });

    // Listen for room deleted
    _wsService.on('room:deleted', (data) {
      try {
        final roomId = data['id'];
        _rooms.removeWhere((r) => r.id == roomId);
        _cacheRooms();
        notifyListeners();
      } catch (e) {
        debugPrint('Error handling room:deleted event: $e');
      }
    });
  }
}
