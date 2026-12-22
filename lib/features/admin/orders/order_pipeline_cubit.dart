import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart'
    show DateTimeRange, visibleForTesting;

import '../../../core/domain/order_status.dart';
import '../../../core/models/order.dart';
import '../../../core/repositories/app_repository.dart';
import '../../../core/services/service_locator.dart';
import '../widgets/data_period_filter.dart';
import 'order_filter_config.dart';

/// Top-level tabs inside the Admin Order Pipeline.
enum OrderPipelineTab {
  pending,
  confirmed,
  onProgress,
  delivered,
  paymentPending,
  completed,
  cancelled,
}

/// Nested sub-tabs under [OrderPipelineTab.onProgress].
enum OnProgressSubTab { picking, ready, onTheWay }

/// Nested sub-tabs under [OrderPipelineTab.delivered].
enum DeliveredSubTab { paymentPending, paymentDone }

/// Sort options supported inside the Order Pipeline.
enum OrderSortOption { latestFirst, oldestFirst, highestAmount, lowestAmount }

/// Centralized order classification, filtering, and tab-count helpers.
class OrderPipelineClassifier {
  const OrderPipelineClassifier._();

  static bool isPending(Order o) => o.orderStatus == OrderStatus.pending;

  static bool isConfirmed(Order o) => o.orderStatus == OrderStatus.confirmed;

  static bool isPicking(Order o) => o.orderStatus == OrderStatus.packing;

  static bool isReady(Order o) => o.orderStatus == OrderStatus.ready;

  static bool isOnTheWay(Order o) => o.orderStatus == OrderStatus.onTheWay;

  static bool isOnProgress(Order o) =>
      isPicking(o) || isReady(o) || isOnTheWay(o);

  static bool isDelivered(Order o) => o.orderStatus == OrderStatus.delivered;

  static bool isDeliveredPaymentPending(Order o) => isDelivered(o) && !o.isPaid;

  static bool isDeliveredPaymentDone(Order o) => isDelivered(o) && o.isPaid;

  /// Cross-order payment tracking: all non-cancelled orders that are not paid.
  static bool isPaymentPending(Order o) => !o.isCancelled && !o.isPaid;

  /// Completed orders: explicitly completed OR delivered with payment done.
  static bool isCompleted(Order o) =>
      o.orderStatus == OrderStatus.completed ||
      (o.orderStatus == OrderStatus.delivered && o.isPaid);

  static bool isCancelled(Order o) => o.orderStatus == OrderStatus.cancelled;

  static List<Order> filterForTab(
    List<Order> orders, {
    required OrderPipelineTab tab,
    required OnProgressSubTab onProgressSubTab,
    required DeliveredSubTab deliveredSubTab,
  }) {
    switch (tab) {
      case OrderPipelineTab.pending:
        return orders.where(isPending).toList(growable: false);
      case OrderPipelineTab.confirmed:
        return orders.where(isConfirmed).toList(growable: false);
      case OrderPipelineTab.onProgress:
        switch (onProgressSubTab) {
          case OnProgressSubTab.picking:
            return orders.where(isPicking).toList(growable: false);
          case OnProgressSubTab.ready:
            return orders.where(isReady).toList(growable: false);
          case OnProgressSubTab.onTheWay:
            return orders.where(isOnTheWay).toList(growable: false);
        }
      case OrderPipelineTab.delivered:
        switch (deliveredSubTab) {
          case DeliveredSubTab.paymentPending:
            return orders
                .where(isDeliveredPaymentPending)
                .toList(growable: false);
          case DeliveredSubTab.paymentDone:
            return orders.where(isDeliveredPaymentDone).toList(growable: false);
        }
      case OrderPipelineTab.paymentPending:
        return orders.where(isPaymentPending).toList(growable: false);
      case OrderPipelineTab.completed:
        return orders.where(isCompleted).toList(growable: false);
      case OrderPipelineTab.cancelled:
        return orders.where(isCancelled).toList(growable: false);
    }
  }

