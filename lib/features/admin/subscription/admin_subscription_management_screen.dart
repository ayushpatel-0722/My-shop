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
import 'subscription_management_cubit.dart';

/// Read-only Admin Panel view for Order-Based Subscription Plans,
/// Product & Category Subscription Plans, and Popular Search Management
/// sourced from Firebase Realtime Database.
class AdminSubscriptionManagementScreen extends StatefulWidget {
  const AdminSubscriptionManagementScreen({
    super.key,
    this.rtdbReader,
    this.usageLoader,
  });

  final SubscriptionRtdbReader? rtdbReader;
  final Future<ShopCatalogUsage> Function()? usageLoader;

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
          length: 3,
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppColors.primary.withValues(
                                  alpha: 0.25,
                                ),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lock_outline_rounded,
                                  size: 14,
                                  color: AppTheme.primaryDeep,
                                ),
                                AppSpacing.h6,
                                Flexible(
                                  child: Text(
                                    'Read-Only • Firebase Realtime Database',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.primaryDeep,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            'View live subscription slabs and popular search keywords without editing.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark
                                  ? AppColors.slate400
                                  : AppColors.slate600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TabBar(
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
                        Tab(
                          icon: Icon(Icons.trending_up_rounded, size: 18),
                          text: 'Popular Searches',
                        ),
                      ],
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
                            _ProductCategoryPlanTab(
                              planState: state.productCategoryPlan,
                              usageState: state.usage,
                              onRetryPlan: _cubit.subscribeProductCategoryPlan,
                              onRetryUsage: _cubit.loadUsage,
                            ),
                            _PopularSearchesTab(
                              state: state.popularSearches,
                              onRetry: _cubit.subscribePopularSearches,
                            ),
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
// Tab 2: Product & Category Subscription Plan
// =============================================================================
class _ProductCategoryPlanTab extends StatelessWidget {
  const _ProductCategoryPlanTab({
    required this.planState,
    required this.usageState,
    required this.onRetryPlan,
    required this.onRetryUsage,
  });

  final SectionLoadState<ProductCategorySubscriptionConfig> planState;
  final SectionLoadState<ShopCatalogUsage> usageState;
  final VoidCallback onRetryPlan;
  final VoidCallback onRetryUsage;

  @override
  Widget build(BuildContext context) {
    if (planState.loading && usageState.loading) {
      return const _CenteredLoading(
        label: 'Loading Product & Category Subscription Plan...',
      );
    }
    if (planState.error != null) {
      return _CenteredError(message: planState.error!, onRetry: onRetryPlan);
    }

    final config =
        planState.data ?? const ProductCategorySubscriptionConfig.empty();
    final usage = usageState.data ?? const ShopCatalogUsage.zero();
    final symbol = config.currencySymbol;

    final matchedProduct = config.matchProductSlab(usage.totalProducts);
    final matchedCategory = config.matchCategorySlab(usage.totalCategories);
    final applicableFee = config.applicableTotalFee(
      totalProducts: usage.totalProducts,
      totalCategories: usage.totalCategories,
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1020),
        child: ListView(
          padding: EdgeInsets.all(context.isMobile ? 14 : 24),
          children: [
            _PlanHeaderCard(
              title: config.title,
              subtitle: 'Independent product-count and category-count subscription slabs matched against your current shop catalog.',
              isActive: config.isActive,
              trailingBadge:
                  '${config.productPlans.length} Product • ${config.categoryPlans.length} Category',
            ),
            AppSpacing.v16,
            _CurrentShopUsageCard(
              usageState: usageState,
              matchedProduct: matchedProduct,
              matchedCategory: matchedCategory,
              applicableFee: applicableFee,
              symbol: symbol,
              onRetryUsage: onRetryUsage,
            ),
            AppSpacing.v20,
            _CountSlabsSection(
              title: 'Product Subscription Slabs',
              emptyMessage: 'No product subscription slabs configured under subscriptionPlans/productCategoryBased/productPlans.',
              slabs: config.productPlans,
              matchedSlabId: matchedProduct?.id,
              unitLabel: 'Products',
              symbol: symbol,
            ),
            AppSpacing.v20,
            _CountSlabsSection(
              title: 'Category Subscription Slabs',
              emptyMessage: 'No category subscription slabs configured under subscriptionPlans/productCategoryBased/categoryPlans.',
              slabs: config.categoryPlans,
              matchedSlabId: matchedCategory?.id,
              unitLabel: 'Categories',
              symbol: symbol,
            ),
          ],
        ),
      ),
    );
  }
}

class _CurrentShopUsageCard extends StatelessWidget {
  const _CurrentShopUsageCard({
    required this.usageState,
    required this.matchedProduct,
    required this.matchedCategory,
    required this.applicableFee,
    required this.symbol,
    required this.onRetryUsage,
  });

