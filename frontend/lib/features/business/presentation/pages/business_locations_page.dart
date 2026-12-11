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

enum _LocationAction { edit, primary, delete }

/// Lists every pickup location owned by the signed-in business.
///
/// Locations are the same records used when publishing offers and when
/// customers collect orders, so this page is the single place to add, edit,
/// promote or remove them.
class BusinessLocationsPage extends StatefulWidget {
  const BusinessLocationsPage({super.key});

  @override
  State<BusinessLocationsPage> createState() => _BusinessLocationsPageState();
}

class _BusinessLocationsPageState extends State<BusinessLocationsPage> {
  String? _busyId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppStoreScope.read(context).ensureBusinessDataLoaded();
      }
    });
  }

  Future<void> _refresh() =>
      AppStoreScope.read(context).loadBusinessData(force: true);

  Future<void> _openForm([BusinessLocation? location]) async {
    await Navigator.of(
      context,
    ).pushNamed(AppRoutes.businessLocationForm, arguments: location);
  }

  Future<void> _makePrimary(BusinessLocation location) async {
    final AppStore store = AppStoreScope.read(context);
    setState(() => _busyId = location.id);
    try {
      await store.setPrimaryLocation(location.id);
      if (mounted) {
        showAppSnackBar(
          context,
          '${location.title} is now your primary pickup point.',
        );
      }
    } on BusinessApiException catch (error) {
      if (mounted) {
        showAppSnackBar(context, error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _busyId = null);
      }
    }
  }

  Future<void> _delete(BusinessLocation location) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      barrierColor: AppColors.forestDeep.withValues(alpha: 0.45),
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: AppColors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Delete location?',
          style: AppTypography.style(
            size: 18,
            weight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        content: Text(
          '${location.title} will stop appearing at checkout. Past offers and '
          'orders keep the address they were collected from.',
          style: AppTypography.style(
            size: 13.5,
            height: 1.5,
            color: AppColors.muted,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Cancel',
              style: AppTypography.style(
                size: 13.5,
                weight: FontWeight.w700,
                color: AppColors.muted,
              ),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            ),
            child: Text(
              'Delete location',
              style: AppTypography.style(
                size: 13,
                weight: FontWeight.w700,
                color: AppColors.white,
              ),
            ),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) {
      return;
    }

    final AppStore store = AppStoreScope.read(context);
    setState(() => _busyId = location.id);
    try {
      await store.deleteLocation(location.id);
      if (mounted) {
        showAppSnackBar(context, 'Pickup location deleted.');
      }
    } on BusinessApiException catch (error) {
      if (mounted) {
        showAppSnackBar(context, error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _busyId = null);
      }
    }
  }

  void _onAction(BusinessLocation location, _LocationAction action) {
    switch (action) {
      case _LocationAction.edit:
        _openForm(location);
      case _LocationAction.primary:
        _makePrimary(location);
      case _LocationAction.delete:
        _delete(location);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStore store = AppStoreScope.of(context);
    final bool editable = store.isApiBusiness;
    final bool loading = store.businessLoading && !store.businessLoaded;
    final List<BusinessLocation> locations = store.locations;
    final String? error = store.locationsError;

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
                  const BusinessPageHeader(title: 'Pickup locations'),
                  Expanded(
                    child: RefreshIndicator(
                      color: AppColors.forest,
                      onRefresh: _refresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: ClampingScrollPhysics(),
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                        children: <Widget>[
                          if (!editable) ...<Widget>[
                            const BusinessInlineError(
                              message:
                                  'Sign in with a business account to add and '
                                  'manage pickup locations.',
                            ),
                            const SizedBox(height: 14),
                          ],
                          if (editable && error != null) ...<Widget>[
                            BusinessErrorCard(
                              message: error,
                              onRetry: _refresh,
                              compact: true,
                            ),
                            const SizedBox(height: 14),
                          ],
                          if (editable && loading)
                            const BusinessLoadingState(
                              label: 'Loading pickup locations…',
                            )
                          else if (editable &&
                              locations.isEmpty &&
                              error == null)
                            _EmptyLocations(onAdd: _openForm)
                          else if (editable &&
                              locations.isNotEmpty) ...<Widget>[
                            _LocationsIntro(count: locations.length),
                            const SizedBox(height: 11),
                            for (final BusinessLocation location in locations)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _LocationCard(
                                  location: location,
                                  busy: _busyId == location.id,
                                  onAction: (action) =>
                                      _onAction(location, action),
                                ),
                              ),
                            const SizedBox(height: 6),
                            _AddLocationButton(onPressed: _openForm),
                          ],
                        ],
                      ),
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

class _LocationsIntro extends StatelessWidget {
  const _LocationsIntro({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.sageTint,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(
            Icons.storefront_outlined,
            size: 17,
            color: AppColors.forest,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              count == 1
                  ? 'You have one pickup location. It is used for every offer '
                        'you publish.'
                  : 'You have $count pickup locations. The primary one is '
                        'prefilled when you publish an offer.',
              style: AppTypography.style(
                size: 11,
                height: 1.4,
                weight: FontWeight.w500,
                color: AppColors.forest,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({
    required this.location,
    required this.busy,
    required this.onAction,
  });

  final BusinessLocation location;
  final bool busy;
  final ValueChanged<_LocationAction> onAction;

  @override
  Widget build(BuildContext context) {
    final String? label = location.label?.trim();
    final String title = (label != null && label.isNotEmpty)
        ? label
        : location.title;
    final String subtitle = location.subtitle;

    return Container(
      padding: const EdgeInsets.fromLTRB(13, 12, 7, 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: location.isPrimary ? AppColors.forest : AppColors.sageTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              location.isPrimary
                  ? Icons.place_rounded
                  : Icons.location_on_outlined,
              size: 19,
              color: location.isPrimary
                  ? AppColors.amberSoft
                  : AppColors.forest,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.style(
                          size: 13.5,
                          weight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    if (location.isPrimary) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.amberTint,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'PRIMARY',
                          style: AppTypography.style(
                            size: 8,
                            weight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: AppColors.amberInk,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (subtitle.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: AppTypography.style(
                      size: 11,
                      height: 1.35,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 2),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: SizedBox(
                width: 17,
                height: 17,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.forest,
                ),
              ),
            )
          else
            PopupMenuButton<_LocationAction>(
              tooltip: 'Location actions',
              color: AppColors.white,
              icon: const Icon(
                Icons.more_horiz_rounded,
                size: 20,
                color: AppColors.muted,
              ),
              onSelected: onAction,
              itemBuilder: (BuildContext context) =>
                  <PopupMenuEntry<_LocationAction>>[
                    PopupMenuItem<_LocationAction>(
                      value: _LocationAction.edit,
                      child: _MenuLabel(
                        icon: Icons.edit_outlined,
                        label: 'Edit location',
                      ),
                    ),
                    if (!location.isPrimary)
                      PopupMenuItem<_LocationAction>(
                        value: _LocationAction.primary,
                        child: _MenuLabel(
                          icon: Icons.place_outlined,
                          label: 'Set as primary',
                        ),
                      ),
                    PopupMenuItem<_LocationAction>(
                      value: _LocationAction.delete,
                      child: _MenuLabel(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete',
                        danger: true,
                      ),
                    ),
                  ],
            ),
        ],
      ),
    );
  }
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel({
    required this.icon,
    required this.label,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color color = danger ? AppColors.danger : AppColors.ink;
    return Row(
      children: <Widget>[
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 9),
        Text(
          label,
          style: AppTypography.style(
            size: 12,
            weight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _EmptyLocations extends StatelessWidget {
  const _EmptyLocations({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.sageTint,
              borderRadius: BorderRadius.circular(17),
            ),
            child: const Icon(
              Icons.add_location_alt_outlined,
              size: 25,
              color: AppColors.forest,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Add your pickup address',
            textAlign: TextAlign.center,
            style: AppTypography.style(
              size: 15,
              weight: FontWeight.w800,
              letterSpacing: -0.3,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Customers collect their orders here, and every published offer '
            'needs a complete address.',
            textAlign: TextAlign.center,
            style: AppTypography.style(
              size: 11.5,
              height: 1.45,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 15),
          _AddLocationButton(onPressed: onAdd),
        ],
      ),
    );
  }
}

class _AddLocationButton extends StatelessWidget {
  const _AddLocationButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.forest,
          foregroundColor: AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        icon: const Icon(Icons.add_rounded, size: 18),
        label: Text(
          'Add pickup location',
          style: AppTypography.style(
            size: 13,
            weight: FontWeight.w700,
            color: AppColors.white,
          ),
        ),
      ),
    );
  }
}