  static int countForTab(List<Order> orders, OrderPipelineTab tab) {
    switch (tab) {
      case OrderPipelineTab.pending:
        return orders.where(isPending).length;
      case OrderPipelineTab.confirmed:
        return orders.where(isConfirmed).length;
      case OrderPipelineTab.onProgress:
        return orders.where(isOnProgress).length;
      case OrderPipelineTab.delivered:
        return orders.where(isDelivered).length;
      case OrderPipelineTab.paymentPending:
        return orders.where(isPaymentPending).length;
      case OrderPipelineTab.completed:
        return orders.where(isCompleted).length;
      case OrderPipelineTab.cancelled:
        return orders.where(isCancelled).length;
    }
  }

  static int countForOnProgressSub(List<Order> orders, OnProgressSubTab sub) {
    switch (sub) {
      case OnProgressSubTab.picking:
        return orders.where(isPicking).length;
      case OnProgressSubTab.ready:
        return orders.where(isReady).length;
      case OnProgressSubTab.onTheWay:
        return orders.where(isOnTheWay).length;
    }
  }

  static int countForDeliveredSub(List<Order> orders, DeliveredSubTab sub) {
    switch (sub) {
      case DeliveredSubTab.paymentPending:
        return orders.where(isDeliveredPaymentPending).length;
      case DeliveredSubTab.paymentDone:
        return orders.where(isDeliveredPaymentDone).length;
    }
  }

  static List<Order> sortOrders(List<Order> orders, OrderSortOption sort) {
    final copy = List<Order>.from(orders);
    switch (sort) {
      case OrderSortOption.latestFirst:
        copy.sort((a, b) {
          final ad = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bd = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return bd.compareTo(ad);
        });
      case OrderSortOption.oldestFirst:
        copy.sort((a, b) {
          final ad = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bd = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return ad.compareTo(bd);
        });
      case OrderSortOption.highestAmount:
        copy.sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
      case OrderSortOption.lowestAmount:
        copy.sort((a, b) => a.totalAmount.compareTo(b.totalAmount));
    }
    return copy;
  }
}

class OrderScreenFilters extends Equatable {
  const OrderScreenFilters({
    this.searchQuery = '',
    this.dateRange,
    this.paymentMethod = 'all',
    this.paymentStatus = 'all',
    this.sortOption = OrderSortOption.latestFirst,
  });

  final String searchQuery;
  final DateTimeRange? dateRange;
  final String paymentMethod;
  final String paymentStatus;
  final OrderSortOption sortOption;

  OrderScreenFilters copyWith({
    String? searchQuery,
    DateTimeRange? dateRange,
    bool clearDateRange = false,
    String? paymentMethod,
    String? paymentStatus,
    OrderSortOption? sortOption,
  }) {
    return OrderScreenFilters(
      searchQuery: searchQuery ?? this.searchQuery,
      dateRange: clearDateRange ? null : (dateRange ?? this.dateRange),
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      sortOption: sortOption ?? this.sortOption,
    );
  }

  @override
  List<Object?> get props => [
    searchQuery,
    dateRange,
    paymentMethod,
    paymentStatus,
    sortOption,
  ];
}

class OrderScreenLoadState extends Equatable {
  const OrderScreenLoadState({
    this.loading = false,
    this.loadingMore = false,
    this.refreshing = false,
    this.hasMore = false,
    this.currentPage = 0,
    this.nextCursor,
    this.lastFetchedAt,
    this.error,
    this.dirty = false,
  });

  final bool loading;
  final bool loadingMore;
  final bool refreshing;
  final bool hasMore;
  final int currentPage;
  final DateTime? nextCursor;
  final DateTime? lastFetchedAt;
  final String? error;
  final bool dirty;

  bool get isLoaded => lastFetchedAt != null;

  OrderScreenLoadState copyWith({
    bool? loading,
    bool? loadingMore,
    bool? refreshing,
    bool? hasMore,
    int? currentPage,
    DateTime? nextCursor,
    bool clearCursor = false,
    DateTime? lastFetchedAt,
    bool clearFetchedAt = false,
    String? error,
    bool clearError = false,
    bool? dirty,
  }) {
    return OrderScreenLoadState(
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      refreshing: refreshing ?? this.refreshing,
      hasMore: hasMore ?? this.hasMore,
      currentPage: currentPage ?? this.currentPage,
      nextCursor: clearCursor ? null : (nextCursor ?? this.nextCursor),
      lastFetchedAt: clearFetchedAt
          ? null
          : (lastFetchedAt ?? this.lastFetchedAt),
      error: clearError ? null : (error ?? this.error),
      dirty: dirty ?? this.dirty,
    );
  }

