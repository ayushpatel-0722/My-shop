import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/models/order.dart';
import '../../../core/models/product.dart';
import '../../../core/models/review.dart';
import '../../../core/services/service_locator.dart';
import '../orders/order_pipeline_cubit.dart';
import '../widgets/data_period_filter.dart';

class AdminDashboardState extends Equatable {
  const AdminDashboardState({
    required this.loading,
    required this.refreshing,
    required this.period,
    required this.orders,
    required this.products,
    required this.reviews,
    this.error,
  });

  const AdminDashboardState.initial({this.period = const DataPeriod()})
    : loading = true,
      refreshing = false,
      orders = const [],
      products = const [],
      reviews = const [],
      error = null;

  final bool loading;
  final bool refreshing;
  final DataPeriod period;
  final List<Order> orders;
  final List<Product> products;
  final List<Review> reviews;
  final String? error;

  AdminDashboardState copyWith({
    bool? loading,
    bool? refreshing,
    DataPeriod? period,
    List<Order>? orders,
    List<Product>? products,
    List<Review>? reviews,
    String? error,
    bool clearError = false,
  }) {
    return AdminDashboardState(
      loading: loading ?? this.loading,
      refreshing: refreshing ?? this.refreshing,
      period: period ?? this.period,
      orders: orders ?? this.orders,
      products: products ?? this.products,
      reviews: reviews ?? this.reviews,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  List<Object?> get props => [
    loading,
    refreshing,
    period,
    orders,
    products,
    reviews,
    error,
  ];
}

/// State manager for [AdminDashboardScreen].
///
/// Shares the single centralized [OrderPipelineCubit] live `repo.orders` stream
/// via [AdminOrderPipelineManager] so Dashboard and all 7 Order Screens read
/// from one Firebase fetch + live stream subscription, while keeping lifetime
/// `repo.products` and `repo.reviews` streams independent.
class AdminDashboardCubit extends Cubit<AdminDashboardState> {
  AdminDashboardCubit({
    required this.companyId,
    AdminDataPeriodController? periodController,
    OrderPipelineCubit? orderPipelineCubit,
  }) : _periodController =
           periodController ?? AdminDataPeriodController.instance,
       _injectedPipelineCubit = orderPipelineCubit,
       super(
         AdminDashboardState.initial(
           period:
               (periodController ?? AdminDataPeriodController.instance).period,
         ),
       );

  final String companyId;
  final AdminDataPeriodController _periodController;
  final OrderPipelineCubit? _injectedPipelineCubit;

  OrderPipelineCubit? _pipelineCubit;
  StreamSubscription<OrderPipelineState>? _pipelineSub;
  StreamSubscription<List<Product>>? _productsSub;
  StreamSubscription<List<Review>>? _reviewsSub;

  bool _listeningController = false;
  bool _staticStreamsStarted = false;

  void start() {
    if (!_listeningController) {
      _periodController.addListener(_onControllerPeriodChanged);
      _listeningController = true;
    }
    if (companyId.isEmpty) {
      emit(
        state.copyWith(
          loading: false,
          refreshing: false,
          orders: const [],
          products: const [],
          reviews: const [],
          clearError: true,
        ),
      );
      return;
    }

    final pipeline =
        _injectedPipelineCubit ??
        AdminOrderPipelineManager.instance.cubitFor(companyId);
    _pipelineCubit = pipeline;
    _syncFromPipeline(pipeline.state);
    _pipelineSub ??= pipeline.stream.listen(_syncFromPipeline);

    if (!_staticStreamsStarted) {
      _staticStreamsStarted = true;
      Future<void>.microtask(() {
        if (isClosed) return;
        _productsSub = repo
            .products(companyId: companyId, includeUnpublished: true)
            .listen((list) {
              if (!isClosed) {
                emit(state.copyWith(products: List.unmodifiable(list)));
              }
            });
        _reviewsSub = repo.reviews(companyId).listen((list) {
          if (!isClosed) {
            emit(state.copyWith(reviews: List.unmodifiable(list)));
          }
        });
      });
    }
  }

  void _syncFromPipeline(OrderPipelineState pState) {
    if (isClosed) return;
    emit(
      state.copyWith(
        loading: pState.loading && !pState.hasReceivedInitialData,
        refreshing: pState.refreshing,
        period: pState.period,
        orders: pState.orders,
        error: pState.error,
        clearError: pState.error == null,
      ),
    );
  }

  void retry() => _pipelineCubit?.retry();

  void setPeriod(DataPeriod nextPeriod) =>
      _pipelineCubit?.setPeriod(nextPeriod);

  void _onControllerPeriodChanged() {
    if (isClosed) return;
    setPeriod(_periodController.period);
  }

  @override
  Future<void> close() async {
    if (_listeningController) {
      _periodController.removeListener(_onControllerPeriodChanged);
      _listeningController = false;
    }
    await _pipelineSub?.cancel();
    await _productsSub?.cancel();
    await _reviewsSub?.cancel();
    return super.close();
  }
}
