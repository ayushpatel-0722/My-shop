import '../models/product.dart';

/// Helper and validation utilities for product order quantities.
class QuantityValidator {
  const QuantityValidator._();

  /// Returns the effective minimum purchase quantity for [product] (at least 1).
  static int minQuantity(Product product) {
    return product.minimumQuantity > 0 ? product.minimumQuantity : 1;
  }

  /// Whether [stock] is considered unlimited for purchase purposes.
  static bool isStockUnlimited(Product product) {
    return product.isUnlimitedStock;
  }

  /// Effective stock ceiling if tracked, or null if unlimited stock.
  static int? availableStock(Product product) {
    if (product.isUnlimitedStock) return null;
    return product.stock < 0 ? 0 : product.stock;
  }

  /// Checks if the product has sufficient stock to satisfy its minimum quantity.
  static bool hasSufficientStockForMinimum(Product product) {
    return isProductAvailable(product);
  }

  /// Whether [product] is available for purchase based on stock and minimum quantity.
  ///
  /// Availability condition:
  /// `availableStock >= minimumQuantity` → In Stock
  /// `availableStock < minimumQuantity` → Out of Stock
  static bool isProductAvailable(Product product) {
    if (product.isUnlimitedStock) return true;
    final minQ = minQuantity(product);
    return product.stock >= minQ && product.stock > 0;
  }

  /// Validates a candidate integer quantity against product minimum and stock limits.
  /// Returns null if valid, or an error string if invalid.
  static String? validateQuantity(
    int? quantity, {
    required int minQuantity,
    int? maxStock,
  }) {
    final effectiveMin = minQuantity > 0 ? minQuantity : 1;
    if (quantity == null || quantity <= 0) {
      return 'Please enter a valid positive quantity';
    }
    if (quantity < effectiveMin) {
      return 'Minimum purchase quantity for this product is $effectiveMin.';
    }
    if (maxStock != null && quantity > maxStock) {
      return 'Entered quantity exceeds available stock ($maxStock).';
    }
    return null;
  }

  /// Parses text from a manual quantity input and validates it.
  /// Returns a record with the parsed quantity (if valid) or an error message.
  static ({int? quantity, String? error}) parseAndValidate(
    String raw, {
    required int minQuantity,
    int? maxStock,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (quantity: null, error: 'Please enter a quantity');
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed <= 0) {
      return (
        quantity: null,
        error: 'Please enter a valid positive whole number',
      );
    }
    final error = validateQuantity(
      parsed,
      minQuantity: minQuantity,
      maxStock: maxStock,
    );
    if (error != null) {
      return (quantity: null, error: error);
    }
    return (quantity: parsed, error: null);
  }
}
