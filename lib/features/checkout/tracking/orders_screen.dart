import 'package:collection/collection.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/addon_lines.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/domain/addon_rules.dart';
import '../../../core/domain/order_eta.dart';
import '../../../core/domain/order_status.dart';
import '../../../core/domain/product_pricing.dart';
import '../../../core/models/company.dart';
import '../../../core/models/order.dart';
import '../../../core/models/product.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/app_product_image.dart';
import '../../../core/widgets/back_to_admin_button.dart';
import '../../../core/widgets/modern_shimmer.dart';
import '../../../core/widgets/order_status_badge.dart';
import '../../auth/auth_cubit.dart';
import '../../auth/widgets/auth_bottom_sheet.dart';
import '../../checkout/cart/cart_cubit.dart';
import '../../marketplace/widgets/app_bar_cart_button.dart';
import '../../marketplace/widgets/marketplace_bottom_nav.dart';
import '../../marketplace/widgets/web_header.dart';
import '../../reviews/widgets/order_review_section.dart';

/// The shopper's order history.
///
/// Improvements over the previous version: status filters with live counts,
/// the real payable amount (including discount and delivery), item previews
/// and a cancel action for orders that have not been dispatched yet.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  /// Incremented whenever checkout places orders (or order list state must
  /// immediately reflect new orders across kept-alive tabs).
  static final ValueNotifier<int> ordersUpdated = ValueNotifier<int>(0);

  static void notifyOrdersUpdated() {
    ordersUpdated.value++;
  }

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  String _statusFilter = 'all';
  final Set<String> _cancellingOrderIds = <String>{};
  final Set<String> _expandedOrderIds = <String>{};

  // This tab is kept alive while others are shown, so the orders query is
  // opened once per signed-in account (not on every rebuild, which showed the
  // loader again), and dropped — with the filter — when the account changes.
  String? _ordersUserId;
  Stream<List<Order>>? _orders;

  @override
  void initState() {
    super.initState();
    OrdersScreen.ordersUpdated.addListener(_handleOrdersUpdated);
  }

  @override
  void dispose() {
    OrdersScreen.ordersUpdated.removeListener(_handleOrdersUpdated);
    super.dispose();
  }

  void _handleOrdersUpdated() {
    if (!mounted) return;
    setState(() {
      _statusFilter = 'all';
      if (_ordersUserId != null && _ordersUserId!.isNotEmpty) {
        _orders = repo.orders(userId: _ordersUserId!);
      }
    });
  }

  Stream<List<Order>> _ordersFor(String userId) {
    if (_ordersUserId != userId) {
      _ordersUserId = userId;
      _orders = repo.orders(userId: userId);
      _statusFilter = 'all';
      _cancellingOrderIds.clear();
      _expandedOrderIds.clear();
    }
    return _orders!;
  }

  void _forgetAccount() {
    _ordersUserId = null;
    _orders = null;
    _statusFilter = 'all';
    _cancellingOrderIds.clear();
    _expandedOrderIds.clear();
  }

  void _toggleOrderExpanded(String orderId) {
    setState(() {
      if (!_expandedOrderIds.add(orderId)) {
        _expandedOrderIds.remove(orderId);
      }
    });
  }

  Future<void> _confirmCancelOrder(
    BuildContext context,
    Order order,
    String userId,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context).cancelOrderTitle),
        content: Text(AppLocalizations.of(context).cancelOrderConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppLocalizations.of(context).keepOrder),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppLocalizations.of(context).yesCancelOrder),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    setState(() => _cancellingOrderIds.add(order.id));

    try {
      await repo.cancelOrder(
        order.id,
        companyId: order.companyId,
        reason: 'Cancelled by customer',
        userId: userId,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).orderCancelledSuccess(order.reference),
          ),
          backgroundColor: AppColors.green.shade800,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      final errorColor = Theme.of(context).colorScheme.error;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            e is StateError ? e.message : 'Could not cancel order: $e',
          ),
          backgroundColor: errorColor,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _cancellingOrderIds.remove(order.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final authCubit = context.watch<AuthCubit>();
    final user = authCubit.currentUser;
    final isLoggedIn = authCubit.isLoggedIn && user != null;
    if (!isLoggedIn) _forgetAccount(); // signed out: nothing of theirs is kept

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          context.go(AppRoutes.home);
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.backgroundLight,
        appBar: context.isDesktop
            ? const PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: WebHeader(currentIndex: 2),
              )
            : AppBar(
                title: Text(
                  l10n.orders,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 19,
                  ),
                ),
                automaticallyImplyLeading: false,
                backgroundColor: AppColors.white,
                elevation: 0,
                scrolledUnderElevation: 1,
                actions: const [
                  BackToAdminButton(),
                  AppBarCartButton(),
                  AppSpacing.h8,
                ],
              ),
        body: !isLoggedIn
            ? _buildGuestView(context)
            : StreamBuilder<List<Order>>(
                stream: _ordersFor(user.id),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting &&
                      (snap.data?.isEmpty ?? true)) {
                    if (context.isDesktop) {
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1140),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 20,
                                    bottom: 12,
                                  ),
                                  child: Text(
                                    l10n.orders,
                                    style: const TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                _StatusChips(
                                  selected: _statusFilter,
                                  onChanged: (value) =>
                                      setState(() => _statusFilter = value),
                                  orders: const [],
                                ),
                                Expanded(
                                  child: ListView.builder(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    itemCount: 4,
                                    itemBuilder: (_, _) =>
                                        const M3OrderCardSkeleton(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }
                    return Column(
                      children: [
                        _StatusChips(
                          selected: _statusFilter,
                          onChanged: (value) =>
                              setState(() => _statusFilter = value),
                          orders: const [],
                        ),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            itemCount: 4,
                            itemBuilder: (_, _) => const M3OrderCardSkeleton(),
                          ),
                        ),
                      ],
                    );
                  }

                  if (snap.hasError && (snap.data?.isEmpty ?? true)) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline,
                              size: 48,
                              color: AppColors.danger,
                            ),
                            AppSpacing.v16,
                            Text(
                              AppLocalizations.of(context).unableLoadOrders,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            AppSpacing.v8,
                            Text(
                              '${snap.error}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.gray500,
                              ),
                            ),
                            AppSpacing.v16,
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: AppColors.white,
                              ),
                              onPressed: () => setState(() {}),
                              icon: const Icon(Icons.refresh),
                              label: Text(
                                AppLocalizations.of(context).tryAgain,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final all = snap.data ?? const <Order>[];
                  final list = _statusFilter == 'all'
                      ? all
                      : all
                            .where((o) => o.orderStatus == _statusFilter)
                            .toList();

                  if (context.isDesktop) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1140),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Breadcrumbs
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 20,
                                  bottom: 8,
                                ),
                                child: Row(
                                  children: [
                                    InkWell(
                                      onTap: () => context.go(AppRoutes.home),
                                      child: Text(
                                        l10n.home,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    AppSpacing.h8,
                                    const Icon(
                                      Icons.chevron_right,
                                      size: 14,
                                      color: AppColors.grey,
                                    ),
                                    AppSpacing.h8,
                                    Text(
                                      l10n.orders,
                                      style: const TextStyle(
                                        color: AppColors.grey,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Title & Count
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Row(
                                  children: [
                                    Text(
                                      l10n.orders,
                                      style: const TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: -0.5,
                                      ),
                                    ),
                                    AppSpacing.h12,
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Text(
                                        AppLocalizations.of(context)
                                            .orderCountPlural(all.length),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              _StatusChips(
                                selected: _statusFilter,
                                onChanged: (value) =>
                                    setState(() => _statusFilter = value),
                                orders: all,
                              ),
                              AppSpacing.v8,

                              Expanded(
                                child: RefreshIndicator(
                                  onRefresh: () async {
                                    setState(() {
                                      if (_ordersUserId != null &&
                                          _ordersUserId!.isNotEmpty) {
                                        _orders = repo.orders(
                                          userId: _ordersUserId!,
                                        );
                                      }
                                    });
                                  },
                                  child: all.isEmpty
                                      ? _buildEmptyOrdersView(context, l10n)
                                      : list.isEmpty
                                      ? Center(
                                          child: Padding(
                                            padding: const EdgeInsets.all(32),
                                            child: Text(
                                              AppLocalizations.of(context)
                                                  .noOrdersWithThisStatus,
                                            ),
                                          ),
                                        )
                                      : ListView.separated(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                          ),
                                          itemCount: list.length,
                                          separatorBuilder: (_, _) =>
                                              AppSpacing.v16,
                                          itemBuilder: (context, i) =>
                                              _orderCard(
                                                context,
                                                list[i],
                                                l10n,
                                              ),
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 0),
                    child: Column(
                      children: [
                        _StatusChips(
                          selected: _statusFilter,
                          onChanged: (value) =>
                              setState(() => _statusFilter = value),
                          orders: all,
                        ),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: () async {
                              setState(() {
                                if (_ordersUserId != null &&
                                    _ordersUserId!.isNotEmpty) {
                                  _orders = repo.orders(userId: _ordersUserId!);
                                }
                              });
                            },
                            child: all.isEmpty
                                ? _buildEmptyOrdersView(context, l10n)
                                : list.isEmpty
                                ? Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(32),
                                      child: Text(
                                        AppLocalizations.of(context)
                                            .noOrdersWithThisStatus,
                                      ),
                                    ),
                                  )
                                : ListView.separated(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      8,
                                      16,
                                      16,
                                    ),
                                    itemCount: list.length,
                                    separatorBuilder: (_, _) => AppSpacing.v12,
                                    itemBuilder: (context, i) =>
                                        _orderCard(context, list[i], l10n),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

        bottomNavigationBar: context.isDesktop
            ? null
            : const MarketplaceBottomNav(currentIndex: 2),
      ),
    );
  }

  Widget _buildGuestView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.receipt_long_outlined,
                size: 56,
                color: AppColors.primary,
              ),
            ),
            AppSpacing.v20,
            Text(
              AppLocalizations.of(context).signInToViewOrders,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            AppSpacing.v8,
            Text(
              AppLocalizations.of(context)
                  .keepTrackOfYourActiveDeliveriesAndPastPurchases,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AppColors.gray500),
            ),
            AppSpacing.v24,
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              onPressed: () => AuthBottomSheet.show(
                context,
                message: AppLocalizations.of(context).loginToViewOrders,
              ),
              icon: const Icon(Icons.login),
              label: Text(
                AppLocalizations.of(context).continueWithGoogle,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyOrdersView(BuildContext context, AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Color(0xFFF3F4F6),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.shopping_bag_outlined,
                size: 56,
                color: AppColors.gray400,
              ),
            ),
            AppSpacing.v20,
            Text(
              AppLocalizations.of(context).noOrdersYet,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            AppSpacing.v8,
            Text(
              AppLocalizations.of(context)
                  .exploreProductsAndPlaceYourFirstOrderToday,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AppColors.gray500),
            ),
            AppSpacing.v24,
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              onPressed: () => context.go(AppRoutes.home),
              child: Text(
                AppLocalizations.of(context).startShopping,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _orderCard(BuildContext context, Order order, AppLocalizations l10n) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canReview = order.canBeReviewed;
    final userId = context.read<AuthCubit>().currentUser?.id ?? '';

    return Container(
      key: Key('order-card-${order.id}'),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceContainerDark : AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? const Color.fromRGBO(0, 0, 0, 0.22)
                : const Color.fromRGBO(15, 23, 42, 0.05),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          onTap: () => context.push(
            AppRoutes.orderPath(order.id, companyId: order.companyId),
          ),
          borderRadius: BorderRadius.circular(16),
          child: FutureBuilder<Company?>(
            future: repo.company(order.companyId),
            builder: (context, companySnap) {
              final company = companySnap.data;
              final isExpanded = _expandedOrderIds.contains(order.id);
              return _buildOrderCardBody(
                context,
                order: order,
                company: company,
                isDark: isDark,
                isDesktop: context.isDesktop,
                isExpanded: isExpanded,
                onToggleExpand: () => _toggleOrderExpanded(order.id),
                l10n: l10n,
                userId: userId,
                canReview: canReview,
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildOrderCardBody(
    BuildContext context, {
    required Order order,
    required Company? company,
    required bool isDark,
    required bool isDesktop,
    required bool isExpanded,
    required VoidCallback onToggleExpand,
    required AppLocalizations l10n,
    required String userId,
    required bool canReview,
  }) {
    final dividerColor = isDark ? AppTheme.borderDark : AppColors.slate100;
    final etaText = OrderEta.label(order, company, DateTime.now());
    final isHome = !order.isSelfPickup;

    final topSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _OrderHeaderRow(
          order: order,
          company: company,
          isDark: isDark,
          l10n: l10n,
          logoSize: isDesktop ? 48 : 44,
          isExpanded: isExpanded,
          onToggleExpand: onToggleExpand,
        ),
        AppSpacing.v10,
        _OrderMetaStrip(order: order, isDark: isDark),
      ],
    );

    final expandedDetails = Padding(
      key: Key('order-expanded-content-${order.id}'),
      padding: EdgeInsets.fromLTRB(
        isDesktop ? 20 : 16,
        0,
        isDesktop ? 20 : 16,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(
            height: isDesktop ? 24 : 20,
            thickness: 1,
            color: dividerColor,
          ),

          // Status / ETA / Cancellation banner + payment method info
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (order.isCancelled)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.cancel_outlined,
                        size: 14,
                        color: AppColors.danger,
                      ),
                      AppSpacing.h6,
                      Flexible(
                        child: Text(
                          order.cancellationReason != null
                              ? AppLocalizations.of(
                                  context,
                                ).cancelledWithReason(order.cancellationReason!)
                              : AppLocalizations.of(context).cancelledLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else if (etaText != null)
                _etaLine(order, company)
              else if (order.canBeReviewed)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle,
                      size: 15,
                      color: AppColors.success,
                    ),
                    AppSpacing.h6,
                    Text(
                      AppLocalizations.of(context).empStageDelivered,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.success,
                      ),
                    ),
                  ],
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isHome
                          ? Icons.local_shipping_outlined
                          : Icons.store_outlined,
                      size: 15,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    AppSpacing.h6,
                    Text(
                      orderStatusLabel(context, order.orderStatus),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              if (order.paymentMethod.trim().isNotEmpty)
                _MetaItem(
                  icon: Icons.payments_outlined,
                  label: order.paymentMethodDisplay,
                  color: isDark ? AppColors.slate400 : AppColors.slate500,
                ),
            ],
          ),
          AppSpacing.v12,

          if (isDesktop)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildOrderItemsList(
                    order,
                    isDark: isDark,
                    thumbSize: 56,
                  ),
                ),
                AppSpacing.h24,
                SizedBox(
                  width: 220,
                  child: _buildOrderActions(
                    context,
                    order: order,
                    userId: userId,
                    canReview: canReview,
                    l10n: l10n,
                    isDesktop: true,
                  ),
                ),
              ],
            )
          else ...[
            _buildOrderItemsList(order, isDark: isDark, thumbSize: 44),
            if (canReview) ...[
              AppSpacing.v12,
              _buildMobileReviewBanner(context, order, isDark),
            ],
            AppSpacing.v12,
            _buildOrderActions(
              context,
              order: order,
              userId: userId,
              canReview: canReview,
              l10n: l10n,
              isDesktop: false,
            ),
          ],
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isDesktop)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: isDark ? AppColors.slate800 : AppColors.slate50,
              borderRadius: isExpanded
                  ? const BorderRadius.vertical(top: Radius.circular(15))
                  : const BorderRadius.vertical(top: Radius.circular(15)),
              border: Border(
                bottom: BorderSide(
                  color: isDark ? AppTheme.borderDark : AppColors.slate200,
                ),
              ),
            ),
            child: topSection,
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: topSection,
          ),

        // Smoothly expands and collapses detailed items & Track Order action.
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: isExpanded ? expandedDetails : const SizedBox.shrink(),
        ),

        // Bottom section: Total Amount, Payment Status and Re-order in one
        // horizontal row across both collapsed and expanded states.
        Padding(
          padding: EdgeInsets.fromLTRB(
            isDesktop ? 20 : 16,
            0,
            isDesktop ? 20 : 16,
            isDesktop ? 18 : 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Divider(
                height: isDesktop ? 24 : 22,
                thickness: 1,
                color: dividerColor,
              ),
              _OrderBottomRow(
                order: order,
                isDark: isDark,
                isCompact: !isDesktop,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOrderItemsList(
    Order order, {
    required bool isDark,
    required double thumbSize,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < order.items.length; i++) ...[
          if (i > 0) AppSpacing.v10,
          _buildOrderItemRow(
            context,
            order.items[i],
            isDark: isDark,
            thumbSize: thumbSize,
          ),
        ],
      ],
    );
  }

  Widget _buildOrderItemRow(
    BuildContext context,
    OrderItem line, {
    required bool isDark,
    required double thumbSize,
  }) {
    final variantOrUnit = line.variantLabel.isNotEmpty
        ? line.variantLabel
        : (line.unitType.trim().isNotEmpty
              ? CartUnit.formatUnitType(line.unitType)
              : '');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: thumbSize,
            height: thumbSize,
            child: AppProductImage(
              url: line.image,
              fit: BoxFit.cover,
              fallback: Container(
                color: isDark ? AppTheme.surfaceDark : AppColors.slate100,
                alignment: Alignment.center,
                child: const Icon(
                  Icons.shopping_bag_outlined,
                  size: 20,
                  color: AppColors.slate400,
                ),
              ),
            ),
          ),
        ),
        AppSpacing.h12,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line.name,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: thumbSize > 48 ? 14 : 13,
                  color: isDark ? AppColors.white : AppColors.textPrimary,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              AppSpacing.v4,
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (variantOrUnit.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.surfaceDark
                            : AppColors.slate100,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: isDark
                              ? AppTheme.borderDark
                              : AppColors.slate200,
                        ),
                      ),
                      child: Text(
                        variantOrUnit,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: isDark
                              ? AppColors.slate300
                              : AppColors.slate600,
                        ),
                      ),
                    ),
                  Text(
                    AppLocalizations.of(context).qtyLabel('${line.qty}'),
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppColors.slate400 : AppColors.slate500,
                    ),
                  ),
                  Text(
                    '× ${formatCurrency(line.unitPrice)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppColors.slate400 : AppColors.slate500,
                    ),
                  ),
                ],
              ),
              if (line.addOns.isNotEmpty) ...[
                AppSpacing.v4,
                AddOnLines(addOns: line.addOns),
              ],
            ],
          ),
        ),
        AppSpacing.h8,
        Text(
          formatCurrency(line.itemTotal),
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
            color: isDark ? AppColors.white : AppColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildMobileReviewBanner(
    BuildContext context,
    Order order,
    bool isDark,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2E2415) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF6B4F1A) : const Color(0xFFFDE68A),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.star_rounded, size: 20, color: AppColors.amber.shade700),
          AppSpacing.h8,
          Expanded(
            child: Text(
              AppLocalizations.of(context).rateExperienceItems,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? const Color(0xFFFDE68A)
                    : const Color(0xFF92400E),
              ),
            ),
          ),
          OutlinedButton.icon(
            key: Key('rate-items-${order.id}'),
            onPressed: () => showOrderReviewSheet(context, order),
            icon: Icon(
              Icons.star_outline,
              size: 14,
              color: AppColors.amber.shade800,
            ),
            label: Text(
              AppLocalizations.of(context).reviewRateYourItems,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.amber.shade900,
              side: BorderSide(color: AppColors.amber.shade600),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 30),
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderActions(
    BuildContext context, {
    required Order order,
    required String userId,
    required bool canReview,
    required AppLocalizations l10n,
    required bool isDesktop,
  }) {
    final canCancel =
        order.isOpen &&
        OrderStatusRules.isCustomerCancellable(order.orderStatus);
    final trackBtn = FilledButton.tonalIcon(
      key: Key('track-order-${order.id}'),
      onPressed: () => context.push(
        AppRoutes.orderPath(order.id, companyId: order.companyId),
      ),
      icon: const Icon(Icons.location_on_outlined, size: 16),
      label: Text(
        l10n.trackOrder,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
      ),
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );

    final cancelBtn = OutlinedButton.icon(
      key: Key('cancel-order-${order.id}'),
      style: OutlinedButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
        side: BorderSide(
          color: Theme.of(context).colorScheme.error.withValues(alpha: 0.4),
        ),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      icon: _cancellingOrderIds.contains(order.id)
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.cancel_outlined, size: 14),
      label: Text(
        AppLocalizations.of(context).cancelOrderBtn,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      onPressed: _cancellingOrderIds.contains(order.id)
          ? null
          : () => _confirmCancelOrder(context, order, userId),
    );

    if (!isDesktop) {
      return Row(
        children: [
          Expanded(child: trackBtn),
          if (canCancel) ...[AppSpacing.h8, Expanded(child: cancelBtn)],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        trackBtn,
        if (canCancel) ...[AppSpacing.v8, cancelBtn],
        if (canReview) ...[
          AppSpacing.v10,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: Key('rate-items-${order.id}'),
              onPressed: () => showOrderReviewSheet(context, order),
              icon: Icon(
                Icons.star_outline,
                size: 16,
                color: AppColors.amber.shade700,
              ),
              label: Text(
                AppLocalizations.of(context).reviewRateYourItems,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.amber.shade900,
                side: BorderSide(color: AppColors.amber.shade600),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// The one-line ETA / Expected Delivery Date shown inside the expanded order details.
  Widget _etaLine(Order order, Company? company) {
    if (order.expectedDeliveryDate != null && !order.isCancelled) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.event_available_outlined,
            size: 14,
            color: AppColors.primary,
          ),
          AppSpacing.h5,
          Flexible(
            child: Text(
              'Expected Delivery Date: ${formatExpectedDeliveryDate(order.expectedDeliveryDate)}',
              key: Key('order-expected-delivery-${order.id}'),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      );
    }
    final text = OrderEta.label(order, company, DateTime.now());
    if (text == null) return const SizedBox.shrink();
    final pickup = order.isSelfPickup;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          pickup ? Icons.store_outlined : Icons.local_shipping_outlined,
          size: 14,
          color: pickup ? const Color(0xFF7C3AED) : const Color(0xFF2563EB),
        ),
        AppSpacing.h5,
        Flexible(
          child: Text(
            text,
            key: Key('order-eta-${order.id}'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: pickup ? const Color(0xFF7C3AED) : const Color(0xFF2563EB),
            ),
          ),
        ),
      ],
    );
  }
}

/// Circular store logo with a letter fallback. [radius] 14 is the small one
/// Shared first row of an order card: top-left rounded square store logo,
/// Order ID & Store Name beside it, and the Order Status badge + expand toggle
/// on the right.
class _OrderHeaderRow extends StatelessWidget {
  final Order order;
  final Company? company;
  final bool isDark;
  final AppLocalizations l10n;
  final double logoSize;
  final bool isExpanded;
  final VoidCallback onToggleExpand;

  const _OrderHeaderRow({
    required this.order,
    required this.company,
    required this.isDark,
    required this.l10n,
    required this.logoSize,
    required this.isExpanded,
    required this.onToggleExpand,
  });

  @override
  Widget build(BuildContext context) {
    final storeName = order.companyName.trim().isEmpty
        ? l10n.store2
        : order.companyName.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _StoreAvatar(
          key: Key('order-shop-logo-${order.id}'),
          logoUrl: company?.logoUrl ?? '',
          name: storeName,
          size: logoSize,
        ),
        AppSpacing.h12,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.order3(order.reference),
                key: Key('order-ref-${order.id}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: isDark ? AppColors.white : AppColors.textPrimary,
                ),
              ),
              AppSpacing.v2,
              Text(
                storeName,
                key: Key('order-shop-name-${order.id}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: isDark ? AppColors.slate300 : AppColors.slate600,
                ),
              ),
            ],
          ),
        ),
        AppSpacing.h8,
        OrderStatusBadge(status: order.orderStatus),
        AppSpacing.h4,
        IconButton(
          key: Key('order-expand-toggle-${order.id}'),
          onPressed: onToggleExpand,
          tooltip: isExpanded ? 'Collapse details' : 'Expand details',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(
              isExpanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              key: ValueKey<bool>(isExpanded),
              size: 22,
              color: isDark ? AppColors.slate300 : AppColors.slate600,
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact metadata strip showing order date/time and delivery address/mode
/// without horizontal overflow on small screens.
class _OrderMetaStrip extends StatelessWidget {
  final Order order;
  final bool isDark;

  const _OrderMetaStrip({required this.order, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final textColor = isDark ? AppColors.slate400 : AppColors.slate500;
    final deliveryLabel = order.isSelfPickup
        ? 'Self Pickup'
        : (order.address.trim().isNotEmpty
              ? 'Delivery • ${order.address.trim()}'
              : 'Home Delivery');

    return Wrap(
      spacing: 14,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _MetaItem(
          icon: Icons.schedule_outlined,
          label: formatDate(order.createdAt),
          color: textColor,
        ),
        if (order.expectedDeliveryDate != null && !order.isCancelled)
          _MetaItem(
            icon: Icons.event_available_outlined,
            label:
                'Expected Delivery Date: ${formatExpectedDeliveryDate(order.expectedDeliveryDate)}',
            color: AppColors.primary,
          ),
        _MetaItem(
          icon: order.isSelfPickup
              ? Icons.store_outlined
              : Icons.local_shipping_outlined,
          label: deliveryLabel,
          color: textColor,
        ),
      ],
    );
  }
}

class _MetaItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _MetaItem({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13.5, color: color),
        AppSpacing.h4,
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared bottom row keeping Total Amount, Payment Status, and Re-order button
/// in one horizontal row across both mobile and desktop layouts.
class _OrderBottomRow extends StatelessWidget {
  final Order order;
  final bool isDark;
  final bool isCompact;

  const _OrderBottomRow({
    required this.order,
    required this.isDark,
    required this.isCompact,
  });

  @override
  Widget build(BuildContext context) {
    final labelStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: isDark ? AppColors.slate400 : AppColors.slate500,
      letterSpacing: 0.3,
    );

    final totalWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(AppLocalizations.of(context).totalAmountLabel, style: labelStyle),
        AppSpacing.v3,
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatCurrency(order.totalAmount),
            key: Key('order-total-${order.id}'),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: isDark ? AppColors.white : AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );

    final paymentWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(AppLocalizations.of(context).paymentStatus, style: labelStyle),
        AppSpacing.v3,
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: _PaymentChip(
            paid: order.isPaid,
            paymentStatus: order.paymentStatus,
          ),
        ),
      ],
    );

    return Row(
      key: Key('order-bottom-row-${order.id}'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: isCompact
          ? [
              Expanded(flex: 3, child: totalWidget),
              AppSpacing.h12,
              Expanded(flex: 4, child: paymentWidget),
              AppSpacing.h12,
              Expanded(
                flex: 4,
                child: _ReorderButton(order: order, expanded: true),
              ),
            ]
          : [
              totalWidget,
              AppSpacing.h32,
              paymentWidget,
              const Spacer(),
              SizedBox(
                width: 170,
                child: _ReorderButton(order: order, expanded: true),
              ),
            ],
    );
  }
}

