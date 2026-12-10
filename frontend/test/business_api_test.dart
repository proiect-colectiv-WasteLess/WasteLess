import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/features/business/data/business_api.dart';
import 'package:frontend/features/business/domain/models/business_offer.dart';

void main() {
  test('offers list parses the paginated business response', () async {
    late http.Request captured;
    final MockClient client = MockClient((http.Request request) async {
      captured = request;

      return http.Response.bytes(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'content': <Object?>[
              <String, Object?>{
                'id': '11111111-1111-1111-1111-111111111111',
                'title': 'Croissant rescue bag',
                'imageAsset': 'https://cdn.example.com/croissant.jpg',
                'available': 7,
                'price': 3.2,
                'originalPrice': 6.4,
                'stockLevel': 'low',
                'category': 'Bakery',
                'description': 'A surprise bag.',
                'pickupWindow': '17:30–19:00',
                'isPaused': false,
                'status': 'ACTIVE',
              },
            ],
            'page': 0,
            'size': 20,
            'totalElements': 1,
            'totalPages': 1,
          }),
        ),
        200,
        headers: <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    });

    final BusinessApi api = BusinessApi(
      accessToken: 'token-123',
      client: client,
    );
    final ApiPage<BusinessOffer> page = await api.offers();

    expect(captured.url.path, '/api/v1/businesses/me/offers');
    expect(captured.url.queryParameters['page'], '0');
    expect(captured.headers['Authorization'], 'Bearer token-123');
    expect(page.totalElements, 1);
    expect(page.items.single.title, 'Croissant rescue bag');
    expect(page.items.single.available, 7);
    expect(page.items.single.isPaused, false);
  });

  test('a problem+json rejection becomes a friendly exception', () async {
    final MockClient client = MockClient((http.Request request) async {
      return http.Response(
        jsonEncode(<String, Object?>{
          'type': 'about:blank',
          'title': 'Bad Request',
          'status': 400,
          'detail': 'Pickup start must be in the future',
          'code': 'VALIDATION',
          'fieldErrors': <Object?>[
            <String, Object?>{
              'field': 'pickupStartAt',
              'message': 'Pickup start must be in the future',
            },
          ],
        }),
        400,
        headers: <String, String>{'content-type': 'application/problem+json'},
      );
    });

    final BusinessApi api = BusinessApi(
      accessToken: 'token-123',
      client: client,
    );

    await expectLater(
      api.createOffer(<String, Object?>{}),
      throwsA(
        isA<BusinessApiException>()
            .having(
              (BusinessApiException e) => e.message,
              'message',
              'Pickup start must be in the future',
            )
            .having((BusinessApiException e) => e.statusCode, 'status', 400)
            .having(
              (BusinessApiException e) => e.fieldErrors['pickupStartAt'],
              'field error',
              'Pickup start must be in the future',
            ),
      ),
    );
  });

  test('an unreachable server becomes a friendly message', () async {
    final MockClient client = MockClient((http.Request request) async {
      throw http.ClientException('connection refused');
    });

    final BusinessApi api = BusinessApi(
      accessToken: 'token-123',
      client: client,
    );

    await expectLater(
      api.orders(),
      throwsA(
        isA<BusinessApiException>().having(
          (BusinessApiException e) => e.message,
          'message',
          contains('Could not reach the WasteLess server'),
        ),
      ),
    );
  });
}
