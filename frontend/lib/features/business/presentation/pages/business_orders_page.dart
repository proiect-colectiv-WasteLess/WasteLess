import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/business_api.dart';
import '../../domain/models/business_order.dart';
import '../widgets/business_async_state.dart';
import '../widgets/order_card.dart';
import '../widgets/order_tabs.dart';
import '../widgets/order_validation_sheet.dart';

/// Orders tab: active pickups and the completed-order archive.
///
/// Both lists come from the shared store, so a customer order or a pickup
/// validated elsewhere is reflected here immediately.
class BusinessOrdersPage extends StatefulWidget {
  const BusinessOrdersPage({super.key});

  @override
  State<BusinessOrdersPage> createState() => _BusinessOrdersPageState();
}

class _BusinessOrdersPageState extends State<BusinessOrdersPage> {
  int _selectedTab = 0;
  String? _validatingOrderId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppStoreScope.read(context).ensureBusinessDataLoaded();
      }
    });
  }

  Future<void> _validateOrder(BusinessOrder order) async {
    final bool confirmed = await showOrderValidationSheet(context, order);
    if (!mounted || !confirmed) {
      return;
    }

    setState(() => _validatingOrderId = order.id);
    try {
      await AppStoreScope.read(context).validatePickup(order, order.code);
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, 'Order #${order.id} completed.');
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, error.message);
    } finally {
      if (mounted) {
        setState(() => _validatingOrderId = null);
      }
    }
  }

  Future<void> _refresh() =>
      AppStoreScope.read(context).loadBusinessData(force: true);

  @override
  Widget build(BuildContext context) {
    final AppStore store = AppStoreScope.of(context);
    final List<BusinessOrder> activeOrders = store.activeOrders;
    final List<BusinessOrder> completedOrders = store.archivedOrders;
    final List<BusinessOrder> visibleOrders = _selectedTab == 0
        ? activeOrders
        : completedOrders;
    final String? error = store.ordersError;
    final bool loading = store.businessLoading && store.orders.isEmpty;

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
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                  child: Text(
                    'Order management',
                    textAlign: TextAlign.center,
                    style: AppTypography.style(
                      size: 20,
                      weight: FontWeight.w800,
                      letterSpacing: -0.55,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OrderTabs(
                    activeCount: activeOrders.length,
                    selectedIndex: _selectedTab,
                    onSelected: (int index) =>
                        setState(() => _selectedTab = index),
                  ),
                ),
                const SizedBox(height: 14),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: BusinessErrorCard(
                      message: error,
                      onRetry: _refresh,
                      compact: true,
                    ),
                  ),
                Expanded(
                  child: loading
                      ? const BusinessLoadingState(
                          label: 'Loading your orders…',
                        )
                      : visibleOrders.isEmpty
                      ? _OrdersEmptyState(completed: _selectedTab == 1)
                      : RefreshIndicator(
                          color: AppColors.forest,
                          onRefresh: _refresh,
                          child: ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                            itemCount: visibleOrders.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (BuildContext context, int index) {
                              final BusinessOrder order = visibleOrders[index];
                              return OrderCard(
                                order: order,
                                onValidate:
                                    order.isCompleted ||
                                        order.isCanceled ||
                                        _validatingOrderId != null
                                    ? null
                                    : () => _validateOrder(order),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OrdersEmptyState extends StatelessWidget {
  const _OrdersEmptyState({required this.completed});

  final bool completed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 58,
              height: 58,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.sageTint,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                completed ? Icons.task_alt_rounded : Icons.receipt_long_rounded,
                size: 27,
                color: AppColors.forest,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              completed ? 'No completed orders yet' : 'No active orders',
              textAlign: TextAlign.center,
              style: AppTypography.style(
                size: 17,
                weight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              completed
                  ? 'Validated pickups will be archived here.'
                  : 'New customer orders will show up here.',
              textAlign: TextAlign.center,
              style: AppTypography.style(
                size: 12.5,
                height: 1.45,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
