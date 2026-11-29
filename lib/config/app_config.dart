import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Centralized runtime and compile-time configuration for the Flutter client.
///
/// Values resolve in priority order:
/// 1. `--dart-define` compile-time environment flags
/// 2. Optional `.env` / `.env.example` asset loaded via `flutter_dotenv`
/// 3. Neutral open-source defaults (no hardcoded organization or LAN IPs)
class AppConfig {
  static const String _dartDefineAppName = String.fromEnvironment('APP_NAME');
  static const String _dartDefineOrganizationName = String.fromEnvironment(
    'ORGANIZATION_NAME',
  );
  static const String _dartDefineApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );
  static const String _dartDefineApiTimeoutSeconds = String.fromEnvironment(
    'API_TIMEOUT_SECONDS',
  );
  static const String _dartDefineFirebaseEnabled = String.fromEnvironment(
    'FIREBASE_ENABLED',
  );
  static const String _dartDefineEnableDebugLogs = String.fromEnvironment(
    'ENABLE_DEBUG_LOGS',
  );
  static const String _dartDefineMsClientId = String.fromEnvironment(
    'MICROSOFT_CLIENT_ID',
  );
  static const String _dartDefineMsTenant = String.fromEnvironment(
    'MICROSOFT_TENANT',
  );
  static const String _dartDefineMsRedirectUri = String.fromEnvironment(
    'MICROSOFT_REDIRECT_URI',
  );

  /// Load `.env` if bundled, falling back silently to `.env.example` or defaults.
  static Future<void> loadEnvironment() async {
    try {
      await dotenv.load(fileName: '.env');
    } catch (_) {
      try {
        await dotenv.load(fileName: '.env.example');
      } catch (_) {
        // Safe to run purely from --dart-define values or runtime SetupScreen config.
      }
    }
  }

  static String _readSetting(
    String envKey,
    String dartDefineValue, [
    String fallback = '',
  ]) {
    if (dartDefineValue.trim().isNotEmpty) {
      return dartDefineValue.trim();
    }
    try {
      final value = dotenv.env[envKey];
      if (value != null && value.trim().isNotEmpty) {
        return value.trim();
      }
    } catch (_) {
      // dotenv is not initialized; fall through to neutral default.
    }
    return fallback;
  }

  static String get appName =>
      _readSetting('APP_NAME', _dartDefineAppName, 'Meeting Scheduler');

  static String get organizationName => _readSetting(
    'ORGANIZATION_NAME',
    _dartDefineOrganizationName,
    'Your Organization',
  );

  static String get defaultServerOrigin {
    final configured = _readSetting('API_BASE_URL', _dartDefineApiBaseUrl);
    if (configured.isNotEmpty) {
      return configured.replaceAll(RegExp(r'/+$'), '');
    }
    if (kIsWeb) {
      return 'http://localhost:3000';
    }
    if (Platform.isAndroid) {
      // Android emulator maps 10.0.2.2 to the host loopback interface.
      return 'http://10.0.2.2:3000';
    }
    return 'http://localhost:3000';
  }

  static int get apiTimeoutSeconds {
    final raw = _readSetting(
      'API_TIMEOUT_SECONDS',
      _dartDefineApiTimeoutSeconds,
      '30',
    );
    final parsed = int.tryParse(raw);
    return (parsed != null && parsed > 0) ? parsed : 30;
  }

  static bool get firebaseEnabled {
    final raw = _readSetting(
      'FIREBASE_ENABLED',
      _dartDefineFirebaseEnabled,
      'false',
    );
    return raw.toLowerCase() == 'true';
  }

  static bool get enableDebugLogs {
    final raw = _readSetting(
      'ENABLE_DEBUG_LOGS',
      _dartDefineEnableDebugLogs,
      kDebugMode ? 'true' : 'false',
    );
    return raw.toLowerCase() == 'true';
  }

  static String get microsoftClientId =>
      _readSetting('MICROSOFT_CLIENT_ID', _dartDefineMsClientId, '');

  static String get microsoftTenant =>
      _readSetting('MICROSOFT_TENANT', _dartDefineMsTenant, 'common');

  static String get microsoftRedirectUri => _readSetting(
    'MICROSOFT_REDIRECT_URI',
    _dartDefineMsRedirectUri,
    'msauth.com.example.meeting_scheduler://auth',
  );
}
