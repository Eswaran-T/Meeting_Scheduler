import 'package:flutter/material.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import 'api_service.dart';

/// Singleton Socket.IO client handling real-time meeting, room, notification,
/// session-revocation, and durable replay synchronization events.
class WebSocketService {
  static final WebSocketService _instance = WebSocketService._internal();
  factory WebSocketService() => _instance;
  WebSocketService._internal();

  io.Socket? _socket;
  bool _isConnected = false;
  bool _replayInProgress = false;
  int _lastReceivedEventId = 0;
  String? _activeUserId;
  static const String _legacyLastSyncEventIdKey = 'last_sync_event_id';
  static const String _lastSyncEventIdKeyPrefix = 'last_sync_event_id:';

  // Callbacks for different events
  final Map<String, List<Function(dynamic)>> _listeners = {};

  bool get isConnected => _isConnected;

  /// Initialize and connect to WebSocket server
  Future<void> connect({String? authToken}) async {
    if (_socket != null && _isConnected) {
      debugPrint('⚠️ WebSocket already connected');
      return;
    }

    try {
      await _loadLastReceivedEventId();

      final token = authToken ?? ApiService().token;
      if (token == null || token.isEmpty) {
        debugPrint('⚠️ WebSocket token unavailable, skipping connect');
        return;
      }

      // Extract base URL without /api for WebSocket connection
      final baseUrl = ApiConfig.baseUrl.replaceAll('/api', '');

      debugPrint('🔌 Connecting to WebSocket: $baseUrl');

      // Ensure stale socket references do not keep old auth.
      _socket?.dispose();

      _socket = io.io(
        baseUrl,
        io.OptionBuilder()
            .setTransports(['websocket'])
            .disableAutoConnect()
            .enableReconnection()
            .setAuth({'token': token})
            .build(),
      );

      _socket!.onConnect((_) {
        _isConnected = true;
        debugPrint('✅ WebSocket connected');
      });

      _socket!.onDisconnect((_) {
        _isConnected = false;
        debugPrint('❌ WebSocket disconnected');
      });

      _socket!.onError((error) {
        debugPrint('❌ WebSocket error: $error');
      });

      _socket!.onConnectError((error) {
        debugPrint('❌ WebSocket connection error: $error');
      });

      _socket!.on('sync:connected', (data) {
        _handleSyncConnected(data);
      });

      _socket!.on('sync:event', (data) {
        _handleSyncEvent(data);
      });

      _socket!.on('sync:replay:done', (data) {
        _handleReplayDone(data);
      });

      _socket!.on('session:revoked', (data) {
        debugPrint('🚫 Session revoked by server: $data');
        _notifyListeners('session:revoked', data);
      });

      // Register event listeners
      _registerEventListeners();

      // Connect
      _socket!.connect();
    } catch (e) {
      debugPrint('❌ Failed to initialize WebSocket: $e');
    }
  }

  Future<void> _loadLastReceivedEventId() async {
    final prefs = await SharedPreferences.getInstance();
    _lastReceivedEventId = prefs.getInt(_legacyLastSyncEventIdKey) ?? 0;
  }

  Future<void> _saveLastReceivedEventId(int eventId) async {
    final prefs = await SharedPreferences.getInstance();
    if (_activeUserId != null && _activeUserId!.isNotEmpty) {
      await prefs.setInt('$_lastSyncEventIdKeyPrefix$_activeUserId', eventId);
    }
    // Keep legacy key in sync for backward compatibility/migrations.
    await prefs.setInt(_legacyLastSyncEventIdKey, eventId);
  }

  Future<int> _readUserScopedEventId(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('$_lastSyncEventIdKeyPrefix$userId') ?? 0;
  }

  Future<void> _handleSyncConnected(dynamic data) async {
    debugPrint('🔁 Sync session established: $data');

    if (data is! Map) {
      return;
    }

    final userId = '${data['userId'] ?? ''}'.trim();
    if (userId.isEmpty) {
      return;
    }

    final serverAck = int.tryParse('${data['lastAckedEventId'] ?? 0}') ?? 0;
    final scopedStored = await _readUserScopedEventId(userId);
    final baseline = [
      _lastReceivedEventId,
      scopedStored,
      serverAck,
    ].reduce((a, b) => a > b ? a : b);

    _activeUserId = userId;
    _lastReceivedEventId = baseline;
    await _saveLastReceivedEventId(_lastReceivedEventId);

    if (_socket != null && _isConnected && !_replayInProgress) {
      _replayInProgress = true;
      _socket!.emit('sync:replay', {'afterEventId': _lastReceivedEventId});
    }
  }

