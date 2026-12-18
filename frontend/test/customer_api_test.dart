import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/features/business/data/business_api.dart';
import 'package:frontend/features/business/domain/models/business_order.dart';
import 'package:frontend/features/customer/data/customer_api.dart';
import 'package:frontend/features/customer/domain/models/customer_impact.dart';
import 'package:frontend/features/customer/domain/models/deal.dart';

http.Response _json(Object body, [int status = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

const Map<String, Object?> _dealJson = <String, Object?>{
  'id': '089b55a0-ce4b-5df4-9f6a-728ce9c0d7ae',
  'name': 'Bakery surprise bag',
  'shop': 'Fresh Bakery',
  'oldPrice': 12.00,
  'price': 4.00,
  'distanceKm': 0.35,
  'pickupStart': '17:30',
  'pickupEnd': '19:00',
  'left': 17,
  'rating': 4.90,
  'imageAsset': 'https://placehold.co/600x400.png',
  'category': 'bakery',
  'description': 'Development demo data',
};

const Map<String, Object?> _orderJson = <String, Object?>{
  'id': 'WL-00004',
  'quantity': 2,
  'itemName': 'Bakery surprise bag',
  'shop': 'Fresh Bakery',
  'imageAsset': 'https://placehold.co/600x400.png',
  'pickupWindow': 'Today, 17:30-19:00',
  'code': '4821',
  'price': 8.00,
  'timeAgo': 'Just now',
  'isCompleted': false,
  'status': 'ACTIVE',
};

void main() {
  test('nearby sends the discovery query and parses deals', () async {
    late http.Request captured;
    final CustomerApi api = CustomerApi(
      accessToken: 'client-token',
      client: MockClient((http.Request request) async {
        captured = request;
        return _json(<String, Object?>{
          'content': <Object?>[_dealJson],
          'page': 0,
          'size': 50,
          'totalElements': 1,
          'totalPages': 1,
        });
      }),
    );

    final ApiPage<Deal> page = await api.nearby(query: '  bag ');

    expect(captured.method, 'GET');
    expect(captured.url.path, '/api/v1/offers/nearby');
    expect(captured.headers['Authorization'], 'Bearer client-token');
    expect(captured.url.queryParameters['radiusKm'], '50.0');
    expect(captured.url.queryParameters['query'], 'bag');
    expect(captured.url.queryParameters['latitude'], isNotEmpty);
    expect(captured.url.queryParameters['longitude'], isNotEmpty);
    expect(captured.url.queryParameters.containsKey('category'), isFalse);

    final Deal deal = page.items.single;
    expect(deal.id, '089b55a0-ce4b-5df4-9f6a-728ce9c0d7ae');
    expect(deal.price, 4.0);
    expect(deal.oldPrice, 12.0);
    expect(deal.discountPercent, 67);
    expect(deal.left, 17);
    expect(deal.category, DealCategory.bakery);
    expect(deal.pickupWindow, '17:30–19:00');
    expect(deal.distanceLabel, '350m');
  });

  test('placing an order posts the payload with an idempotency key', () async {
    late http.Request captured;
    final CustomerApi api = CustomerApi(
      accessToken: 'client-token',
      client: MockClient((http.Request request) async {
        captured = request;
        return _json(_orderJson, 201);
      }),
    );

    final BusinessOrder order = await api.placeOrder(
      offerId: '089b55a0-ce4b-5df4-9f6a-728ce9c0d7ae',
      quantity: 2,
      paymentMethod: 'APPLE_PAY',
      idempotencyKey: 'key-1',
    );

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/orders');
    expect(captured.headers['Idempotency-Key'], 'key-1');
    expect(jsonDecode(captured.body), <String, Object?>{
      'offerId': '089b55a0-ce4b-5df4-9f6a-728ce9c0d7ae',
      'quantity': 2,
      'paymentMethod': 'APPLE_PAY',
    });
    expect(order.id, 'WL-00004');
    expect(order.code, '4821');
    expect(order.isCompleted, isFalse);
    expect(order.isCanceled, isFalse);
  });

  test('canceling posts the reason with a fresh idempotency key', () async {
    late http.Request captured;
    final CustomerApi api = CustomerApi(
      accessToken: 'client-token',
      client: MockClient((http.Request request) async {
        captured = request;
        return _json(<String, Object?>{..._orderJson, 'status': 'CANCELED'});
      }),
    );

    final BusinessOrder order = await api.cancelOrder(
      'WL-00004',
      reason: 'Plans changed',
    );

    expect(captured.url.path, '/api/v1/orders/WL-00004/cancel');
    expect(captured.headers['Idempotency-Key'], isNotEmpty);
    expect(jsonDecode(captured.body), <String, Object?>{
      'reason': 'Plans changed',
    });
    expect(order.isCanceled, isTrue);
  });

  test('a 401 renews the token once and retries the same request', () async {
    final List<http.Request> requests = <http.Request>[];
    int refreshes = 0;
    final CustomerApi api = CustomerApi(
      accessToken: 'expired',
      onUnauthorized: () async {
        refreshes++;
        return 'renewed';
      },
      client: MockClient((http.Request request) async {
        requests.add(request);
        if (request.headers['Authorization'] == 'Bearer expired') {
          return _json(<String, Object?>{'title': 'Unauthorized'}, 401);
        }
        return _json(_orderJson, 201);
      }),
    );

    await api.placeOrder(
      offerId: 'offer',
      quantity: 1,
      paymentMethod: 'CARD',
      idempotencyKey: 'same-key',
    );

    expect(refreshes, 1);
    expect(requests, hasLength(2));
    expect(requests.last.headers['Authorization'], 'Bearer renewed');
    // The rejected attempt never ran, so retrying with the same key is safe.
    expect(requests.first.headers['Idempotency-Key'], 'same-key');
    expect(requests.last.headers['Idempotency-Key'], 'same-key');
    expect(api.accessToken, 'renewed');
  });

  test('a 401 surfaces when the session cannot be renewed', () async {
    final CustomerApi api = CustomerApi(
      accessToken: 'expired',
      onUnauthorized: () async => null,
      client: MockClient(
        (http.Request request) async => _json(<String, Object?>{}, 401),
      ),
    );

    await expectLater(
      api.impact(),
      throwsA(
        isA<BusinessApiException>().having(
          (BusinessApiException e) => e.isUnauthorized,
          'isUnauthorized',
          isTrue,
        ),
      ),
    );
  });

  test('other errors are not retried', () async {
    int calls = 0;
    int refreshes = 0;
    final CustomerApi api = CustomerApi(
      accessToken: 'token',
      onUnauthorized: () async {
        refreshes++;
        return 'renewed';
      },
      client: MockClient((http.Request request) async {
        calls++;
        return _json(<String, Object?>{
          'detail': 'Only 2 bags are left.',
        }, 409);
      }),
    );

    await expectLater(
      api.placeOrder(
        offerId: 'offer',
        quantity: 5,
        paymentMethod: 'CARD',
        idempotencyKey: 'k',
      ),
      throwsA(
        isA<BusinessApiException>().having(
          (BusinessApiException e) => e.message,
          'message',
          'Only 2 bags are left.',
        ),
      ),
    );
    expect(calls, 1);
    expect(refreshes, 0);
  });

  test('idempotency keys are random version-4 UUIDs', () {
    final RegExp uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    final String a = CustomerApi.newIdempotencyKey();
    final String b = CustomerApi.newIdempotencyKey();
    expect(a, matches(uuid));
    expect(b, matches(uuid));
    expect(a, isNot(b));
  });

  test('deal categories map from the backend names', () {
    expect(Deal.categoryFromName('fruitAndVeg'), DealCategory.fruitAndVeg);
    expect(Deal.categoryFromName('fruit-and-veg'), DealCategory.fruitAndVeg);
    expect(Deal.categoryFromName('drinks'), DealCategory.drinks);
    expect(Deal.categoryFromName('other'), DealCategory.meals);
    expect(Deal.categoryFromName(null), DealCategory.meals);
  });

  test('impact parses and reports progress to the next level', () {
    final CustomerImpact impact = CustomerImpact.fromJson(<String, Object?>{
      'mealsRescued': 6,
      'moneySaved': 61.00,
      'co2AvoidedKg': 7.2,
      'level': 1,
      'mealsToNextLevel': 4,
      'currency': 'EUR',
    });

    expect(impact.mealsRescued, 6);
    expect(impact.moneySaved, 61.0);
    expect(impact.co2AvoidedKg, 7.2);
    expect(impact.levelProgress, closeTo(0.6, 1e-9));

    const CustomerImpact top = CustomerImpact(
      mealsRescued: 140,
      moneySaved: 0,
      co2AvoidedKg: 0,
      level: 5,
      mealsToNextLevel: 0,
    );
    expect(top.levelProgress, 1);
  });
}
