/// Aggregated performance snapshot from
/// `GET /api/v1/businesses/me/dashboard`.
class BusinessDashboardSummary {
  const BusinessDashboardSummary({
    this.revenue = 0,
    this.commission = 0,
    this.netRevenue = 0,
    this.productsSold = 0,
    this.wasteAvoidedKg = 0,
    this.activeOffers = 0,
    this.pausedOffers = 0,
    this.activeOrders = 0,
    this.completedOrders = 0,
    this.canceledOrders = 0,
    this.currency = 'EUR',
    this.from,
    this.to,
  });

  final double revenue;
  final double commission;
  final double netRevenue;
  final int productsSold;
  final double wasteAvoidedKg;
  final int activeOffers;
  final int pausedOffers;
  final int activeOrders;
  final int completedOrders;
  final int canceledOrders;
  final String currency;
  final DateTime? from;
  final DateTime? to;

  String get revenueLabel => _money(revenue);
  String get commissionLabel => _money(commission);
  String get netRevenueLabel => _money(netRevenue);
  String get wasteAvoidedLabel => '${wasteAvoidedKg.toStringAsFixed(1)}kg';

  factory BusinessDashboardSummary.fromJson(Map<String, dynamic> json) {
    return BusinessDashboardSummary(
      revenue: _toDouble(json['revenue']),
      commission: _toDouble(json['commission']),
      netRevenue: _toDouble(json['netRevenue']),
      productsSold: (json['productsSold'] as num?)?.toInt() ?? 0,
      wasteAvoidedKg: _toDouble(json['co2AvoidedKg']),
      activeOffers: (json['activeOffers'] as num?)?.toInt() ?? 0,
      pausedOffers: (json['pausedOffers'] as num?)?.toInt() ?? 0,
      activeOrders: (json['activeOrders'] as num?)?.toInt() ?? 0,
      completedOrders: (json['completedOrders'] as num?)?.toInt() ?? 0,
      canceledOrders: (json['canceledOrders'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'EUR',
      from: DateTime.tryParse(json['from'] as String? ?? ''),
      to: DateTime.tryParse(json['to'] as String? ?? ''),
    );
  }

  static String _money(double value) => '€${value.toStringAsFixed(2)}';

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
