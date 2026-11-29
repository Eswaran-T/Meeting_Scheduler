import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

/// Tracks device network connectivity state and notifies listeners on transitions.
class ConnectivityProvider extends ChangeNotifier {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  bool _isOnline = true;
  bool _isDisposed = false;

  /// Whether the device currently has an active network interface.
  bool get isOnline => _isOnline;

  /// Creates a [ConnectivityProvider] and begins monitoring connectivity changes.
  ConnectivityProvider() {
    _init();
  }

  Future<void> _init() async {
    try {
      final results = await _connectivity.checkConnectivity();
      if (_isDisposed) return;
      _updateConnectionStatus(results);

      _subscription = _connectivity.onConnectivityChanged.listen((results) {
        if (!_isDisposed) {
          _updateConnectionStatus(results);
        }
      });
    } catch (_) {
      // Fall back to assuming online if connectivity platform channels are unavailable.
    }
  }

  void _updateConnectionStatus(List<ConnectivityResult> results) {
    final wasOnline = _isOnline;
    _isOnline =
        results.isNotEmpty && !results.contains(ConnectivityResult.none);

    if (wasOnline != _isOnline) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