  final SectionLoadState<ShopCatalogUsage> usageState;
  final CountSubscriptionSlab? matchedProduct;
  final CountSubscriptionSlab? matchedCategory;
  final num? applicableFee;
  final String symbol;
  final VoidCallback onRetryUsage;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final usage = usageState.data ?? const ShopCatalogUsage.zero();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.analytics_outlined,
                color: AppColors.primary,
                size: 20,
              ),
              AppSpacing.h8,
              const Expanded(
                child: Text(
                  'Current Shop Usage',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
              ),
              if (usageState.error != null)
                TextButton.icon(
                  onPressed: onRetryUsage,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry Counts'),
                ),
            ],
          ),
          AppSpacing.v12,
          if (usageState.loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            )
          else if (usageState.error != null)
            Text(
              usageState.error!,
              style: const TextStyle(color: AppColors.danger, fontSize: 13),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 680 ? 2 : 1;
                final itemWidth = cols == 2
                    ? (constraints.maxWidth - 12) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _UsageMetricTile(
                      width: itemWidth,
                      label: 'Total Products',
                      value: '${usage.totalProducts}',
                      detail:
                          '${usage.publishedProducts} published • ${usage.unpublishedProducts} unpublished',
                      icon: Icons.inventory_2_outlined,
                    ),
                    _UsageMetricTile(
                      width: itemWidth,
                      label: 'Total Categories',
                      value: '${usage.totalCategories}',
                      detail: 'Active shop categories',
                      icon: Icons.category_outlined,
                    ),
                    _UsageMetricTile(
                      width: itemWidth,
                      label: 'Product Subscription',
                      value: matchedProduct != null
                          ? '${matchedProduct!.label} (${formatInr(matchedProduct!.monthlyFee, symbol: symbol)})'
                          : 'No matching slab',
                      detail: matchedProduct != null
                          ? 'Range: ${matchedProduct!.rangeLabel} products'
                          : 'Waiting for Firebase product slab configuration',
                      icon: Icons.check_circle_outline_rounded,
                      highlighted: matchedProduct != null,
                    ),
                    _UsageMetricTile(
                      width: itemWidth,
                      label: 'Category Subscription',
                      value: matchedCategory != null
                          ? '${matchedCategory!.label} (${formatInr(matchedCategory!.monthlyFee, symbol: symbol)})'
                          : 'No matching slab',
                      detail: matchedCategory != null
                          ? 'Range: ${matchedCategory!.rangeLabel} categories'
                          : 'Waiting for Firebase category slab configuration',
                      icon: Icons.check_circle_outline_rounded,
                      highlighted: matchedCategory != null,
                    ),
                  ],
                );
              },
            ),
          if (applicableFee != null) ...[
            AppSpacing.v14,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Applicable Monthly Fee (Product + Category)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryDeep,
                      ),
                    ),
                  ),
                  AppSpacing.h12,
                  Text(
                    formatInr(applicableFee!, symbol: symbol),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.primaryDeep,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UsageMetricTile extends StatelessWidget {
  const _UsageMetricTile({
    required this.width,
    required this.label,
    required this.value,
    required this.detail,
    required this.icon,
    this.highlighted = false,
  });

  final double width;
  final String label;
  final String value;
  final String detail;
  final IconData icon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: width,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlighted
            ? AppColors.success.withValues(alpha: isDark ? 0.14 : 0.07)
            : (isDark ? AppTheme.surfaceContainerDark : AppColors.slate50),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlighted
              ? AppColors.success.withValues(alpha: 0.4)
              : (isDark ? AppTheme.borderDark : AppColors.slate200),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 18,
            color: highlighted ? AppColors.success : AppColors.slate500,
          ),
          AppSpacing.h10,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.slate500,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                AppSpacing.v2,
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                AppSpacing.v2,
                Text(
                  detail,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.slate500,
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

class _CountSlabsSection extends StatelessWidget {
  const _CountSlabsSection({
    required this.title,
    required this.emptyMessage,
    required this.slabs,
    required this.matchedSlabId,
    required this.unitLabel,
    required this.symbol,
  });

  final String title;
  final String emptyMessage;
  final List<CountSubscriptionSlab> slabs;
  final String? matchedSlabId;
  final String unitLabel;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        AppSpacing.v10,
        if (slabs.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? AppTheme.surfaceDark : AppColors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark ? AppTheme.borderDark : AppColors.slate200,
              ),
            ),
            child: Text(
              emptyMessage,
              style: const TextStyle(color: AppColors.slate500, fontSize: 13),
            ),
          )
        else if (context.isMobile)
          Column(
            children: [
              for (var i = 0; i < slabs.length; i++) ...[
                if (i > 0) AppSpacing.v10,
                _CountSlabMobileCard(
                  slab: slabs[i],
                  unitLabel: unitLabel,
                  symbol: symbol,
                  isMatched: slabs[i].id == matchedSlabId,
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
              columns: [
                const DataColumn(label: Text('Plan')),
                DataColumn(label: Text('Min $unitLabel')),
                DataColumn(label: Text('Max $unitLabel')),
                const DataColumn(label: Text('Monthly Fee'), numeric: true),
                const DataColumn(label: Text('Match')),
              ],
              rows: [
                for (final slab in slabs)
                  DataRow(
                    selected: slab.id == matchedSlabId,
                    cells: [
                      DataCell(
                        Text(
                          slab.label,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      DataCell(Text('${slab.minCount}')),
                      DataCell(
                        Text(
                          slab.maxCount == null
                              ? 'Unlimited'
                              : '${slab.maxCount}',
                        ),
                      ),
                      DataCell(
                        Text(
                          formatInr(slab.monthlyFee, symbol: symbol),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryDeep,
                          ),
                        ),
                      ),
                      DataCell(
                        slab.id == matchedSlabId
                            ? const _MatchedChip()
                            : const Text('—'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CountSlabMobileCard extends StatelessWidget {
  const _CountSlabMobileCard({
    required this.slab,
    required this.unitLabel,
    required this.symbol,
    required this.isMatched,
  });

  final CountSubscriptionSlab slab;
  final String unitLabel;
  final String symbol;
  final bool isMatched;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isMatched
              ? AppColors.success
              : (isDark ? AppTheme.borderDark : AppColors.slate200),
          width: isMatched ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      slab.label,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (isMatched) const _MatchedChip(),
                  ],
                ),
                AppSpacing.v4,
                Text(
                  '${slab.rangeLabel} $unitLabel',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.slate500,
                  ),
                ),
              ],
            ),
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
    );
  }
}

class _MatchedChip extends StatelessWidget {
  const _MatchedChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'Current Match',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppColors.success,
        ),
      ),
    );
  }
}

