import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../app/routes/app_router.dart';
import '../../../core/domain/order_status.dart';
import '../../../core/models/order.dart';
import '../../../core/models/review.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/modern_shimmer.dart';
import '../../../core/widgets/order_status_badge.dart';
import '../admin_shell.dart';
import '../widgets/data_period_filter.dart';
import 'order_filter_config.dart';
import 'order_pipeline_cubit.dart';
import 'widgets/order_filter_bar.dart';
import 'widgets/order_items_dialog.dart';
import 'widgets/payment_verification_dialog.dart';

/// Master Order Pipeline for the signed-in store.
///
/// Organizes orders into 7 dedicated main tabs (`Pending Orders`,
/// `Confirmed Orders`, `On Progress` [Picking / Ready / On The Way],
/// `Delivered` [Payment Pending / Delivered & Payment Done], `Payment Pending`,
/// `Completed`, and `Cancelled Orders`) backed by [OrderPipelineCubit] so
/// status updates immediately update local lists and tab counts without leaving
/// or reopening the screen.
class AdminOrdersScreen extends StatefulWidget {
  const AdminOrdersScreen({
    super.key,
    this.initialTab,
    this.title,
    this.singleSectionMode = false,
  });

  final OrderPipelineTab? initialTab;
  final String? title;
  final bool singleSectionMode;

  @override
  State<AdminOrdersScreen> createState() => _AdminOrdersScreenState();
}

class _AdminOrdersScreenState extends State<AdminOrdersScreen> {
  static const int _pageSize = 20;

  final _searchCtrl = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _searchDebounce;
  String _debouncedQuery = '';
  late final OrderPipelineCubit _cubit;
  late final bool _ownsCubit;

  late OrderPipelineTab _selectedTab;
  OnProgressSubTab _onProgressSubTab = OnProgressSubTab.picking;
  DeliveredSubTab _deliveredSubTab = DeliveredSubTab.paymentPending;
  int _visibleLimit = _pageSize;

  DateTimeRange? _dateRange;
  String _paymentMethodFilter = 'all';
  String _paymentStatusFilter = 'all';
  OrderSortOption _sortOption = OrderSortOption.latestFirst;