  void _handleReplayDone(dynamic data) {
    debugPrint('✅ Sync replay completed: $data');

    if (data is! Map) {
      _replayInProgress = false;
      return;
    }

    final hasMore = data['hasMore'] == true;
    final lastEventId = int.tryParse('${data['lastEventId'] ?? 0}') ?? 0;

    if (hasMore && _socket != null && _isConnected) {
      final nextAfter = lastEventId > _lastReceivedEventId
          ? lastEventId
          : _lastReceivedEventId;
      _socket!.emit('sync:replay', {'afterEventId': nextAfter});
      return;
    }

    _replayInProgress = false;
  }

  void _handleSyncEvent(dynamic data) {
    if (data is! Map) {
      return;
    }

    final dynamic eventNameRaw = data['eventName'];
    final dynamic eventTypeRaw = data['eventType'];
    final dynamic payload = data['payload'];
    final int eventId = int.tryParse('${data['eventId']}') ?? 0;
    String? eventName = eventNameRaw?.toString();

    // Fallback resolution from typed contracts if eventName is not present.
    if ((eventName == null || eventName.isEmpty) && eventTypeRaw != null) {
      final eventType = eventTypeRaw.toString();
      switch (eventType) {
        case 'meeting.lifecycle.created':
          eventName = 'meeting:created';
          break;
        case 'meeting.lifecycle.updated':
          eventName = 'meeting:updated';
          break;
        case 'meeting.lifecycle.deleted':
          eventName = 'meeting:deleted';
          break;
        case 'room.lifecycle.created':
          eventName = 'room:created';
          break;
        case 'room.lifecycle.updated':
          eventName = 'room:updated';
          break;
        case 'room.lifecycle.deleted':
          eventName = 'room:deleted';
          break;
        case 'notification.push.event':
          eventName = 'notification:event';
          break;
        default:
          break;
      }
    }

    if (eventId > 0 && eventId <= _lastReceivedEventId) {
      // Idempotent ack for already-processed events.
      _socket?.emit('sync:ack', {'eventId': eventId});
      return;
    }

    bool processedOk = true;
    if (eventName != null && eventName.isNotEmpty) {
      processedOk = _notifyListeners(eventName, payload);
    }

    // Ack only after listener processing to reduce acknowledged-but-dropped risk.
    if (eventId > 0 && processedOk) {
      _lastReceivedEventId = eventId;
      _saveLastReceivedEventId(eventId);
      _socket?.emit('sync:ack', {'eventId': eventId});
    } else if (eventId > 0 && !processedOk) {
      debugPrint(
        '⚠️ Sync event processing failed; event not acked: $eventId ($eventName)',
      );
    }
  }

  /// Register listeners for all events
  void _registerEventListeners() {
    if (_socket == null) return;

    // Meeting events
    _socket!.on('meeting:created', (data) {
      _notifyListeners('meeting:created', data);
    });

    _socket!.on('meeting:updated', (data) {
      _notifyListeners('meeting:updated', data);
    });

    _socket!.on('meeting:deleted', (data) {
      _notifyListeners('meeting:deleted', data);
    });

    // Room events
    _socket!.on('room:created', (data) {
      _notifyListeners('room:created', data);
    });

    _socket!.on('room:updated', (data) {
      _notifyListeners('room:updated', data);
    });

    _socket!.on('room:deleted', (data) {
      _notifyListeners('room:deleted', data);
    });
  }

  /// Subscribe to an event
  void on(String event, Function(dynamic) callback) {
    if (!_listeners.containsKey(event)) {
      _listeners[event] = [];
    }
    _listeners[event]!.add(callback);
  }

  /// Unsubscribe from an event
  void off(String event, [Function(dynamic)? callback]) {
    if (callback != null) {
      _listeners[event]?.remove(callback);
    } else {
      _listeners.remove(event);
    }
  }

  /// Notify all listeners for an event
  bool _notifyListeners(String event, dynamic data) {
    var success = true;
    if (_listeners.containsKey(event)) {
      for (var callback in _listeners[event]!) {
        try {
          callback(data);
        } catch (e) {
          success = false;
          debugPrint('❌ Error in WebSocket listener for $event: $e');
        }
      }
    }
    return success;
  }

  /// Emit an event to the server
  void emit(String event, [dynamic data]) {
    if (_socket != null && _isConnected) {
      _socket!.emit(event, data);
    } else {
      debugPrint('⚠️ Cannot emit $event: WebSocket not connected');
    }
  }

  /// Disconnect from WebSocket
  void disconnect() {
    if (_socket != null) {
      _socket!.disconnect();
      _socket!.dispose();
      _socket = null;
      _isConnected = false;
      _replayInProgress = false;
      _activeUserId = null;
      _listeners.clear();
      debugPrint('👋 WebSocket disconnected');
    }
  }

  /// Reconnect to WebSocket
  Future<void> reconnect() async {
    disconnect();
    await connect();
  }
}
