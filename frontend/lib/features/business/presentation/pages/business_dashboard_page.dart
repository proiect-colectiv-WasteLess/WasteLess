import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/router/app_routes.dart';
import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/business_api.dart';
import '../../domain/models/business_dashboard_summary.dart';
import '../../domain/models/business_offer.dart';
import '../widgets/business_async_state.dart';
import '../widgets/business_header.dart';
import '../widgets/create_offer_button.dart';
import '../widgets/offer_card.dart';
import '../widgets/offer_dialogs.dart';
import '../widgets/revenue_card.dart';
import '../widgets/stat_tile.dart';

/// Home tab of the business area: performance snapshot plus offer management.
class BusinessDashboardPage extends StatefulWidget {
  const BusinessDashboardPage({super.key});

  @override
  State<BusinessDashboardPage> createState() => _BusinessDashboardPageState();
}

class _BusinessDashboardPageState extends State<BusinessDashboardPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppStoreScope.read(context).ensureBusinessDataLoaded();
      }
    });
  }

  void _createOffer() {
    Navigator.of(context).pushNamed(AppRoutes.createOffer);
  }

  void _openNotifications() {
    showAppSnackBar(context, "You're all caught up.");
  }

  Future<void> _viewOffer(BusinessOffer offer) async {
    final OfferDetailsAction? action = await showOfferDetails(context, offer);
    if (!mounted || action == null) {
      return;
    }

    switch (action) {
      case OfferDetailsAction.edit:
        await _editOffer(offer);
        break;
      case OfferDetailsAction.delete:
        await _deleteOffer(offer);
        break;
    }
  }

  Future<void> _editOffer(BusinessOffer offer) async {
    final AppStore store = AppStoreScope.read(context);
    final BusinessOffer? updated = await showEditOfferDialog(
      context,
      offer,
      allowStockEdit: !store.isApiBusiness,
    );
    if (!mounted || updated == null) {
      return;
    }

    try {
      await AppStoreScope.read(context).updateOffer(updated);
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, '“${updated.title}” updated.');
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, error.message);
    }
  }

  Future<void> _deleteOffer(BusinessOffer offer) async {
    final bool confirmed = await confirmDeleteOffer(context, offer);
    if (!mounted || !confirmed) {
      return;
    }

    try {
      await AppStoreScope.read(context).deleteOffer(offer.id);
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, '“${offer.title}” deleted.');
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, error.message);
    }
  }

  Future<void> _togglePause(BusinessOffer offer) async {
    try {
      await AppStoreScope.read(context).toggleOfferPaused(offer.id);
      if (!mounted) {
        return;
      }
      showAppSnackBar(
        context,
        offer.isPaused
            ? '“${offer.title}” is live again.'
            : '“${offer.title}” paused.',
      );
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, error.message);
    }
  }

  Future<void> _refresh() =>
      AppStoreScope.read(context).loadBusinessData(force: true);

  @override
  Widget build(BuildContext context) {
    final AppStore store = AppStoreScope.of(context);
    final List<BusinessOffer> offers = store.offers;
    final BusinessDashboardSummary? dashboard = store.businessDashboard;
    final String? error = store.offersError ?? store.dashboardError;
    final bool loading =
        store.businessLoading && dashboard == null && offers.isEmpty;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: AppColors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSpacing.contentMaxWidth,
            ),
            child: RefreshIndicator(
              color: AppColors.forest,
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pageGutter,
                  8,
                  AppSpacing.pageGutter,
                  28,
                ),
                children: <Widget>[
                  BusinessHeader(
                    businessName: store.businessDisplayName,
                    initials: store.businessInitials,
                    onNotificationsPressed: _openNotifications,
                  ),
                  const SizedBox(height: 20),
                  if (loading)
                    const BusinessLoadingState(label: 'Loading your dashboard…')
                  else ...<Widget>[
                    RevenueCard(
                      revenueLabel:
                          dashboard?.revenueLabel ??
                          (store.isApiBusiness ? '€0.00' : '€284.40'),
                      caption: _revenueCaption(dashboard, store.isApiBusiness),
                      trendLabel: store.isApiBusiness ? null : '18%',
                      showChart: !store.isApiBusiness,
                    ),
                    const SizedBox(height: 14),
                    _StatsGrid(
                      activeOffers:
                          dashboard?.activeOffers ?? store.activeOffers.length,
                      productsSold: dashboard?.productsSold,
                      wasteAvoided: dashboard?.wasteAvoidedLabel,
                      commission: dashboard?.commissionLabel,
                      isLive: store.isApiBusiness,
                    ),
                  ],
                  const SizedBox(height: 18),
                  CreateOfferButton(onPressed: _createOffer),
                  const SizedBox(height: 26),
                  _OffersHeader(count: offers.length),
                  const SizedBox(height: 12),
                  if (error != null) ...<Widget>[
                    BusinessErrorCard(
                      message: error,
                      onRetry: _refresh,
                      compact: true,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (loading)
                    const BusinessLoadingState(label: 'Loading your offers…')
                  else if (offers.isEmpty)
                    const _EmptyOffers()
                  else
                    for (final BusinessOffer offer in offers) ...<Widget>[
                      OfferCard(
                        offer: offer,
                        onView: () => _viewOffer(offer),
                        onEdit: () => _editOffer(offer),
                        onTogglePause: () => _togglePause(offer),
                        onDelete: () => _deleteOffer(offer),
                      ),
                      const SizedBox(height: 12),
                    ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _revenueCaption(BusinessDashboardSummary? dashboard, bool isLive) {
    if (!isLive) {
      return 'Paid out from 24 rescues this week';
    }
    final int sold = dashboard?.productsSold ?? 0;
    if (sold == 0) {
      return 'No completed sales yet today';
    }
    return 'Paid out from $sold ${sold == 1 ? 'rescue' : 'rescues'} today';
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({
    required this.activeOffers,
    this.productsSold,
    this.wasteAvoided,
    this.commission,
    this.isLive = false,
  });

  final int activeOffers;
  final int? productsSold;
  final String? wasteAvoided;
  final String? commission;
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: StatTile(
                icon: Icons.shopping_bag_outlined,
                value: isLive ? '${productsSold ?? 0}' : '42',
                label: 'Products sold',
                iconBackground: AppColors.sageTint,
                iconColor: AppColors.forest,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StatTile(
                icon: Icons.eco_outlined,
                value: isLive ? (wasteAvoided ?? '0.0kg') : '18.6kg',
                label: 'Waste avoided',
                iconBackground: AppColors.glowTint,
                iconColor: AppColors.forest,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: StatTile(
                icon: Icons.local_offer_outlined,
                value: '$activeOffers',
                label: 'Active offers',
                iconBackground: AppColors.amberTint,
                iconColor: AppColors.amberInk,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StatTile(
                icon: Icons.euro_rounded,
                value: isLive ? (commission ?? '€0.00') : '€31.60',
                label: 'Commission',
                iconBackground: AppColors.infoTint,
                iconColor: AppColors.info,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _OffersHeader extends StatelessWidget {
  const _OffersHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          'Active Offers',
          style: AppTypography.style(
            size: 19,
            weight: FontWeight.w800,
            letterSpacing: -0.45,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.sageTint,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '$count',
            style: AppTypography.style(
              size: 11,
              weight: FontWeight.w800,
              color: AppColors.forest,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyOffers extends StatelessWidget {
  const _EmptyOffers();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.sageTint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.eco_rounded,
              size: 22,
              color: AppColors.forest,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'No active offers yet',
            textAlign: TextAlign.center,
            style: AppTypography.style(
              size: 15,
              weight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Create an offer to start rescuing food today.',
            textAlign: TextAlign.center,
            style: AppTypography.style(
              size: 12.5,
              height: 1.45,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}
