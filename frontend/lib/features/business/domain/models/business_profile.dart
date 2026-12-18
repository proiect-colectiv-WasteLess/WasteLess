/// A pickup location owned by a business.
///
/// Mirrors the `BusinessLocation` entity returned by
/// `/api/v1/businesses/me/locations`.
class BusinessLocation {
  const BusinessLocation({
    required this.id,
    this.label,
    this.addressLine1 = '',
    this.addressLine2,
    this.city = '',
    this.postalCode,
    this.countryCode = '',
    this.latitude,
    this.longitude,
    this.isPrimary = false,
  });

  final String id;
  final String? label;
  final String addressLine1;
  final String? addressLine2;
  final String city;
  final String? postalCode;
  final String countryCode;
  final double? latitude;
  final double? longitude;
  final bool isPrimary;

  bool get isEmptyAddress => addressLine1.trim().isEmpty || city.trim().isEmpty;

  String get title {
    final String value = (label ?? '').trim();
    if (value.isNotEmpty) {
      return value;
    }
    return city.trim().isEmpty ? 'Pickup location' : city.trim();
  }

  String get subtitle {
    final List<String> parts = <String>[
      addressLine1.trim(),
      city.trim(),
      countryCode.trim(),
    ].where((String part) => part.isNotEmpty).toList(growable: false);
    return parts.join(', ');
  }

  BusinessLocation copyWith({bool? isPrimary}) {
    return BusinessLocation(
      id: id,
      label: label,
      addressLine1: addressLine1,
      addressLine2: addressLine2,
      city: city,
      postalCode: postalCode,
      countryCode: countryCode,
      latitude: latitude,
      longitude: longitude,
      isPrimary: isPrimary ?? this.isPrimary,
    );
  }

  factory BusinessLocation.fromJson(Map<String, dynamic> json) {
    return BusinessLocation(
      id: json['id']?.toString() ?? '',
      label: json['label'] as String?,
      addressLine1: json['addressLine1'] as String? ?? '',
      addressLine2: json['addressLine2'] as String?,
      city: json['city'] as String? ?? '',
      postalCode: json['postalCode'] as String?,
      countryCode: json['countryCode'] as String? ?? '',
      latitude: _toDouble(json['latitude']),
      longitude: _toDouble(json['longitude']),
      isPrimary:
          json['isPrimary'] as bool? ?? json['primary'] as bool? ?? false,
    );
  }
}

/// The private business account returned by `GET /api/v1/businesses/me`.
class BusinessProfile {
  const BusinessProfile({
    required this.id,
    required this.name,
    this.slug = '',
    this.description = '',
    this.phone = '',
    this.email = '',
    this.logoUrl,
    this.coverUrl,
    this.vatNumber,
    this.ratingAvg,
    this.ratingCount = 0,
    this.isVerified = false,
    this.status = 'ACTIVE',
    this.primaryLocation,
  });

  final String id;
  final String name;
  final String slug;
  final String description;
  final String phone;
  final String email;
  final String? logoUrl;
  final String? coverUrl;
  final String? vatNumber;
  final double? ratingAvg;
  final int ratingCount;
  final bool isVerified;
  final String status;
  final BusinessLocation? primaryLocation;

  String get initials {
    final List<String> parts = name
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

  factory BusinessProfile.fromJson(Map<String, dynamic> json) {
    final Object? location = json['primaryLocation'];
    return BusinessProfile(
      id: json['id']?.toString() ?? '',
      name: (json['name'] as String? ?? '').trim(),
      slug: json['slug'] as String? ?? '',
      description: json['description'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String? ?? '',
      logoUrl: json['logoUrl'] as String?,
      coverUrl: json['coverUrl'] as String?,
      vatNumber: json['vatNumber'] as String?,
      ratingAvg: _toDouble(json['ratingAvg']),
      ratingCount: (json['ratingCount'] as num?)?.toInt() ?? 0,
      isVerified:
          json['isVerified'] as bool? ?? json['verified'] as bool? ?? false,
      status: json['status'] as String? ?? 'ACTIVE',
      primaryLocation: location is Map<String, dynamic>
          ? BusinessLocation.fromJson(location)
          : null,
    );
  }
}

double? _toDouble(Object? value) {
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value);
  }
  return null;
}