  @override
  List<Object?> get props => [
    loading,
    loadingMore,
    refreshing,
    hasMore,
    currentPage,
    nextCursor,
    lastFetchedAt,
    error,
    dirty,
  ];
}

class OrderPipelineState extends Equatable {
  const OrderPipelineState({
    required this.loading,
    required this.refreshing,
    required this.period,
    required this.orders,
    required this.updatingOrderIds,
    this.hasReceivedInitialData = false,
    this.screenStates = const {},
    this.ordersByCategory = const {},
    this.filtersByCategory = const {},
    this.error,
  });

  const OrderPipelineState.initial({this.period = const DataPeriod()})
    : loading = true,
      refreshing = false,
      hasReceivedInitialData = false,
      orders = const [],
      updatingOrderIds = const {},
      screenStates = const {},
      ordersByCategory = const {},
      filtersByCategory = const {},
      error = null;

  final bool loading;
  final bool refreshing;
  final bool hasReceivedInitialData;
  final DataPeriod period;
  final List<Order> orders;
  final Set<String> updatingOrderIds;
  final Map<OrderScreenType, OrderScreenLoadState> screenStates;
  final Map<OrderScreenType, List<Order>> ordersByCategory;
  final Map<OrderScreenType, OrderScreenFilters> filtersByCategory;
  final String? error;

  OrderScreenLoadState stateFor(OrderScreenType screen) =>
      screenStates[screen] ?? const OrderScreenLoadState();

  List<Order> ordersForCategory(OrderScreenType screen) =>
      ordersByCategory[screen] ?? orders;

  OrderScreenFilters filtersFor(OrderScreenType screen) =>
      filtersByCategory[screen] ?? const OrderScreenFilters();

