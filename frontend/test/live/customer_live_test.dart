// Live integration test: drives the app's real AppStore and API clients
// against a running backend with the development seed (docker compose up).
//
//   LIVE_API=1 flutter test test/live \
//     --dart-define=API_BASE_URL=http://localhost:8080
//
// The base URL must be passed explicitly: `flutter test` reports Android as
// the target platform, so the app would otherwise dial the emulator host.
//
// Skipped by default so the regular suite stays offline.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/core/auth/auth_api.dart';
import 'package:frontend/core/auth/auth_session.dart';
import 'package:frontend/core/store/app_store.dart';
import 'package:frontend/features/business/data/business_api.dart';
import 'package:frontend/features/business/domain/models/business_offer.dart';
import 'package:frontend/features/business/domain/models/business_order.dart';
import 'package:frontend/features/business/domain/models/business_profile.dart';
import 'package:frontend/features/customer/domain/models/deal.dart';

const String _password = 'WasteLess-Dev-Only-2026!';

final bool _live = Platform.environment['LIVE_API'] == '1';

void _liveTest(String name, Future<void> Function() body) {
  test(name, body, skip: !_live);
}

Future<AuthSession> _login(String email) async {
  final AuthApi api = AuthApi();
  try {
    return await api.login(email: email, password: _password);
  } finally {
    api.close();
  }
}

