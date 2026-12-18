/// The signed-in customer's rescue totals from `/api/v1/users/me/impact`.
class CustomerImpact {
  const CustomerImpact({
    required this.mealsRescued,
    required this.moneySaved,
    required this.co2AvoidedKg,
    required this.level,
    required this.mealsToNextLevel,
  });

  final int mealsRescued;
  final double moneySaved;
  final double co2AvoidedKg;
  final int level;
  final int mealsToNextLevel;

  /// Meals at which each level starts; mirrors the backend's `ImpactLevels`.
  static const List<int> levelStarts = <int>[0, 10, 25, 50, 100];

  /// Shown when no account is signed in, so the demo profile looks lived-in.
  static const CustomerImpact demo = CustomerImpact(
    mealsRescued: 18,
    moneySaved: 72,
    co2AvoidedKg: 21.6,
    level: 2,
    mealsToNextLevel: 7,
  );

  /// Progress from the current level's start to the next one, 0–1.
  double get levelProgress {
    if (level >= levelStarts.length) {
      return 1;
    }
    final int start = levelStarts[(level - 1).clamp(0, levelStarts.length - 1)];
    final int span = levelStarts[level] - start;
    if (span <= 0) {
      return 1;
    }
    return ((span - mealsToNextLevel) / span).clamp(0.0, 1.0);
  }

  factory CustomerImpact.fromJson(Map<String, dynamic> json) {
    return CustomerImpact(
      mealsRescued: (json['mealsRescued'] as num?)?.toInt() ?? 0,
      moneySaved: (json['moneySaved'] as num?)?.toDouble() ?? 0,
      co2AvoidedKg: (json['co2AvoidedKg'] as num?)?.toDouble() ?? 0,
      level: (json['level'] as num?)?.toInt() ?? 1,
      mealsToNextLevel: (json['mealsToNextLevel'] as num?)?.toInt() ?? 0,
    );
  }
}
