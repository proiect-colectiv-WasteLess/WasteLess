import 'dart:math';

import '../../business/data/business_api.dart';
import '../../business/domain/models/business_order.dart';
import '../domain/models/customer_impact.dart';
import '../domain/models/deal.dart';

/// HTTP client for the customer ("I'm hungry") endpoints.
///
/// Reuses [BusinessApi]'s authenticated transport and `problem+json` error
/// decoding; failures surface as [BusinessApiException].
class CustomerApi extends BusinessApi {
  CustomerApi({required super.accessToken, super.onUnauthorized, super.client});

  /// Where discovery is centred when the device location is unknown. The
  /// development seed places its businesses in central Bucharest. Override
  /// with `--dart-define=DISCOVERY_LAT=... --dart-define=DISCOVERY_LNG=...`.
  static final double defaultLatitude =
      double.tryParse(const String.fromEnvironment('DISCOVERY_LAT')) ?? 44.4268;
  static final double defaultLongitude =
      double.tryParse(const String.fromEnvironment('DISCOVERY_LNG')) ?? 26.1025;

  /// Shown in the header while discovery uses the default centre.
  static const String defaultAreaLabel = String.fromEnvironment(
    'DISCOVERY_LABEL',
    defaultValue: 'Bucharest, Romania',
  );

  /// The backend accepts at most 50 km.
  static const double defaultRadiusKm = 50;

  /// `GET /api/v1/offers/nearby`
  Future<ApiPage<Deal>> nearby({
    double? latitude,
    double? longitude,
    double radiusKm = defaultRadiusKm,
    String? query,
    String? category,
    String sort = 'NEAREST',
    int page = 0,
    int size = 50,
  }) async {
    final Object? body = await send(
      'GET',
      '/api/v1/offers/nearby',
      query: <String, String>{
        'latitude': '${latitude ?? defaultLatitude}',
        'longitude': '${longitude ?? defaultLongitude}',
        'radiusKm': '$radiusKm',
        'sort': sort,
        'page': '$page',
        'size': '$size',
        if (query != null && query.trim().isNotEmpty) 'query': query.trim(),
        if (category != null && category.isNotEmpty) 'category': category,
      },
    );
    return _page(body, Deal.fromJson, page, size);
  }

  /// `GET /api/v1/offers/{id}` — 404 when the offer is no longer orderable.
  Future<Deal> deal(String id) async {
    final Object? body = await send('GET', '/api/v1/offers/$id');
    return Deal.fromJson(BusinessApi.asMap(body));
  }

  /// `GET /api/v1/orders`
  Future<ApiPage<BusinessOrder>> myOrders({int page = 0, int size = 50}) async {
    final Object? body = await send(
      'GET',
      '/api/v1/orders',
      query: <String, String>{'page': '$page', 'size': '$size'},
    );
    return _page(body, BusinessOrder.fromJson, page, size);
  }

  /// `POST /api/v1/orders` — pays and reserves stock in one transaction.
  ///
  /// [idempotencyKey] must stay the same when retrying the same checkout so a
  /// flaky network never charges the customer twice.
  Future<BusinessOrder> placeOrder({
    required String offerId,
    required int quantity,
    required String paymentMethod,
    required String idempotencyKey,
  }) async {
    final Object? body = await send(
      'POST',
      '/api/v1/orders',
      body: <String, Object?>{
        'offerId': offerId,
        'quantity': quantity,
        'paymentMethod': paymentMethod,
      },
      extraHeaders: <String, String>{'Idempotency-Key': idempotencyKey},
    );
    return BusinessOrder.fromJson(BusinessApi.asMap(body));
  }

  /// `POST /api/v1/orders/{id}/cancel` — refunds the payment.
  Future<BusinessOrder> cancelOrder(String id, {String? reason}) async {
    final Object? body = await send(
      'POST',
      '/api/v1/orders/$id/cancel',
      body: <String, Object?>{'reason': ?reason},
      extraHeaders: <String, String>{'Idempotency-Key': newIdempotencyKey()},
    );
    return BusinessOrder.fromJson(BusinessApi.asMap(body));
  }

  /// `GET /api/v1/users/me/impact`
  Future<CustomerImpact> impact() async {
    final Object? body = await send('GET', '/api/v1/users/me/impact');
    return CustomerImpact.fromJson(BusinessApi.asMap(body));
  }

  static final Random _random = Random.secure();

  /// A random RFC 4122 version-4 UUID.
  static String newIdempotencyKey() {
    final List<int> bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final String hex = bytes
        .map((int b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static ApiPage<T> _page<T>(
    Object? body,
    T Function(Map<String, dynamic>) parse,
    int page,
    int size,
  ) {
    final Map<String, dynamic> json = BusinessApi.asMap(body);
    final List<dynamic> content =
        json['content'] as List<dynamic>? ?? const <dynamic>[];
    return ApiPage<T>(
      items: content
          .whereType<Map<String, dynamic>>()
          .map(parse)
          .toList(growable: false),
      page: (json['page'] as num?)?.toInt() ?? page,
      size: (json['size'] as num?)?.toInt() ?? size,
      totalElements: (json['totalElements'] as num?)?.toInt() ?? content.length,
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 1,
    );
  }
}
