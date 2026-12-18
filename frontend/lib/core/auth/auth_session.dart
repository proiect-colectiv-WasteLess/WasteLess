/// Authenticated account details returned by the WasteLess backend.
///
/// Mirrors the `UserView` contract from `/api/v1/auth/*` and `/api/v1/users/me`.
class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.firstName,
    required this.lastName,
    this.phone,
    this.avatarUrl,
    this.preferredLocale,
    this.status = 'ACTIVE',
    this.emailVerified = false,
    this.roles = const <String>[],
    this.locationSharingEnabled = false,
    this.marketingOptIn = false,
    this.memberSince,
  });

  final String id;
  final String email;
  final String firstName;
  final String lastName;
  final String? phone;
  final String? avatarUrl;
  final String? preferredLocale;
  final String status;
  final bool emailVerified;
  final List<String> roles;
  final bool locationSharingEnabled;
  final bool marketingOptIn;
  final DateTime? memberSince;

  String get fullName {
    final String name = <String>[firstName, lastName]
        .map((String part) => part.trim())
        .where((String part) => part.isNotEmpty)
        .join(' ');
    return name.isEmpty ? email : name;
  }

  String get initials {
    final List<String> parts = fullName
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

  bool get isBusiness => roles.contains('ROLE_BUSINESS');

  bool get isClient => roles.contains('ROLE_CLIENT');

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      firstName: json['firstName'] as String? ?? '',
      lastName: json['lastName'] as String? ?? '',
      phone: json['phone'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      preferredLocale: json['preferredLocale'] as String?,
      status: json['status'] as String? ?? 'ACTIVE',
      emailVerified: json['emailVerified'] as bool? ?? false,
      roles:
          (json['roles'] as List<dynamic>?)
              ?.map((dynamic role) => role.toString())
              .toList(growable: false) ??
          const <String>[],
      locationSharingEnabled: json['locationSharingEnabled'] as bool? ?? false,
      marketingOptIn: json['marketingOptIn'] as bool? ?? false,
      memberSince: DateTime.tryParse(json['memberSince'] as String? ?? ''),
    );
  }
}

/// A successful login: bearer tokens plus the signed-in account.
class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.tokenType,
    required this.user,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final String tokenType;
  final AuthUser user;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final Object? rawUser = json['user'];
    return AuthSession(
      accessToken: json['accessToken'] as String? ?? '',
      refreshToken: json['refreshToken'] as String? ?? '',
      expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 0,
      tokenType: json['tokenType'] as String? ?? 'Bearer',
      user: rawUser is Map<String, dynamic>
          ? AuthUser.fromJson(rawUser)
          : const AuthUser(id: '', email: '', firstName: '', lastName: ''),
    );
  }
}

/// A user-facing authentication failure with a backend-provided message.
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}
