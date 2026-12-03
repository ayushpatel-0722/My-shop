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
import '../../../core/domain/order_eta.dart';
import '../../../core/domain/order_status.dart';
import '../../../core/models/company.dart';
import '../../../core/models/order.dart';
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

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  String _statusFilter = 'all';
  final Set<String> _cancellingOrderIds = <String>{};

  // This tab is kept alive while others are shown, so the orders query is
  // opened once per signed-in account (not on every rebuild, which showed the
  // loader again), and dropped — with the filter — when the account changes.
  String? _ordersUserId;
  Stream<List<Order>>? _orders;

  Stream<List<Order>> _ordersFor(String userId) {
    if (_ordersUserId != userId) {
      _ordersUserId = userId;
      _orders = repo.orders(userId: userId);
      _statusFilter = 'all';
      _cancellingOrderIds.clear();
    }
    return _orders!;
  }

  void _forgetAccount() {
    _ordersUserId = null;
    _orders = null;
    _statusFilter = 'all';
    _cancellingOrderIds.clear();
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
                                    setState(() {});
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
                              setState(() {});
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
              if (context.isDesktop) {
                return _buildDesktopOrderCard(
                  context,
                  order: order,
                  company: company,
                  isDark: isDark,
                  l10n: l10n,
                  userId: userId,
                  canReview: canReview,
                );
              }
              return _buildMobileOrderCard(
                context,
                order: order,
                company: company,
                isDark: isDark,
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

  Widget _buildDesktopOrderCard(
    BuildContext context, {
    required Order order,
    required Company? company,
    required bool isDark,
    required AppLocalizations l10n,
    required String userId,
    required bool canReview,
  }) {
    final etaText = OrderEta.label(order, company, DateTime.now());
    final isHome = !order.isSelfPickup;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top Header Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: isDark ? AppColors.slate800 : AppColors.slate50,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
            border: Border(
              bottom: BorderSide(
                color: isDark ? AppTheme.borderDark : AppColors.slate200,
              ),
            ),
          ),
          child: Row(
            children: [
              // 1. Order Date
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppLocalizations.of(context).orderPlacedCaps,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.slate500,
                      letterSpacing: 0.5,
                    ),
                  ),
                  AppSpacing.v3,
                  Text(
                    formatDate(order.createdAt),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppColors.white : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              AppSpacing.h32,

              // 2. Order Total
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppLocalizations.of(context).totalAmountCaps,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.slate500,
                      letterSpacing: 0.5,
                    ),
                  ),
                  AppSpacing.v3,
                  Text(
                    formatCurrency(order.totalAmount),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.white : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              AppSpacing.h24,

              // 3. Payment Status
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppLocalizations.of(context).paymentStatusCaps,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.slate500,
                      letterSpacing: 0.5,
                    ),
                  ),
                  AppSpacing.v3,
                  _PaymentChip(
                    paid: order.isPaid,
                    paymentStatus: order.paymentStatus,
                  ),
                ],
              ),
              AppSpacing.h32,

              // 4. Store Identity
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.of(context).storeCaps,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.slate500,
                        letterSpacing: 0.5,
                      ),
                    ),
                    AppSpacing.v3,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _StoreAvatar(
                          logoUrl: company?.logoUrl ?? '',
                          name: order.companyName,
                        ),
                        AppSpacing.h8,
                        Flexible(
                          child: Text(
                            order.companyName.isEmpty
                                ? l10n.store2
                                : order.companyName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? AppColors.white
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // 4. Order Reference + Status Badge
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.order3(order.reference),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? AppColors.slate300
                              : AppColors.slate600,
                        ),
                      ),
                      AppSpacing.h8,
                      _PaymentIcon(paid: order.isPaid),
                    ],
                  ),
                  AppSpacing.v4,
                  OrderStatusBadge(status: order.orderStatus),
                ],
              ),
            ],
          ),
        ),

        // Main Card Body
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Status / ETA banner
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (order.isCancelled) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cancel_outlined,
                            size: 15,
                            color: AppColors.danger,
                          ),
                          AppSpacing.h6,
                          Text(
                            (order.cancellationReason != null
                                ? AppLocalizations.of(context)
                                      .cancelledWithReason(
                                        order.cancellationReason!,
                                      )
                                : AppLocalizations.of(context).cancelledLabel),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (etaText != null) ...[
                    _etaLine(order, company),
                  ] else if (order.canBeReviewed) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.check_circle,
                          size: 16,
                          color: AppColors.success,
                        ),
                        AppSpacing.h6,
                        Text(
                          AppLocalizations.of(context).empStageDelivered,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isHome
                              ? Icons.local_shipping_outlined
                              : Icons.store_outlined,
                          size: 16,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        AppSpacing.h6,
                        Text(
                          orderStatusLabel(context, order.orderStatus),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
              AppSpacing.v14,

              // Items and Actions 2-Column Split

              // Items and Actions 2-Column Split
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left: Items List
                  Expanded(child: _buildDesktopItemsList(order, isDark, l10n)),
                  AppSpacing.h24,

                  // Right: Action Column
                  SizedBox(
                    width: 220,
                    child: _buildDesktopActionColumn(
                      context,
                      order: order,
                      userId: userId,
                      canReview: canReview,
                      l10n: l10n,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopItemsList(
    Order order,
    bool isDark,
    AppLocalizations l10n,
  ) {
    final shown = order.items.take(3).toList();
    final remaining = order.items.length - shown.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: AppProductImage(
                      url: line.image,
                      fit: BoxFit.cover,
                      fallback: Container(
                        color: isDark
                            ? AppTheme.surfaceDark
                            : AppColors.slate100,
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.shopping_bag_outlined,
                          size: 22,
                          color: AppColors.slate400,
                        ),
                      ),
                    ),
                  ),
                ),
                AppSpacing.h14,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      AppSpacing.v4,
                      Row(
                        children: [
                          if (line.variantLabel.isNotEmpty) ...[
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
                                line.variantLabel,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? AppColors.slate300
                                      : AppColors.slate600,
                                ),
                              ),
                            ),
                            AppSpacing.h8,
                          ],
                          Text(
                            AppLocalizations.of(context)
                                .qtyLabel('${line.qty}'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark
                                  ? AppColors.slate400
                                  : AppColors.slate500,
                            ),
                          ),
                          AppSpacing.h12,
                          Text(
                            formatCurrency(line.unitPrice * line.qty),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? AppColors.white
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      if (line.addOns.isNotEmpty)
                        AddOnLines(addOns: line.addOns),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (remaining > 0)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.surfaceDark : AppColors.slate50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark ? AppTheme.borderDark : AppColors.slate200,
                ),
              ),
              child: Text(
                l10n.more('$remaining'),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slate500,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDesktopActionColumn(
    BuildContext context, {
    required Order order,
    required String userId,
    required bool canReview,
    required AppLocalizations l10n,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Track Order Button
        FilledButton.tonalIcon(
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
            padding: const EdgeInsets.symmetric(vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        AppSpacing.v8,

        // Buy It Again Button (scoped loading & stock/min-qty validation)
        _ReorderButton(order: order, expanded: true),

        // Cancel Order Button
        if (order.isOpen) ...[
          AppSpacing.v8,
          if (OrderStatusRules.isCustomerCancellable(order.orderStatus)) ...[
            OutlinedButton.icon(
              key: Key('cancel-order-${order.id}'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
                side: BorderSide(
                  color: Theme.of(context).colorScheme.error
                      .withValues(alpha: 0.4),
                ),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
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
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: _cancellingOrderIds.contains(order.id)
                  ? null
                  : () => _confirmCancelOrder(context, order, userId),
            ),
          ] else ...[
            Tooltip(
              message:
                  OrderStatusRules.customerCancellationIneligibleReason(
                    order.orderStatus,
                  ) ??
                  'Orders can only be cancelled while pending.',
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  AppLocalizations.of(context).inProgress,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.outline,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ],

        // Review Stars on Completed Orders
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

  Widget _buildMobileOrderCard(
    BuildContext context, {
    required Order order,
    required Company? company,
    required bool isDark,
    required AppLocalizations l10n,
    required String userId,
    required bool canReview,
  }) {
    final dividerColor = isDark ? AppTheme.borderDark : AppColors.slate100;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: the order (reference and date) with its status.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                      formatDate(order.createdAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: isDark ? AppColors.slate400 : AppColors.slate500,
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.h8,
              OrderStatusBadge(status: order.orderStatus),
            ],
          ),

          // Row 2: the shop's logo, centred.
          AppSpacing.v12,
          Center(
            child: _StoreAvatar(
              key: Key('order-shop-logo-${order.id}'),
              logoUrl: company?.logoUrl ?? '',
              name: order.companyName,
              radius: 28,
            ),
          ),

          // Row 3: the shop's name, on its own line under the logo.
          AppSpacing.v8,
          Center(
            child: Text(
              order.companyName.isEmpty ? l10n.store2 : order.companyName,
              key: Key('order-shop-name-${order.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: isDark ? AppColors.white : AppColors.textPrimary,
              ),
            ),
          ),

          // Divider 1: between Header and Items
          Divider(height: 24, thickness: 1, color: dividerColor),

          // Item preview: thumbnails + "+N more".
          _ItemPreview(order: order, isDark: isDark),

          // Delivery ETA while the parcel is actually moving.
          _etaLine(order, company),

          if (order.isCancelled) ...[
            AppSpacing.v8,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.cancel_outlined,
                    size: 14,
                    color: AppColors.danger,
                  ),
                  AppSpacing.h6,
                  Expanded(
                    child: Text(
                      (order.cancellationReason != null
                          ? AppLocalizations.of(context)
                                .cancelledWithReason(order.cancellationReason!)
                          : AppLocalizations.of(context).cancelledLabel),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Dedicated Rate Your Items Section on completed reviewable orders
          if (canReview) ...[
            AppSpacing.v12,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF2E2415)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF6B4F1A)
                      : const Color(0xFFFDE68A),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.star_rounded,
                    size: 20,
                    color: AppColors.amber.shade700,
                  ),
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                      visualDensity: VisualDensity.compact,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Divider 2: between Items/Reviews and Amount/Actions
          // Open Order Actions: Track Order & Cancel / In Progress
          if (order.isOpen) ...[
            AppSpacing.v12,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.info_outline, size: 15),
                    label: Text(
                      l10n.trackOrder,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        vertical: 6,
                        horizontal: 8,
                      ),
                      visualDensity: VisualDensity.compact,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => context.push(
                      AppRoutes.orderPath(order.id, companyId: order.companyId),
                    ),
                  ),
                ),
                if (OrderStatusRules.isCustomerCancellable(
                  order.orderStatus,
                )) ...[
                  AppSpacing.h8,
                  Expanded(
                    child: OutlinedButton.icon(
                      key: Key('cancel-order-${order.id}'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.error
                              .withValues(alpha: 0.4),
                        ),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: _cancellingOrderIds.contains(order.id)
                          ? const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cancel_outlined, size: 14),
                      label: Text(
                        AppLocalizations.of(context).cancelOrderBtn,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: _cancellingOrderIds.contains(order.id)
                          ? null
                          : () => _confirmCancelOrder(context, order, userId),
                    ),
                  ),
                ] else ...[
                  AppSpacing.h8,
                  Tooltip(
                    message:
                        OrderStatusRules.customerCancellationIneligibleReason(
                          order.orderStatus,
                        ) ??
                        'Orders can only be cancelled while pending.',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        AppLocalizations.of(context).inProgress,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.outline,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],

          // Divider 2: between Items/Reviews/OpenActions and Amount/Reorder
          Divider(height: 24, thickness: 1, color: dividerColor),

          // Bottom section: Total Amount, Payment Status and Re-order in one
          // row that uses the card's whole width.
          Row(
            key: Key('order-bottom-row-${order.id}'),
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.of(context).totalAmountLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppColors.slate400 : AppColors.slate500,
                        letterSpacing: 0.3,
                      ),
                    ),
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
                          color: isDark
                              ? AppColors.white
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.h12,
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.of(context).paymentStatus,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppColors.slate400 : AppColors.slate500,
                        letterSpacing: 0.3,
                      ),
                    ),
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
                ),
              ),
              AppSpacing.h12,
              Expanded(
                flex: 4,
                child: _ReorderButton(order: order, expanded: true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The one-line ETA shown under the item preview for moving orders.
  Widget _etaLine(Order order, Company? company) {
    final text = OrderEta.label(order, company, DateTime.now());
    if (text == null) return const SizedBox.shrink();
    final pickup = order.isSelfPickup;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(
            pickup ? Icons.store_outlined : Icons.local_shipping_outlined,
            size: 14,
            color: pickup ? const Color(0xFF7C3AED) : const Color(0xFF2563EB),
          ),
          AppSpacing.h5,
          Text(
            text,
            key: Key('order-eta-${order.id}'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: pickup ? const Color(0xFF7C3AED) : const Color(0xFF2563EB),
            ),
          ),
        ],
      ),
    );
  }
}