// =============================================================================
// Tab 3: Popular Search Management (Strictly Read-Only)
// =============================================================================
class _PopularSearchesTab extends StatelessWidget {
  const _PopularSearchesTab({required this.state, required this.onRetry});

  final SectionLoadState<List<PopularSearchKeyword>> state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (state.loading) {
      return const _CenteredLoading(
        label: 'Loading Popular Search Keywords...',
      );
    }
    if (state.error != null) {
      return _CenteredError(message: state.error!, onRetry: onRetry);
    }

    final keywords = state.data ?? const <PopularSearchKeyword>[];
    if (keywords.isEmpty) {
      return _CenteredEmpty(
        icon: Icons.trending_up_rounded,
        title: 'No Popular Searches Configured',
        subtitle: 'No popular search keywords were found in Firebase Realtime Database.',
        onRetry: onRetry,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1020),
        child: ListView(
          padding: EdgeInsets.all(context.isMobile ? 14 : 24),
          children: [
            _PlanHeaderCard(
              title: 'Popular Search Management',
              subtitle: 'Read-only keywords displayed in exact Firebase Realtime Database order.',
              isActive: true,
              trailingBadge: '${keywords.length} Keywords',
            ),
            AppSpacing.v16,
            if (context.isMobile)
              Column(
                children: [
                  for (var i = 0; i < keywords.length; i++) ...[
                    if (i > 0) AppSpacing.v8,
                    _PopularKeywordMobileTile(
                      item: keywords[i],
                      displayIndex: i + 1,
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
                    DataColumn(label: Text('Order')),
                    DataColumn(label: Text('Keyword')),
                    DataColumn(label: Text('Category')),
                    DataColumn(label: Text('Searches'), numeric: true),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: [
                    for (var i = 0; i < keywords.length; i++)
                      DataRow(
                        cells: [
                          DataCell(
                            Text(
                              '#${keywords[i].order}',
                              style: const TextStyle(
                                color: AppColors.slate500,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              keywords[i].keyword,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              keywords[i].category.isEmpty
                                  ? '—'
                                  : keywords[i].category,
                            ),
                          ),
                          DataCell(
                            Text(
                              keywords[i].searchCount == null
                                  ? '—'
                                  : '${keywords[i].searchCount}',
                            ),
                          ),
                          DataCell(_StatusPill(isActive: keywords[i].isActive)),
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

class _PopularKeywordMobileTile extends StatelessWidget {
  const _PopularKeywordMobileTile({
    required this.item,
    required this.displayIndex,
  });

  final PopularSearchKeyword item;
  final int displayIndex;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$displayIndex',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppTheme.primaryDeep,
                fontSize: 12,
              ),
            ),
          ),
          AppSpacing.h12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.keyword,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (item.category.isNotEmpty || item.searchCount != null)
                  Text(
                    [
                      if (item.category.isNotEmpty) item.category,
                      if (item.searchCount != null)
                        '${item.searchCount} searches',
                    ].join(' • '),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.slate500,
                    ),
                  ),
              ],
            ),
          ),
          _StatusPill(isActive: item.isActive),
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
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 720),
          child: child,
        ),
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
