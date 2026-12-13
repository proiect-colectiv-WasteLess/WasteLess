import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/auth/auth_session.dart';
import 'package:frontend/features/business/data/business_api.dart';
import 'package:frontend/features/business/domain/models/business_offer.dart';
import 'package:frontend/features/business/domain/models/business_profile.dart';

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

  test('updating the owner account sends the personal fields', () async {
    late http.Request captured;
    final MockClient client = MockClient((http.Request request) async {
      captured = request;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'id': '11111111-1111-1111-1111-111111111111',
            'email': 'owner@example.com',
            'firstName': 'Ada',
            'lastName': 'Lovelace',
            'phone': '+40 700 000 000',
            'avatarUrl': null,
            'preferredLocale': null,
            'status': 'ACTIVE',
            'emailVerified': true,
            'roles': <String>['ROLE_BUSINESS'],
            'locationSharingEnabled': false,
            'marketingOptIn': false,
            'memberSince': '2026-01-02T10:00:00Z',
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
    final AuthUser user = await api.updateAccount(<String, Object?>{
      'firstName': 'Ada',
      'lastName': 'Lovelace',
      'phone': '+40 700 000 000',
    });

    expect(captured.method, 'PATCH');
    expect(captured.url.path, '/api/v1/users/me');
    expect(jsonDecode(captured.body) as Map<String, dynamic>, <String, Object?>{
      'firstName': 'Ada',
      'lastName': 'Lovelace',
      'phone': '+40 700 000 000',
    });
    expect(user.fullName, 'Ada Lovelace');
    expect(user.emailVerified, true);
    expect(user.isBusiness, true);
  });

  test('creating a pickup location posts the address payload', () async {
    late http.Request captured;
    final MockClient client = MockClient((http.Request request) async {
      captured = request;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'id': '22222222-2222-2222-2222-222222222222',
            'label': 'Main bakery',
            'addressLine1': '12 Baker Street',
            'addressLine2': null,
            'city': 'Bucharest',
            'postalCode': '010101',
            'countryCode': 'RO',
            'latitude': 44.4268,
            'longitude': 26.1025,
            'isPrimary': true,
          }),
        ),
        201,
        headers: <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    });

    final BusinessApi api = BusinessApi(
      accessToken: 'token-123',
      client: client,
    );
    final BusinessLocation location = await api
        .createLocation(<String, Object?>{
          'label': 'Main bakery',
          'addressLine1': '12 Baker Street',
          'city': 'Bucharest',
          'postalCode': '010101',
          'countryCode': 'RO',
          'latitude': 44.4268,
          'longitude': 26.1025,
        });

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/businesses/me/locations');
    expect(jsonDecode(captured.body) as Map<String, dynamic>, <String, Object?>{
      'label': 'Main bakery',
      'addressLine1': '12 Baker Street',
      'city': 'Bucharest',
      'postalCode': '010101',
      'countryCode': 'RO',
      'latitude': 44.4268,
      'longitude': 26.1025,
    });
    expect(location.isPrimary, true);
    expect(location.subtitle, '12 Baker Street, Bucharest, RO');
  });
}
