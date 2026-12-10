import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/business_api.dart';
import '../../domain/models/business_profile.dart';
import '../widgets/business_async_state.dart';

/// Editor for the business profile and its primary pickup address.
///
/// Both sections map one-to-one onto `PATCH /api/v1/businesses/me` and
/// `PUT /api/v1/businesses/me/location`, so the data shown on the dashboard
/// and used when publishing offers stays in sync with the backend.
class BusinessDetailsPage extends StatefulWidget {
  const BusinessDetailsPage({super.key});

  @override
  State<BusinessDetailsPage> createState() => _BusinessDetailsPageState();
}

class _BusinessDetailsPageState extends State<BusinessDetailsPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _vat = TextEditingController();
  final TextEditingController _description = TextEditingController();

  final TextEditingController _label = TextEditingController();
  final TextEditingController _address1 = TextEditingController();
  final TextEditingController _address2 = TextEditingController();
  final TextEditingController _city = TextEditingController();
  final TextEditingController _postalCode = TextEditingController();
  final TextEditingController _country = TextEditingController(text: 'RO');
  final TextEditingController _latitude = TextEditingController();
  final TextEditingController _longitude = TextEditingController();

  AppStore? _store;
  bool _prefilled = false;
  bool _savingProfile = false;
  bool _savingLocation = false;
  String? _profileError;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final AppStore store = AppStoreScope.read(context);
      _store = store;
      store.addListener(_onStoreChanged);
      store.ensureBusinessDataLoaded();
      _fillFromStore(store);
    });
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _vat.dispose();
    _description.dispose();
    _label.dispose();
    _address1.dispose();
    _address2.dispose();
    _city.dispose();
    _postalCode.dispose();
    _country.dispose();
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (!mounted || _prefilled) {
      return;
    }
    final AppStore? store = _store;
    if (store != null) {
      _fillFromStore(store);
    }
  }

  Future<void> _refresh() async {
    final AppStore? store = _store;
    if (store == null) {
      return;
    }
    await store.loadBusinessData(force: true);
    if (!mounted) {
      return;
    }
    setState(() => _prefilled = false);
    _fillFromStore(store);
  }

  void _fillFromStore(AppStore store) {
    final BusinessProfile? profile = store.businessProfile;
    final bool ready =
        !store.isApiBusiness || profile != null || store.businessLoaded;
    if (!ready) {
      return;
    }

    _name.text = profile?.name ?? store.businessDisplayName;
    _email.text = profile?.email ?? store.businessDisplayEmail;
    _phone.text = profile?.phone ?? '';
    _vat.text = profile?.vatNumber ?? '';
    _description.text = profile?.description ?? '';

    final BusinessLocation? location =
        store.primaryLocation ?? profile?.primaryLocation;
    _label.text = location?.label ?? '';
    _address1.text = location?.addressLine1 ?? '';
    _address2.text = location?.addressLine2 ?? '';
    _city.text = location?.city ?? '';
    _postalCode.text = location?.postalCode ?? '';
    _country.text = (location?.countryCode ?? '').isEmpty
        ? 'RO'
        : location!.countryCode;
    _latitude.text = location?.latitude?.toString() ?? '';
    _longitude.text = location?.longitude?.toString() ?? '';

    setState(() => _prefilled = true);
  }

  Future<void> _saveProfile() async {
    final AppStore? store = _store;
    if (store == null || !store.isApiBusiness) {
      return;
    }

    final String name = _name.text.trim();
    final String email = _email.text.trim();
    if (name.isEmpty) {
      setState(() => _profileError = 'Enter your business name.');
      return;
    }
    if (email.isNotEmpty && (!email.contains('@') || !email.contains('.'))) {
      setState(() => _profileError = 'Enter a valid email address.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _savingProfile = true;
      _profileError = null;
    });
    try {
      await store.updateBusinessProfile(<String, Object?>{
        'name': name,
        'email': email,
        'phone': _phone.text.trim(),
        'vatNumber': _vat.text.trim(),
        'description': _description.text.trim(),
      });
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, 'Business details saved.');
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _profileError = error.message);
    } finally {
      if (mounted) {
        setState(() => _savingProfile = false);
      }
    }
  }

  Future<void> _saveLocation() async {
    final AppStore? store = _store;
    if (store == null || !store.isApiBusiness) {
      return;
    }

    final String address1 = _address1.text.trim();
    final String city = _city.text.trim();
    final String country = _country.text.trim().toUpperCase();
    final double? latitude = double.tryParse(
      _latitude.text.trim().replaceAll(',', '.'),
    );
    final double? longitude = double.tryParse(
      _longitude.text.trim().replaceAll(',', '.'),
    );
    String? error;
    if (address1.isEmpty) {
      error = 'Enter the street and number of your pickup address.';
    } else if (city.isEmpty) {
      error = 'Enter the city of your pickup address.';
    } else if (!RegExp(r'^[A-Za-z]{2}$').hasMatch(country)) {
      error = 'Use a two-letter country code, such as RO.';
    } else if (country == 'ZZ') {
      error = 'Enter the country where customers pick up their orders.';
    } else if (latitude == null || latitude < -90 || latitude > 90) {
      error = 'Enter a latitude between -90 and 90.';
    } else if (longitude == null || longitude < -180 || longitude > 180) {
      error = 'Enter a longitude between -180 and 180.';
    }
    if (error != null) {
      setState(() => _locationError = error);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _savingLocation = true;
      _locationError = null;
    });
    try {
      await store.savePrimaryLocation(<String, Object?>{
        'label': _label.text.trim(),
        'addressLine1': address1,
        'addressLine2': _address2.text.trim(),
        'city': city,
        'postalCode': _postalCode.text.trim(),
        'countryCode': country,
        'latitude': double.parse(latitude!.toStringAsFixed(6)),
        'longitude': double.parse(longitude!.toStringAsFixed(6)),
        'isPrimary': true,
      });
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, 'Pickup address saved.');
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _locationError = error.message);
    } finally {
      if (mounted) {
        setState(() => _savingLocation = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStore store = AppStoreScope.of(context);
    final bool editable = store.isApiBusiness;
    final String? dataError = store.profileError ?? store.locationsError;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: AppColors.cream,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.contentMaxWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const _PageHeader(),
                  Expanded(
                    child: ListView(
                      physics: const ClampingScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      children: <Widget>[
                        if (!editable) ...<Widget>[
                          const BusinessInlineError(
                            message:
                                'Sign in with a business account to edit your '
                                'details and pickup address.',
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (dataError != null) ...<Widget>[
                          BusinessErrorCard(
                            message: dataError,
                            onRetry: _refresh,
                            compact: true,
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (!store.isApiBusiness || _prefilled)
                          _ProfileSection(
                            name: _name,
                            email: _email,
                            phone: _phone,
                            vat: _vat,
                            description: _description,
                            enabled: editable && !_savingProfile,
                            saving: _savingProfile,
                            error: _profileError,
                            onSave: _saveProfile,
                          )
                        else
                          const BusinessLoadingState(
                            label: 'Loading business details…',
                          ),
                        const SizedBox(height: 16),
                        if (!store.isApiBusiness || _prefilled)
                          _LocationSection(
                            label: _label,
                            address1: _address1,
                            address2: _address2,
                            city: _city,
                            postalCode: _postalCode,
                            country: _country,
                            latitude: _latitude,
                            longitude: _longitude,
                            enabled: editable && !_savingLocation,
                            saving: _savingLocation,
                            error: _locationError,
                            onSave: _saveLocation,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageHeader extends StatelessWidget {
  const _PageHeader();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
      child: SizedBox(
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            const Align(
              alignment: Alignment.centerLeft,
              child: AppBackButton(),
            ),
            Text(
              'Business details',
              style: AppTypography.style(
                size: 18,
                weight: FontWeight.w800,
                letterSpacing: -0.5,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.name,
    required this.email,
    required this.phone,
    required this.vat,
    required this.description,
    required this.enabled,
    required this.saving,
    required this.error,
    required this.onSave,
  });

  final TextEditingController name;
  final TextEditingController email;
  final TextEditingController phone;
  final TextEditingController vat;
  final TextEditingController description;
  final bool enabled;
  final bool saving;
  final String? error;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: 'Business profile',
      subtitle: 'These details appear to customers browsing your offers.',
      children: <Widget>[
        _LabeledField(
          label: 'Business name',
          controller: name,
          enabled: enabled,
        ),
        const SizedBox(height: 11),
        _LabeledField(
          label: 'Contact email',
          controller: email,
          enabled: enabled,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 11),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _LabeledField(
                label: 'Phone',
                controller: phone,
                enabled: enabled,
                keyboardType: TextInputType.phone,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _LabeledField(
                label: 'VAT number',
                controller: vat,
                enabled: enabled,
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        _LabeledField(
          label: 'About your business',
          controller: description,
          enabled: enabled,
          minLines: 3,
          maxLines: 5,
        ),
        if (error != null) ...<Widget>[
          const SizedBox(height: 10),
          _InlineError(message: error!),
        ],
        const SizedBox(height: 14),
        _SaveButton(
          label: 'Save business details',
          enabled: enabled,
          saving: saving,
          onPressed: onSave,
        ),
      ],
    );
  }
}

class _LocationSection extends StatelessWidget {
  const _LocationSection({
    required this.label,
    required this.address1,
    required this.address2,
    required this.city,
    required this.postalCode,
    required this.country,
    required this.latitude,
    required this.longitude,
    required this.enabled,
    required this.saving,
    required this.error,
    required this.onSave,
  });

  final TextEditingController label;
  final TextEditingController address1;
  final TextEditingController address2;
  final TextEditingController city;
  final TextEditingController postalCode;
  final TextEditingController country;
  final TextEditingController latitude;
  final TextEditingController longitude;
  final bool enabled;
  final bool saving;
  final String? error;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: 'Pickup address',
      subtitle:
          'Customers collect their orders here, and every published offer '
          'needs a complete address.',
      children: <Widget>[
        _LabeledField(
          label: 'Location label (optional)',
          controller: label,
          enabled: enabled,
          hint: 'e.g. Main bakery',
        ),
        const SizedBox(height: 11),
        _LabeledField(
          label: 'Street and number',
          controller: address1,
          enabled: enabled,
          hint: '12 Baker Street',
        ),
        const SizedBox(height: 11),
        _LabeledField(
          label: 'Apartment, floor (optional)',
          controller: address2,
          enabled: enabled,
        ),
        const SizedBox(height: 11),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              flex: 3,
              child: _LabeledField(
                label: 'City',
                controller: city,
                enabled: enabled,
                hint: 'Bucharest',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: _LabeledField(
                label: 'Postal code',
                controller: postalCode,
                enabled: enabled,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: _LabeledField(
                label: 'Country',
                controller: country,
                enabled: enabled,
                textCapitalization: TextCapitalization.characters,
                hint: 'RO',
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _LabeledField(
                label: 'Latitude',
                controller: latitude,
                enabled: enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                hint: '44.4268',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _LabeledField(
                label: 'Longitude',
                controller: longitude,
                enabled: enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                hint: '26.1025',
              ),
            ),
          ],
        ),
        if (error != null) ...<Widget>[
          const SizedBox(height: 10),
          _InlineError(message: error!),
        ],
        const SizedBox(height: 14),
        _SaveButton(
          label: 'Save pickup address',
          enabled: enabled,
          saving: saving,
          onPressed: onSave,
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: AppColors.cardShadow,
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: AppTypography.style(
              size: 15,
              weight: FontWeight.w800,
              letterSpacing: -0.3,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: AppTypography.style(
              size: 11,
              height: 1.4,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    required this.controller,
    required this.enabled,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.sentences,
    this.hint,
    this.minLines,
    this.maxLines = 1,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final String? hint;
  final int? minLines;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Text(
            label,
            style: AppTypography.style(
              size: 10,
              weight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ),
        TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          textCapitalization: textCapitalization,
          minLines: minLines,
          maxLines: maxLines,
          style: AppTypography.style(
            size: 13,
            weight: FontWeight.w600,
            color: AppColors.ink,
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: enabled ? AppColors.white : AppColors.canvas,
            hintText: hint,
            hintStyle: AppTypography.style(
              size: 12.5,
              weight: FontWeight.w500,
              color: AppColors.mist,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            border: _border(AppColors.divider),
            enabledBorder: _border(AppColors.divider),
            disabledBorder: _border(AppColors.divider),
            focusedBorder: _border(AppColors.forest, width: 1.4),
          ),
        ),
      ],
    );
  }

  OutlineInputBorder _border(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: BorderSide(color: color, width: width),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(
            Icons.error_outline_rounded,
            size: 15,
            color: AppColors.danger,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: AppTypography.style(
                size: 11,
                height: 1.4,
                weight: FontWeight.w600,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.label,
    required this.enabled,
    required this.saving,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final bool saving;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.forest,
          foregroundColor: AppColors.white,
          disabledBackgroundColor: AppColors.divider,
          disabledForegroundColor: AppColors.muted,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        child: saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.white,
                ),
              )
            : Text(
                label,
                style: AppTypography.style(
                  size: 13,
                  weight: FontWeight.w700,
                  color: enabled ? AppColors.white : AppColors.muted,
                ),
              ),
      ),
    );
  }
}
