import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show protected;
import 'package:http/http.dart' as http;

import '../../../../core/auth/auth_api.dart';
import '../../../../core/auth/auth_session.dart';
import '../domain/models/business_dashboard_summary.dart';
import '../domain/models/business_offer.dart';
import '../domain/models/business_order.dart';
import '../domain/models/business_profile.dart';

/// A single page returned by the backend's paginated list endpoints.
class ApiPage<T> {
  const ApiPage({
    required this.items,
    required this.page,
    required this.size,
    required this.totalElements,
    required this.totalPages,
  });

  final List<T> items;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;
}

/// A user-facing business API failure with the backend-provided message.
class BusinessApiException implements Exception {
  const BusinessApiException(
    this.message, {
    this.statusCode,
    this.code,
    this.fieldErrors = const <String, String>{},
  });

  final String message;
  final int? statusCode;
  final String? code;
  final Map<String, String> fieldErrors;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// HTTP client for the owner-facing business endpoints.
///
/// Every request is authenticated with the access token obtained from
/// `/api/v1/auth/login`. Errors are decoded from RFC 9457 `problem+json`
/// responses so the UI can show the backend's message directly.
class BusinessApi {
  BusinessApi({
    required String accessToken,
    this.onUnauthorized,
    http.Client? client,
  }) : _token = accessToken,
       _client = client ?? http.Client(),
       _ownsClient = client == null;

  static const Duration _timeout = Duration(seconds: 15);

  String _token;

  /// Called once when a request is rejected with 401. Returns a fresh access
  /// token to retry with, or `null` when the session cannot be renewed.
  final Future<String?> Function()? onUnauthorized;

  String get accessToken => _token;
  final http.Client _client;
  final bool _ownsClient;

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Future<BusinessProfile> profile() async {
    final Object? body = await send('GET', '/api/v1/businesses/me');
    return BusinessProfile.fromJson(asMap(body));
  }

  Future<BusinessProfile> updateProfile(Map<String, Object?> patch) async {
    final Object? body = await send(
      'PATCH',
      '/api/v1/businesses/me',
      body: patch,
    );
    return BusinessProfile.fromJson(asMap(body));
  }

  Future<BusinessDashboardSummary> dashboard({
    DateTime? from,
    DateTime? to,
  }) async {
    final Object? body = await send(
      'GET',
      '/api/v1/businesses/me/dashboard',
      query: <String, String>{
        if (from != null) 'from': _date(from),
        if (to != null) 'to': _date(to),
      },
    );
    return BusinessDashboardSummary.fromJson(asMap(body));
  }

  Future<ApiPage<BusinessOffer>> offers({
    String status = 'ALL',
    int page = 0,
    int size = 50,
  }) async {
    final Object? body = await send(
      'GET',
      '/api/v1/businesses/me/offers',
      query: <String, String>{
        'status': status,
        'page': '$page',
        'size': '$size',
      },
    );
    final Map<String, dynamic> json = asMap(body);
    final List<dynamic> content =
        json['content'] as List<dynamic>? ?? const <dynamic>[];
    return ApiPage<BusinessOffer>(
      items: content
          .whereType<Map<String, dynamic>>()
          .map(BusinessOffer.fromJson)
          .toList(growable: false),
      page: (json['page'] as num?)?.toInt() ?? page,
      size: (json['size'] as num?)?.toInt() ?? size,
      totalElements: (json['totalElements'] as num?)?.toInt() ?? content.length,
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 1,
    );
  }

  Future<BusinessOffer> createOffer(Map<String, Object?> payload) async {
    final Object? body = await send(
      'POST',
      '/api/v1/businesses/me/offers',
      body: payload,
    );
    return BusinessOffer.fromJson(asMap(body));
  }

  Future<BusinessOffer> patchOffer(
    String id,
    Map<String, Object?> patch,
  ) async {
    final Object? body = await send(
      'PATCH',
      '/api/v1/businesses/me/offers/$id',
      body: patch,
    );
    return BusinessOffer.fromJson(asMap(body));
  }

  Future<BusinessOffer> pauseOffer(String id) async {
    final Object? body = await send(
      'POST',
      '/api/v1/businesses/me/offers/$id/pause',
    );
    return BusinessOffer.fromJson(asMap(body));
  }

  Future<BusinessOffer> resumeOffer(String id) async {
    final Object? body = await send(
      'POST',
      '/api/v1/businesses/me/offers/$id/resume',
    );
    return BusinessOffer.fromJson(asMap(body));
  }

  Future<void> deleteOffer(String id) async {
    await send('DELETE', '/api/v1/businesses/me/offers/$id');
  }

  Future<ApiPage<BusinessOrder>> orders({
    String? status,
    int page = 0,
    int size = 50,
  }) async {
    final Map<String, String> query = <String, String>{
      'page': '$page',
      'size': '$size',
    };
    if (status != null) {
      query['status'] = status;
    }
    final Object? body = await send(
      'GET',
      '/api/v1/businesses/me/orders',
      query: query,
    );
    final Map<String, dynamic> json = asMap(body);
    final List<dynamic> content =
        json['content'] as List<dynamic>? ?? const <dynamic>[];
    return ApiPage<BusinessOrder>(
      items: content
          .whereType<Map<String, dynamic>>()
          .map(BusinessOrder.fromJson)
          .toList(growable: false),
      page: (json['page'] as num?)?.toInt() ?? page,
      size: (json['size'] as num?)?.toInt() ?? size,
      totalElements: (json['totalElements'] as num?)?.toInt() ?? content.length,
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 1,
    );
  }

