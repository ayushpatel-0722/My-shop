import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/models/subscription_management.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/rtdb_subscription_service.dart';
import '../../../core/services/service_locator.dart';

class SectionLoadState<T> extends Equatable {
  const SectionLoadState({required this.loading, this.data, this.error});

  const SectionLoadState.loading() : loading = true, data = null, error = null;

  const SectionLoadState.data(T value)
    : loading = false,
      data = value,
      error = null;

  const SectionLoadState.error(String message)
    : loading = false,
      data = null,
      error = message;

  final bool loading;
  final T? data;
  final String? error;

  @override
  List<Object?> get props => [loading, data, error];
}

class ShopCatalogUsage extends Equatable {
  const ShopCatalogUsage({
    required this.totalProducts,
    required this.publishedProducts,
    required this.unpublishedProducts,
    required this.totalCategories,
  });

  const ShopCatalogUsage.zero()
    : totalProducts = 0,
      publishedProducts = 0,
      unpublishedProducts = 0,
      totalCategories = 0;

  final int totalProducts;
  final int publishedProducts;
  final int unpublishedProducts;
  final int totalCategories;

  @override
  List<Object?> get props => [
    totalProducts,
    publishedProducts,
    unpublishedProducts,
    totalCategories,
  ];
}

class SubscriptionManagementState extends Equatable {
  const SubscriptionManagementState({
    required this.orderPlan,
    required this.productCategoryPlan,
    required this.popularSearches,
    required this.usage,
  });

  const SubscriptionManagementState.initial()
    : orderPlan = const SectionLoadState.loading(),
      productCategoryPlan = const SectionLoadState.loading(),
      popularSearches = const SectionLoadState.loading(),
      usage = const SectionLoadState.loading();

  final SectionLoadState<OrderSubscriptionPlanConfig> orderPlan;
  final SectionLoadState<ProductCategorySubscriptionConfig> productCategoryPlan;
  final SectionLoadState<List<PopularSearchKeyword>> popularSearches;
  final SectionLoadState<ShopCatalogUsage> usage;

  SubscriptionManagementState copyWith({
    SectionLoadState<OrderSubscriptionPlanConfig>? orderPlan,
    SectionLoadState<ProductCategorySubscriptionConfig>? productCategoryPlan,
    SectionLoadState<List<PopularSearchKeyword>>? popularSearches,
    SectionLoadState<ShopCatalogUsage>? usage,
  }) {
    return SubscriptionManagementState(
      orderPlan: orderPlan ?? this.orderPlan,
      productCategoryPlan: productCategoryPlan ?? this.productCategoryPlan,
      popularSearches: popularSearches ?? this.popularSearches,
      usage: usage ?? this.usage,
    );
  }

  @override
  List<Object?> get props => [
    orderPlan,
    productCategoryPlan,
    popularSearches,
    usage,
  ];
}

/// ViewModel / Cubit for the read-only Subscription Management & Popular
/// Search Management module.
class SubscriptionManagementCubit extends Cubit<SubscriptionManagementState> {
  SubscriptionManagementCubit({
    SubscriptionRtdbReader? rtdbReader,
    this.usageLoader,
  }) : _rtdb = rtdbReader ?? FirebaseSubscriptionRtdbReader(),
       super(const SubscriptionManagementState.initial());

  final SubscriptionRtdbReader _rtdb;
  final Future<ShopCatalogUsage> Function()? usageLoader;

  StreamSubscription<OrderSubscriptionPlanConfig>? _orderSub;
  StreamSubscription<ProductCategorySubscriptionConfig>? _productCatSub;
  StreamSubscription<List<PopularSearchKeyword>>? _popularSub;

  void start() {
    subscribeOrderPlan();
    subscribeProductCategoryPlan();
    subscribePopularSearches();
    loadUsage();
  }

  void subscribeOrderPlan() {
    _orderSub?.cancel();
    emit(state.copyWith(orderPlan: const SectionLoadState.loading()));
    _orderSub = _rtdb.watchOrderPlan().listen(
      (config) {
        if (!isClosed) {
          emit(state.copyWith(orderPlan: SectionLoadState.data(config)));
        }
      },
      onError: (Object error) {
        if (!isClosed) {
          emit(
            state.copyWith(
              orderPlan: SectionLoadState.error(
                'Could not load order subscription plan: $error',
              ),
            ),
          );
        }
      },
    );
  }

  void subscribeProductCategoryPlan() {
    _productCatSub?.cancel();
    emit(state.copyWith(productCategoryPlan: const SectionLoadState.loading()));
    _productCatSub = _rtdb.watchProductCategoryPlan().listen(
      (config) {
        if (!isClosed) {
          emit(
            state.copyWith(productCategoryPlan: SectionLoadState.data(config)),
          );
        }
      },
      onError: (Object error) {
        if (!isClosed) {
          emit(
            state.copyWith(
              productCategoryPlan: SectionLoadState.error(
                'Could not load product & category plan: $error',
              ),
            ),
          );
        }
      },
    );
  }

  void subscribePopularSearches() {
    _popularSub?.cancel();
    emit(state.copyWith(popularSearches: const SectionLoadState.loading()));
    _popularSub = _rtdb.watchPopularSearches().listen(
      (keywords) {
        if (!isClosed) {
          emit(
            state.copyWith(popularSearches: SectionLoadState.data(keywords)),
          );
        }
      },
      onError: (Object error) {
        if (!isClosed) {
          emit(
            state.copyWith(
              popularSearches: SectionLoadState.error(
                'Could not load popular searches: $error',
              ),
            ),
          );
        }
      },
    );
  }

  Future<void> loadUsage() async {
    emit(state.copyWith(usage: const SectionLoadState.loading()));
    try {
      final result = await (usageLoader != null
          ? usageLoader!()
          : _fetchRepoUsage());
      if (!isClosed) {
        emit(state.copyWith(usage: SectionLoadState.data(result)));
      }
    } catch (error) {
      if (!isClosed) {
        emit(
          state.copyWith(
            usage: SectionLoadState.error('Could not load shop counts: $error'),
          ),
        );
      }
    }
  }

  Future<ShopCatalogUsage> _fetchRepoUsage() async {
    final companyId = AuthSession.currentUser?.companyId ?? '';
    final counts = await repo.productCounts(companyId);
    final categories = await repo.categoryCount(companyId);
    return ShopCatalogUsage(
      totalProducts: counts.total,
      publishedProducts: counts.published,
      unpublishedProducts: counts.unpublished,
      totalCategories: categories,
    );
  }

  @override
  Future<void> close() async {
    await _orderSub?.cancel();
    await _productCatSub?.cancel();
    await _popularSub?.cancel();
    return super.close();
  }
}
