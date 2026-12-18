import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../features/business/data/business_api.dart';
import '../../features/business/domain/models/business_dashboard_summary.dart';
import '../../features/business/domain/models/business_offer.dart';
import '../../features/business/domain/models/business_order.dart';
import '../../features/business/domain/models/business_profile.dart';
import '../../features/customer/data/customer_api.dart';
import '../../features/customer/domain/models/customer_impact.dart';
import '../../features/customer/domain/models/deal.dart';
import '../auth/auth_api.dart';
import '../auth/auth_session.dart';
import '../constants/app_assets.dart';

/// Single source of truth shared by the customer and business experiences.
///
/// In the demo flow (no backend session) the store keeps the bundled seed
/// offers and orders so both experiences stay fully offline. When a business
/// account signs in, the store loads its real data from the API and the
/// business pages read that instead. When a customer account signs in, the
/// deal feed, basket checkout, order history and impact all go through the
/// customer endpoints.
class AppStore extends ChangeNotifier {
  AppStore({List<BusinessOffer>? offers, List<BusinessOrder>? orders})
    : _offers = List<BusinessOffer>.of(offers ?? _seedOffers),
      _orders = List<BusinessOrder>.of(orders ?? _seedOrders);

  /// The single hardcoded business account used by the demo flow.
  static const String businessName = 'Fresh Bakery';
  static const String businessEmail = 'freshbakery@wasteless.app';

  /// The single hardcoded customer account.
  static const String customerName = 'Noa Martins';
  static const String customerEmail = 'noa@wasteless.app';

  /// CO2e kept out of the atmosphere per rescued meal, in kilograms.
  static const double co2PerMeal = 1.2;

  final List<BusinessOffer> _offers;
  final List<BusinessOrder> _orders;

  AuthSession? _session;
  BusinessApi? _businessApi;

  final List<BusinessOffer> _apiOffers = <BusinessOffer>[];
  final List<BusinessOrder> _apiOrders = <BusinessOrder>[];
  List<BusinessLocation> _locations = <BusinessLocation>[];
  BusinessProfile? _businessProfile;
  BusinessDashboardSummary? _businessDashboard;

  int _sessionGeneration = 0;
  bool _businessLoading = false;
  bool _businessLoaded = false;

  String? _businessError;
  String? _profileError;
  String? _dashboardError;
  String? _offersError;
  String? _ordersError;
  String? _locationsError;

  int _nextOfferNumber = 1;
  int _nextOrderNumber = 8043;
  int _pickupSeed = 2917;

  Deal? _basketDeal;
  int _basketQuantity = 0;

  /// Reused across retries of the same checkout so a flaky network can never
  /// charge twice; renewed whenever the basket changes.
  String? _checkoutKey;

  CustomerApi? _customerApi;
  final List<Deal> _apiDeals = <Deal>[];
  final List<BusinessOrder> _customerOrders = <BusinessOrder>[];
  CustomerImpact? _impact;
  bool _customerLoading = false;
  bool _customerLoaded = false;
  String? _dealsError;
  String? _customerOrdersError;
  String? _impactError;

  // ---------------------------------------------------------------------------
  // Session and backend state
  // ---------------------------------------------------------------------------

  AuthSession? get session => _session;

  AuthUser? get currentUser => _session?.user;

  bool get isSignedIn => _session != null;

  /// True when the signed-in account owns a business and can use the API.
  bool get isApiBusiness => _session?.user.isBusiness ?? false;

  BusinessProfile? get businessProfile => _businessProfile;

  BusinessDashboardSummary? get businessDashboard => _businessDashboard;

  List<BusinessLocation> get locations =>
      List<BusinessLocation>.unmodifiable(_locations);

  BusinessLocation? get primaryLocation {
    for (final BusinessLocation location in _locations) {
      if (location.isPrimary) {
        return location;
      }
    }
    return _locations.isEmpty ? null : _locations.first;
  }

  String get businessDisplayName {
    final String profileName = _businessProfile?.name.trim() ?? '';
    if (profileName.isNotEmpty) {
      return profileName;
    }
    if (isApiBusiness) {
      return 'Your business';
    }
    return businessName;
  }

  String get businessDisplayEmail {
    final String profileEmail = _businessProfile?.email.trim() ?? '';
    if (profileEmail.isNotEmpty) {
      return profileEmail;
    }
    return _session?.user.email ?? businessEmail;
  }

  String get businessInitials {
    final BusinessProfile? profile = _businessProfile;
    if (profile != null) {
      return profile.initials;
    }
    final List<String> parts = businessDisplayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) {
      return 'WL';
    }
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  bool get businessVerified => _businessProfile?.isVerified ?? !isApiBusiness;

  bool get businessLoading => isApiBusiness && _businessLoading;

  bool get businessLoaded => _businessLoaded;

  String? get businessError => isApiBusiness ? _businessError : null;

  String? get profileError => isApiBusiness ? _profileError : null;

  String? get dashboardError => isApiBusiness ? _dashboardError : null;

