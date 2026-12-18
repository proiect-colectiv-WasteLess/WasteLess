import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'auth_session.dart';

/// Thin HTTP client for the backend authentication endpoints.
///
/// The base URL defaults to the local backend (loopback on desktop/web and
/// `10.0.2.2` on the Android emulator). Override it at build time with:
/// `flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8080`.
class AuthApi {
  AuthApi({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const String _configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );

  static const Duration _timeout = Duration(seconds: 12);

  final http.Client _client;
  final bool _ownsClient;

  /// Releases the socket pool when this instance created its own client.
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  static String get baseUrl {
    if (_configuredBaseUrl.isNotEmpty) {
      return _configuredBaseUrl.replaceFirst(RegExp(r'/+$'), '');
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  /// `POST /api/v1/auth/login`
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final Map<String, dynamic> body = await _post(
      '/api/v1/auth/login',
      <String, Object?>{'email': email.trim(), 'password': password},
    );
    return AuthSession.fromJson(body);
  }

  /// `POST /api/v1/auth/refresh` — rotates the refresh token and returns a
  /// fresh session. The old refresh token stops working.
  Future<AuthSession> refresh(String refreshToken) async {
    final Map<String, dynamic> body = await _post(
      '/api/v1/auth/refresh',
      <String, Object?>{'refreshToken': refreshToken},
    );
    return AuthSession.fromJson(body);
  }

  /// `POST /api/v1/auth/logout` — revokes this device's refresh token.
  Future<void> logout(String refreshToken) async {
    await _post('/api/v1/auth/logout', <String, Object?>{
      'refreshToken': refreshToken,
    }, allowEmpty: true);
  }

  /// `POST /api/v1/auth/register` — returns the new public account.
  ///
  /// Registration deliberately does not create a session, so callers should
  /// [login] afterwards.
  Future<AuthUser> register({
    required String role,
    required String email,
    required String password,
    required String firstName,
    required String lastName,
    String? phone,
    String? businessName,
  }) async {
    final Map<String, Object?> payload = <String, Object?>{
      'role': role,
      'email': email.trim(),
      'password': password,
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (businessName != null && businessName.trim().isNotEmpty)
        'businessName': businessName.trim(),
    };
    final Map<String, dynamic> body = await _post(
      '/api/v1/auth/register',
      payload,
    );
    return AuthUser.fromJson(body);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, Object?> payload, {
    bool allowEmpty = false,
  }) async {
    http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: const <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const AuthException('The server took too long to respond.');
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Could not reach the WasteLess server. Is the backend running?',
      );
    }

    final String text = utf8.decode(response.bodyBytes, allowMalformed: true);
    Object? decoded;
    if (text.isNotEmpty) {
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        decoded = null;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (allowEmpty && decoded == null) {
        return const <String, dynamic>{};
      }
      throw const AuthException('The server returned an unexpected response.');
    }

    throw AuthException(_problemMessage(decoded, response.statusCode));
  }

  String _problemMessage(Object? body, int statusCode) {
    if (body is Map<String, dynamic>) {
      final Object? fieldErrors = body['fieldErrors'];
      if (fieldErrors is List && fieldErrors.isNotEmpty) {
        final Object? first = fieldErrors.first;
        if (first is Map && first['message'] is String) {
          return first['message'] as String;
        }
      }
      for (final String key in <String>['detail', 'message', 'title']) {
        final Object? value = body[key];
        if (value is String && value.trim().isNotEmpty) {
          return value;
        }
      }
    }
    return 'Authentication failed (HTTP $statusCode).';
  }
}
