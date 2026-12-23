import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/services/admin_company_name.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/models/order.dart';
import '../../../core/models/product.dart';
import '../../../core/models/review.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/qr_deep_link_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../admin_shell.dart';
import '../orders/order_pipeline_cubit.dart';
import '../orders/widgets/confirm_order_dialog.dart';
import '../orders/widgets/order_items_dialog.dart';
import '../orders/widgets/payment_verification_dialog.dart';
import '../qr/widgets/entity_qr_dialog.dart';
import '../widgets/data_period_filter.dart';
import 'admin_dashboard_cubit.dart';

/// Comprehensive Admin Dashboard matching the reference design:
///  * "Needs Attention Today" banner
///  * 2x2 Core Metric Grid (Today's Orders, Pending Action, Today's Revenue, Store Rating)
///  * Order Pipeline Preview (Pending & Confirmed columns with customer name primary)
///  * Payments Awaiting Confirmation list
///  * Operational Hub (12 modules with live count badges)
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late final AdminDashboardCubit _cubit;

  @override
  void initState() {
    super.initState();
    _cubit = AdminDashboardCubit(
      companyId: AuthSession.currentUser?.companyId ?? '',
    )..start();
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return BlocProvider<AdminDashboardCubit>.value(
      value: _cubit,
      child: AdminShell(
        title: l10n.dashboard,
        actions: [
          const DataPeriodAppBarButton(),
          IconButton(
            icon: const Icon(Icons.qr_code_2_rounded),
            tooltip: 'Shop QR & Share Link',
            onPressed: () {
              final user = AuthSession.currentUser;
              final shopId = user?.companyId.isNotEmpty == true
                  ? user!.companyId
                  : 'masala-mart';
              final shopName = AdminCompanyName.instance.displayName(user);
              showEntityQrDialog(
                context: context,
                type: QrEntityType.shop,
                title: shopName,
                shopId: shopId,
                shopName: shopName,
                subtitle: 'Shop ID: $shopId',
              );
            },
          ),
        ],
        child: BlocBuilder<AdminDashboardCubit, AdminDashboardState>(
          builder: (context, state) {
            return Column(
              children: [
                if (state.refreshing)
                  const LinearProgressIndicator(minHeight: 2),
                if (state.error != null && state.orders.isNotEmpty)
                  Material(
                    color: AppColors.danger.withValues(alpha: 0.08),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: AppColors.danger,
                          ),
                          AppSpacing.h8,
                          Expanded(
                            child: Text(
                              'Could not refresh dashboard: ${state.error}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _cubit.retry,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: _DashboardBody(
                    period: state.period,
                    orders: state.orders,
                    products: state.products,
                    reviews: state.reviews,
                    isLoading: state.loading && state.orders.isEmpty,
                    error: state.orders.isEmpty ? state.error : null,
                    onRetry: _cubit.retry,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DashboardBody extends StatelessWidget {
  final DataPeriod period;
  final List<Order> orders;
  final List<Product> products;
  final List<Review> reviews;
  final bool isLoading;
  final String? error;
  final VoidCallback onRetry;

  const _DashboardBody({
    required this.period,
    required this.orders,
    required this.products,
    required this.reviews,
    required this.isLoading,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    // Date metrics calculation for the current business day
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);

    final todayOrders = orders.where((o) {
      if (o.createdAt == null) return false;
      return o.createdAt!.isAfter(startOfToday) &&
          o.createdAt!.isBefore(endOfToday);
    }).toList();

    final pendingOrders = orders
        .where((o) => o.orderStatus == OrderStatus.pending)
        .toList();

    final confirmedOrders = orders
        .where((o) => o.orderStatus == OrderStatus.confirmed)
        .toList();

    final todayRevenue = todayOrders
        .where((o) => !o.isCancelled)
        .fold<double>(0, (sum, o) => sum + o.totalAmount);

    final pendingPayments = orders
        .where((o) => !o.isPaid && !o.isCancelled)
        .toList();

    final lowStockSkus = products
        .where((p) => !p.isUnlimitedStock && p.stockQty <= 5)
        .toList();

    final avgRating = reviews.isEmpty
        ? 5.0
        : (reviews.fold<double>(0, (sum, r) => sum + r.rating) /
              reviews.length);

    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 40,
                color: AppColors.danger,
              ),
              AppSpacing.v12,
              const Text(
                'Error loading dashboard',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              AppSpacing.v6,
              Text(
                error!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.slate500),
              ),
              AppSpacing.v14,
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. "Needs Attention Today" Banner
              if (pendingOrders.isNotEmpty ||
                  pendingPayments.isNotEmpty ||
                  lowStockSkus.isNotEmpty) ...[
                _NeedsAttentionBanner(
                  pendingCount: pendingOrders.length,
                  unpaidCount: pendingPayments.length,
                  lowStockCount: lowStockSkus.length,
                ),
                AppSpacing.v18,
              ],

              // 2. 2x2 Metric Grid
              _MetricsGrid(
                todayOrdersCount: todayOrders.length,
                pendingCount: pendingOrders.length,
                todayRevenue: todayRevenue,
                storeRating: avgRating,
                reviewCount: reviews.length,
              ),
              AppSpacing.v24,

              // 2b. Selected Period Breakdown (date-dependent vs lifetime)
              _PeriodSummarySection(period: period, orders: orders),
              AppSpacing.v24,

              // 3. Order Pipeline Preview (Pending & Confirmed)
              _OrderPipelinePreview(
                pendingOrders: pendingOrders,
                confirmedOrders: confirmedOrders,
              ),
              AppSpacing.v24,

              // 4. Payments Awaiting Confirmation Section
              if (pendingPayments.isNotEmpty) ...[
                _PaymentsAwaitingConfirmation(
                  orders: pendingPayments.take(4).toList(),
                ),
                AppSpacing.v24,
              ],

              // 5. Store Modules / Operational Hub (12 Modules)
              _OperationalHub(
                openOrdersCount: orders.where((o) => o.isOpen).length,
                productsCount: products.length,
                lowStockCount: lowStockSkus.length,
              ),
              AppSpacing.v32,
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 1. "Needs Attention Today" Banner
// -----------------------------------------------------------------------------
class _PeriodSummarySection extends StatelessWidget {
  const _PeriodSummarySection({required this.period, required this.orders});

  final DataPeriod period;
  final List<Order> orders;

  @override
  Widget build(BuildContext context) {
    final pendingCount = orders
        .where((o) => o.orderStatus == OrderStatus.pending)
        .length;
    final confirmedCount = orders
        .where((o) => o.orderStatus == OrderStatus.confirmed)
        .length;
    final inProgressCount = orders
        .where(
          (o) =>
              o.orderStatus == OrderStatus.packing ||
              o.orderStatus == OrderStatus.ready ||
              o.orderStatus == OrderStatus.onTheWay,
        )
        .length;
    final deliveredCount = orders
        .where((o) => o.orderStatus == OrderStatus.delivered)
        .length;
    final completedCount = orders
        .where((o) => o.orderStatus == OrderStatus.completed)
        .length;
    final cancelledCount = orders
        .where((o) => o.orderStatus == OrderStatus.cancelled)
        .length;
    final periodRevenue = orders
        .where((o) => !o.isCancelled)
        .fold<double>(0, (sum, o) => sum + o.totalAmount);
    final paymentPendingCount = orders
        .where((o) => !o.isPaid && !o.isCancelled)
        .length;

    return Container(
      key: const Key('dashboard-period-summary'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(
                Icons.date_range_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              Text(
                'Selected Period · ${period.label}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'Date-filtered',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.v12,
          if (orders.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.inbox_outlined,
                    size: 20,
                    color: AppColors.slate500,
                  ),
                  AppSpacing.h8,
                  Expanded(
                    child: Text(
                      'No data available for the selected period.',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.slate500,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _PeriodStatChip(
                  label: 'Total Orders',
                  value: '${orders.length}',
                  color: AppColors.textPrimary,
                ),
                _PeriodStatChip(
                  label: 'Period Revenue',
                  value: formatCurrency(periodRevenue),
                  color: const Color(0xFF2E7D32),
                ),
                _PeriodStatChip(
                  label: 'Pending',
                  value: '$pendingCount',
                  color: const Color(0xFFE65100),
                  onTap: () => context.push(AppRoutes.adminOrdersPending),
                ),
                _PeriodStatChip(
                  label: 'Confirmed',
                  value: '$confirmedCount',
                  color: const Color(0xFF1565C0),
                  onTap: () => context.push(AppRoutes.adminOrdersConfirmed),
                ),
                _PeriodStatChip(
                  label: 'In Progress',
                  value: '$inProgressCount',
                  color: const Color(0xFF6A1B9A),
                  onTap: () => context.push(AppRoutes.adminOrdersOnProgress),
                ),
                _PeriodStatChip(
                  label: 'Delivered',
                  value: '$deliveredCount',
                  color: const Color(0xFF00838F),
                  onTap: () => context.push(AppRoutes.adminOrdersDelivered),
                ),
                _PeriodStatChip(
                  label: 'Completed',
                  value: '$completedCount',
                  color: const Color(0xFF2E7D32),
                  onTap: () => context.push(AppRoutes.adminOrdersCompleted),
                ),
                _PeriodStatChip(
                  label: 'Cancelled',
                  value: '$cancelledCount',
                  color: AppColors.danger,
                  onTap: () => context.push(AppRoutes.adminOrdersCancelled),
                ),
                _PeriodStatChip(
                  label: 'Payment Pending',
                  value: '$paymentPendingCount',
                  color: const Color(0xFFD84315),
                  onTap: () =>
                      context.push(AppRoutes.adminOrdersPaymentPending),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _PeriodStatChip extends StatefulWidget {
  const _PeriodStatChip({
    required this.label,
    required this.value,
    required this.color,
    this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;

  @override
  State<_PeriodStatChip> createState() => _PeriodStatChipState();
}

class _PeriodStatChipState extends State<_PeriodStatChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _hovered
            ? widget.color.withValues(alpha: 0.06)
            : AppColors.slate50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _hovered
              ? widget.color.withValues(alpha: 0.4)
              : AppColors.slate200,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slate500,
                ),
              ),
              if (widget.onTap != null) ...[
                const SizedBox(width: 2),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 13,
                  color: AppColors.slate400,
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            widget.value,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: widget.color,
            ),
          ),
        ],
      ),
    );
    if (widget.onTap == null) return content;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(10),
        child: content,
      ),
    );
  }
}

class _NeedsAttentionBanner extends StatelessWidget {
  final int pendingCount;
  final int unpaidCount;
  final int lowStockCount;

  const _NeedsAttentionBanner({
    required this.pendingCount,
    required this.unpaidCount,
    required this.lowStockCount,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 18 : 16,
        vertical: isDesktop ? 16 : 14,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1), // Light amber
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFD54F)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: const Color(0xFFF57C00),
                size: isDesktop ? 24 : 22,
              ),
              AppSpacing.h8,
              Text(
                'Needs Attention Today',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: isDesktop ? 16.5 : 15,
                  color: const Color(0xFFE65100),
                ),
              ),
            ],
          ),
          AppSpacing.v10,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (pendingCount > 0)
                _ChipItem(
                  label: 'Awaiting Approval: $pendingCount',
                  icon: Icons.pending_actions,
                  color: const Color(0xFFD84315),
                  onTap: () => context.push(AppRoutes.adminOrdersPending),
                ),
              if (unpaidCount > 0)
                _ChipItem(
                  label: 'Pending Payments: $unpaidCount',
                  icon: Icons.payment,
                  color: const Color(0xFFE65100),
                  onTap: () =>
                      context.push(AppRoutes.adminOrdersPaymentPending),
                ),
              if (lowStockCount > 0)
                _ChipItem(
                  label: 'Low Stock SKUs: $lowStockCount',
                  icon: Icons.inventory_2_outlined,
                  color: const Color(0xFFBF360C),
                  onTap: () => context.go(AppRoutes.adminProducts),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChipItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ChipItem({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 12 : 10,
          vertical: isDesktop ? 6 : 5,
        ),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: isDesktop ? 15 : 14, color: color),
            AppSpacing.h6,
            Text(
              label,
              style: TextStyle(
                fontSize: isDesktop ? 13 : 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 2. 2x2 Core Metrics Grid
// -----------------------------------------------------------------------------
class _MetricsGrid extends StatelessWidget {
  final int todayOrdersCount;
  final int pendingCount;
  final double todayRevenue;
  final double storeRating;
  final int reviewCount;

  const _MetricsGrid({
    required this.todayOrdersCount,
    required this.pendingCount,
    required this.todayRevenue,
    required this.storeRating,
    required this.reviewCount,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 650;
        final double itemWidth = isNarrow
            ? (constraints.maxWidth - 12) / 2
            : (constraints.maxWidth - 36) / 4;

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            // Card 1: Today's Orders
            SizedBox(
              width: itemWidth,
              child: _MetricCard(
                icon: Icons.receipt_long_outlined,
                iconColor: AppColors.blue.shade700,
                iconBg: AppColors.blue.shade50,
                title: 'Today\'s Orders',
                value: '$todayOrdersCount',
                subtitle: 'Placed since midnight',
                onTap: () => context.push(AppRoutes.adminOrdersPending),
              ),
            ),

            // Card 2: Pending Action (Urgent)
            SizedBox(
              width: itemWidth,
              child: _MetricCard(
                icon: Icons.pending_actions_outlined,
                iconColor: AppColors.orange.shade800,
                iconBg: AppColors.orange.shade50,
                title: 'Pending Action',
                value: '$pendingCount',
                subtitle: 'Awaiting confirmation',
                badgeText: pendingCount > 0 ? 'URGENT' : null,
                badgeColor: AppColors.red.shade700,
                onTap: () => context.push(AppRoutes.adminOrdersPending),
              ),
            ),

            // Card 3: Today's Revenue
            SizedBox(
              width: itemWidth,
              child: _MetricCard(
                icon: Icons.currency_rupee,
                iconColor: AppColors.green.shade700,
                iconBg: AppColors.green.shade50,
                title: 'Today\'s Revenue',
                value: formatCurrency(todayRevenue),
                subtitle: 'Gross sales today',
                onTap: () => context.go(AppRoutes.adminReports),
              ),
            ),

            // Card 4: Store Rating
            SizedBox(
              width: itemWidth,
              child: _MetricCard(
                icon: Icons.star_rounded,
                iconColor: AppColors.amber.shade800,
                iconBg: AppColors.amber.shade50,
                title: 'Store Rating',
                value: '${storeRating.toStringAsFixed(1)} ★',
                subtitle: 'From $reviewCount reviews',
                onTap: () => context.go(AppRoutes.adminReviews),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MetricCard extends StatefulWidget {
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String title;
  final String value;
  final String subtitle;
  final String? badgeText;
  final Color? badgeColor;
  final VoidCallback onTap;

  const _MetricCard({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.title,
    required this.value,
    required this.subtitle,
    this.badgeText,
    this.badgeColor,
    required this.onTap,
  });

  @override
  State<_MetricCard> createState() => _MetricCardState();
}

class _MetricCardState extends State<_MetricCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final defaultBorder = AppTheme.adminCardBorder(context);
    final hoverBorder = widget.iconColor.withValues(alpha: 0.6);
    final isDesktop = context.isDesktop;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        transform: _isHovered
            ? Matrix4.translationValues(0.0, -2.0, 0.0)
            : Matrix4.identity(),
        decoration: BoxDecoration(
          color: _isHovered
              ? (isDark
                    ? AppTheme.adminCardHoverDark
                    : AppTheme.adminCardHoverLight)
              : theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _isHovered ? hoverBorder : defaultBorder,
            width: _isHovered ? 1.5 : 1.0,
          ),
          boxShadow: _isHovered
              ? [
                  BoxShadow(
                    color: widget.iconColor.withValues(
                      alpha: isDark ? 0.2 : 0.08,
                    ),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [
                  BoxShadow(
                    color: AppColors.black.withValues(
                      alpha: isDark ? 0.15 : 0.02,
                    ),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Material(
          color: AppColors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: EdgeInsets.all(isDesktop ? 16 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(isDesktop ? 8 : 7),
                        decoration: BoxDecoration(
                          color: widget.iconBg,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          widget.icon,
                          size: isDesktop ? 22 : 18,
                          color: widget.iconColor,
                        ),
                      ),
                      const Spacer(),
                      if (widget.badgeText != null)
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: isDesktop ? 7 : 6,
                            vertical: isDesktop ? 3 : 2,
                          ),
                          decoration: BoxDecoration(
                            color: (widget.badgeColor ?? AppColors.red)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            widget.badgeText!,
                            style: AppTheme.adminBadgeText(context).copyWith(
                              color: widget.badgeColor ?? AppColors.red,
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: isDesktop ? 14 : 12),
                  Text(
                    widget.value,
                    style: AppTheme.adminMetricValue(context),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  AppSpacing.v2,
                  Text(widget.title, style: AppTheme.adminMetricLabel(context)),
                  Text(
                    widget.subtitle,
                    style: TextStyle(
                      fontSize: isDesktop ? 12.5 : 10.5,
                      color: AppColors.grey.shade500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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

// -----------------------------------------------------------------------------
// 3. Order Pipeline Preview (Pending & Confirmed)
// -----------------------------------------------------------------------------
class _OrderPipelinePreview extends StatelessWidget {
  final List<Order> pendingOrders;
  final List<Order> confirmedOrders;

  const _OrderPipelinePreview({
    required this.pendingOrders,
    required this.confirmedOrders,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ClickableSectionTitle(
          key: const Key('dashboard-section-order-pipeline'),
          title: 'Order Pipeline',
          onTap: () => context.push(AppRoutes.adminOrdersPending),
        ),
        AppSpacing.v8,
        LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 650;
            return isMobile
                ? Column(
                    children: [
                      _PipelinePreviewColumn(
                        title: 'PENDING',
                        orders: pendingOrders.take(3).toList(),
                        color: AppColors.orange.shade800,
                        isPendingColumn: true,
                      ),
                      AppSpacing.v12,
                      _PipelinePreviewColumn(
                        title: 'CONFIRMED',
                        orders: confirmedOrders.take(3).toList(),
                        color: AppColors.blue.shade700,
                        isPendingColumn: false,
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _PipelinePreviewColumn(
                          title: 'PENDING',
                          orders: pendingOrders.take(3).toList(),
                          color: AppColors.orange.shade800,
                          isPendingColumn: true,
                        ),
                      ),
                      AppSpacing.h14,
                      Expanded(
                        child: _PipelinePreviewColumn(
                          title: 'CONFIRMED',
                          orders: confirmedOrders.take(3).toList(),
                          color: AppColors.blue.shade700,
                          isPendingColumn: false,
                        ),
                      ),
                    ],
                  );
          },
        ),
      ],
    );
  }
}

class _PipelinePreviewColumn extends StatelessWidget {
  final String title;
  final List<Order> orders;
  final Color color;
  final bool isPendingColumn;

  const _PipelinePreviewColumn({
    required this.title,
    required this.orders,
    required this.color,
    required this.isPendingColumn,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = context.isDesktop;

    return Container(
      padding: EdgeInsets.all(isDesktop ? 16 : 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ClickableColumnTitle(
            key: Key(
              isPendingColumn
                  ? 'dashboard-section-pending'
                  : 'dashboard-section-confirmed',
            ),
            title: '$title (${orders.length})',
            color: color,
            onTap: () => context.push(
              isPendingColumn
                  ? AppRoutes.adminOrdersPending
                  : AppRoutes.adminOrdersConfirmed,
            ),
          ),
          AppSpacing.v10,
          if (orders.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No orders in $title',
                  style: TextStyle(
                    fontSize: isDesktop ? 13 : 12,
                    color: AppColors.grey,
                  ),
                ),
              ),
            )
          else
            for (final o in orders) ...[
              _CompactPreviewCard(order: o, isPending: isPendingColumn),
              AppSpacing.v8,
            ],
        ],
      ),
    );
  }
}

class _CompactPreviewCard extends StatelessWidget {
  final Order order;
  final bool isPending;

  const _CompactPreviewCard({required this.order, required this.isPending});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = context.isDesktop;
    final dateStr = order.createdAt != null
        ? DateFormat('hh:mm a').format(order.createdAt!)
        : '';

    return Container(
      padding: EdgeInsets.all(isDesktop ? 12 : 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  order.customerName.isNotEmpty
                      ? order.customerName
                      : 'Guest Customer',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: isDesktop ? 15 : 13.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                formatCurrency(order.totalAmount),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: isDesktop ? 15.5 : 13.5,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          AppSpacing.v4,
          Row(
            children: [
              Text(
                order.reference,
                style: TextStyle(
                  fontSize: isDesktop ? 12.5 : 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.grey.shade600,
                ),
              ),
              if (dateStr.isNotEmpty)
                Text(
                  ' · $dateStr',
                  style: TextStyle(
                    fontSize: isDesktop ? 12 : 11,
                    color: AppColors.grey.shade500,
                  ),
                ),
              const Spacer(),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isDesktop ? 7 : 5,
                  vertical: isDesktop ? 2.5 : 1.5,
                ),
                decoration: BoxDecoration(
                  color: order.isSelfPickup
                      ? AppColors.blue.withValues(alpha: 0.1)
                      : AppColors.teal.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  order.isSelfPickup ? 'Pickup' : 'Delivery',
                  style: TextStyle(
                    fontSize: isDesktop ? 11 : 9.5,
                    fontWeight: FontWeight.bold,
                    color: order.isSelfPickup
                        ? AppColors.blue.shade800
                        : AppColors.teal.shade800,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 14),
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.shopping_bag_outlined,
                  size: isDesktop ? 18 : 16,
                ),
                tooltip: 'Preview Items',
                onPressed: () => OrderItemsPreviewDialog.show(context, order),
              ),
              const Spacer(),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () =>
                    context.push(AppRoutes.adminOrderDetailsPath(order.id)),
                child: Text(
                  'Details',
                  style: TextStyle(fontSize: isDesktop ? 13 : 12),
                ),
              ),
              if (isPending) ...[
                AppSpacing.h4,
                FilledButton(
                  key: Key('dashboard-confirm-${order.id}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green.shade700,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => _quickConfirm(context, order),
                  child: Text(
                    'Confirm',
                    style: TextStyle(fontSize: isDesktop ? 13 : 12),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  void _quickConfirm(BuildContext context, Order order) async {
    final targetCompanyId = order.companyId.isNotEmpty
        ? order.companyId
        : (AuthSession.currentUser?.companyId ?? '');
    final confirmed = await showConfirmOrderDialog(
      context,
      order: order,
      onConfirm: (selectedDate) async {
        if (targetCompanyId.isNotEmpty) {
          await AdminOrderPipelineManager.instance
              .cubitFor(targetCompanyId)
              .advanceOrder(
                order,
                OrderStatus.confirmed,
                expectedDeliveryDate: selectedDate,
              );
        } else {
          await repo.updateOrderStatus(
            order.id,
            OrderStatus.confirmed,
            companyId: order.companyId,
            expectedDeliveryDate: selectedDate,
          );
        }
      },
    );
    if (!confirmed || !context.mounted) return;
    ScaffoldMessenger.of(context).showAppToast(
      SnackBar(
        content: Text('Order ${order.reference} confirmed!'),
        backgroundColor: AppColors.green.shade800,
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 4. Payments Awaiting Confirmation Section
// -----------------------------------------------------------------------------
class _PaymentsAwaitingConfirmation extends StatelessWidget {
  final List<Order> orders;

  const _PaymentsAwaitingConfirmation({required this.orders});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = context.isDesktop;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ClickableSectionTitle(
          key: const Key('dashboard-section-payments-awaiting'),
          icon: Icons.payments_outlined,
          iconColor: AppColors.orange.shade800,
          title: 'Payments Awaiting Confirmation',
          onTap: () => context.push(AppRoutes.adminOrdersPaymentPending),
        ),
        AppSpacing.v8,
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: orders.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final o = orders[i];
              return ListTile(
                dense: !isDesktop,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: isDesktop ? 16 : 12,
                  vertical: isDesktop ? 4 : 0,
                ),
                title: Text(
                  o.customerName.isNotEmpty ? o.customerName : 'Guest Customer',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: isDesktop ? 15 : 14,
                  ),
                ),
                subtitle: Row(
                  children: [
                    Text(
                      o.reference,
                      style: TextStyle(fontSize: isDesktop ? 12.5 : 11),
                    ),
                    AppSpacing.h6,
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: o.hasPaymentMethod
                            ? (o.isUpi
                                  ? AppColors.indigo.withValues(alpha: 0.1)
                                  : AppColors.teal.withValues(alpha: 0.1))
                            : AppColors.orange.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            o.isUpi
                                ? Icons.qr_code_2
                                : (o.isCash
                                      ? Icons.payments_outlined
                                      : Icons.schedule),
                            size: 11,
                            color: o.hasPaymentMethod
                                ? (o.isUpi
                                      ? AppColors.indigo.shade700
                                      : AppColors.teal.shade700)
                                : AppColors.orange.shade800,
                          ),
                          AppSpacing.h3,
                          Text(
                            o.paymentMethodDisplay,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                              color: o.hasPaymentMethod
                                  ? (o.isUpi
                                        ? AppColors.indigo.shade700
                                        : AppColors.teal.shade700)
                                  : AppColors.orange.shade900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatCurrency(o.totalAmount),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: isDesktop ? 15.5 : 14,
                      ),
                    ),
                    AppSpacing.h12,
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.symmetric(
                          horizontal: isDesktop ? 12 : 10,
                          vertical: isDesktop ? 8 : 4,
                        ),
                      ),
                      onPressed: () => _confirmPayment(context, o),
                      child: Text(
                        'Verify',
                        style: TextStyle(fontSize: isDesktop ? 13 : 12),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _confirmPayment(BuildContext context, Order order) async {
    await PaymentVerificationDialog.show(context, order);
  }
}

// -----------------------------------------------------------------------------
// 5. Store Modules / Operational Hub
// -----------------------------------------------------------------------------
class _OperationalHub extends StatelessWidget {
  final int openOrdersCount;
  final int productsCount;
  final int lowStockCount;

  const _OperationalHub({
    required this.openOrdersCount,
    required this.productsCount,
    required this.lowStockCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final modules = [
      _HubItem(
        icon: Icons.view_kanban,
        title: 'Orders Pipeline',
        subtitle: 'Manage & dispatch orders',
        route: AppRoutes.adminOrdersPending,
        badge: openOrdersCount > 0 ? '$openOrdersCount' : null,
        badgeColor: AppColors.orange.shade800,
        color: AppColors.blue.shade700,
      ),
      _HubItem(
        icon: Icons.inventory_2,
        title: 'Products',
        subtitle: 'Catalog, pricing & stock',
        route: AppRoutes.adminProducts,
        badge: productsCount > 0 ? '$productsCount' : null,
        color: AppColors.teal.shade700,
      ),
      _HubItem(
        icon: Icons.category,
        title: 'Categories',
        subtitle: 'Organize catalog taxonomy',
        route: AppRoutes.adminCategories,
        color: AppColors.indigo.shade700,
      ),
      _HubItem(
        icon: Icons.local_offer,
        title: 'Vouchers',
        subtitle: 'Coupons & discounts',
        route: AppRoutes.adminVouchers,
        color: AppColors.pink.shade700,
      ),
      _HubItem(
        icon: Icons.badge,
        title: 'Employees',
        subtitle: 'Staff roles & permissions',
        route: AppRoutes.adminEmployees,
        color: AppColors.deepPurple.shade700,
      ),
      _HubItem(
        icon: Icons.admin_panel_settings,
        title: 'Admins',
        subtitle: 'Admin access controls',
        route: AppRoutes.adminAdmins,
        color: AppColors.brown.shade700,
      ),
      _HubItem(
        icon: Icons.local_shipping,
        title: 'Delivery Charges',
        subtitle: 'Pincode delivery fees',
        route: AppRoutes.adminDelivery,
        color: AppColors.blueGrey.shade700,
      ),
      _HubItem(
        icon: Icons.storefront,
        title: AppLocalizations.of(context).shopSettings,
        subtitle: AppLocalizations.of(context).shopSettingsSubtitle,
        route: AppRoutes.adminShopSettings,
        color: AppColors.indigo.shade700,
      ),
      _HubItem(
        icon: Icons.image,
        title: 'Banners',
        subtitle: 'Promos & hero carousels',
        route: AppRoutes.adminBanners,
        color: AppColors.amber.shade900,
      ),
      _HubItem(
        icon: Icons.star,
        title: 'Reviews',
        subtitle: 'Ratings & feedback',
        route: AppRoutes.adminReviews,
        color: AppColors.orange.shade800,
      ),
      _HubItem(
        icon: Icons.bar_chart,
        title: 'Reports',
        subtitle: 'Sales & revenue metrics',
        route: AppRoutes.adminReports,
        color: AppColors.green.shade800,
      ),
      _HubItem(
        icon: Icons.qr_code_2,
        title: 'QR Codes',
        subtitle: 'Store & product deep links',
        route: AppRoutes.adminQr,
        color: AppColors.purple.shade700,
      ),
      _HubItem(
        icon: Icons.grid_view_rounded,
        title: 'Home Explore Categories',
        subtitle: 'Curate home category pills',
        route: AppRoutes.adminExploreCategories,
        color: AppColors.deepOrange.shade700,
      ),
      _HubItem(
        icon: Icons.local_fire_department,
        title: 'Home Trending Now',
        subtitle: 'Manage trending home shelf',
        route: AppRoutes.adminTrendingNow,
        color: AppColors.amber.shade800,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              'Store Modules',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '${modules.length} modules available',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.7,
                ),
              ),
            ),
          ],
        ),
        AppSpacing.v12,
        LayoutBuilder(
          builder: (context, constraints) {
            final int crossAxisCount;
            final double childAspectRatio;

            if (constraints.maxWidth < 600) {
              // Mobile: compact 2-column layout
              crossAxisCount = 2;
              childAspectRatio = 1.15;
            } else if (constraints.maxWidth < 950) {
              // Tablet: 3 columns
              crossAxisCount = 3;
              childAspectRatio = 1.22;
            } else if (constraints.maxWidth < 1300) {
              // Desktop: 4 columns
              crossAxisCount = 4;
              childAspectRatio = 1.28;
            } else {
              // Wide desktop: 4 columns
              crossAxisCount = 4;
              childAspectRatio = 1.35;
            }

            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                childAspectRatio: childAspectRatio,
              ),
              itemCount: modules.length,
              itemBuilder: (context, i) => _StoreModuleCard(module: modules[i]),
            );
          },
        ),
      ],
    );
  }
}

class _StoreModuleCard extends StatefulWidget {
  final _HubItem module;

  const _StoreModuleCard({required this.module});

  @override
  State<_StoreModuleCard> createState() => _StoreModuleCardState();
}

class _StoreModuleCardState extends State<_StoreModuleCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final m = widget.module;

    final defaultBorderColor = AppTheme.adminCardBorder(context);
    final hoverBorderColor = m.color.withValues(alpha: 0.7);

    final cardBgColor = _isHovered
        ? (isDark ? AppTheme.adminCardHoverDark : AppTheme.adminCardHoverLight)
        : theme.colorScheme.surface;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        transform: _isHovered
            ? Matrix4.translationValues(0.0, -3.0, 0.0)
            : Matrix4.identity(),
        decoration: BoxDecoration(
          color: cardBgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _isHovered ? hoverBorderColor : defaultBorderColor,
            width: _isHovered ? 1.5 : 1.0,
          ),
          boxShadow: _isHovered
              ? [
                  BoxShadow(
                    color: m.color.withValues(alpha: isDark ? 0.25 : 0.12),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                  BoxShadow(
                    color: AppColors.black.withValues(
                      alpha: isDark ? 0.35 : 0.04,
                    ),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : [
                  BoxShadow(
                    color: AppColors.black.withValues(
                      alpha: isDark ? 0.2 : 0.03,
                    ),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Material(
          color: AppColors.transparent,
          child: InkWell(
            onTap: () {
              try {
                context.go(m.route);
              } catch (_) {}
            },
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Themed icon container placed at top
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _isHovered
                                ? m.color.withValues(alpha: 0.18)
                                : m.color.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(m.icon, color: m.color, size: 26),
                        ),
                        AppSpacing.v10,
                        // Centered title directly below icon
                        Text(
                          m.title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            height: 1.2,
                            color: _isHovered
                                ? m.color
                                : theme.colorScheme.onSurface,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        AppSpacing.v4,
                        // Supporting text
                        Text(
                          m.subtitle,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: theme.colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.8),
                            height: 1.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
                if (m.badge != null)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: m.badgeColor ?? theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: (m.badgeColor ?? theme.colorScheme.primary)
                                .withValues(alpha: 0.35),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Text(
                        m.badge!,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppColors.white,
                          height: 1.0,
                        ),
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

class _ClickableSectionTitle extends StatefulWidget {
  const _ClickableSectionTitle({
    super.key,
    required this.title,
    required this.onTap,
    this.icon,
    this.iconColor,
  });

  final String title;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? iconColor;

  @override
  State<_ClickableSectionTitle> createState() => _ClickableSectionTitleState();
}

class _ClickableSectionTitleState extends State<_ClickableSectionTitle> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;
    final theme = Theme.of(context);
    final baseStyle = AppTheme.adminSectionTitle(context);

    final accentColor = widget.iconColor ?? theme.colorScheme.primary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: _hovered
                ? accentColor.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                AnimatedScale(
                  scale: _hovered ? 1.08 : 1.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    widget.icon,
                    size: isDesktop ? 22 : 20,
                    color: accentColor,
                  ),
                ),
                AppSpacing.h8,
              ],
              Flexible(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  style: baseStyle.copyWith(
                    color: _hovered
                        ? theme.colorScheme.primary
                        : baseStyle.color,
                  ),
                  child: Text(widget.title),
                ),
              ),
              AppSpacing.h4,
              AnimatedSlide(
                offset: _hovered ? const Offset(0.2, 0) : Offset.zero,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: isDesktop ? 22 : 20,
                  color: _hovered
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClickableColumnTitle extends StatefulWidget {
  const _ClickableColumnTitle({
    super.key,
    required this.title,
    required this.color,
    required this.onTap,
  });

  final String title;
  final Color color;
  final VoidCallback onTap;

  @override
  State<_ClickableColumnTitle> createState() => _ClickableColumnTitleState();
}

class _ClickableColumnTitleState extends State<_ClickableColumnTitle> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
          decoration: BoxDecoration(
            color: _hovered
                ? widget.color.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: _hovered ? 5 : 4,
                height: isDesktop ? 18 : 16,
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              AppSpacing.h8,
              Text(
                widget.title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: isDesktop ? 14.5 : 13,
                  color: widget.color,
                ),
              ),
              AppSpacing.h4,
              AnimatedSlide(
                offset: _hovered ? const Offset(0.2, 0) : Offset.zero,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: isDesktop ? 18 : 16,
                  color: widget.color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubItem {
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
  final String? badge;
  final Color? badgeColor;
  final Color color;

  const _HubItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
    this.badge,
    this.badgeColor,
    required this.color,
  });
}