/// Circular store logo with a letter fallback. [radius] 14 is the small one
/// beside a name; the order card's header uses a larger one.
class _StoreAvatar extends StatelessWidget {
  final String logoUrl;
  final String name;
  final double radius;

  const _StoreAvatar({
    super.key,
    required this.logoUrl,
    required this.name,
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final hasLogo = logoUrl.trim().isNotEmpty;
    final initial = name.trim().isNotEmpty
        ? name.trim().substring(0, 1).toUpperCase()
        : 'S';
    final letter = Text(
      initial,
      style: TextStyle(fontSize: radius * 0.86, fontWeight: FontWeight.bold),
    );
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.primarySoft,
      foregroundColor: AppColors.errorDeep,
      child: ClipOval(
        child: hasLogo
            ? Image.network(
                logoUrl.trim(),
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => letter,
              )
            : letter,
      ),
    );
  }
}

/// Wallet icon hinting the payment state, next to the status badge.
class _PaymentIcon extends StatelessWidget {
  final bool paid;

  const _PaymentIcon({required this.paid});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: paid
          ? AppLocalizations.of(context).paid
          : AppLocalizations.of(context).paymentOnDelivery,
      child: Icon(
        paid ? Icons.check_circle : Icons.account_balance_wallet_outlined,
        size: 16,
        color: paid ? AppColors.success : AppColors.gray400,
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

/// Thumbnails of the first lines plus a "+N more" chip and item count summary.
class _ItemPreview extends StatelessWidget {
  final Order order;
  final bool isDark;

  const _ItemPreview({required this.order, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final shown = order.items.take(3).toList();
    final remaining = order.items.length - shown.length;
    final totalQty = order.items.fold<int>(0, (sum, item) => sum + item.qty);
    final firstItemName = order.items.isNotEmpty ? order.items.first.name : '';
    final summaryText = order.items.length > 1
        ? '$firstItemName + ${order.items.length - 1} more'
        : firstItemName;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (final line in shown)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _previewThumb(line.image, line.name, isDark),
          ),
        if (remaining > 0)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.surfaceDark : AppColors.slate50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? AppTheme.borderDark : AppColors.slate200,
                ),
              ),
              child: Text(
                AppLocalizations.of(context).more('$remaining'),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.slate500,
                ),
              ),
            ),
          ),
        if (order.items.isNotEmpty)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  summaryText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.white : AppColors.textPrimary,
                  ),
                ),
                AppSpacing.v2,
                Text(
                  '$totalQty ${totalQty == 1 ? 'item' : 'items'}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: isDark ? AppColors.slate400 : AppColors.slate500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _previewThumb(String image, String name, bool isDark) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : AppColors.slate100,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
          width: 0.8,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: AppProductImage(
          url: image,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          fallback: const Icon(
            Icons.shopping_bag_outlined,
            size: 18,
            color: AppColors.slate400,
          ),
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
        if (product == null) {
          missing++;
          continue;
        }
        final variant = line.variantSku.isEmpty
            ? null
            : product.variants.firstWhereOrNull(
                (v) => v.sku == line.variantSku,
              );

        final minQty = product.minimumQuantity > 0
            ? product.minimumQuantity
            : 1;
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

        cart.add(
          product,
          variant: variant,
          companyId: widget.order.companyId,
          companyName: widget.order.companyName,
          qty: desiredQty,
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
