enum DealCategory { bakery, meals, groceries, desserts, fruitAndVeg, drinks }

/// A surplus-food offer a customer can rescue.
///
/// Customer deals are generated from the shared [BusinessOffer] list, so the
/// `id` always matches the originating offer.
class Deal {
  const Deal({
    required this.id,
    required this.name,
    required this.shop,
    required this.oldPrice,
    required this.price,
    required this.distanceKm,
    required this.pickupStart,
    required this.pickupEnd,
    required this.left,
    required this.rating,
    required this.imageAsset,
    required this.category,
    this.description = '',
  });

  final String id;
  final String name;
  final String shop;
  final double oldPrice;
  final double price;
  final double distanceKm;

  /// Pickup window boundaries as `HH:mm`.
  final String pickupStart;
  final String pickupEnd;
  final int left;
  final double rating;
  final String imageAsset;
  final DealCategory category;
  final String description;

  /// Maps `DealResponse` from `/api/v1/offers/nearby` and `/offers/{id}`.
  ///
  /// The backend sends the category as the enum name used here
  /// (`fruitAndVeg` included); unknown categories such as `other` fall back
  /// to meals.
  factory Deal.fromJson(Map<String, dynamic> json) {
    return Deal(
      id: json['id']?.toString() ?? '',
      name: json['name'] as String? ?? 'Rescue bag',
      shop: json['shop'] as String? ?? '',
      oldPrice: _toDouble(json['oldPrice'] ?? json['price']),
      price: _toDouble(json['price']),
      distanceKm: _toDouble(json['distanceKm']),
      pickupStart: json['pickupStart'] as String? ?? '',
      pickupEnd: json['pickupEnd'] as String? ?? '',
      left: (json['left'] as num?)?.toInt() ?? 0,
      rating: _toDouble(json['rating']),
      imageAsset: json['imageAsset'] as String? ?? '',
      category: categoryFromName(json['category'] as String?),
      description: json['description'] as String? ?? '',
    );
  }

  static DealCategory categoryFromName(String? name) {
    for (final DealCategory category in DealCategory.values) {
      if (category.name == name) {
        return category;
      }
    }
    return name == 'fruit-and-veg'
        ? DealCategory.fruitAndVeg
        : DealCategory.meals;
  }

  static double _toDouble(Object? value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value) ?? 0;
    }
    return 0;
  }

  int get discountPercent =>
      oldPrice <= 0 ? 0 : ((1 - price / oldPrice) * 100).round().clamp(0, 100);

  double get saving => oldPrice - price;

  String get discountLabel => '-$discountPercent%';

  String get priceLabel => formatEuro(price);

  String get oldPriceLabel => formatEuro(oldPrice);

  String get savingLabel => formatEuro(saving);

  String get pickupWindow => '$pickupStart–$pickupEnd';

  int get pickupStartHour {
    final int? hour = int.tryParse(pickupStart.split(':').first);
    return hour ?? 0;
  }

  String get distanceLabel => distanceKm < 1
      ? '${(distanceKm * 1000).round()}m'
      : '${distanceKm.toStringAsFixed(1)}km';
}

String formatEuro(double value) => '€${value.toStringAsFixed(2)}';