/// Square rounded-corner store logo with an initial/store fallback when the
/// logo URL is missing or fails to load.
class _StoreAvatar extends StatelessWidget {
  final String logoUrl;
  final String name;
  final double size;

  const _StoreAvatar({
    super.key,
    required this.logoUrl,
    required this.name,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trimmedLogo = logoUrl.trim();
    final trimmedName = name.trim();
    final initial = trimmedName.isNotEmpty
        ? trimmedName.substring(0, 1).toUpperCase()
        : '';
    final fallback = Container(
      width: size,
      height: size,
      color: isDark ? AppColors.slate800 : AppColors.primarySoft,
      alignment: Alignment.center,
      child: initial.isNotEmpty
          ? Text(
              initial,
              style: TextStyle(
                fontSize: size * 0.42,
                fontWeight: FontWeight.w700,
                color: AppColors.errorDeep,
              ),
            )
          : Icon(
              Icons.storefront_outlined,
              size: size * 0.48,
              color: AppColors.errorDeep,
            ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isDark ? AppColors.slate800 : AppColors.slate100,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: trimmedLogo.isNotEmpty
            ? Image.network(
                trimmedLogo,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              )
            : fallback,
      ),
    );
  }
}

/// Payment Status chip indicating Paid, Payment Pending, Failed, or Refunded.
class _PaymentChip extends StatelessWidget {
  final bool? paid;
  final String? paymentStatus;

