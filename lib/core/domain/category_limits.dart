/// What a shop may do with its categories under its subscription plan.
///
/// Pure logic with no Firebase in it: the Category Create / Edit screen, the
/// repositories, and the tests all use it (the Cloud Function in
/// `functions/product_limits.js` applies the same rules on the server).
class CategoryLimits {
  const CategoryLimits(this.maxCategories);

  /// Maximum categories allowed on the shop's plan; null when unlimited.
  final int? maxCategories;

  bool get hasLimit => maxCategories != null;

  /// Whether saving a category should proceed given [otherTotal] distinct
  /// existing categories in the shop (excluding the category being saved).
  /// Editing an existing category (`isNew == false`) never consumes a new slot.
  bool canSave({required bool isNew, required int otherTotal}) {
    final max = maxCategories;
    if (max == null || !isNew) return true;
    return otherTotal < max;
  }

  /// Validates creating a new category against [otherTotal], throwing
  /// [CategoryLimitException] when at or over capacity.
  void guardSave({required bool isNew, required int otherTotal}) {
    if (!canSave(isNew: isNew, otherTotal: otherTotal)) {
      throw CategoryLimitException(maxCategories!);
    }
  }
}

/// Thrown by a repository that refuses to create a category over the limit.
class CategoryLimitException implements Exception {
  const CategoryLimitException(this.cap);

  /// Maximum categories allowed by the plan.
  final int cap;

  @override
  String toString() =>
      'CategoryLimitException: the plan allows at most $cap categories';
}
