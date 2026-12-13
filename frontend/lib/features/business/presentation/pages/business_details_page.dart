import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/router/app_routes.dart';
import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/business_api.dart';
import '../../domain/models/business_profile.dart';
import '../widgets/business_async_state.dart';
import '../widgets/business_form.dart';

/// Editor for the public business profile.
///
/// Maps one-to-one onto `PATCH /api/v1/businesses/me`, so the data shown on
/// the dashboard and used when publishing offers stays in sync with the
/// backend. Pickup addresses are managed on [AppRoutes.businessLocations].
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
  final TextEditingController _logoUrl = TextEditingController();
  final TextEditingController _coverUrl = TextEditingController();

  AppStore? _store;
  bool _prefilled = false;
  bool _savingProfile = false;
  String? _profileError;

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
    _logoUrl.dispose();
    _coverUrl.dispose();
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
    _logoUrl.text = profile?.logoUrl ?? '';
    _coverUrl.text = profile?.coverUrl ?? '';

    setState(() => _prefilled = true);
  }

  bool _isHttpUrl(String value) {
    final Uri? uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Future<void> _saveProfile() async {
    final AppStore? store = _store;
    if (store == null || !store.isApiBusiness) {
      return;
    }

    final String name = _name.text.trim();
    final String email = _email.text.trim();
    final String logoUrl = _logoUrl.text.trim();
    final String coverUrl = _coverUrl.text.trim();
    String? error;
    if (name.isEmpty) {
      error = 'Enter your business name.';
    } else if (email.isNotEmpty &&
        (!email.contains('@') || !email.contains('.'))) {
      error = 'Enter a valid email address.';
    } else if (logoUrl.isNotEmpty && !_isHttpUrl(logoUrl)) {
      error = 'Enter a logo URL starting with http:// or https://.';
    } else if (coverUrl.isNotEmpty && !_isHttpUrl(coverUrl)) {
      error = 'Enter a cover image URL starting with http:// or https://.';
    }
    if (error != null) {
      setState(() => _profileError = error);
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
        'logoUrl': logoUrl,
        'coverUrl': coverUrl,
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

  @override
  Widget build(BuildContext context) {
    final AppStore store = AppStoreScope.of(context);
    final bool editable = store.isApiBusiness;
    final String? dataError = store.profileError;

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
                  const BusinessPageHeader(title: 'Business details'),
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
                                'business details.',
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
                            logoUrl: _logoUrl,
                            coverUrl: _coverUrl,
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
                        const _LocationsShortcut(),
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

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.name,
    required this.email,
    required this.phone,
    required this.vat,
    required this.description,
    required this.logoUrl,
    required this.coverUrl,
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
  final TextEditingController logoUrl;
  final TextEditingController coverUrl;
  final bool enabled;
  final bool saving;
  final String? error;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return BusinessFormSection(
      title: 'Business profile',
      subtitle: 'These details appear to customers browsing your offers.',
      children: <Widget>[
        BusinessFormField(
          label: 'Business name',
          controller: name,
          enabled: enabled,
        ),
        const SizedBox(height: 11),
        BusinessFormField(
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
              child: BusinessFormField(
                label: 'Phone',
                controller: phone,
                enabled: enabled,
                keyboardType: TextInputType.phone,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BusinessFormField(
                label: 'VAT number',
                controller: vat,
                enabled: enabled,
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        BusinessFormField(
          label: 'About your business',
          controller: description,
          enabled: enabled,
          minLines: 3,
          maxLines: 5,
        ),
        const SizedBox(height: 11),
        BusinessFormField(
          label: 'Logo URL (optional)',
          controller: logoUrl,
          enabled: enabled,
          keyboardType: TextInputType.url,
          hint: 'https://example.com/logo.png',
        ),
        const SizedBox(height: 11),
        BusinessFormField(
          label: 'Cover image URL (optional)',
          controller: coverUrl,
          enabled: enabled,
          keyboardType: TextInputType.url,
          hint: 'https://example.com/cover.jpg',
        ),
        if (error != null) ...<Widget>[
          const SizedBox(height: 10),
          BusinessFormError(message: error!),
        ],
        const SizedBox(height: 14),
        BusinessFormSaveButton(
          label: 'Save business details',
          enabled: enabled,
          saving: saving,
          onPressed: onSave,
        ),
      ],
    );
  }
}

class _LocationsShortcut extends StatelessWidget {
  const _LocationsShortcut();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () =>
            Navigator.of(context).pushNamed(AppRoutes.businessLocations),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 33,
                height: 33,
                decoration: BoxDecoration(
                  color: AppColors.sageTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.location_on_outlined,
                  size: 18,
                  color: AppColors.forest,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Pickup locations',
                      style: AppTypography.style(
                        size: 12.5,
                        weight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Add or edit the addresses customers collect from.',
                      style: AppTypography.style(
                        size: 10,
                        height: 1.35,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
