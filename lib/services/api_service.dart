import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';

/// Singleton REST API client that attaches bearer authentication headers,
/// enforces request timeouts, and decodes JSON/text backend responses.
class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  String? _token;
  http.Client? _clientOverride;

  /// Overrides the underlying [http.Client] for offline unit tests.
  @visibleForTesting
  void setHttpClient(http.Client? client) {
    _clientOverride = client;
  }

  Future<http.Response> _sendRequest(
    Future<http.Response> Function(http.Client client) sender,
  ) async {
    final override = _clientOverride;
    if (override != null) {
      return sender(override).timeout(ApiConfig.timeout);
    }
    final client = http.Client();
    try {
      return await sender(client).timeout(ApiConfig.timeout);
    } finally {
      client.close();
    }
  }

  // Initialize token from storage
  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('auth_token');
  }

  // Set authentication token
  Future<void> setToken(String token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', token);
  }

  // Clear authentication token
  Future<void> clearToken() async {
    _token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
  }

  // Get authentication token
  String? get token => _token;

  // Get headers with authentication
  Map<String, String> get _headers {
    final headers = {'Content-Type': 'application/json'};

    if (_token != null) {
      headers['Authorization'] = 'Bearer $_token';
    }

    return headers;
  }

  // GET request
  Future<dynamic> get(
    String endpoint, {
    Map<String, String>? queryParams,
  }) async {
    try {
      var uri = Uri.parse('${ApiConfig.baseUrl}$endpoint');

      if (queryParams != null && queryParams.isNotEmpty) {
        uri = uri.replace(queryParameters: queryParams);
      }

      final response = await _sendRequest(
        (client) => client.get(uri, headers: _headers),
      );

      return _handleResponse(response);
    } catch (e) {
      throw _handleError(e);
    }
  }

  // GET request for raw text/CSV (doesn't parse as JSON)
  Future<String> getRaw(
    String endpoint, {
    Map<String, String>? queryParams,
  }) async {
    try {
      var uri = Uri.parse('${ApiConfig.baseUrl}$endpoint');

      if (queryParams != null && queryParams.isNotEmpty) {
        uri = uri.replace(queryParameters: queryParams);
      }

      final response = await _sendRequest(
        (client) => client.get(uri, headers: _headers),
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.body;
      } else {
        throw ApiException(
          statusCode: response.statusCode,
          message: 'Request failed with status ${response.statusCode}',
        );
      }
    } catch (e) {
      throw _handleError(e);
    }
  }

  // POST request
  Future<dynamic> post(String endpoint, {Map<String, dynamic>? body}) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}$endpoint');

      final response = await _sendRequest(
        (client) => client.post(
          uri,
          headers: _headers,
          body: body != null ? jsonEncode(body) : null,
        ),
      );

      return _handleResponse(response);
    } catch (e) {
      throw _handleError(e);
    }
  }

  // PUT request
  Future<dynamic> put(String endpoint, {Map<String, dynamic>? body}) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}$endpoint');

      final response = await _sendRequest(
        (client) => client.put(
          uri,
          headers: _headers,
          body: body != null ? jsonEncode(body) : null,
        ),
      );

      return _handleResponse(response);
    } catch (e) {
      throw _handleError(e);
    }
  }

  // PATCH request
  Future<dynamic> patch(String endpoint, {Map<String, dynamic>? body}) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}$endpoint');

      final response = await _sendRequest(
        (client) => client.patch(
          uri,
          headers: _headers,
          body: body != null ? jsonEncode(body) : null,
        ),
      );

      return _handleResponse(response);
    } catch (e) {
      throw _handleError(e);
    }
  }

  // DELETE request
  Future<dynamic> delete(String endpoint) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}$endpoint');

      final response = await _sendRequest(
        (client) => client.delete(uri, headers: _headers),
      );

      return _handleResponse(response);
    } catch (e) {
      throw _handleError(e);
    }
  }

  // Handle HTTP response
  dynamic _handleResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) {
        return null;
      }
      return jsonDecode(response.body);
    } else {
      // Try to parse error message from response
      String errorMessage = 'Request failed with status ${response.statusCode}';

      try {
        final errorBody = jsonDecode(response.body);
        if (errorBody['error'] != null) {
          errorMessage = errorBody['error'];
          if (errorBody['message'] != null) {
            errorMessage += ': ${errorBody['message']}';
          }
        }
      } catch (e) {
        // If parsing fails, use default error message
      }

      throw ApiException(
        statusCode: response.statusCode,
        message: errorMessage,
      );
    }
  }

  // Handle errors
  Exception _handleError(dynamic error) {
    if (error is ApiException) {
      return error;
    }

    if (error.toString().contains('TimeoutException')) {
      return ApiException(
        statusCode: 408,
        message: 'Request timeout. Please check your connection.',
      );
    }

    if (error.toString().contains('SocketException')) {
      return ApiException(
        statusCode: 0,
        message: 'No internet connection. Please check your network.',
      );
    }

    return ApiException(
      statusCode: 0,
      message: 'An unexpected error occurred: ${error.toString()}',
    );
  }
}

// Search users by email or name
Future<List<Map<String, dynamic>>> searchUsers(String query) async {
  try {
    final response = await ApiService().get(
      '/auth/users/search',
      queryParams: {'q': query},
    );

    if (response is List) {
      return List<Map<String, dynamic>>.from(
        response.map((item) => Map<String, dynamic>.from(item as Map)),
      );
    }

    return [];
  } catch (e) {
    return [];
  }
}

// Custom API Exception class
class ApiException implements Exception {
  final int statusCode;
  final String message;

  ApiException({required this.statusCode, required this.message});

  @override
  String toString() => message;

  bool get isUnauthorized => statusCode == 401 || statusCode == 403;
  bool get isNotFound => statusCode == 404;
  bool get isServerError => statusCode >= 500;
  bool get isNetworkError => statusCode == 0;
}