  const _PaymentChip({this.paid, this.paymentStatus});

  @override
  Widget build(BuildContext context) {
    final status = (paymentStatus ?? '').toLowerCase();
    final isDone = (paid == true) || status == PaymentStatus.done;
    final isFailed = status == PaymentStatus.failed;
    final isRefunded = status == 'refunded';

    final Color color;
    final Color bg;
    final String label;

    if (isDone) {
      color = AppColors.success;
      bg = const Color(0xFFE6F7F2);
      label = AppLocalizations.of(context).paid;
    } else if (isFailed) {
      color = AppColors.danger;
      bg = const Color(0xFFFEE2E2);
      label = 'Failed';
    } else if (isRefunded) {
      color = const Color(0xFF7C3AED);
      bg = const Color(0xFFF3E8FF);
      label = 'Refunded';
    } else {
      color = const Color(0xFFD46B08);
      bg = const Color(0xFFFFF7E6);
      label = 'Payment Pending';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
}

/// One-tap "Re-order" button with scoped loading state, stock/min-qty validation, and toast feedback.
class _ReorderButton extends StatefulWidget {
  final Order order;
  final bool expanded;

  const _ReorderButton({required this.order, this.expanded = false});

  @override
  State<_ReorderButton> createState() => _ReorderButtonState();
}

class _ReorderButtonState extends State<_ReorderButton> {
  bool _loading = false;

  Future<void> _reorder() async {
    if (_loading) return;
    setState(() => _loading = true);

    try {
      final cart = context.read<CartCubit>();
      var added = 0;
      var missing = 0;

      for (final line in widget.order.items) {
        final product = await repo.product(line.productId);
        if (product == null || !product.isPublished) {
          missing++;
          continue;
        }
        final variant = line.variantSku.isEmpty
            ? null
            : product.variants.firstWhereOrNull(
                (v) => v.sku == line.variantSku,
              );
        if (line.variantSku.isNotEmpty && variant == null) {
          missing++;
          continue;
        }

        final minQty = ProductPricing.effectiveMinQty(
          minQty: product.minimumQuantity,
        );
        final isAvailable = variant != null
            ? variant.isAvailableForMinQty(minQty)
            : (product.isInStock &&
                  (product.isUnlimitedStock || product.stockQty >= minQty));
        if (!isAvailable) {
          missing++;
          continue;
        }

        final isUnlimited = variant != null
            ? variant.isUnlimitedStock
            : product.isUnlimitedStock;
        final stockQty = variant != null ? variant.stockQty : product.stockQty;
        var desiredQty = line.qty < minQty ? minQty : line.qty;
        if (!isUnlimited && desiredQty > stockQty) {
          desiredQty = stockQty;
        }
        if (desiredQty < minQty) {
          missing++;
          continue;
        }
        final refreshedAddOns = AddOnRules.refresh(product, line.addOns);

        cart.add(
          product,
          variant: variant,
          companyId: widget.order.companyId,
          companyName: widget.order.companyName,
          qty: desiredQty,
          addOns: refreshedAddOns.addOns,
        );
        added++;
      }

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
      if (added > 0) {
        messenger.showAppToast(
          SnackBar(
            content: Text(
              missing > 0
                  ? AppLocalizations.of(context)
                        .addedToCartNoLongerAvailable(added, '$missing')
                  : AppLocalizations.of(context).itemsAddedToCart(added),
            ),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: AppLocalizations.of(context).viewCart,
              onPressed: () => context.push(AppRoutes.cart),
            ),
          ),
        );
      } else {
        messenger.showAppToast(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).theseProductsAreNoLongerAvailable,
            ),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showAppToast(
          SnackBar(
            content: Text(AppLocalizations.of(context).unableReorder),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton.icon(
      key: Key('reorder-${widget.order.id}'),
      onPressed: _loading ? null : _reorder,
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.errorDeep,
        side: const BorderSide(color: Color(0xFFFFD6D3)),
        padding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: widget.expanded ? 10 : 6,
        ),
        minimumSize: Size(0, widget.expanded ? 38 : 32),
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      icon: _loading
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.errorDeep),
              ),
            )
          : const Icon(Icons.refresh_rounded, size: 15),
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _loading ? 'Adding...' : 'Re-order',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ),
    );
    return widget.expanded
        ? SizedBox(width: double.infinity, child: button)
        : button;
  }
}