/// Polls until [condition] holds; store refreshes run in the background.
Future<void> _eventually(bool Function() condition) async {
  for (int i = 0; i < 50 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  expect(condition(), isTrue);
}

void main() {
  late BusinessApi business;

  /// One shared customer login for tests that only use the access token,
  /// keeping the suite well under the backend's 20 logins / 15 min limit.
  late AuthSession customer;
  late String offerId;
  late String title;

  setUpAll(() async {
    if (!_live) {
      return;
    }
    customer = await _login('noa@wasteless.app');
    final AuthSession owner = await _login('freshbakery@wasteless.app');
    business = BusinessApi(accessToken: owner.accessToken);
    final List<BusinessLocation> locations = await business.locations();
    final DateTime start = DateTime.now().toUtc().add(const Duration(hours: 2));
    title = 'Live QA bag ${DateTime.now().millisecondsSinceEpoch % 100000}';
    final BusinessOffer offer = await business.createOffer(<String, Object?>{
      'title': title,
      'category': 'Bakery',
      'description': 'Created by the live integration test',
      'originalPrice': 9.0,
      'price': 3.0,
      'quantity': 5,
      'pickupStartAt': start.toIso8601String(),
      'pickupEndAt': start.add(const Duration(hours: 1)).toIso8601String(),
      'imageAsset': 'https://placehold.co/600x400.png',
      'locationId': locations
          .firstWhere(
            (BusinessLocation l) => l.isPrimary,
            orElse: () => locations.first,
          )
          .id,
      'currency': 'EUR',
    });
    offerId = offer.id;
  });

  tearDownAll(() async {
    if (!_live) {
      return;
    }
    await business.deleteOffer(offerId);
    business.close();
  });

  _liveTest('customer session loads deals, orders and impact', () async {
    final AppStore store = AppStore();
    store.signIn(customer);
    expect(store.isApiCustomer, isTrue);

    await store.loadCustomerData(force: true);

    expect(store.dealsError, isNull);
    expect(store.customerOrdersError, isNull);
    expect(store.impactError, isNull);
    expect(store.deals.map((Deal d) => d.id), contains(offerId));
    expect(store.impact, isNotNull);
    store.dispose();
  });

  _liveTest(
    'basket checkout, business sync, and cancel with restock',
    () async {
      final AppStore store = AppStore();
      store.signIn(customer);
      await store.loadCustomerData(force: true);

      final Deal deal = store.deals.firstWhere((Deal d) => d.id == offerId);
      final int left = deal.left;
      store.addToBasket(deal);
      store.setBasketQuantity(2);
      expect(store.basketTotal, closeTo(6.0, 1e-9));

      final BusinessOrder? order = await store.placeBasketOrder(
        paymentMethod: 'Google Pay',
      );
      expect(order, isNotNull);
      expect(order!.status, 'ACTIVE');
      expect(order.code, hasLength(4));
      expect(store.hasBasket, isFalse);
      expect(store.activeOrders.first.id, order.id);
      await _eventually(
        () =>
            store.deals.firstWhere((Deal d) => d.id == offerId).left ==
            left - 2,
      );

      // The business sees the same order.
      final ApiPage<BusinessOrder> theirs = await business.orders();
      expect(theirs.items.map((BusinessOrder o) => o.id), contains(order.id));

      await store.cancelCustomerOrder(order.id);
      final BusinessOrder canceled = store.orders.firstWhere(
        (BusinessOrder o) => o.id == order.id,
      );
      expect(canceled.isCanceled, isTrue);
      expect(
        store.archivedOrders.map((BusinessOrder o) => o.id),
        contains(order.id),
      );
      expect(
        store.deals.firstWhere((Deal d) => d.id == offerId).left,
        left,
        reason: 'canceled bags go back on sale',
      );
      store.dispose();
    },
  );

  _liveTest('a basket made stale by another customer fails cleanly', () async {
    // Two customers look at the same deal at the same time.
    final AppStore slow = AppStore();
    slow.signIn(customer);
    await slow.loadCustomerData(force: true);
    final Deal seen = slow.deals.firstWhere((Deal d) => d.id == offerId);
    slow.addToBasket(seen);
    slow.setBasketQuantity(seen.left);
    expect(slow.basketQuantity, seen.left);

    final AppStore fast = AppStore();
    fast.signIn(customer);
    await fast.loadCustomerData(force: true);
    fast.addToBasket(fast.deals.firstWhere((Deal d) => d.id == offerId));
    final BusinessOrder? winner = await fast.placeBasketOrder();
    expect(winner, isNotNull);

    // The slower checkout now asks for more than is left.
    await expectLater(
      slow.placeBasketOrder(),
      throwsA(isA<BusinessApiException>()),
    );
    expect(slow.hasBasket, isTrue, reason: 'the customer can adjust and retry');
    await _eventually(
      () => slow.deals.firstWhere((Deal d) => d.id == offerId).left < seen.left,
    );

    await fast.cancelCustomerOrder(winner!.id);
    slow.dispose();
    fast.dispose();
  });

  _liveTest('an expired access token is renewed transparently', () async {
    final AuthSession real = await _login('noa@wasteless.app');
    final AppStore store = AppStore();
    // Same refresh token, but an access token the server rejects with 401.
    store.signIn(
      AuthSession(
        accessToken: 'expired-token',
        refreshToken: real.refreshToken,
        expiresIn: 0,
        tokenType: 'Bearer',
        user: real.user,
      ),
    );

    // Three loaders hit 401 at once; they must share a single refresh,
    // because the refresh token rotates on use.
    await store.loadCustomerData(force: true);

    expect(store.dealsError, isNull);
    expect(store.customerOrdersError, isNull);
    expect(store.impactError, isNull);
    expect(store.session!.accessToken, isNot('expired-token'));
    expect(store.session!.refreshToken, isNot(real.refreshToken));
    expect(store.deals, isNotEmpty);
    store.dispose();
  });

  _liveTest('sign-out revokes the refresh token on the server', () async {
    final AuthSession session = await _login('noa@wasteless.app');
    final AppStore store = AppStore();
    store.signIn(session);
    store.signOut();
    await Future<void>.delayed(const Duration(milliseconds: 800));

    final AuthApi api = AuthApi();
    await expectLater(
      api.refresh(session.refreshToken),
      throwsA(isA<AuthException>()),
    );
    api.close();
    store.dispose();
  });
}
