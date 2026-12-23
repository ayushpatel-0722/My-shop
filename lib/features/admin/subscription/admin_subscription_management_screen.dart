import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/models/subscription_management.dart';
import '../../../core/services/rtdb_subscription_service.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../admin_shell.dart';
import 'admin_subscription_screen.dart';
import 'subscription_management_cubit.dart';

/// Read-only Admin Panel view for Order-Based Subscription Plans and
/// Product & Category Subscription Plans sourced from Firebase Realtime Database.
class AdminSubscriptionManagementScreen extends StatefulWidget {
  const AdminSubscriptionManagementScreen({
    super.key,
    this.rtdbReader,
    this.usageLoader,
    this.initialTabIndex = 0,
  });

  final SubscriptionRtdbReader? rtdbReader;
  final Future<ShopCatalogUsage> Function()? usageLoader;
  final int initialTabIndex;

  @override
  State<AdminSubscriptionManagementScreen> createState() =>
      _AdminSubscriptionManagementScreenState();
}

class _AdminSubscriptionManagementScreenState
    extends State<AdminSubscriptionManagementScreen> {
  late final SubscriptionManagementCubit _cubit;

  @override
  void initState() {
    super.initState();
    _cubit = SubscriptionManagementCubit(
      rtdbReader: widget.rtdbReader,
      usageLoader: widget.usageLoader,
    )..start();
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BlocProvider<SubscriptionManagementCubit>.value(
      value: _cubit,
      child: AdminShell(
        title: 'Subscription Management',
        showBack: true,
        backRoute: AppRoutes.admin,
        child: DefaultTabController(
          length: 2,
          initialIndex: widget.initialTabIndex.clamp(0, 1),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.surfaceDark : AppColors.white,
                  border: Border(
                    bottom: BorderSide(
                      color: isDark ? AppTheme.borderDark : AppColors.slate200,
                    ),
                  ),
                ),
                child: TabBar(
                  isScrollable: context.isMobile,
                  tabAlignment: context.isMobile
                      ? TabAlignment.start
                      : TabAlignment.fill,
                  labelColor: AppTheme.primaryDeep,
                  unselectedLabelColor: isDark
                      ? AppColors.slate400
                      : AppColors.slate600,
                  indicatorColor: AppColors.primary,
                  indicatorWeight: 2.5,
                  tabs: const [
                    Tab(
                      icon: Icon(Icons.receipt_long_outlined, size: 18),
                      text: 'Order Plan',
                    ),
                    Tab(
                      icon: Icon(Icons.inventory_2_outlined, size: 18),
                      text: 'Product & Category Plan',
                    ),
                  ],
                ),
              ),
              Expanded(
                child:
                    BlocBuilder<
                      SubscriptionManagementCubit,
                      SubscriptionManagementState
                    >(
                      builder: (context, state) {
                        return TabBarView(
                          children: [
                            _OrderPlanTab(
                              state: state.orderPlan,
                              onRetry: _cubit.subscribeOrderPlan,
                            ),
                            const ProductCategorySubscriptionBody(),
                          ],
                        );
                      },
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Tab 1: Order Subscription Plan
// =============================================================================
class _OrderPlanTab extends StatelessWidget {
  const _OrderPlanTab({required this.state, required this.onRetry});

  final SectionLoadState<OrderSubscriptionPlanConfig> state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (state.loading) {
      return const _CenteredLoading(
        label: 'Loading Order Subscription Plan...',
      );
    }
    if (state.error != null) {
      return _CenteredError(message: state.error!, onRetry: onRetry);
    }
    final config = state.data;
    if (config == null || config.plans.isEmpty) {
      return _CenteredEmpty(
        icon: Icons.receipt_long_outlined,
        title: 'No Order Subscription Slabs Found',
        subtitle: 'No pricing slabs are currently configured under subscriptionPlans/orderBased.',
        onRetry: onRetry,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final symbol = config.currencySymbol;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1020),
        child: ListView(
          padding: EdgeInsets.all(context.isMobile ? 14 : 24),
          children: [
            _PlanHeaderCard(
              title: config.title,
              subtitle:
                  'Monthly website fee slabs calculated from monthly shop sales (${config.currency} • ${config.billingCycle}).',
              isActive: config.isActive,
              trailingBadge: '${config.plans.length} Slabs',
            ),
            AppSpacing.v16,
            if (context.isMobile)
              Column(
                children: [
                  for (var i = 0; i < config.plans.length; i++) ...[
                    if (i > 0) AppSpacing.v10,
                    _OrderSlabMobileCard(
                      slab: config.plans[i],
                      index: i + 1,
                      symbol: symbol,
                    ),
                  ],
                ],
              )
            else
              _StyledTableContainer(
                isDark: isDark,
                child: DataTable(
                  headingRowColor: WidgetStatePropertyAll(
                    isDark ? AppTheme.surfaceContainerDark : AppColors.slate50,
                  ),
                  columns: const [
                    DataColumn(label: Text('#')),
                    DataColumn(label: Text('Monthly Sales')),
                    DataColumn(
                      label: Text('Monthly Website Fee'),
                      numeric: true,
                    ),
                  ],
                  rows: [
                    for (var i = 0; i < config.plans.length; i++)
                      DataRow(
                        cells: [
                          DataCell(
                            Text(
                              '${i + 1}',
                              style: const TextStyle(
                                color: AppColors.slate500,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              config.plans[i].salesLabel,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              formatInr(
                                config.plans[i].monthlyFee,
                                symbol: symbol,
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppTheme.primaryDeep,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OrderSlabMobileCard extends StatelessWidget {
  const _OrderSlabMobileCard({
    required this.slab,
    required this.index,
    required this.symbol,
  });

  final OrderSubscriptionSlab slab;
  final int index;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$index',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppTheme.primaryDeep,
                fontSize: 12.5,
              ),
            ),
          ),
          AppSpacing.h12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Monthly Sales',
                  style: TextStyle(fontSize: 11, color: AppColors.slate500),
                ),
                Text(
                  slab.salesLabel,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text(
                'Monthly Fee',
                style: TextStyle(fontSize: 11, color: AppColors.slate500),
              ),
              Text(
                formatInr(slab.monthlyFee, symbol: symbol),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primaryDeep,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Shared UI Helpers
// =============================================================================
class _PlanHeaderCard extends StatelessWidget {
  const _PlanHeaderCard({
    required this.title,
    required this.subtitle,
    required this.isActive,
    required this.trailingBadge,
  });

  final String title;
  final String subtitle;
  final bool isActive;
  final String trailingBadge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    _StatusPill(isActive: isActive),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.surfaceContainerDark
                            : AppColors.slate100,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        trailingBadge,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                AppSpacing.v6,
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? AppColors.slate400 : AppColors.slate600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.isActive});

  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.success : AppColors.slate500;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isActive ? 'Active' : 'Inactive',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _StyledTableContainer extends StatelessWidget {
  const _StyledTableContainer({required this.isDark, required this.child});

  final bool isDark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final targetWidth = constraints.maxWidth > 680
              ? constraints.maxWidth
              : 680.0;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: targetWidth),
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class _CenteredLoading extends StatelessWidget {
  const _CenteredLoading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            AppSpacing.v12,
            Text(label, style: const TextStyle(color: AppColors.slate500)),
          ],
        ),
      ),
    );
  }
}

class _CenteredEmpty extends StatelessWidget {
  const _CenteredEmpty({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onRetry,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 42, color: AppColors.slate400),
              AppSpacing.v12,
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              AppSpacing.v6,
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.slate500),
              ),
              AppSpacing.v16,
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Refresh'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CenteredError extends StatelessWidget {
  const _CenteredError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 42,
                color: AppColors.danger,
              ),
              AppSpacing.v12,
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13.5),
              ),
              AppSpacing.v16,
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