  String? get offersError => isApiBusiness ? _offersError : null;

  String? get ordersError => isApiBusiness ? _ordersError : null;

  String? get locationsError => isApiBusiness ? _locationsError : null;

  BusinessApi? get _businessClient {
    if (!isApiBusiness) {
      return null;
    }
    return _businessApi ??= BusinessApi(
      accessToken: _session!.accessToken,
      onUnauthorized: _refreshAccessToken,
    );
  }

  void signIn(AuthSession session) {
    _session = session;
    _sessionGeneration++;
    _resetBusinessState();
    _resetCustomerState();
    notifyListeners();
    if (session.user.isBusiness) {
      unawaited(loadBusinessData());
    } else if (isApiCustomer) {
      unawaited(loadCustomerData());
    }
  }

  /// Clears the session locally and revokes this device's refresh token on
  /// the server. Revocation is best effort so logging out never blocks.
  void signOut() {
    final String? refreshToken = _session?.refreshToken;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      final AuthApi api = AuthApi();
      unawaited(
        api
            .logout(refreshToken)
            .catchError((Object _) {})
            .whenComplete(api.close),
      );
    }
    _session = null;
    _sessionGeneration++;
    _resetBusinessState();
    _resetCustomerState();
    notifyListeners();
  }

  Future<String?>? _refreshing;

  /// Renews the access token with the refresh token, at most once at a time.
  ///
  /// Refresh tokens rotate on every use, so the parallel loaders that all hit
  /// a 401 together must share one refresh rather than each spending the
  /// same token.
  Future<String?> _refreshAccessToken() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<String?> _doRefresh() async {
    final AuthSession? current = _session;
    if (current == null || current.refreshToken.isEmpty) {
      return null;
    }
    final int generation = _sessionGeneration;
    final AuthApi api = AuthApi();
    try {
      final AuthSession renewed = await api.refresh(current.refreshToken);
      if (generation != _sessionGeneration || renewed.accessToken.isEmpty) {
        return null;
      }
      _session = AuthSession(
        accessToken: renewed.accessToken,
        refreshToken: renewed.refreshToken,
        expiresIn: renewed.expiresIn,
        tokenType: renewed.tokenType,
        user: renewed.user.id.isEmpty ? current.user : renewed.user,
      );
      return renewed.accessToken;
    } on AuthException {
      return null;
    } finally {
      api.close();
    }
  }

  // ---------------------------------------------------------------------------
  // Customer backend state
  // ---------------------------------------------------------------------------

  /// True when a customer account is signed in and the customer pages read
  /// the API instead of the demo catalogue.
  bool get isApiCustomer {
    final AuthUser? user = _session?.user;
    return user != null && !user.isBusiness && user.isClient;
  }

  bool get customerLoading => isApiCustomer && _customerLoading;

  bool get customerLoaded => _customerLoaded;

  String? get dealsError => isApiCustomer ? _dealsError : null;

  String? get customerOrdersError =>
      isApiCustomer ? _customerOrdersError : null;

  String? get impactError => isApiCustomer ? _impactError : null;

  /// Rescue totals for the signed-in customer; `null` in the demo or until
  /// they load.
  CustomerImpact? get impact => _impact;

  CustomerApi? get _customerClient {
    if (!isApiCustomer) {
      return null;
    }
    return _customerApi ??= CustomerApi(
      accessToken: _session!.accessToken,
      onUnauthorized: _refreshAccessToken,
    );
  }

  void _resetCustomerState() {
    _customerApi?.close();
    _customerApi = null;
    _apiDeals.clear();
    _customerOrders.clear();
    _impact = null;
    _customerLoading = false;
    _customerLoaded = false;
    _dealsError = null;
    _customerOrdersError = null;
    _impactError = null;
    // A basket built from demo deals (or another account) must never reach
    // the API, so it is dropped whenever the session changes.
    _basketDeal = null;
    _basketQuantity = 0;
    _checkoutKey = null;
  }

  /// Loads the signed-in customer once. Safe to call from page init hooks.
  void ensureCustomerDataLoaded() {
    if (!isApiCustomer || _customerLoaded || _customerLoading) {
      return;
    }
    unawaited(loadCustomerData());
  }

  /// Loads nearby deals, order history and impact in parallel. Each section
  /// keeps its own error so one failing endpoint does not blank the others.
  Future<void> loadCustomerData({bool force = false}) async {
    if (!isApiCustomer || (_customerLoading && !force)) {
      return;
    }
    final int generation = _sessionGeneration;
    _customerLoading = true;
    notifyListeners();

    try {
      await Future.wait<void>(<Future<void>>[
        _loadDeals(generation),
        _loadCustomerOrders(generation),
        _loadImpact(generation),
      ]);
    } catch (_) {
      // Every loader records its own API error; see the loaders.
    }

    if (generation != _sessionGeneration) {
      return;
    }
    _customerLoading = false;
    _customerLoaded = true;
    notifyListeners();
  }

  Future<void> _loadDeals(int generation) async {
    final CustomerApi? api = _customerClient;
    if (api == null) {
      return;
    }
    try {
      final List<Deal> loaded = <Deal>[];
      int page = 0;
      int totalPages = 1;
      do {
        final ApiPage<Deal> result = await api.nearby(page: page);
        loaded.addAll(result.items);
        totalPages = result.totalPages;
        page++;
      } while (page < totalPages && page < 10);
      if (generation != _sessionGeneration) {
        return;
      }
      _apiDeals
        ..clear()
        ..addAll(loaded.where((Deal deal) => deal.left > 0));
      _dealsError = null;
    } on BusinessApiException catch (error) {
      if (generation == _sessionGeneration) {
        _dealsError = error.message;
      }
    }
  }

  Future<void> _loadCustomerOrders(int generation) async {
    final CustomerApi? api = _customerClient;
    if (api == null) {
      return;
    }
    try {
      final List<BusinessOrder> loaded = <BusinessOrder>[];
      int page = 0;
      int totalPages = 1;
      do {
        final ApiPage<BusinessOrder> result = await api.myOrders(page: page);
        loaded.addAll(result.items);
        totalPages = result.totalPages;
        page++;
      } while (page < totalPages && page < 10);
      if (generation != _sessionGeneration) {
        return;
      }
      _customerOrders
        ..clear()
        ..addAll(loaded);
      _customerOrdersError = null;
    } on BusinessApiException catch (error) {
      if (generation == _sessionGeneration) {
        _customerOrdersError = error.message;
      }
    }
  }

  Future<void> _loadImpact(int generation) async {
    final CustomerApi? api = _customerClient;
    if (api == null) {
      return;
    }
    try {
      final CustomerImpact impact = await api.impact();
      if (generation != _sessionGeneration) {
        return;
      }
      _impact = impact;
      _impactError = null;
    } on BusinessApiException catch (error) {
      if (generation == _sessionGeneration) {
        _impactError = error.message;
      }
    }
  }

  /// Cancels an active order for the signed-in customer; the backend refunds
  /// the payment and releases the stock.
  Future<void> cancelCustomerOrder(String id, {String? reason}) async {
    final CustomerApi? api = _customerClient;
    if (api == null) {
      throw const BusinessApiException(
        'Sign in with a customer account to cancel an order.',
      );
    }
    final int generation = _sessionGeneration;
    final BusinessOrder updated = await api.cancelOrder(id, reason: reason);
    if (generation != _sessionGeneration) {
      return;
    }
    final int index = _customerOrders.indexWhere(
      (BusinessOrder order) => order.id == id,
    );
    if (index == -1) {
      _customerOrders.insert(0, updated);
    } else {
      _customerOrders[index] = updated;
    }
    notifyListeners();
    // Stock went back on sale.
    await _loadDeals(generation);
    if (generation == _sessionGeneration) {
      notifyListeners();
    }
  }

  void _resetBusinessState() {
    _businessApi?.close();
    _businessApi = null;
    _apiOffers.clear();
    _apiOrders.clear();
    _locations = <BusinessLocation>[];
    _businessProfile = null;
    _businessDashboard = null;
    _businessLoading = false;
    _businessLoaded = false;
    _businessError = null;
    _profileError = null;
    _dashboardError = null;
    _offersError = null;
    _ordersError = null;
    _locationsError = null;
  }

  /// Loads the signed-in business once. Safe to call from page init hooks.
  void ensureBusinessDataLoaded() {
    if (!isApiBusiness || _businessLoaded || _businessLoading) {
      return;
    }
    unawaited(loadBusinessData());
  }

  /// Loads profile, dashboard, offers, orders and locations in parallel.
  ///
  /// Each section keeps its own error so a single failing endpoint does not
  /// hide the rest of the page. Pass [force] to refresh after a retry.
  Future<void> loadBusinessData({bool force = false}) async {
    if (!isApiBusiness || (_businessLoading && !force)) {
      return;
    }
    final int generation = _sessionGeneration;
    _businessLoading = true;
    _businessError = null;
    notifyListeners();

    try {
      await Future.wait<void>(<Future<void>>[
        _loadProfile(generation),
        _loadDashboard(generation),
        _loadOffers(generation),
        _loadOrders(generation),
        _loadLocations(generation),
      ]);
    } catch (_) {
      // Each loader already reports its own API error. Anything unexpected
      // still leaves the rest of the page usable and retryable.
    }

    if (generation != _sessionGeneration) {
      return;
    }
    _businessLoading = false;
    _businessLoaded = true;
    _businessError =
        _profileError ??
        _dashboardError ??
        _offersError ??
        _ordersError ??
        _locationsError;
    notifyListeners();
  }

  Future<void> _loadProfile(int generation) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      return;
    }
    try {
      final BusinessProfile profile = await api.profile();
      if (generation != _sessionGeneration) {
        return;
      }
      _businessProfile = profile;
      _profileError = null;
    } on BusinessApiException catch (error) {
      if (generation != _sessionGeneration) {
        return;
      }
      _profileError = error.message;
    }
  }

  Future<void> _loadDashboard(int generation) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      return;
    }
    try {
      final BusinessDashboardSummary dashboard = await api.dashboard();
      if (generation != _sessionGeneration) {
        return;
      }
      _businessDashboard = dashboard;
      _dashboardError = null;
    } on BusinessApiException catch (error) {
      if (generation != _sessionGeneration) {
        return;
      }
      _dashboardError = error.message;
    }
  }

  Future<void> _loadOffers(int generation) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      return;
    }
    try {
      final List<BusinessOffer> loaded = <BusinessOffer>[];
      int page = 0;
      int totalPages = 1;
      do {
        final ApiPage<BusinessOffer> result = await api.offers(page: page);
        loaded.addAll(result.items);
        totalPages = result.totalPages;
        page++;
      } while (page < totalPages && page < 10);

      if (generation != _sessionGeneration) {
        return;
      }
      _apiOffers
        ..clear()
        ..addAll(loaded);
      _offersError = null;
    } on BusinessApiException catch (error) {
      if (generation != _sessionGeneration) {
        return;
      }
      _offersError = error.message;
    }
  }

  Future<void> _loadOrders(int generation) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      return;
    }
    try {
      final List<BusinessOrder> loaded = <BusinessOrder>[];
      int page = 0;
      int totalPages = 1;
      do {
        final ApiPage<BusinessOrder> result = await api.orders(page: page);
        loaded.addAll(result.items);
        totalPages = result.totalPages;
        page++;
      } while (page < totalPages && page < 10);

      if (generation != _sessionGeneration) {
        return;
      }
      _apiOrders
        ..clear()
        ..addAll(loaded);
      _ordersError = null;
    } on BusinessApiException catch (error) {
      if (generation != _sessionGeneration) {
        return;
      }
      _ordersError = error.message;
    }
  }

  Future<void> _loadLocations(int generation) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      return;
    }
    try {
      final List<BusinessLocation> loaded = await api.locations();
      if (generation != _sessionGeneration) {
        return;
      }
      _locations = List<BusinessLocation>.of(loaded);
      _locationsError = null;
    } on BusinessApiException catch (error) {
      if (generation != _sessionGeneration) {
        return;
      }
      _locationsError = error.message;
    }
  }

  // ---------------------------------------------------------------------------
  // Offers
  // ---------------------------------------------------------------------------

  List<BusinessOffer> get offers {
    final List<BusinessOffer> source = isApiBusiness ? _apiOffers : _offers;
    return List<BusinessOffer>.unmodifiable(source.where(_isVisibleOffer));
  }

  List<BusinessOffer> get activeOffers => offers
      .where((BusinessOffer offer) => !offer.isPaused)
      .toList(growable: false);

  /// Offers the customer can currently order from the demo catalogue.
  List<BusinessOffer> get customerOffers => _offers
      .where((BusinessOffer offer) => !offer.isPaused && offer.available > 0)
      .toList(growable: false);

  /// Customer-facing deals: nearby offers from the API for a signed-in
  /// customer, otherwise derived from the shared demo offers.
  List<Deal> get deals {
    if (isApiCustomer) {
      return List<Deal>.unmodifiable(_apiDeals);
    }
    final List<BusinessOffer> live = customerOffers;
    return <Deal>[for (int i = 0; i < live.length; i++) _toDeal(live[i], i)];
  }

  BusinessOffer? offerById(String id) {
    final List<BusinessOffer> source = isApiBusiness ? _apiOffers : _offers;
    final int index = source.indexWhere(
      (BusinessOffer offer) => offer.id == id && _isVisibleOffer(offer),
    );
    return index == -1 ? null : source[index];
  }

  /// The API's `status=ALL` also returns soft-deleted and expired offers, so
  /// they are hidden from the dashboard.
  static bool _isVisibleOffer(BusinessOffer offer) {
    final String status = offer.status.toUpperCase();
    return status != 'DELETED' && status != 'EXPIRED';
  }

  /// Publishes a new offer and makes it immediately visible to the customer.
  ///
  /// With a backend session the offer is created through the API; otherwise
  /// it is added to the in-memory demo catalogue.
  Future<BusinessOffer> createOffer({
    required String title,
    required String category,
    required String description,
    required double originalPrice,
    required double price,
    required int quantity,
    required String pickupWindow,
    DateTime? pickupStartAt,
    DateTime? pickupEndAt,
    String? imageAsset,
  }) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      final BusinessOffer offer = BusinessOffer(
        id: 'offer-${_nextOfferNumber++}',
        title: title,
        imageAsset: imageAsset ?? AppAssets.offerCroissant,
        available: quantity,
        price: price,
        originalPrice: originalPrice,
        stockLevel: stockLevelFor(quantity),
        category: category,
        description: description,
        pickupWindow: pickupWindow,
      );
      _offers.insert(0, offer);
      notifyListeners();
      return offer;
    }

    if (pickupStartAt == null ||
        pickupEndAt == null ||
        !pickupEndAt.isAfter(pickupStartAt)) {
      throw const BusinessApiException(
        'Enter a pickup window such as 18:00 – 20:00.',
      );
    }
    final BusinessLocation? location = primaryLocation;
    if (location == null) {
      throw const BusinessApiException(
        'Add a pickup address in Business details before publishing.',
      );
    }

    final int generation = _sessionGeneration;
    final BusinessOffer offer = await api.createOffer(<String, Object?>{
      'title': title,
      'category': category,
      'description': description,
      'originalPrice': _money(originalPrice),
      'price': _money(price),
      'quantity': quantity,
      'pickupStartAt': pickupStartAt.toUtc().toIso8601String(),
      'pickupEndAt': pickupEndAt.toUtc().toIso8601String(),
      'imageAsset': imageAsset != null && imageAsset.startsWith('http')
          ? imageAsset
          : AppAssets.remoteOfferImage,
      'locationId': location.id,
      'currency': 'EUR',
    });

    if (generation != _sessionGeneration) {
      return offer;
    }
    _apiOffers.insert(0, offer);
    notifyListeners();
    unawaited(_loadDashboard(generation));
    return offer;
  }

  /// Updates an existing offer.
  ///
  /// Demo offers accept title, stock and price. Live offers only patch title
  /// and price because the API's `quantity` is the total stock including
  /// already-reserved items.
  Future<void> updateOffer(BusinessOffer updated) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      final int index = _offers.indexWhere(
        (BusinessOffer offer) => offer.id == updated.id,
      );
      if (index == -1) {
        return;
      }
      _offers[index] = updated;
      notifyListeners();
      return;
    }

    final int generation = _sessionGeneration;
    final BusinessOffer result = await api.patchOffer(
      updated.id,
      <String, Object?>{'title': updated.title, 'price': _money(updated.price)},
    );
    if (generation != _sessionGeneration) {
      return;
    }
    _replaceApiOffer(result);
    notifyListeners();
    unawaited(_loadDashboard(generation));
  }

  Future<void> deleteOffer(String id) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      final int index = _offers.indexWhere(
        (BusinessOffer offer) => offer.id == id,
      );
      if (index == -1) {
        return;
      }
      _offers.removeAt(index);
      notifyListeners();
      return;
    }

    final int generation = _sessionGeneration;
    await api.deleteOffer(id);
    if (generation != _sessionGeneration) {
      return;
    }
    _apiOffers.removeWhere((BusinessOffer offer) => offer.id == id);
    notifyListeners();
    unawaited(_loadDashboard(generation));
  }

  Future<void> toggleOfferPaused(String id) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      final int index = _offers.indexWhere(
        (BusinessOffer offer) => offer.id == id,
      );
      if (index == -1) {
        return;
      }
      final BusinessOffer offer = _offers[index];
      _offers[index] = offer.copyWith(isPaused: !offer.isPaused);
      notifyListeners();
      return;
    }

    final BusinessOffer? offer = offerById(id);
    if (offer == null) {
      return;
    }

    final int generation = _sessionGeneration;
    final BusinessOffer result = offer.isPaused
        ? await api.resumeOffer(id)
        : await api.pauseOffer(id);
    if (generation != _sessionGeneration) {
      return;
    }
    _replaceApiOffer(result);
    notifyListeners();
    unawaited(_loadDashboard(generation));
  }

  void _replaceApiOffer(BusinessOffer offer) {
    final int index = _apiOffers.indexWhere(
      (BusinessOffer item) => item.id == offer.id,
    );
    if (index == -1) {
      _apiOffers.insert(0, offer);
      return;
    }
    _apiOffers[index] = offer;
  }

  static OfferStockLevel stockLevelFor(int available) {
    if (available <= 10) {
      return OfferStockLevel.low;
    }
    if (available <= 25) {
      return OfferStockLevel.medium;
    }
    return OfferStockLevel.high;
  }

  static double _money(double value) => double.parse(value.toStringAsFixed(2));

  Deal _toDeal(BusinessOffer offer, int index) {
    final List<String> parts = offer.pickupWindow
        .split(RegExp(r'[–-]'))
        .map((String part) => part.trim())
        .where((String part) => part.isNotEmpty)
        .toList(growable: false);

    return Deal(
      id: offer.id,
      name: offer.title,
      shop: businessName,
      oldPrice: offer.originalPrice ?? offer.price,
      price: offer.price,
      distanceKm: 0.35 + index * 0.28,
      pickupStart: parts.isNotEmpty ? parts.first : '17:30',
      pickupEnd: parts.length > 1 ? parts[1] : '19:00',
      left: offer.available,
      rating: 4.9,
      imageAsset: offer.imageAsset,
      category: _categoryOf(offer.category),
      description: offer.description,
    );
  }

  static DealCategory _categoryOf(String category) {
    return switch (category.toLowerCase()) {
      'bakery' => DealCategory.bakery,
      'restaurant' => DealCategory.meals,
      'grocery' => DealCategory.groceries,
      'cafe' => DealCategory.drinks,
      _ => DealCategory.meals,
    };
  }

  // ---------------------------------------------------------------------------
  // Orders
  // ---------------------------------------------------------------------------

  List<BusinessOrder> get orders {
    final List<BusinessOrder> source = isApiBusiness
        ? _apiOrders
        : isApiCustomer
        ? _customerOrders
        : _orders;
    return List<BusinessOrder>.unmodifiable(source);
  }

  List<BusinessOrder> get activeOrders => orders
      .where((BusinessOrder order) => !order.isCompleted && !order.isCanceled)
      .toList(growable: false);

  List<BusinessOrder> get completedOrders => orders
      .where((BusinessOrder order) => order.isCompleted)
      .toList(growable: false);

  /// Orders that no longer need action: collected or canceled.
  List<BusinessOrder> get archivedOrders => orders
      .where((BusinessOrder order) => order.isCompleted || order.isCanceled)
      .toList(growable: false);

  /// Validates a pickup code through the API, or completes the demo order.
  Future<void> validatePickup(BusinessOrder order, String code) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      completeOrder(order.id);
      return;
    }

    final int generation = _sessionGeneration;
    await api.validatePickup(order.id, code);
    if (generation != _sessionGeneration) {
      return;
    }
    final int index = _apiOrders.indexWhere(
      (BusinessOrder item) => item.id == order.id,
    );
    if (index != -1) {
      _apiOrders[index] = _apiOrders[index].copyWith(
        isCompleted: true,
        status: 'COMPLETED',
      );
    }
    notifyListeners();
    unawaited(_loadDashboard(generation));
  }

  /// Places an order for [quantity] units of the offer with [offerId].
  ///
  /// Decrements the offer's remaining stock and adds the order to the shared
  /// list shown by both roles. Returns `null` when the offer is gone, paused
  /// or does not have enough stock.
  BusinessOrder? placeOrder(String offerId, int quantity) {
    final int index = _offers.indexWhere(
      (BusinessOffer offer) => offer.id == offerId,
    );
    if (index == -1) {
      return null;
    }

    final BusinessOffer offer = _offers[index];
    if (offer.isPaused || quantity < 1 || offer.available < quantity) {
      return null;
    }

    final int remaining = offer.available - quantity;
    _offers[index] = offer.copyWith(
      available: remaining,
      stockLevel: stockLevelFor(remaining),
    );

    final BusinessOrder order = BusinessOrder(
      id: 'WL-${_nextOrderNumber++}',
      quantity: quantity,
      itemName: offer.title,
      shop: businessName,
      imageAsset: offer.imageAsset,
      pickupWindow: 'Today, ${offer.pickupWindow}',
      code: _nextPickupCode(),
      price: offer.price * quantity,
      timeAgo: 'Just now',
    );
    _orders.insert(0, order);
    notifyListeners();
    return order;
  }

  void completeOrder(String id) {
    final int index = _orders.indexWhere(
      (BusinessOrder order) => order.id == id,
    );
    if (index == -1) {
      return;
    }
    _orders[index] = _orders[index].copyWith(
      isCompleted: true,
      status: 'COMPLETED',
    );
    notifyListeners();
  }

  String _nextPickupCode() {
    _pickupSeed = (_pickupSeed * 37 + 11) % 9000 + 1000;
    return '$_pickupSeed';
  }

  // ---------------------------------------------------------------------------
  // Business profile and locations
  // ---------------------------------------------------------------------------

  Future<BusinessProfile> updateBusinessProfile(
    Map<String, Object?> patch,
  ) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      throw const BusinessApiException(
        'Sign in with a business account to update these details.',
      );
    }
    final BusinessProfile profile = await api.updateProfile(patch);
    _businessProfile = profile;
    notifyListeners();
    return profile;
  }

  Future<BusinessLocation> createLocation(Map<String, Object?> payload) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      throw const BusinessApiException(
        'Sign in with a business account to add a pickup location.',
      );
    }
    final int generation = _sessionGeneration;
    final BusinessLocation location = await api.createLocation(payload);
    if (generation == _sessionGeneration) {
      if (location.isPrimary) {
        _demotePrimaryLocations(exceptId: location.id);
      }
      _locations.add(location);
      _locationsError = null;
      notifyListeners();
    }
    return location;
  }

  Future<BusinessLocation> updateLocation(
    String id,
    Map<String, Object?> patch,
  ) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      throw const BusinessApiException(
        'Sign in with a business account to edit a pickup location.',
      );
    }
    final int generation = _sessionGeneration;
    final BusinessLocation location = await api.updateLocation(id, patch);
    if (generation == _sessionGeneration) {
      if (location.isPrimary) {
        _demotePrimaryLocations(exceptId: location.id);
      }
      final int index = _locations.indexWhere(
        (BusinessLocation item) => item.id == location.id,
      );
      if (index == -1) {
        _locations.add(location);
      } else {
        _locations[index] = location;
      }
      _locationsError = null;
      notifyListeners();
    }
    return location;
  }

  Future<BusinessLocation> setPrimaryLocation(String id) {
    return updateLocation(id, <String, Object?>{'isPrimary': true});
  }

  Future<void> deleteLocation(String id) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      throw const BusinessApiException(
        'Sign in with a business account to delete a pickup location.',
      );
    }
    final int generation = _sessionGeneration;
    await api.deleteLocation(id);
    if (generation != _sessionGeneration) {
      return;
    }
    _locations.removeWhere((BusinessLocation item) => item.id == id);
    notifyListeners();
    // The backend promotes another location when the primary one is deleted.
    await _loadLocations(generation);
    if (generation == _sessionGeneration) {
      notifyListeners();
    }
  }

  void _demotePrimaryLocations({required String exceptId}) {
    for (int i = 0; i < _locations.length; i++) {
      if (_locations[i].id != exceptId && _locations[i].isPrimary) {
        _locations[i] = _locations[i].copyWith(isPrimary: false);
      }
    }
  }

  /// Updates the personal account details of the signed-in business owner.
  Future<AuthUser> updateAccount(Map<String, Object?> patch) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      throw const BusinessApiException(
        'Sign in with a business account to edit your account.',
      );
    }
    final AuthUser user = await api.updateAccount(patch);
    final AuthSession? session = _session;
    if (session != null) {
      _session = AuthSession(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
        expiresIn: session.expiresIn,
        tokenType: session.tokenType,
        user: user,
      );
      notifyListeners();
    }
    return user;
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final BusinessApi? api = _businessClient;
    if (api == null) {
      throw const BusinessApiException(
        'Sign in with a business account to change your password.',
      );
    }
    await api.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
  }

  /// Revokes every refresh token, then clears the local session.
  Future<void> signOutEverywhere() async {
    final BusinessApi? api = _businessClient;
    if (api != null) {
      await api.signOutEverywhere();
    }
    signOut();
  }

  // ---------------------------------------------------------------------------
  // Customer basket
  // ---------------------------------------------------------------------------

  Deal? get basketDeal => _basketDeal;

  int get basketQuantity => _basketQuantity;

  bool get hasBasket => _basketDeal != null && _basketQuantity > 0;

  double get basketTotal =>
      hasBasket ? _basketDeal!.price * _basketQuantity : 0;

  double get basketOriginalTotal =>
      hasBasket ? _basketDeal!.oldPrice * _basketQuantity : 0;

  double get basketSavings => basketOriginalTotal - basketTotal;

  /// Adds one bag of [deal]. Adding a different deal replaces the basket.
  void addToBasket(Deal deal) {
    if (_basketDeal?.id == deal.id) {
      _basketQuantity = (_basketQuantity + 1).clamp(1, _maxBasketQuantity);
    } else {
      _basketDeal = deal;
      _basketQuantity = 1;
    }
    _checkoutKey = null;
    notifyListeners();
  }

  void setBasketQuantity(int quantity) {
    if (!hasBasket) {
      return;
    }
    _basketQuantity = quantity.clamp(1, _maxBasketQuantity);
    _checkoutKey = null;
    notifyListeners();
  }

  /// Remaining bags of the basket deal, from the freshest data available.
  int get _maxBasketQuantity {
    final Deal? deal = _basketDeal;
    if (deal == null) {
      return 1;
    }
    int max = deal.left;
    if (isApiCustomer) {
      for (final Deal item in _apiDeals) {
        if (item.id == deal.id) {
          max = item.left;
        }
      }
    } else {
      max = offerById(deal.id)?.available ?? deal.left;
    }
    return max < 1 ? 1 : max;
  }

  /// Payment methods accepted by `POST /api/v1/orders`, keyed by UI label.
  static const Map<String, String> paymentMethods = <String, String>{
    'Card': 'CARD',
    'Apple Pay': 'APPLE_PAY',
    'Google Pay': 'GOOGLE_PAY',
  };

  /// Turns the basket into an order and empties it.
  ///
  /// A signed-in customer pays through the API, which reserves stock in the
  /// same transaction; failures throw [BusinessApiException] and keep the
  /// basket so the customer can retry with the same idempotency key. In the
  /// demo the order is placed in memory and `null` means it could not be.
  Future<BusinessOrder?> placeBasketOrder({
    String paymentMethod = 'Card',
  }) async {
    final Deal? deal = _basketDeal;
    if (deal == null || _basketQuantity < 1) {
      return null;
    }

    final CustomerApi? api = _customerClient;
    if (api == null) {
      final BusinessOrder? order = placeOrder(deal.id, _basketQuantity);
      if (order == null) {
        return null;
      }
      _clearBasket();
      notifyListeners();
      return order;
    }

    final int generation = _sessionGeneration;
    final String key = _checkoutKey ??= CustomerApi.newIdempotencyKey();
    final BusinessOrder order;
    try {
      order = await api.placeOrder(
        offerId: deal.id,
        quantity: _basketQuantity,
        paymentMethod: paymentMethods[paymentMethod] ?? 'CARD',
        idempotencyKey: key,
      );
    } on BusinessApiException catch (error) {
      // Stock or availability changed under us: show the customer what is
      // left now instead of letting them retry a stale basket.
      if (error.statusCode == 404 || error.statusCode == 409) {
        unawaited(_refreshAfterOrder(generation));
      }
      rethrow;
    }
    if (generation != _sessionGeneration) {
      return order;
    }
    _customerOrders.removeWhere((BusinessOrder item) => item.id == order.id);
    _customerOrders.insert(0, order);
    _clearBasket();
    notifyListeners();
    // Stock and impact changed on the server; refresh them in the background.
    unawaited(_refreshAfterOrder(generation));
    return order;
  }

  Future<void> _refreshAfterOrder(int generation) async {
    await Future.wait<void>(<Future<void>>[
      _loadDeals(generation),
      _loadImpact(generation),
    ]);
    if (generation == _sessionGeneration) {
      notifyListeners();
    }
  }

  void _clearBasket() {
    _basketDeal = null;
    _basketQuantity = 0;
    _checkoutKey = null;
  }

  @override
  void dispose() {
    _businessApi?.close();
    _customerApi?.close();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Seed data
  // ---------------------------------------------------------------------------

  static const List<BusinessOffer> _seedOffers = <BusinessOffer>[
    BusinessOffer(
      id: 'offer-croissant',
      title: 'Croissant rescue bag',
      imageAsset: AppAssets.offerCroissant,
      available: 12,
      price: 3.20,
      originalPrice: 6.40,
      stockLevel: OfferStockLevel.low,
      category: 'Bakery',
      description: 'A surprise mix of our flaky, freshly baked croissants.',
      pickupWindow: '17:30–19:00',
    ),
    BusinessOffer(
      id: 'offer-pastry',
      title: 'Pastry selection',
      imageAsset: AppAssets.offerPastry,
      available: 5,
      price: 2.00,
      originalPrice: 6.00,
      stockLevel: OfferStockLevel.low,
      category: 'Bakery',
      description: 'A hand-picked box of today’s sweet and savoury pastries.',
      pickupWindow: '16:30–18:30',
    ),
  ];

  static const List<BusinessOrder> _seedOrders = <BusinessOrder>[
    BusinessOrder(
      id: 'WL-8042',
      quantity: 1,
      itemName: 'Bakery surprise bag',
      shop: businessName,
      imageAsset: AppAssets.offerCroissant,
      pickupWindow: 'Today, 17:30–19:00',
      code: '4862',
      price: 7.00,
      timeAgo: '6 min ago',
    ),
    BusinessOrder(
      id: 'WL-8041',
      quantity: 2,
      itemName: 'Bakery surprise bag',
      shop: businessName,
      imageAsset: AppAssets.offerCroissant,
      pickupWindow: 'Today, 17:30–19:00',
      code: '2914',
      price: 3.50,
      timeAgo: '14 min ago',
    ),
    BusinessOrder(
      id: 'WL-8039',
      quantity: 3,
      itemName: 'Bakery surprise bag',
      shop: businessName,
      imageAsset: AppAssets.offerCroissant,
      pickupWindow: 'Today, 17:30–19:00',
      code: '7305',
      price: 10.50,
      timeAgo: '22 min ago',
    ),
    BusinessOrder(
      id: 'WL-8031',
      quantity: 1,
      itemName: 'Pastry selection',
      shop: businessName,
      imageAsset: AppAssets.offerPastry,
      pickupWindow: 'Today, 15:00–17:00',
      code: '1184',
      price: 2.00,
      timeAgo: '1 h ago',
      isCompleted: true,
      status: 'COMPLETED',
    ),
    BusinessOrder(
      id: 'WL-8027',
      quantity: 2,
      itemName: 'Croissant rescue bag',
      shop: businessName,
      imageAsset: AppAssets.offerCroissant,
      pickupWindow: 'Yesterday, 17:30–19:00',
      code: '6402',
      price: 6.40,
      timeAgo: 'Yesterday',
      isCompleted: true,
      status: 'COMPLETED',
    ),
  ];
}

/// Exposes the shared [AppStore] to the widget tree.
///
/// [of] subscribes the caller to store changes; [read] only fetches the store
/// and is safe inside callbacks and async continuations.
class AppStoreScope extends InheritedNotifier<AppStore> {
  const AppStoreScope({
    super.key,
    required AppStore store,
    required super.child,
  }) : super(notifier: store);

  static AppStore of(BuildContext context) {
    final AppStoreScope? scope = context
        .dependOnInheritedWidgetOfExactType<AppStoreScope>();
    assert(scope != null, 'No AppStoreScope found in the widget tree.');
    return scope!.notifier!;
  }

  static AppStore read(BuildContext context) {
    final AppStoreScope? scope = context
        .getInheritedWidgetOfExactType<AppStoreScope>();
    assert(scope != null, 'No AppStoreScope found in the widget tree.');
    return scope!.notifier!;
  }
}