  OrderScreenType get _screenType => OrderScreenType.fromTab(_selectedTab);
  OrderScreenFilterConfig get _filterConfig =>
      OrderScreenFilterConfig.forScreen(_screenType);
  bool get _showPaymentMethodFilter =>
      _filterConfig.showPaymentMethod &&
      !(_selectedTab == OrderPipelineTab.delivered &&
          _deliveredSubTab == DeliveredSubTab.paymentDone);

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab ?? OrderPipelineTab.pending;
    _scrollController.addListener(_onScroll);
    final companyId = AuthSession.currentUser?.companyId ?? '';
    if (widget.singleSectionMode) {
      _cubit = AdminOrderPipelineManager.instance.cubitFor(companyId);
      _ownsCubit = false;
      _restoreFiltersFromCubit();
    } else {
      _cubit = OrderPipelineCubit(companyId: companyId)..start();
      _ownsCubit = true;
    }
  }

  @override
  void didUpdateWidget(covariant AdminOrdersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.singleSectionMode && widget.initialTab != oldWidget.initialTab) {
      _selectedTab = widget.initialTab ?? OrderPipelineTab.pending;
      _restoreFiltersFromCubit();
      _resetUnsupportedFilters();
      _visibleLimit = _pageSize;
    }
  }

  void _restoreFiltersFromCubit() {
    final saved = _cubit.state.filtersFor(_screenType);
    _searchCtrl.text = saved.searchQuery;
    _debouncedQuery = saved.searchQuery;
    _dateRange = saved.dateRange;
    _paymentMethodFilter = saved.paymentMethod;
    _paymentStatusFilter = saved.paymentStatus;
    _sortOption = saved.sortOption;
  }

  void _persistFiltersToCubit() {
    if (!widget.singleSectionMode) return;
    _cubit.updateScreenFilters(
      _screenType,
      OrderScreenFilters(
        searchQuery: _debouncedQuery,
        dateRange: _dateRange,
        paymentMethod: _paymentMethodFilter,
        paymentStatus: _paymentStatusFilter,
        sortOption: _sortOption,
      ),
    );
  }

  void _resetUnsupportedFilters() {
    final cfg = _filterConfig;
    if (!cfg.showPaymentMethod) _paymentMethodFilter = 'all';
    if (!cfg.showPaymentStatus) _paymentStatusFilter = 'all';
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      setState(() => _visibleLimit += _pageSize);
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() {
        _debouncedQuery = '';
        _visibleLimit = _pageSize;
      });
      _persistFiltersToCubit();
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() {
        _debouncedQuery = value.trim();
        _visibleLimit = _pageSize;
      });
      _persistFiltersToCubit();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchCtrl.dispose();
    if (_ownsCubit) {
      _cubit.close();
    }
    super.dispose();
  }

  bool get _hasFilters {
    final cfg = _filterConfig;
    return _debouncedQuery.isNotEmpty ||
        _dateRange != null ||
        (_showPaymentMethodFilter && _paymentMethodFilter != 'all') ||
        (cfg.showPaymentStatus && _paymentStatusFilter != 'all') ||
        _sortOption != OrderSortOption.latestFirst;
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _searchCtrl.clear();
      _debouncedQuery = '';
      _dateRange = null;
      _paymentMethodFilter = 'all';
      _paymentStatusFilter = 'all';
      _sortOption = OrderSortOption.latestFirst;
      _visibleLimit = _pageSize;
    });
    _persistFiltersToCubit();
  }

  bool _matches(Order order, String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    if (order.id.toLowerCase().contains(q)) return true;
    if (order.reference.toLowerCase().contains(q)) return true;
    if (order.customerName.toLowerCase().contains(q)) return true;
    if (order.customerPhone.toLowerCase().contains(q)) return true;
    if (order.customerEmail.toLowerCase().contains(q)) return true;
    if (order.pincode.toLowerCase().contains(q)) return true;
    if (order.address.toLowerCase().contains(q)) return true;
    if (order.userId.toLowerCase().contains(q)) return true;
    if (order.companyName.toLowerCase().contains(q)) return true;
    if (order.cancellationReason?.toLowerCase().contains(q) == true) {
      return true;
    }
    return order.items.any((item) => item.name.toLowerCase().contains(q));
  }

  bool _matchesPaymentFilters(Order order) {
    final cfg = _filterConfig;
    if (_showPaymentMethodFilter) {
      if (_paymentMethodFilter == 'cash' && !order.isCash) return false;
      if (_paymentMethodFilter == 'upi' && !order.isUpi) return false;
    }
    if (cfg.showPaymentStatus &&
        _paymentStatusFilter != 'all' &&
        order.paymentStatus.toLowerCase() != _paymentStatusFilter) {
      return false;
    }
    return true;
  }

  List<Order> _applyCommonFilters(List<Order> orders) {
    final query = _debouncedQuery;
    return orders
        .where(
          (o) =>
              orderInDateRange(o.createdAt, _dateRange) &&
              _matches(o, query) &&
              _matchesPaymentFilters(o),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<OrderPipelineCubit>.value(
      value: _cubit,
      child: BlocConsumer<OrderPipelineCubit, OrderPipelineState>(
        listenWhen: (prev, curr) => prev.period != curr.period,
        listener: (_, _) => setState(() => _visibleLimit = _pageSize),
        builder: (context, state) {
          final sourceOrders = state.orders;
          final isBackgroundRefreshing = state.refreshing;
          final filteredBase = _applyCommonFilters(sourceOrders);
          final tabOrders = OrderPipelineClassifier.sortOrders(
            OrderPipelineClassifier.filterForTab(
              filteredBase,
              tab: _selectedTab,
              onProgressSubTab: _onProgressSubTab,
              deliveredSubTab: _deliveredSubTab,
            ),
            _sortOption,
          );

          return AdminShell(
            showBack: false,
            backRoute: AppRoutes.admin,
            title: widget.title ?? AppLocalizations.of(context).ordersPipeline,
            actions: [
              if (isBackgroundRefreshing)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Center(
                    child: SizedBox(
                      key: Key('appbar-background-refresh-indicator'),
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              const DataPeriodAppBarButton(),
            ],
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Column(
                    children: [
                      OrderFilterBar(
                        searchKey: const Key('order-search-field'),
                        searchController: _searchCtrl,
                        searchHint: _filterConfig.searchHint,
                        onSearchChanged: _onSearchChanged,
                        dateRange: _dateRange,
                        onDateRangeChanged: (r) {
                          setState(() {
                            _dateRange = r;
                            _visibleLimit = _pageSize;
                          });
                          _persistFiltersToCubit();
                        },
                        onClear: _clearFilters,
                        hasActiveFilters: _hasFilters,
                      ),
                      AppSpacing.v8,
                      _SecondaryFilterRow(
                        showPaymentMethod: _showPaymentMethodFilter,
                        showPaymentStatus: _filterConfig.showPaymentStatus,
                        showSort: _filterConfig.showSort,
                        paymentMethod: _paymentMethodFilter,
                        paymentStatus: _paymentStatusFilter,
                        sortOption: _sortOption,
                        onMethodChanged: (v) {
                          setState(() {
                            _paymentMethodFilter = v;
                            _visibleLimit = _pageSize;
                          });
                          _persistFiltersToCubit();
                        },
                        onPaymentStatusChanged: (v) {
                          setState(() {
                            _paymentStatusFilter = v;
                            _visibleLimit = _pageSize;
                          });
                          _persistFiltersToCubit();
                        },
                        onSortChanged: (v) {
                          setState(() {
                            _sortOption = v;
                            _visibleLimit = _pageSize;
                          });
                          _persistFiltersToCubit();
                        },
                      ),
                    ],
                  ),
                ),
                if (!widget.singleSectionMode)
                  _MainPipelineTabs(
                    orders: filteredBase,
                    selected: _selectedTab,
                    onChanged: (tab) => setState(() {
                      _selectedTab = tab;
                      _resetUnsupportedFilters();
                      _visibleLimit = _pageSize;
                    }),
                  ),
                if (_selectedTab == OrderPipelineTab.onProgress)
                  _OnProgressSubTabs(
                    orders: filteredBase,
                    selected: _onProgressSubTab,
                    onChanged: (sub) => setState(() {
                      _onProgressSubTab = sub;
                      _visibleLimit = _pageSize;
                    }),
                  ),
                if (_selectedTab == OrderPipelineTab.delivered)
                  _DeliveredSubTabs(
                    orders: filteredBase,
                    selected: _deliveredSubTab,
                    onChanged: (sub) => setState(() {
                      _deliveredSubTab = sub;
                      _visibleLimit = _pageSize;
                    }),
                  ),
                if (state.refreshing)
                  const LinearProgressIndicator(minHeight: 2),
                if (state.error != null &&
                    (state.hasReceivedInitialData || state.orders.isNotEmpty))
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
                              'Could not refresh orders: ${state.error}',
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
                  child: _buildBody(
                    context,
                    state: state,
                    filteredBase: filteredBase,
                    tabOrders: tabOrders,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required OrderPipelineState state,
    required List<Order> filteredBase,
    required List<Order> tabOrders,
  }) {
    final isLoading = state.loading && !state.hasReceivedInitialData;
    final screenError = state.error;

    if (isLoading) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: 4,
        itemBuilder: (_, _) => const M3OrderCardSkeleton(),
      );
    }

    final showFullError =
        screenError != null &&
        !state.hasReceivedInitialData &&
        state.orders.isEmpty;
    if (showFullError) {
      return _CenteredMessage(
        icon: Icons.error_outline,
        message: 'Error loading orders',
        detail: screenError,
        action: OutlinedButton.icon(
          onPressed: _cubit.retry,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Retry'),
        ),
      );
    }

    if (!widget.singleSectionMode && state.orders.isEmpty) {
      return _CenteredMessage(
        icon: Icons.receipt_long_outlined,
        message: 'No data available for the selected period.',
        detail:
            'No orders found in ${state.period.label.toLowerCase()}. Try selecting a longer day range from the AppBar filter.',
      );
    }

    final visibleCount = tabOrders.length > _visibleLimit
        ? _visibleLimit
        : tabOrders.length;
    final hasMore = tabOrders.length > visibleCount;
    final itemCount = tabOrders.isEmpty
        ? 2
        : 2 + visibleCount + (hasMore ? 1 : 0);

    return RefreshIndicator(
      onRefresh: () async => _cubit.retry(),
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: itemCount,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _PipelineSummary(
                orders: widget.singleSectionMode ? tabOrders : state.orders,
              ),
            );
          }
          if (tabOrders.isEmpty) {
            return Padding(
              padding: const EdgeInsets.only(top: 24),
              child: _CenteredMessage(
                icon: _hasFilters
                    ? Icons.filter_alt_off_outlined
                    : Icons.inbox_outlined,
                message: _hasFilters
                    ? AppLocalizations.of(context).noOrdersMatchTheseFilters
                    : (widget.singleSectionMode
                          ? 'No data available for the selected period.'
                          : 'No orders in ${_tabDisplayTitle()}'),
                detail: _hasFilters
                    ? AppLocalizations.of(context)
                          .clearTheSearchBoxOrPickAnotherStatus
                    : 'Orders will appear here automatically as they move through the pipeline.',
              ),
            );
          }
          if (index == 1) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _SectionHeaderBar(
                title: _tabDisplayTitle(),
                count: tabOrders.length,
              ),
            );
          }
          final orderIndex = index - 2;
          if (orderIndex < visibleCount) {
            final order = tabOrders[orderIndex];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _OrderCard(
                key: Key('order-card-${order.id}'),
                order: order,
                isUpdating: state.updatingOrderIds.contains(order.id),
                showPaymentBreakdown:
                    _selectedTab == OrderPipelineTab.paymentPending ||
                    (_selectedTab == OrderPipelineTab.delivered &&
                        _deliveredSubTab == DeliveredSubTab.paymentPending),
                readOnly: _selectedTab == OrderPipelineTab.cancelled,
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Center(
              child: OutlinedButton.icon(
                key: const Key('order-load-more-btn'),
                onPressed: () => setState(() => _visibleLimit += _pageSize),
                icon: const Icon(Icons.expand_more_rounded, size: 18),
                label: Text(
                  'Load more (${tabOrders.length - visibleCount} remaining)',
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _tabDisplayTitle() {
    switch (_selectedTab) {
      case OrderPipelineTab.pending:
        return 'Pending Orders';
      case OrderPipelineTab.confirmed:
        return 'Confirmed Orders';
      case OrderPipelineTab.onProgress:
        switch (_onProgressSubTab) {
          case OnProgressSubTab.picking:
            return 'On Progress · Picking';
          case OnProgressSubTab.ready:
            return 'On Progress · Ready';
          case OnProgressSubTab.onTheWay:
            return 'On Progress · On The Way';
        }
      case OrderPipelineTab.delivered:
        switch (_deliveredSubTab) {
          case DeliveredSubTab.paymentPending:
            return 'Delivered · Payment Pending';
          case DeliveredSubTab.paymentDone:
            return 'Delivered · Payment Done';
        }
      case OrderPipelineTab.paymentPending:
        return 'Payment Pending';
      case OrderPipelineTab.completed:
        return 'Completed Orders';
      case OrderPipelineTab.cancelled:
        return 'Cancelled Orders';
    }
  }
}

// =============================================================================
// Secondary Filters (Payment Method, Payment Status, Sort)
// =============================================================================
class _SecondaryFilterRow extends StatelessWidget {
  const _SecondaryFilterRow({
    required this.showPaymentMethod,
    required this.showPaymentStatus,
    required this.showSort,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.sortOption,
    required this.onMethodChanged,
    required this.onPaymentStatusChanged,
    required this.onSortChanged,
  });

  final bool showPaymentMethod;
  final bool showPaymentStatus;
  final bool showSort;
  final String paymentMethod;
  final String paymentStatus;
  final OrderSortOption sortOption;
  final ValueChanged<String> onMethodChanged;
  final ValueChanged<String> onPaymentStatusChanged;
  final ValueChanged<OrderSortOption> onSortChanged;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    if (showPaymentMethod) {
      children.add(
        _CompactDropdown<String>(
          key: const Key('order-payment-method-filter'),
          label: 'Method',
          value: paymentMethod,
          items: const [
            DropdownMenuItem(value: 'all', child: Text('Method: All')),
            DropdownMenuItem(value: 'cash', child: Text('Method: Cash')),
            DropdownMenuItem(value: 'upi', child: Text('Method: UPI')),
          ],
          onChanged: (v) {
            if (v != null) onMethodChanged(v);
          },
        ),
      );
    }
    if (showPaymentStatus) {
      if (children.isNotEmpty) children.add(AppSpacing.h8);
      children.add(
        _CompactDropdown<String>(
          key: const Key('order-payment-status-filter'),
          label: 'Payment',
          value: paymentStatus,
          items: const [
            DropdownMenuItem(value: 'all', child: Text('Payment: All')),
            DropdownMenuItem(
              value: PaymentStatus.pending,
              child: Text('Payment: Pending'),
            ),
            DropdownMenuItem(
              value: PaymentStatus.done,
              child: Text('Payment: Paid'),
            ),
            DropdownMenuItem(
              value: PaymentStatus.failed,
              child: Text('Payment: Failed'),
            ),
          ],
          onChanged: (v) {
            if (v != null) onPaymentStatusChanged(v);
          },
        ),
      );
    }
    if (showSort) {
      if (children.isNotEmpty) children.add(AppSpacing.h8);
      children.add(
        _CompactDropdown<OrderSortOption>(
          key: const Key('order-sort-filter'),
          label: 'Sort',
          value: sortOption,
          items: const [
            DropdownMenuItem(
              value: OrderSortOption.latestFirst,
              child: Text('Sort: Latest First'),
            ),
            DropdownMenuItem(
              value: OrderSortOption.oldestFirst,
              child: Text('Sort: Oldest First'),
            ),
            DropdownMenuItem(
              value: OrderSortOption.highestAmount,
              child: Text('Sort: Highest Amount'),
            ),
            DropdownMenuItem(
              value: OrderSortOption.lowestAmount,
              child: Text('Sort: Lowest Amount'),
            ),
          ],
          onChanged: (v) {
            if (v != null) onSortChanged(v);
          },
        ),
      );
    }
    if (children.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 36,
      child: ListView(scrollDirection: Axis.horizontal, children: children),
    );
  }
}

class _CompactDropdown<T> extends StatelessWidget {
  const _CompactDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isDense: true,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

// =============================================================================
// Main & Nested Pipeline Tabs
// =============================================================================
class _MainPipelineTabs extends StatelessWidget {
  const _MainPipelineTabs({
    required this.orders,
    required this.selected,
    required this.onChanged,
  });

  final List<Order> orders;
  final OrderPipelineTab selected;
  final ValueChanged<OrderPipelineTab> onChanged;

  static const _tabDefs = <(OrderPipelineTab, String)>[
    (OrderPipelineTab.pending, 'Pending Orders'),
    (OrderPipelineTab.confirmed, 'Confirmed Orders'),
    (OrderPipelineTab.onProgress, 'On Progress'),
    (OrderPipelineTab.delivered, 'Delivered'),
    (OrderPipelineTab.paymentPending, 'Payment Pending'),
    (OrderPipelineTab.completed, 'Completed'),
    (OrderPipelineTab.cancelled, 'Cancelled Orders'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chips = [
      for (final (tab, title) in _tabDefs)
        Builder(
          builder: (context) {
            final count = OrderPipelineClassifier.countForTab(orders, tab);
            final isSelected = tab == selected;
            return ChoiceChip(
              key: Key('pipeline-tab-${tab.name}'),
              label: Text('$title ($count)'),
              selected: isSelected,
              showCheckmark: false,
              selectedColor: AppColors.primarySoft,
              labelStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: isSelected
                    ? AppColors.errorDeep
                    : scheme.onSurfaceVariant,
              ),
              side: BorderSide(
                color: isSelected
                    ? AppColors.primary
                    : scheme.outlineVariant.withValues(alpha: 0.8),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              onSelected: (_) => onChanged(tab),
            );
          },
        ),
    ];

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 900) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Wrap(spacing: 8, runSpacing: 8, children: chips),
            );
          }
          return SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              itemCount: chips.length,
              separatorBuilder: (_, _) => AppSpacing.h8,
              itemBuilder: (_, index) => chips[index],
            ),
          );
        },
      ),
    );
  }
}