  OrderPipelineState copyWith({
    bool? loading,
    bool? refreshing,
    bool? hasReceivedInitialData,
    DataPeriod? period,
    List<Order>? orders,
    Set<String>? updatingOrderIds,
    Map<OrderScreenType, OrderScreenLoadState>? screenStates,
    Map<OrderScreenType, List<Order>>? ordersByCategory,
    Map<OrderScreenType, OrderScreenFilters>? filtersByCategory,
    String? error,
    bool clearError = false,
  }) {
    return OrderPipelineState(
      loading: loading ?? this.loading,
      refreshing: refreshing ?? this.refreshing,
      hasReceivedInitialData:
          hasReceivedInitialData ?? this.hasReceivedInitialData,
      period: period ?? this.period,
      orders: orders ?? this.orders,
      updatingOrderIds: updatingOrderIds ?? this.updatingOrderIds,
      screenStates: screenStates ?? this.screenStates,
      ordersByCategory: ordersByCategory ?? this.ordersByCategory,
      filtersByCategory: filtersByCategory ?? this.filtersByCategory,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  List<Object?> get props => [
    loading,
    refreshing,
    hasReceivedInitialData,
    period,
    orders,
    updatingOrderIds,
    screenStates,
    ordersByCategory,
    filtersByCategory,
    error,
  ];
}

/// Centralized Order Pipeline state manager.
///
/// Supports both:
/// - Legacy full-board mode ([start]) for `AdminOrdersScreen`
/// - Per-screen lazy loading, caching, and pagination ([initLazy],
///   [ensureScreenLoaded], [loadMoreForScreen]) for the 7 dedicated screens.
///
/// Updates the centralized order cache immediately when `advanceOrder`,
/// `cancelOrder`, or `markOrderPaidLocally` succeeds so every screen stays
/// synchronized without refetching unrelated categories.
class OrderPipelineCubit extends Cubit<OrderPipelineState> {
  OrderPipelineCubit({
    required this.companyId,
    AdminDataPeriodController? periodController,
  }) : _periodController =
           periodController ?? AdminDataPeriodController.instance,
       super(
         OrderPipelineState.initial(
           period:
               (periodController ?? AdminDataPeriodController.instance).period,
         ),
       );

  static const int pageSize = 20;
  static const Duration cacheTtl = Duration(seconds: 60);

  final String companyId;
  final AdminDataPeriodController _periodController;
  StreamSubscription<List<Order>>? _ordersSub;
  int _requestEpoch = 0;
  final Map<OrderScreenType, int> _screenEpochs = {};
  final Map<OrderScreenType, int> _screenFetchCounts = {};
  final Map<OrderScreenType, Future<void>> _inFlightScreenLoads = {};
  OrderScreenType? _activeLazyScreen;
  bool _listeningController = false;
  bool _lazyMode = false;

  int ordersStreamSubscriptionCount = 0;

  int fetchCountFor(OrderScreenType screen) => _screenFetchCounts[screen] ?? 0;

  void updateScreenFilters(OrderScreenType screen, OrderScreenFilters filters) {
    if (isClosed) return;
    if (state.filtersFor(screen) == filters) return;
    final nextFilters = Map<OrderScreenType, OrderScreenFilters>.from(
      state.filtersByCategory,
    );
    nextFilters[screen] = filters;
    emit(state.copyWith(filtersByCategory: Map.unmodifiable(nextFilters)));
  }

  @visibleForTesting
  void markScreenStaleForTesting(OrderScreenType screen) {
    final current = state.stateFor(screen);
    _updateScreenState(screen, current.copyWith(dirty: true));
  }

  void initLazy() {
    _lazyMode = true;
    if (!_listeningController) {
      _periodController.addListener(_onControllerPeriodChanged);
      _listeningController = true;
    }
    if (state.loading) {
      emit(state.copyWith(loading: false, period: _periodController.period));
    }
  }

  void start() {
    _lazyMode = false;
    if (!_listeningController) {
      _periodController.addListener(_onControllerPeriodChanged);
      _listeningController = true;
    }
    _subscribe(period: _periodController.period, force: true);
  }

  void retry() {
    if (_lazyMode && _activeLazyScreen != null) {
      ensureScreenLoaded(_activeLazyScreen!, forceRefresh: true);
      return;
    }
    _subscribe(period: state.period, force: true);
  }

  void setPeriod(DataPeriod nextPeriod) {
    if (_lazyMode) {
      if (nextPeriod == state.period) return;
      _requestEpoch++;
      final clearedScreens = <OrderScreenType, OrderScreenLoadState>{
        for (final entry in state.screenStates.entries)
          entry.key: const OrderScreenLoadState(dirty: true),
      };
      _inFlightScreenLoads.clear();
      emit(
        state.copyWith(
          period: nextPeriod,
          orders: const [],
          ordersByCategory: const {},
          screenStates: Map.unmodifiable(clearedScreens),
          clearError: true,
        ),
      );
      if (_activeLazyScreen != null) {
        ensureScreenLoaded(_activeLazyScreen!, forceRefresh: true);
      }
      return;
    }
    if (nextPeriod == state.period && _ordersSub != null) return;
    _subscribe(period: nextPeriod, force: true);
  }

  Future<void> ensureScreenLoaded(
    OrderScreenType screen, {
    bool forceRefresh = false,
  }) {
    _activeLazyScreen = screen;
    if (companyId.isEmpty) {
      _updateScreenState(
        screen,
        const OrderScreenLoadState(loading: false, hasMore: false),
      );
      return Future<void>.value();
    }

    final inFlight = _inFlightScreenLoads[screen];
    if (inFlight != null && !forceRefresh) {
      return inFlight;
    }

    final current = state.stateFor(screen);
    final now = DateTime.now();
    final isFresh =
        current.lastFetchedAt != null &&
        !current.dirty &&
        now.difference(current.lastFetchedAt!) < cacheTtl;
    if (isFresh && !forceRefresh) {
      return Future<void>.value();
    }

    final future = _fetchScreenFirstPage(screen);
    _inFlightScreenLoads[screen] = future;
    future.whenComplete(() {
      if (identical(_inFlightScreenLoads[screen], future)) {
        _inFlightScreenLoads.remove(screen);
      }
    });
    return future;
  }

  Future<void> _fetchScreenFirstPage(OrderScreenType screen) async {
    final current = state.stateFor(screen);
    final epoch = (_screenEpochs[screen] ?? 0) + 1;
    _screenEpochs[screen] = epoch;
    final periodEpoch = _requestEpoch;
    final targetPeriod = state.period;
    final cfg = OrderScreenFilterConfig.forScreen(screen);

    final hasExisting = current.isLoaded;
    _updateScreenState(
      screen,
      current.copyWith(
        loading: !hasExisting,
        refreshing: hasExisting,
        clearError: true,
      ),
    );

    _screenFetchCounts[screen] = (_screenFetchCounts[screen] ?? 0) + 1;

    try {
      final result = await repo.ordersPage(
        companyId: companyId,
        startDate: targetPeriod.startDate,
        endDate: targetPeriod.endDate,
        statuses: cfg.statuses,
        paymentPendingOnly: cfg.paymentPendingOnly,
        limit: pageSize,
      );
      if (isClosed ||
          _screenEpochs[screen] != epoch ||
          _requestEpoch != periodEpoch) {
        return;
      }

      final merged = _mergeOrders(state.orders, result.orders);
      final nextByCategory = Map<OrderScreenType, List<Order>>.from(
        state.ordersByCategory,
      );
      nextByCategory[screen] = _mergeOrders(
        state.ordersByCategory[screen] ?? const [],
        result.orders,
      );
      final nextMap = Map<OrderScreenType, OrderScreenLoadState>.from(
        state.screenStates,
      );
      nextMap[screen] = OrderScreenLoadState(
        loading: false,
        loadingMore: false,
        refreshing: false,
        hasMore: result.hasMore,
        currentPage: 1,
        nextCursor: result.nextCursor,
        lastFetchedAt: DateTime.now(),
        error: null,
        dirty: false,
      );
      emit(
        state.copyWith(
          loading: false,
          refreshing: false,
          orders: merged,
          ordersByCategory: Map.unmodifiable(nextByCategory),
          screenStates: Map.unmodifiable(nextMap),
          clearError: true,
        ),
      );
    } catch (err) {
      if (isClosed ||
          _screenEpochs[screen] != epoch ||
          _requestEpoch != periodEpoch) {
        return;
      }
      _updateScreenState(
        screen,
        state
            .stateFor(screen)
            .copyWith(loading: false, refreshing: false, error: err.toString()),
      );
    }
  }

  Future<void> loadMoreForScreen(OrderScreenType screen) async {
    if (companyId.isEmpty) return;
    final current = state.stateFor(screen);
    if (current.loading ||
        current.loadingMore ||
        !current.hasMore ||
        current.nextCursor == null) {
      return;
    }

    final epoch = _screenEpochs[screen] ?? 0;
    final periodEpoch = _requestEpoch;
    final targetPeriod = state.period;
    final cfg = OrderScreenFilterConfig.forScreen(screen);

    _updateScreenState(
      screen,
      current.copyWith(loadingMore: true, clearError: true),
    );

    try {
      final result = await repo.ordersPage(
        companyId: companyId,
        startDate: targetPeriod.startDate,
        endDate: targetPeriod.endDate,
        statuses: cfg.statuses,
        paymentPendingOnly: cfg.paymentPendingOnly,
        limit: pageSize,
        startAfterCreatedAt: current.nextCursor,
      );
      if (isClosed ||
          (_screenEpochs[screen] ?? 0) != epoch ||
          _requestEpoch != periodEpoch) {
        return;
      }

      final merged = _mergeOrders(state.orders, result.orders);
      final nextByCategory = Map<OrderScreenType, List<Order>>.from(
        state.ordersByCategory,
      );
      nextByCategory[screen] = _mergeOrders(
        state.ordersByCategory[screen] ?? const [],
        result.orders,
      );
      final nextMap = Map<OrderScreenType, OrderScreenLoadState>.from(
        state.screenStates,
      );
      nextMap[screen] = current.copyWith(
        loadingMore: false,
        hasMore: result.hasMore,
        currentPage: current.currentPage + 1,
        nextCursor: result.nextCursor,
        lastFetchedAt: DateTime.now(),
        clearError: true,
      );
      emit(
        state.copyWith(
          orders: merged,
          ordersByCategory: Map.unmodifiable(nextByCategory),
          screenStates: Map.unmodifiable(nextMap),
        ),
      );
    } catch (err) {
      if (isClosed ||
          (_screenEpochs[screen] ?? 0) != epoch ||
          _requestEpoch != periodEpoch) {
        return;
      }
      _updateScreenState(
        screen,
        state
            .stateFor(screen)
            .copyWith(loadingMore: false, error: err.toString()),
      );
    }
  }

  void _updateScreenState(
    OrderScreenType screen,
    OrderScreenLoadState nextScreenState,
  ) {
    final nextMap = Map<OrderScreenType, OrderScreenLoadState>.from(
      state.screenStates,
    );
    nextMap[screen] = nextScreenState;
    emit(state.copyWith(screenStates: Map.unmodifiable(nextMap)));
  }

  List<Order> _mergeOrders(List<Order> existing, List<Order> incoming) {
    final byId = <String, Order>{for (final o in existing) o.id: o};
    for (final o in incoming) {
      byId[o.id] = o;
    }
    final list = byId.values.toList(growable: false);
    list.sort((a, b) {
      final da = a.createdAt;
      final db = b.createdAt;
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return db.compareTo(da);
    });
    return List.unmodifiable(list);
  }

  void _onControllerPeriodChanged() {
    if (isClosed) return;
    setPeriod(_periodController.period);
  }

  void _subscribe({required DataPeriod period, bool force = false}) {
    if (!force && period == state.period && _ordersSub != null) return;
    final epoch = ++_requestEpoch;
    _ordersSub?.cancel();

    if (companyId.isEmpty) {
      emit(
        state.copyWith(
          loading: false,
          refreshing: false,
          period: period,
          orders: const [],
          clearError: true,
        ),
      );
      return;
    }

    final hasExisting = state.hasReceivedInitialData || state.orders.isNotEmpty;
    emit(
      state.copyWith(
        loading: !hasExisting,
        refreshing: hasExisting,
        period: period,
        clearError: true,
      ),
    );

    ordersStreamSubscriptionCount++;
    _ordersSub = repo
        .orders(
          companyId: companyId,
          startDate: period.startDate,
          endDate: period.endDate,
        )
        .listen(
          (list) {
            if (isClosed || epoch != _requestEpoch) return;
            emit(
              state.copyWith(
                loading: false,
                refreshing: false,
                hasReceivedInitialData: true,
                orders: List.unmodifiable(list),
                clearError: true,
              ),
            );
          },
          onError: (Object err) {
            if (isClosed || epoch != _requestEpoch) return;
            emit(
              state.copyWith(
                loading: false,
                refreshing: false,
                error: err.toString(),
              ),
            );
          },
        );
  }

  bool isUpdating(String orderId) => state.updatingOrderIds.contains(orderId);

  /// Transitions [order] to [nextStatus] and immediately patches local state
  /// on success so tabs and counts update without waiting for navigation.
  Future<void> advanceOrder(
    Order order,
    String nextStatus, {
    DateTime? expectedDeliveryDate,
  }) async {
    if (isUpdating(order.id)) return;
    OrderStatusRules.ensureTransition(order.orderStatus, nextStatus);

    emit(
      state.copyWith(
        updatingOrderIds: {...state.updatingOrderIds, order.id},
        clearError: true,
      ),
    );

    try {
      await repo.updateOrderStatus(
        order.id,
        nextStatus,
        companyId: order.companyId,
        expectedDeliveryDate: expectedDeliveryDate,
      );
      if (isClosed) return;
      final now = DateTime.now();
      final updated = order.copyWith(
        orderStatus: nextStatus,
        updatedAt: now,
        expectedDeliveryDate:
            expectedDeliveryDate ?? order.expectedDeliveryDate,
        statusHistory: [
          ...order.statusHistory,
          OrderStatusHistoryEntry(
            status: nextStatus,
            note: 'Status changed to $nextStatus',
            timestamp: now,
          ),
        ],
      );
      _replaceOrderLocally(updated);
    } finally {
      if (!isClosed) {
        final nextIds = Set<String>.from(state.updatingOrderIds)
          ..remove(order.id);
        emit(state.copyWith(updatingOrderIds: nextIds));
      }
    }
  }

  /// Cancels [order] via the repository and immediately updates local state.
  Future<void> cancelOrder(Order order, {required String reason}) async {
    if (isUpdating(order.id)) return;

    emit(
      state.copyWith(
        updatingOrderIds: {...state.updatingOrderIds, order.id},
        clearError: true,
      ),
    );

    try {
      await repo.cancelOrder(
        order.id,
        companyId: order.companyId,
        reason: reason,
      );
      if (isClosed) return;
      final now = DateTime.now();
      final updated = order.copyWith(
        orderStatus: OrderStatus.cancelled,
        cancellationReason: reason,
        cancelledAt: now,
        updatedAt: now,
        statusHistory: [
          ...order.statusHistory,
          OrderStatusHistoryEntry(
            status: OrderStatus.cancelled,
            note: reason,
            timestamp: now,
          ),
        ],
      );
      _replaceOrderLocally(updated);
    } finally {
      if (!isClosed) {
        final nextIds = Set<String>.from(state.updatingOrderIds)
          ..remove(order.id);
        emit(state.copyWith(updatingOrderIds: nextIds));
      }
    }
  }

  /// Updates local payment state immediately after [PaymentVerificationDialog]
  /// confirms payment, while also syncing with the live repository stream.
  void markOrderPaidLocally(Order order) {
    if (isClosed) return;
    final now = DateTime.now();
    _replaceOrderLocally(
      order.copyWith(
        paymentStatus: PaymentStatus.done,
        amountPaid: order.totalAmount,
        paidAt: now,
        updatedAt: now,
      ),
    );
  }

  void _replaceOrderLocally(Order updated) {
    final existsInOrders = state.orders.any((o) => o.id == updated.id);
    final nextList = existsInOrders
        ? [for (final o in state.orders) o.id == updated.id ? updated : o]
        : _mergeOrders(state.orders, [updated]);

    final nextByCategory = <OrderScreenType, List<Order>>{};
    for (final entry in state.ordersByCategory.entries) {
      final filtered = entry.value
          .map((o) => o.id == updated.id ? updated : o)
          .where((o) => _belongsToScreen(o, entry.key))
          .toList(growable: false);
      final alreadyHas = filtered.any((o) => o.id == updated.id);
      if (!alreadyHas && _belongsToScreen(updated, entry.key)) {
        nextByCategory[entry.key] = _mergeOrders(filtered, [updated]);
      } else {
        nextByCategory[entry.key] = List.unmodifiable(filtered);
      }
    }

    emit(
      state.copyWith(
        orders: List.unmodifiable(nextList),
        ordersByCategory: Map.unmodifiable(nextByCategory),
      ),
    );
  }

  bool _belongsToScreen(Order order, OrderScreenType screen) {
    final OrderPipelineTab tab;
    switch (screen) {
      case OrderScreenType.pending:
        tab = OrderPipelineTab.pending;
      case OrderScreenType.confirmed:
        tab = OrderPipelineTab.confirmed;
      case OrderScreenType.onProgress:
        tab = OrderPipelineTab.onProgress;
      case OrderScreenType.delivered:
        tab = OrderPipelineTab.delivered;
      case OrderScreenType.paymentPending:
        tab = OrderPipelineTab.paymentPending;
      case OrderScreenType.completed:
        tab = OrderPipelineTab.completed;
      case OrderScreenType.cancelled:
        tab = OrderPipelineTab.cancelled;
    }
    return OrderPipelineClassifier.countForTab([order], tab) > 0;
  }

  @override
  Future<void> close() async {
    if (_listeningController) {
      _periodController.removeListener(_onControllerPeriodChanged);
      _listeningController = false;
    }
    await _ordersSub?.cancel();
    return super.close();
  }
}

/// Shared session-scoped registry for [OrderPipelineCubit].
///
/// Ensures all 7 independent Order Pipeline screens share one live
/// [OrderPipelineCubit], one `repo.orders(...)` subscription, and one
/// [AdminDataPeriodController], so status transitions (e.g. Pending -> Confirmed)
/// update every screen's list and counts immediately without refetching.
class AdminOrderPipelineManager {
  AdminOrderPipelineManager._();

  static final AdminOrderPipelineManager instance =
      AdminOrderPipelineManager._();

  OrderPipelineCubit? _cubit;
  AppRepository? _boundRepo;
  String? _boundCompanyId;

  OrderPipelineCubit cubitFor(String companyId) {
    final currentRepo = repo;
    final existing = _cubit;
    if (existing != null &&
        !existing.isClosed &&
        identical(_boundRepo, currentRepo) &&
        _boundCompanyId == companyId) {
      return existing;
    }
    existing?.close();
    final created = OrderPipelineCubit(companyId: companyId)..start();
    _cubit = created;
    _boundRepo = currentRepo;
    _boundCompanyId = companyId;
    return created;
  }

  Future<void> reset() async {
    final existing = _cubit;
    _cubit = null;
    _boundRepo = null;
    _boundCompanyId = null;
    if (existing != null && !existing.isClosed) {
      await existing.close();
    }
  }
}
