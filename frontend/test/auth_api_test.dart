import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/auth/auth_api.dart';
import 'package:frontend/core/auth/auth_session.dart';

void main() {
  test('login parses the backend session and user', () async {
    final MockClient client = MockClient((http.Request request) async {
      expect(request.url.path, '/api/v1/auth/login');
      final Map<String, dynamic> body =
          jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['email'], 'noa@wasteless.app');

      return http.Response(
        jsonEncode(<String, Object?>{
          'accessToken': 'access-token',
          'refreshToken': 'refresh-token',
          'expiresIn': 900,
          'tokenType': 'Bearer',
          'user': <String, Object?>{
            'id': '8d1f2b40-0000-4000-8000-000000000000',
            'email': 'noa@wasteless.app',
            'firstName': 'Noa',
            'lastName': 'Martins',
            'status': 'ACTIVE',
            'emailVerified': false,
            'roles': <String>['ROLE_CLIENT'],
            'locationSharingEnabled': false,
            'marketingOptIn': false,
          },
        }),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });

    final AuthApi api = AuthApi(client: client);
    final AuthSession session = await api.login(
      email: ' noa@wasteless.app ',
      password: 'WasteLess-Dev-Only-2026!',
    );

    expect(session.accessToken, 'access-token');
    expect(session.refreshToken, 'refresh-token');
    expect(session.expiresIn, 900);
    expect(session.user.fullName, 'Noa Martins');
    expect(session.user.initials, 'NM');
    expect(session.user.isClient, isTrue);
    expect(session.user.isBusiness, isFalse);
  });

  test('a problem+json rejection is surfaced to the caller', () async {
    final MockClient client = MockClient((http.Request request) async {
      return http.Response(
        jsonEncode(<String, Object?>{
          'status': 401,
          'title': 'Unauthorized',
          'detail': 'Email or password is incorrect.',
          'code': 'AUTH_INVALID_CREDENTIALS',
        }),
        401,
        headers: <String, String>{'content-type': 'application/problem+json'},
      );
    });

    final AuthApi api = AuthApi(client: client);
    await expectLater(
      api.login(email: 'noa@wasteless.app', password: 'wrong-password'),
      throwsA(
        isA<AuthException>().having(
          (AuthException error) => error.message,
          'message',
          'Email or password is incorrect.',
        ),
      ),
    );
  });

  test('field errors are preferred over the generic problem title', () async {
    final MockClient client = MockClient((http.Request request) async {
      return http.Response(
        jsonEncode(<String, Object?>{
          'status': 400,
          'title': 'Bad Request',
          'fieldErrors': <Map<String, Object?>>[
            <String, Object?>{
              'field': 'email',
              'message': 'must be a well-formed email address',
            },
          ],
        }),
        400,
        headers: <String, String>{'content-type': 'application/problem+json'},
      );
    });

    final AuthApi api = AuthApi(client: client);
    await expectLater(
      api.login(email: 'not-an-email', password: 'WasteLess-Dev-Only-2026!'),
      throwsA(
        isA<AuthException>().having(
          (AuthException error) => error.message,
          'message',
          'must be a well-formed email address',
        ),
      ),
    );
  });

  test('an unreachable backend becomes a friendly error', () async {
    final MockClient client = MockClient((http.Request request) async {
      throw const SocketExceptionStub();
    });

    final AuthApi api = AuthApi(client: client);
    await expectLater(
      api.login(email: 'noa@wasteless.app', password: 'secret'),
      throwsA(
        isA<AuthException>().having(
          (AuthException error) => error.message,
          'message',
          contains('Could not reach the WasteLess server'),
        ),
      ),
    );
  });
}

class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
}
