import 'product_limits.dart';

/// The subscription plans a shop can be on, and what each one allows.
///
/// A shop's plan is the `plan` field on its company document (`basic`,
/// `golden` or `diamond`), set by the platform. It decides `max_products` and
/// `max_categories`: a shop on a plan gets that plan's limits whatever stored
/// override fields say. Shops without a `plan` keep using their own
/// `max_products` / `max_categories`.
///
/// `functions/product_limits.js` has the same table for the server.
enum SubscriptionPlan {
  basic(id: 'basic', maxProducts: 30, maxCategories: 3),
  golden(id: 'golden', maxProducts: 40, maxCategories: 4),
  diamond(id: 'diamond', maxProducts: 60, maxCategories: 5);

  const SubscriptionPlan({
    required this.id,
    required this.maxProducts,
    required this.maxCategories,
  });

  /// The value stored in the company's `plan` field.
  final String id;

  /// Most products that can be published on this plan.
  final int maxProducts;

  /// Fixed unpublished product allowance for every plan.
  int get extraUnpublishedProducts => ProductLimits.extraUnpublished;

  /// Total products allowed on this plan (`maxProducts + 5`).
  int get totalProducts => maxProducts + extraUnpublishedProducts;

  /// Most categories on this plan.
  final int maxCategories;

  /// The plan named by a stored `plan` value (any case), or null.
  static SubscriptionPlan? fromId(Object? raw) {
    final id = '${raw ?? ''}'.trim().toLowerCase();
    for (final p in values) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// The plan whose product limit is exactly [maxProducts]: how a shop that
  /// only has a `max_products` number (no `plan` yet) is shown. Null for any
  /// other number (a custom limit).
  static SubscriptionPlan? matchingMaxProducts(int? maxProducts) {
    for (final p in values) {
      if (p.maxProducts == maxProducts) return p;
    }
    return null;
  }

  /// Plans bigger than this one, smallest first.
  Iterable<SubscriptionPlan> get upgrades =>
      values.where((p) => p.maxProducts > maxProducts);
}

/// Who to contact to change a plan.
class PlanContact {
  const PlanContact._();

  static const name = 'Ayush Patel';
  static const email = 'work.ayushkumar112428@gmail.com';
}