  Future<BusinessOrder> validatePickup(String id, String code) async {
    final Object? body = await send(
      'POST',
      '/api/v1/businesses/me/orders/$id/validate-pickup',
      body: <String, Object?>{'code': code},
    );
    return BusinessOrder.fromJson(asMap(body));
  }

  Future<List<BusinessLocation>> locations() async {
    final Object? body = await send('GET', '/api/v1/businesses/me/locations');
    if (body is! List) {
      return const <BusinessLocation>[];
    }
    return body
        .whereType<Map<String, dynamic>>()
        .map(BusinessLocation.fromJson)
        .toList(growable: false);
  }

  Future<BusinessLocation> createLocation(Map<String, Object?> payload) async {
    final Object? body = await send(
      'POST',
      '/api/v1/businesses/me/locations',
      body: payload,
    );
    return BusinessLocation.fromJson(asMap(body));
  }

  Future<BusinessLocation> updateLocation(
    String id,
    Map<String, Object?> patch,
  ) async {
    final Object? body = await send(
      'PATCH',
      '/api/v1/businesses/me/locations/$id',
      body: patch,
    );
    return BusinessLocation.fromJson(asMap(body));
  }

  Future<void> deleteLocation(String id) async {
    await send('DELETE', '/api/v1/businesses/me/locations/$id');
  }

  Future<AuthUser> updateAccount(Map<String, Object?> patch) async {
    final Object? body = await send('PATCH', '/api/v1/users/me', body: patch);
    return AuthUser.fromJson(asMap(body));
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await send(
      'POST',
      '/api/v1/users/me/password',
      body: <String, Object?>{
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      },
    );
  }

  Future<void> signOutEverywhere() async {
    await send('POST', '/api/v1/auth/logout-all');
  }

  /// Sends an authenticated JSON request and returns the decoded body.
  ///
  /// Shared with [CustomerApi], which reuses this transport and its
  /// `problem+json` error decoding.
  @protected
  Future<Object?> send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    Map<String, String>? extraHeaders,
  }) async {
    try {
      return await _sendOnce(method, path, body, query, extraHeaders);
    } on BusinessApiException catch (error) {
      final Future<String?> Function()? refresh = onUnauthorized;
      if (!error.isUnauthorized || refresh == null) {
        rethrow;
      }
      final String? token = await refresh();
      if (token == null || token.isEmpty) {
        rethrow;
      }
      _token = token;
      return _sendOnce(method, path, body, query, extraHeaders);
    }
  }

  Future<Object?> _sendOnce(
    String method,
    String path,
    Object? body,
    Map<String, String>? query,
    Map<String, String>? extraHeaders,
  ) async {
    final Uri uri = Uri.parse(
      '${AuthApi.baseUrl}$path',
    ).replace(queryParameters: query);
    final Map<String, String> headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer $_token',
      if (body != null) 'Content-Type': 'application/json',
      ...?extraHeaders,
    };

    final String? encodedBody = body == null ? null : jsonEncode(body);
    final Future<http.Response> pending = switch (method) {
      'GET' => _client.get(uri, headers: headers),
      'POST' => _client.post(uri, headers: headers, body: encodedBody),
      'PUT' => _client.put(uri, headers: headers, body: encodedBody),
      'PATCH' => _client.patch(uri, headers: headers, body: encodedBody),
      'DELETE' => _client.delete(uri, headers: headers),
      _ => throw UnsupportedError('Unsupported HTTP method $method'),
    };

    http.Response response;
    try {
      response = await pending.timeout(_timeout);
    } on TimeoutException {
      throw const BusinessApiException(
        'The server took too long to respond. Please try again.',
      );
    } on BusinessApiException {
      rethrow;
    } catch (_) {
      throw const BusinessApiException(
        'Could not reach the WasteLess server. Check your connection and try again.',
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
      return decoded;
    }

    throw BusinessApiException(
      _problemMessage(decoded, response.statusCode),
      statusCode: response.statusCode,
      code: decoded is Map<String, dynamic> ? decoded['code'] as String? : null,
      fieldErrors: _fieldErrors(decoded),
    );
  }

  String _problemMessage(Object? body, int statusCode) {
    if (body is Map<String, dynamic>) {
      final Map<String, String> fields = _fieldErrors(body);
      if (fields.isNotEmpty) {
        return fields.values.first;
      }
      for (final String key in <String>['detail', 'message', 'title']) {
        final Object? value = body[key];
        if (value is String && value.trim().isNotEmpty) {
          return value;
        }
      }
    }
    return switch (statusCode) {
      401 => 'Your session has expired. Please log out and sign in again.',
      403 => 'You do not have permission to do that.',
      404 => 'That item could not be found. Pull to refresh and try again.',
      409 => 'This action conflicts with the current state. Refresh and retry.',
      429 => 'Too many requests. Please wait a moment and try again.',
      _ => 'The server could not complete the request (HTTP $statusCode).',
    };
  }

  Map<String, String> _fieldErrors(Object? body) {
    if (body is! Map<String, dynamic>) {
      return const <String, String>{};
    }
    final Object? raw = body['fieldErrors'];
    if (raw is! List) {
      return const <String, String>{};
    }
    final Map<String, String> errors = <String, String>{};
    for (final Object? entry in raw) {
      if (entry is Map) {
        final String field = entry['field']?.toString() ?? '';
        final Object? message = entry['message'];
        if (message is String && message.trim().isNotEmpty) {
          errors[field] = message;
        }
      }
    }
    return errors;
  }

  static Map<String, dynamic> asMap(Object? body) {
    if (body is Map<String, dynamic>) {
      return body;
    }
    if (body is Map) {
      return body.map(
        (Object? key, Object? value) => MapEntry(key.toString(), value),
      );
    }
    throw const BusinessApiException(
      'The server returned an unexpected response.',
    );
  }

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
