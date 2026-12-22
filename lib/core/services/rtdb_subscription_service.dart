import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

import '../models/subscription_management.dart';

/// Read-only abstraction over Firebase Realtime Database nodes used by
/// Subscription Management and Popular Search Management.
///
/// Only `onValue` / `get` reads are exposed — write operations are omitted
/// by design.
abstract class SubscriptionRtdbReader {
  Stream<OrderSubscriptionPlanConfig> watchOrderPlan();
  Stream<ProductCategorySubscriptionConfig> watchProductCategoryPlan();
  Stream<List<PopularSearchKeyword>> watchPopularSearches();
}

/// Live Firebase Realtime Database read-only implementation.
///
/// Reads:
/// - `subscriptionPlans/orderBased`
/// - `subscriptionPlans/productCategoryBased`
/// - `popularSearch`
class FirebaseSubscriptionRtdbReader implements SubscriptionRtdbReader {
  FirebaseSubscriptionRtdbReader({FirebaseDatabase? database})
    : _databaseOverride = database;

  final FirebaseDatabase? _databaseOverride;

  FirebaseDatabase get _db => _databaseOverride ?? FirebaseDatabase.instance;

  bool get _hasFirebase =>
      _databaseOverride != null || Firebase.apps.isNotEmpty;

  @override
  Stream<OrderSubscriptionPlanConfig> watchOrderPlan() {
    if (!_hasFirebase) {
      return Stream.value(const OrderSubscriptionPlanConfig.empty());
    }
    return _db
        .ref('subscriptionPlans/orderBased')
        .onValue
        .map((e) => OrderSubscriptionPlanConfig.fromDynamic(e.snapshot.value));
  }

  @override
  Stream<ProductCategorySubscriptionConfig> watchProductCategoryPlan() {
    if (!_hasFirebase) {
      return Stream.value(const ProductCategorySubscriptionConfig.empty());
    }
    return _db
        .ref('subscriptionPlans/productCategoryBased')
        .onValue
        .map(
          (e) =>
              ProductCategorySubscriptionConfig.fromDynamic(e.snapshot.value),
        );
  }

  @override
  Stream<List<PopularSearchKeyword>> watchPopularSearches() {
    if (!_hasFirebase) {
      return Stream.value(const []);
    }
    return _db
        .ref('popularSearch')
        .onValue
        .map((e) => PopularSearchKeyword.listFromDynamic(e.snapshot.value));
  }
}
