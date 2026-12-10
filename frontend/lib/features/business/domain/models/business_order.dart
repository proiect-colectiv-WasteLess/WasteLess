/// A customer order placed with the business.
///
/// The same record powers the business order-management tab and the
/// customer's order history, so validating a pickup on either side is
/// reflected everywhere immediately.
class BusinessOrder {
  const BusinessOrder({
    required this.id,
    required this.quantity,
    required this.itemName,
    required this.shop,
    required this.imageAsset,
    required this.pickupWindow,
    required this.code,
    required this.price,
    required this.timeAgo,
    this.isCompleted = false,
    this.status = 'ACTIVE',
    this.customerName = '',
  });

  final String id;
  final int quantity;
  final String itemName;
  final String shop;
  final String imageAsset;
  final String pickupWindow;
  final String code;
  final double price;
  final String timeAgo;
  final bool isCompleted;

  /// Backend lifecycle status: `ACTIVE`, `COMPLETED` or `CANCELED`.
  final String status;
  final String customerName;

  bool get isCanceled =>
      status == 'CANCELED' || status == 'CANCELLED' || status == 'REFUNDED';

  String get reference => 'ORDER #$id';

  String get title => '$quantity × $itemName';

  String get pickupLabel => 'Pickup: $pickupWindow · Code $code';

  String get priceLabel => '€${price.toStringAsFixed(2)}';

  BusinessOrder copyWith({bool? isCompleted, String? status}) {
    return BusinessOrder(
      id: id,
      quantity: quantity,
      itemName: itemName,
      shop: shop,
      imageAsset: imageAsset,
      pickupWindow: pickupWindow,
      code: code,
      price: price,
      timeAgo: timeAgo,
      isCompleted: isCompleted ?? this.isCompleted,
      status: status ?? this.status,
      customerName: customerName,
    );
  }

  /// Maps `BusinessOrderResponse` from the backend.
  factory BusinessOrder.fromJson(Map<String, dynamic> json) {
    final String status = json['status'] as String? ?? 'ACTIVE';
    final bool isCompleted =
        json['isCompleted'] as bool? ?? status == 'COMPLETED';
    return BusinessOrder(
      id: json['id']?.toString() ?? '',
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      itemName: json['itemName'] as String? ?? 'Order',
      shop: json['shop'] as String? ?? '',
      imageAsset: json['imageAsset'] as String? ?? '',
      pickupWindow: json['pickupWindow'] as String? ?? '',
      code: json['code'] as String? ?? '',
      price: _toDouble(json['price']),
      timeAgo: json['timeAgo'] as String? ?? '',
      isCompleted: isCompleted,
      status: status,
      customerName: json['customerName'] as String? ?? '',
    );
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
}