/// Status filter chips with live counts for the signed-in shopper.
class _StatusChips extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onChanged;
  final List<Order> orders;

  const _StatusChips({
    required this.selected,
    required this.onChanged,
    required this.orders,
  });

  @override
  Widget build(BuildContext context) {
    int countOf(String status) =>
        orders.where((o) => o.orderStatus == status).length;

    final chips = [
      _chip(context, AppLocalizations.of(context).all3, orders.length, 'all'),
      for (final status in OrderStatusRules.openStatuses)
        _chip(
          context,
          orderStatusLabel(context, status),
          countOf(status),
          status,
        ),
      _chip(
        context,
        orderStatusLabel(context, OrderStatus.cancelled),
        countOf(OrderStatus.cancelled),
        OrderStatus.cancelled,
      ),
      _chip(
        context,
        orderStatusLabel(context, OrderStatus.completed),
        countOf(OrderStatus.completed),
        OrderStatus.completed,
      ),
    ];

    if (context.isDesktop) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Wrap(spacing: 8, runSpacing: 8, children: chips),
      );
    }

    return SizedBox(
      height: 46,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: chips),
      ),
    );
  }

  Widget _chip(BuildContext context, String label, int count, String value) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        label: Text('$label ($count)'),
        selected: selected == value,
        onSelected: (_) => onChanged(value),
      ),
    );
  }
}