class _OnProgressSubTabs extends StatelessWidget {
  const _OnProgressSubTabs({
    required this.orders,
    required this.selected,
    required this.onChanged,
  });

  final List<Order> orders;
  final OnProgressSubTab selected;
  final ValueChanged<OnProgressSubTab> onChanged;

  static const _subs = <(OnProgressSubTab, String)>[
    (OnProgressSubTab.picking, 'Picking'),
    (OnProgressSubTab.ready, 'Ready'),
    (OnProgressSubTab.onTheWay, 'On The Way'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < _subs.length; i++) ...[
              if (i > 0) AppSpacing.h8,
              ChoiceChip(
                key: Key('on-progress-sub-${_subs[i].$1.name}'),
                label: Text(
                  '${_subs[i].$2} (${OrderPipelineClassifier.countForOnProgressSub(orders, _subs[i].$1)})',
                ),
                selected: selected == _subs[i].$1,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onChanged(_subs[i].$1),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeliveredSubTabs extends StatelessWidget {
  const _DeliveredSubTabs({
    required this.orders,
    required this.selected,
    required this.onChanged,
  });

  final List<Order> orders;
  final DeliveredSubTab selected;
  final ValueChanged<DeliveredSubTab> onChanged;

  static const _subs = <(DeliveredSubTab, String)>[
    (DeliveredSubTab.paymentPending, 'Payment Pending'),
    (DeliveredSubTab.paymentDone, 'Delivered & Payment Done'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < _subs.length; i++) ...[
              if (i > 0) AppSpacing.h8,
              ChoiceChip(
                key: Key('delivered-sub-${_subs[i].$1.name}'),
                label: Text(
                  '${_subs[i].$2} (${OrderPipelineClassifier.countForDeliveredSub(orders, _subs[i].$1)})',
                ),
                selected: selected == _subs[i].$1,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onChanged(_subs[i].$1),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionHeaderBar extends StatelessWidget {
  const _SectionHeaderBar({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.errorDeep,
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Summary Metrics
// =============================================================================
class _PipelineSummary extends StatelessWidget {
  final List<Order> orders;

  const _PipelineSummary({required this.orders});

  @override
  Widget build(BuildContext context) {
    final open = orders.where((o) => o.isOpen).length;
    final revenue = orders
        .where((o) => !o.isCancelled)
        .fold<double>(0, (sum, o) => sum + o.totalAmount);

    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: _Metric(
            label: l10n.openOrders,
            value: '$open',
            icon: Icons.timelapse,
            color: const Color(0xFFD97706),
          ),
        ),
        AppSpacing.h10,
        Expanded(
          child: _Metric(
            label: l10n.allOrders,
            value: '${orders.length}',
            icon: Icons.receipt_long,
            color: const Color(0xFF2563EB),
          ),
        ),
        AppSpacing.h10,
        Expanded(
          child: _Metric(
            label: l10n.revenue2,
            value: formatCurrency(revenue),
            icon: Icons.currency_rupee,
            color: const Color(0xFF16A34A),
          ),
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _Metric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 16 : 10,
        vertical: isDesktop ? 14 : 12,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: isDesktop ? 20 : 16, color: color),
              AppSpacing.h6,
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isDesktop ? 13 : 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.v6,
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: isDesktop ? 20 : 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _Pill({required this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          AppSpacing.h4,
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Order Card
// =============================================================================
class _OrderCard extends StatelessWidget {
  const _OrderCard({
    super.key,
    required this.order,
    required this.isUpdating,
    required this.showPaymentBreakdown,
    required this.readOnly,
  });

  final Order order;
  final bool isUpdating;
  final bool showPaymentBreakdown;
  final bool readOnly;

  static const _buttonRadius = BorderRadius.all(Radius.circular(8));

  static final ButtonStyle _primaryStyle = FilledButton.styleFrom(
    minimumSize: const Size(0, 38),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    shape: const RoundedRectangleBorder(borderRadius: _buttonRadius),
    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  );

  static final ButtonStyle _tonalStyle = FilledButton.styleFrom(
    minimumSize: const Size(0, 38),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    shape: const RoundedRectangleBorder(borderRadius: _buttonRadius),
    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  );

  static final ButtonStyle _secondaryStyle = OutlinedButton.styleFrom(
    minimumSize: const Size(0, 38),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    shape: const RoundedRectangleBorder(borderRadius: _buttonRadius),
    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  );

  static final ButtonStyle _actionIconStyle = IconButton.styleFrom(
    minimumSize: const Size(38, 38),
    fixedSize: const Size(38, 38),
    padding: EdgeInsets.zero,
    shape: const RoundedRectangleBorder(borderRadius: _buttonRadius),
  );

  String _forwardActionLabel(BuildContext context, String nextStatus) {
    if (nextStatus == OrderStatus.packing) return 'Picking';
    return orderStatusLabel(context, nextStatus);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = context.isDesktop;
    final perms = AuthSession.orderPermissions;
    final rawNext = OrderStatusRules.nextStage(order.orderStatus);
    final next =
        !readOnly &&
            rawNext != null &&
            perms.canMove(order.orderStatus, rawNext)
        ? rawNext
        : null;
    final cancellable =
        !readOnly &&
        perms.canCancel &&
        OrderStatusRules.isCancellable(order.orderStatus);
    final canVerifyPayment = !readOnly && perms.canVerifyPayment;
    final canConfirm = order.orderStatus == OrderStatus.pending && next != null;
    final dateStr = order.createdAt != null
        ? DateFormat('dd MMM, hh:mm a').format(order.createdAt!)
        : '';

    final paidAmount = order.isPaid
        ? (order.amountPaid ?? order.totalAmount)
        : (order.amountPaid ?? 0);
    final pendingAmount = (order.totalAmount - paidAmount).clamp(
      0.0,
      double.infinity,
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(isDesktop ? 16 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.customerName.isNotEmpty
                            ? order.customerName
                            : (order.customerPhone.isNotEmpty
                                  ? order.customerPhone
                                  : 'Guest Customer'),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: isDesktop ? 16.5 : 15,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      AppSpacing.v3,
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: order.reference,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            if (order.companyName.isNotEmpty)
                              TextSpan(
                                text: ' · ${order.companyName}',
                                style: const TextStyle(color: AppColors.grey),
                              ),
                            if (dateStr.isNotEmpty)
                              TextSpan(
                                text: ' · $dateStr',
                                style: const TextStyle(color: AppColors.grey),
                              ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: isDesktop ? 13 : 12),
                      ),
                      if (order.customerPhone.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            order.customerPhone,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.slate500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                AppSpacing.h8,
                Text(
                  formatCurrency(order.totalAmount),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: isDesktop ? 17.5 : 16,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            AppSpacing.v10,
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OrderStatusBadge(status: order.orderStatus),
                _Pill(
                  icon: order.isUpi
                      ? Icons.qr_code_2
                      : (order.isCash
                            ? Icons.payments_outlined
                            : Icons.help_outline),
                  text: 'Payment: ${order.paymentMethodDisplay}',
                  color: order.isPaid
                      ? (order.isUpi ? AppColors.indigo : AppColors.teal)
                      : AppColors.grey,
                ),
                _Pill(
                  icon: order.isPaid
                      ? Icons.check_circle_outline
                      : (order.isPaymentFailed
                            ? Icons.error_outline
                            : Icons.schedule),
                  text: 'Status: ${order.paymentStatusDisplay.toUpperCase()}',
                  color: order.isPaid
                      ? AppColors.green
                      : (order.isPaymentFailed
                            ? AppColors.red
                            : AppColors.orange),
                ),
                _Pill(
                  icon: order.isSelfPickup
                      ? Icons.storefront_outlined
                      : Icons.local_shipping_outlined,
                  text: order.isSelfPickup ? 'Self Pickup' : 'Delivery',
                  color: order.isSelfPickup ? AppColors.blue : AppColors.teal,
                ),
                if (order.expectedDeliveryDate != null)
                  _Pill(
                    icon: Icons.event_available_outlined,
                    text:
                        'Expected Delivery: ${DateFormat('dd MMM yyyy').format(order.expectedDeliveryDate!)}',
                    color: AppColors.primary,
                  ),
              ],
            ),

            if (showPaymentBreakdown) ...[
              AppSpacing.v8,
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: AppColors.orange.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.orange.withValues(alpha: 0.25),
                  ),
                ),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    Text(
                      'Total: ${formatCurrency(order.totalAmount)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Paid: ${formatCurrency(paidAmount)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Pending: ${formatCurrency(pendingAmount)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.orange.shade800,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (order.isCancelled) ...[
              AppSpacing.v8,
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.red.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: AppColors.red.withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.cancel_outlined,
                      size: isDesktop ? 16 : 14,
                      color: AppColors.red.shade700,
                    ),
                    AppSpacing.h6,
                    Expanded(
                      child: Text(
                        'Cancelled${order.cancellationReason != null ? ": ${order.cancellationReason}" : ""}${order.cancelledAt != null ? " (${DateFormat('dd MMM, hh:mm a').format(order.cancelledAt!)})" : ""}',
                        style: TextStyle(
                          fontSize: isDesktop ? 13 : 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.red.shade800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (order.items.isNotEmpty) ...[
              AppSpacing.v10,
              Row(
                children: [
                  Icon(
                    Icons.shopping_bag_outlined,
                    size: 15,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  AppSpacing.h6,
                  Expanded(
                    child: Text(
                      '${order.itemCount} item${order.itemCount == 1 ? '' : 's'}'
                      ' · ${order.items.map((i) => i.name).join(', ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isDesktop ? 13 : 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],

            if (order.canBeReviewed ||
                order.orderStatus == OrderStatus.completed)
              _OrderReviewSummary(
                key: Key('order-review-${order.id}'),
                order: order,
              ),

            if (isUpdating) ...[
              AppSpacing.v10,
              const LinearProgressIndicator(),
            ],

            const Divider(height: 22),

            LayoutBuilder(
              builder: (context, c) {
                final compact = c.maxWidth < 520;
                final showPay =
                    canVerifyPayment && !order.isPaid && !order.isCancelled;

                final itemsBtn = IconButton.outlined(
                  key: Key('order-items-btn-${order.id}'),
                  icon: const Icon(Icons.shopping_bag_outlined, size: 20),
                  style: _actionIconStyle,
                  tooltip: 'View ordered items (${order.itemCount})',
                  onPressed: () => OrderItemsPreviewDialog.show(context, order),
                );
                final detailsBtn = OutlinedButton(
                  key: Key('order-details-btn-${order.id}'),
                  style: _secondaryStyle,
                  onPressed: () =>
                      context.push(AppRoutes.adminOrderDetailsPath(order.id)),
                  child: const Text('View Details'),
                );
                final payBtn = FilledButton.tonal(
                  key: Key('order-verify-payment-${order.id}'),
                  style: _tonalStyle,
                  onPressed: isUpdating
                      ? null
                      : () async {
                          final ok = await PaymentVerificationDialog.show(
                            context,
                            order,
                          );
                          if (ok == true && context.mounted) {
                            context
                                .read<OrderPipelineCubit>()
                                .markOrderPaidLocally(order);
                          }
                        },
                  child: const Text('Confirm Payment'),
                );
                final Widget? forwardBtn = canConfirm
                    ? FilledButton(
                        key: Key('order-advance-${order.id}'),
                        style: _primaryStyle.copyWith(
                          backgroundColor: WidgetStatePropertyAll(
                            AppColors.green.shade700,
                          ),
                        ),
                        onPressed: isUpdating
                            ? null
                            : () => _confirmOrder(context),
                        child: const Text('Confirm'),
                      )
                    : (next != null
                          ? FilledButton(
                              key: Key('order-advance-${order.id}'),
                              style: _primaryStyle,
                              onPressed: isUpdating
                                  ? null
                                  : () => _advance(context, next),
                              child: Text(_forwardActionLabel(context, next)),
                            )
                          : null);
                final cancelBtn = cancellable
                    ? IconButton(
                        key: Key('order-cancel-${order.id}'),
                        icon: Icon(
                          Icons.cancel_outlined,
                          size: 22,
                          color: theme.colorScheme.error,
                        ),
                        tooltip: 'Cancel Order',
                        onPressed: isUpdating
                            ? null
                            : () => _confirmCancel(context),
                      )
                    : null;

                if (compact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          itemsBtn,
                          AppSpacing.h8,
                          Expanded(child: detailsBtn),
                          if (cancelBtn != null) ...[AppSpacing.h4, cancelBtn],
                        ],
                      ),
                      if (showPay || forwardBtn != null) ...[
                        AppSpacing.v8,
                        Row(
                          children: [
                            if (showPay) Expanded(child: payBtn),
                            if (showPay && forwardBtn != null) AppSpacing.h8,
                            if (forwardBtn != null) Expanded(child: forwardBtn),
                          ],
                        ),
                      ],
                    ],
                  );
                }
                return Row(
                  children: [
                    itemsBtn,
                    AppSpacing.h8,
                    detailsBtn,
                    const Spacer(),
                    if (showPay) ...[payBtn, AppSpacing.h8],
                    ?forwardBtn,
                    if (cancelBtn != null) ...[AppSpacing.h4, cancelBtn],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmOrder(BuildContext context) async {
    final cubit = context.read<OrderPipelineCubit>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    var selectedDate = today.add(const Duration(days: 1));
    var userEditedDate = false;
    var submitting = false;
    String? errorMsg;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          // Best-effort lookup of the shop's configured delivery days.
          if (!userEditedDate && order.companyId.isNotEmpty) {
            repo.company(order.companyId).then((company) {
              if (company == null || userEditedDate || !ctx.mounted) return;
              final days = company.deliveryMinutes > 0
                  ? (company.deliveryMinutes / 1440).round().clamp(1, 365)
                  : 1;
              final computed = today.add(Duration(days: days));
              if (computed != selectedDate) {
                setDialogState(() => selectedDate = computed);
              }
            });
          }

          return AlertDialog(
            title: const Text('Confirm Order'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Order ${order.reference}${order.customerName.isNotEmpty ? " · ${order.customerName}" : ""}${order.companyName.isNotEmpty ? " (${order.companyName})" : ""}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  AppSpacing.v14,
                  const Text(
                    'Expected Delivery Date',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  AppSpacing.v6,
                  InkWell(
                    key: const Key('confirm-expected-delivery-date-field'),
                    onTap: submitting
                        ? null
                        : () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: selectedDate.isBefore(today)
                                  ? today
                                  : selectedDate,
                              firstDate: today,
                              lastDate: today.add(const Duration(days: 365)),
                            );
                            if (picked != null && ctx.mounted) {
                              setDialogState(() {
                                userEditedDate = true;
                                selectedDate = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                );
                                errorMsg = null;
                              });
                            }
                          },
                    borderRadius: BorderRadius.circular(8),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                        ),
                      ),
                      child: Text(
                        DateFormat('EEE, dd MMM yyyy').format(selectedDate),
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    AppSpacing.v10,
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.green.shade700,
                ),
                onPressed: submitting
                    ? null
                    : () async {
                        if (selectedDate.isBefore(today)) {
                          setDialogState(() {
                            errorMsg = 'Expected delivery date cannot be earlier than today.';
                          });
                          return;
                        }
                        setDialogState(() {
                          submitting = true;
                          errorMsg = null;
                        });
                        try {
                          await cubit.advanceOrder(
                            order,
                            OrderStatus.confirmed,
                            expectedDeliveryDate: selectedDate,
                          );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          if (ctx.mounted) {
                            setDialogState(() {
                              submitting = false;
                              errorMsg = AppLocalizations.of(ctx)
                                  .couldNotUpdateOrder('$e');
                            });
                          }
                        }
                      },
                child: submitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.white,
                        ),
                      )
                    : const Text('Confirm'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !context.mounted) return;
    ScaffoldMessenger.of(context).showAppToast(
      SnackBar(
        content: Text('Order ${order.reference} marked as Confirmed!'),
        backgroundColor: AppColors.green.shade800,
      ),
    );
  }

  Future<void> _advance(BuildContext context, String next) async {
    final cubit = context.read<OrderPipelineCubit>();
    try {
      await cubit.advanceOrder(order, next);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)
                .order2(order.reference, orderStatusLabel(context, next)),
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(AppLocalizations.of(context).couldNotUpdateOrder('$e')),
          backgroundColor: AppColors.red,
        ),
      );
    }
  }

  Future<void> _confirmCancel(BuildContext context) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context).cancelThisOrder),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context)
                  .orderWillBeCancelledAndTheCustomerWillSeeItUnderCancelled(
                    order.reference,
                  ),
            ),
            AppSpacing.v14,
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Cancellation Reason',
                hintText: 'e.g. Out of stock, customer requested',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: Text(AppLocalizations.of(context).keep),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () {
              final r = reasonCtrl.text.trim();
              Navigator.pop(ctx, r.isEmpty ? 'Cancelled by admin' : r);
            },
            child: Text(AppLocalizations.of(context).cancelOrder),
          ),
        ],
      ),
    );

    if (reason == null || !context.mounted) return;

    final cubit = context.read<OrderPipelineCubit>();
    try {
      await cubit.cancelOrder(order, reason: reason);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text('Order ${order.reference} cancelled.'),
          backgroundColor: AppColors.orange.shade800,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(AppLocalizations.of(context).couldNotCancelOrder('$e')),
          backgroundColor: AppColors.red,
        ),
      );
    }
  }
}

class _CenteredMessage extends StatelessWidget {
  final IconData icon;
  final String message;
  final String detail;
  final Widget? action;

  const _CenteredMessage({
    required this.icon,
    required this.message,
    required this.detail,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: AppColors.grey),
            AppSpacing.v12,
            Text(
              message,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            AppSpacing.v6,
            Text(
              detail,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.grey),
            ),
            if (action != null) ...[AppSpacing.v14, action!],
          ],
        ),
      ),
    );
  }
}

class _OrderReviewSummary extends StatefulWidget {
  final Order order;
  const _OrderReviewSummary({super.key, required this.order});

  @override
  State<_OrderReviewSummary> createState() => _OrderReviewSummaryState();
}

class _OrderReviewSummaryState extends State<_OrderReviewSummary> {
  late final Future<List<Review>> _reviews = _load();

  Future<List<Review>> _load() async {
    try {
      return await repo.orderReviews(
        widget.order.id,
        companyId: widget.order.companyId,
      );
    } catch (_) {
      return const <Review>[];
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<List<Review>>(
      future: _reviews,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final reviews = snap.data ?? const <Review>[];
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: reviews.isEmpty
                  ? theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.5,
                    )
                  : AppColors.amber.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: reviews.isEmpty
                    ? theme.colorScheme.outlineVariant
                    : AppColors.amber.withValues(alpha: 0.4),
              ),
            ),
            child: reviews.isEmpty
                ? Row(
                    children: [
                      Icon(
                        Icons.rate_review_outlined,
                        size: 15,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      AppSpacing.h6,
                      Text(
                        'Waiting for customer review',
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [for (final r in reviews) _line(theme, r)],
                  ),
          ),
        );
      },
    );
  }

  Widget _line(ThemeData theme, Review r) {
    final when = r.createdAt != null
        ? DateFormat('dd MMM, hh:mm a').format(r.createdAt!.toLocal())
        : '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 1; i <= 5; i++)
                Icon(
                  i <= r.rating
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  size: 16,
                  color: AppColors.amber.shade700,
                ),
              AppSpacing.h6,
              Expanded(
                child: Text(
                  [
                    if (r.productName.isNotEmpty) r.productName,
                    if (when.isNotEmpty) when,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.grey),
                ),
              ),
            ],
          ),
          if (r.message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                r.message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
        ],
      ),
    );
  }
}
