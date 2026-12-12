import '../models/product.dart';
import 'order_pricing.dart' show roundMoney;

/// Single source of truth for per-unit product pricing, quantity totals,
/// discount percentages, stock bounds, and capitalized unit display across
/// Admin, Product Details, Add-ons Sheet, Cart, Checkout, and Order flows.
///
/// Internally the measurement multiplier is always `1` for count-based
/// products: `unitPrice` is the price of ONE individual unit, and
/// `totalForQuantity` is strictly `qty * unitPrice`.
/// Validation result for product quantity discount tiers.
class DiscountTierValidationResult {
  final Map<int, String> tierErrors;
  final String? generalError;

  const DiscountTierValidationResult({
    this.tierErrors = const <int, String>{},
    this.generalError,
  });

  const DiscountTierValidationResult.valid()
    : tierErrors = const <int, String>{},
      generalError = null;

  bool get isValid => tierErrors.isEmpty && generalError == null;
  bool get hasErrors => !isValid;

  String? errorForIndex(int index) => tierErrors[index];

  String? get firstError {
    if (generalError != null && generalError!.isNotEmpty) return generalError;
    if (tierErrors.isEmpty) return null;
    final keys = tierErrors.keys.toList()..sort();
    return tierErrors[keys.first];
  }
}

abstract final class ProductPricing {
  ProductPricing._();

  static const String ascendingDiscountTierError =
      'Higher purchase quantities must have an equal or greater discount percentage than lower quantities. Please increase the discount percentage.';

  /// Normalizes floating-point noise in percentage values (e.g.
  /// `7.000000000000001` -> `7.0`, preserving up to 4 fractional digits).
  static double normalizeTierPercent(double pct) {
    if (pct.isNaN || pct.isInfinite) return 0;
    if ((pct - pct.roundToDouble()).abs() < 1e-6) {
      return pct.roundToDouble();
    }
    return (pct * 10000).roundToDouble() / 10000;
  }

  /// Centralized calculation: derives Discount % from [actualPrice] and
  /// [discountPrice]: `((Actual Price - Discount Price) / Actual Price) × 100`.
  static double discountPercentFromPrice({
    required double actualPrice,
    required double discountPrice,
  }) {
    if (actualPrice <= 0) return 0;
    return normalizeTierPercent(
      ((actualPrice - discountPrice) / actualPrice) * 100.0,
    );
  }

  /// Centralized calculation: derives Discount Price from [actualPrice] and
  /// [discountPercent]: `Actual Price × (1 - Discount % / 100)`.
  static double discountPriceFromPercent({
    required double actualPrice,
    required double discountPercent,
  }) {
    if (actualPrice <= 0) return 0;
    return roundMoney(actualPrice * (1 - discountPercent / 100.0));
  }

  /// Exact percentage discount in [0, 100), or 0 when there is no discount.
  static double exactDiscountPercent({
    required double originalPrice,
    required double sellingPrice,
  }) {
    if (originalPrice <= 0 || sellingPrice <= 0) return 0;
    if (sellingPrice >= originalPrice) return 0;
    return ((originalPrice - sellingPrice) / originalPrice) * 100.0;
  }

  /// Validates all [tiers] sorted by ascending `minQty`, including the base
  /// one-unit discount reference (`baseOriginalPrice` vs `baseSellingPrice`).
  ///
  /// Higher purchase quantities must always have an equal or greater discount
  /// percentage than every lower-quantity tier and the base 1-unit discount.
  static DiscountTierValidationResult validateDiscountTiers({
    required double baseOriginalPrice,
    required double baseSellingPrice,
    required List<ProductDiscountTier> tiers,
    List<double?>? enteredDiscountPrices,
  }) {
    if (tiers.isEmpty) return const DiscountTierValidationResult.valid();

    final errors = <int, String>{};
    String? generalError;
    final basePercent = exactDiscountPercent(
      originalPrice: baseOriginalPrice,
      sellingPrice: baseSellingPrice,
    );

    final effectiveBaseSelling =
        (baseOriginalPrice > 0 &&
            baseSellingPrice > 0 &&
            baseSellingPrice < baseOriginalPrice)
        ? baseSellingPrice
        : baseOriginalPrice;

    final indexed = [
      for (var i = 0; i < tiers.length; i++)
        (
          index: i,
          tier: tiers[i],
          enteredPrice:
              enteredDiscountPrices != null && i < enteredDiscountPrices.length
              ? enteredDiscountPrices[i]
              : null,
        ),
    ];

    final resolvedPrices = List<double>.filled(tiers.length, 0.0);
    final resolvedPercents = List<double>.filled(tiers.length, 0.0);

    // 1. Validate intrinsic monetary & quantity bounds first.
    for (final entry in indexed) {
      final tier = entry.tier;
      final actualPrice = (baseOriginalPrice > 0 && tier.minQty > 0)
          ? roundMoney(baseOriginalPrice * tier.minQty)
          : 0.0;
      final actualDiscountedPrice =
          (effectiveBaseSelling > 0 && tier.minQty > 0)
          ? roundMoney(effectiveBaseSelling * tier.minQty)
          : 0.0;

      if (tier.minQty <= 1) {
        errors[entry.index] = 'Purchase quantity must be greater than 1 unit.';
        continue;
      }

      // Resolve monetary Discount Price: prefer explicit UI input, then saved
      // `discountPrice`, else derive from legacy `discountPercent`.
      final double price;
      if (entry.enteredPrice != null) {
        price = entry.enteredPrice!;
      } else if (tier.discountPrice > 0) {
        price = roundMoney(tier.discountPrice);
      } else if (actualPrice > 0 && tier.discountPercent > 0) {
        price = roundMoney(
          actualPrice * (1 - tier.discountPercent.clamp(0.0, 99.99) / 100.0),
        );
      } else {
        price = tier.discountPrice;
      }

      if (price <= 0) {
        errors[entry.index] = 'Discount price must be greater than 0.';
        continue;
      }

      if (actualDiscountedPrice > 0 && price > actualDiscountedPrice + 1e-6) {
        errors[entry.index] =
            'Discount price cannot exceed Actual Discounted Price.';
        continue;
      }

      if (actualPrice > 0 && price > actualPrice + 1e-6) {
        errors[entry.index] = 'Discount price cannot exceed Actual Price.';
        continue;
      }

      resolvedPrices[entry.index] = price;
      resolvedPercents[entry.index] = actualPrice > 0
          ? ((actualPrice - price) / actualPrice) * 100.0
          : tier.discountPercent;
    }

    // 2. Sort all tiers by quantity ascending and validate monotonically
    // non-decreasing discount percentages starting from the 1-unit base.
    final sorted = [...indexed]
      ..sort((a, b) {
        final cmp = a.tier.minQty.compareTo(b.tier.minQty);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });

    final seenQuantities = <int>{};
    var runningMaxPercent = basePercent;

    for (final entry in sorted) {
      final tier = entry.tier;
      if (tier.minQty <= 1) continue;

      if (!seenQuantities.add(tier.minQty)) {
        errors.putIfAbsent(
          entry.index,
          () =>
              'Duplicate purchase quantity (${tier.minQty}). Use unique quantities.',
        );
        continue;
      }

      if (errors.containsKey(entry.index)) continue;

      final pct = resolvedPercents[entry.index];
      if (pct + 1e-4 < runningMaxPercent) {
        errors.putIfAbsent(entry.index, () => ascendingDiscountTierError);
        generalError ??= ascendingDiscountTierError;
      } else if (pct > runningMaxPercent) {
        runningMaxPercent = pct;
      }
    }

    if (errors.isEmpty && generalError == null) {
      return const DiscountTierValidationResult.valid();
    }
    return DiscountTierValidationResult(
      tierErrors: errors,
      generalError: generalError ?? errors.values.first,
    );
  }

  /// Highest applicable quantity discount tier for [qty], or `null` when none
  /// match (e.g. `qty` below the first tier or variant has a custom price).
  static ProductDiscountTier? applicableTier(
    Product product,
    int qty, [
    ProductVariant? variant,
  ]) {
    if (variant != null && variant.priceOverride > 0) return null;
    if (qty <= 1 || product.discountTiers.isEmpty || product.amount <= 0) {
      return null;
    }
    final validTiers = product.discountTiers.where((t) {
      if (t.minQty <= 1 || t.minQty > qty) return false;
      if (t.discountPrice > 0) {
        return t.discountPrice <= t.actualPriceFor(product.amount) + 1e-6;
      }
      return t.discountPercent >= 0 && t.discountPercent < 100;
    }).toList()..sort((a, b) => a.minQty.compareTo(b.minQty));
    if (validTiers.isEmpty) return null;
    return validTiers.last;
  }

  /// Effective selling price per individual unit at purchase quantity [qty].
  static double effectiveUnitPriceForQty(
    Product product,
    int qty, [
    ProductVariant? variant,
  ]) {
    final tier = applicableTier(product, qty, variant);
    if (tier == null) return unitPrice(product, variant);
    final mrp = unitMrp(product, variant);
    if (mrp <= 0) return unitPrice(product, variant);
    final discountedUnit = tier.discountedUnitPriceFor(mrp);
    final baseUnit = unitPrice(product, variant);
    if (discountedUnit <= 0) return baseUnit;
    // Never return a higher unit price than the base 1-unit selling price.
    if (baseUnit > 0 && discountedUnit > baseUnit + 0.01) {
      return baseUnit;
    }
    return discountedUnit;
  }

  /// Total selling price for purchasing [qty] units of [product], applying the
  /// matching quantity discount tier when configured.
  static double totalForProductQuantity(
    Product product,
    int qty, [
    ProductVariant? variant,
  ]) {
    if (qty <= 0) return 0;
    final tier = applicableTier(product, qty, variant);
    if (tier == null) {
      return totalForQuantity(unitPrice: unitPrice(product, variant), qty: qty);
    }
    final mrp = unitMrp(product, variant);
    if (mrp <= 0) {
      return totalForQuantity(unitPrice: unitPrice(product, variant), qty: qty);
    }
    final double tierTotal;
    if (tier.discountPrice > 0) {
      tierTotal = roundMoney((tier.discountPrice / tier.minQty) * qty);
    } else {
      tierTotal = roundMoney(
        mrp * qty * (1 - tier.discountPercent.clamp(0.0, 99.99) / 100.0),
      );
    }
    final baseTotal = totalForQuantity(
      unitPrice: unitPrice(product, variant),
      qty: qty,
    );
    if (baseTotal > 0 && tierTotal > baseTotal + 0.01) {
      return baseTotal;
    }
    return tierTotal;
  }

  /// Effective integer discount badge % for purchasing [qty] units.
  static int discountPercentForQty(
    Product product,
    int qty, [
    ProductVariant? variant,
  ]) {
    final mrp = unitMrp(product, variant);
    final baseUnit = unitPrice(product, variant);
    final basePct = discountPercent(originalPrice: mrp, sellingPrice: baseUnit);
    final tier = applicableTier(product, qty, variant);
    if (tier != null) {
      final tierPct = tier.resolvedDiscountPercentFor(mrp).round().clamp(0, 99);
      return tierPct < basePct ? basePct : tierPct;
    }
    return basePct;
  }

  /// Effective selling price of ONE unit (or variant selection).
  static double unitPrice(Product product, [ProductVariant? variant]) =>
      product.priceOf(variant);

  /// Effective regular MRP of ONE unit (or variant selection).
  static double unitMrp(Product product, [ProductVariant? variant]) =>
      product.mrpOf(variant);

  /// Exact total product price for purchasing [qty] units at [unitPrice]:
  /// `qty * unitPrice`, rounded cleanly to 2 decimals.
  static double totalForQuantity({
    required double unitPrice,
    required int qty,
  }) {
    if (unitPrice <= 0 || qty <= 0) return 0;
    return roundMoney(unitPrice * qty);
  }

  /// Percentage discount between [originalPrice] and [sellingPrice], rounded
  /// to the nearest integer percent (`0`–`99`).
  static int discountPercent({
    required double originalPrice,
    required double sellingPrice,
  }) {
    if (originalPrice <= 0 || sellingPrice <= 0) return 0;
    if (sellingPrice >= originalPrice) return 0;
    return (((originalPrice - sellingPrice) / originalPrice) * 100)
        .round()
        .clamp(0, 99);
  }

  /// Effective minimum purchase quantity (at least 1).
  static int effectiveMinQty({required int minQty}) => minQty > 0 ? minQty : 1;

  /// Maximum valid purchasable quantity given optional tracked stock.
  /// Returns `0` when [trackedStock] is insufficient for [minQty].
  static int maxPurchasableQty({
    required int? trackedStock,
    required int minQty,
    int cap = 99,
  }) {
    final safeMin = effectiveMinQty(minQty: minQty);
    final effectiveCap = cap >= safeMin ? cap : safeMin;
    if (trackedStock == null) return effectiveCap;
    if (trackedStock < safeMin) return 0;
    return trackedStock.clamp(0, effectiveCap);
  }

  /// Validates that [qty] is positive, meets [minQty], and does not exceed
  /// [maxStock] when stock is tracked.
  static bool isValidPurchaseQty({
    required int qty,
    required int minQty,
    int? maxStock,
  }) {
    final safeMin = effectiveMinQty(minQty: minQty);
    if (qty <= 0 || qty < safeMin) return false;
    if (maxStock != null && qty > maxStock) return false;
    return true;
  }

  /// Human-readable unit label for a product / variant selection.
  ///
  /// - Legacy measured variants/products (`500 g`, `1 kg`, `250 ml`) keep their
  ///   formatted measurement for backward compatibility.
  /// - Count products (`Unit`, `Pieces`, `Box`, `Pack`, `Bottle`) normalize
  ///   any legacy `unit > 1` to the capitalized unit type (`Pieces`, `Unit`,
  ///   etc.) because pricing and quantities represent individual units (`1`).
  static String displayUnitLabel(Product product, [ProductVariant? variant]) {
    if (variant != null &&
        variant.unitValue > 0 &&
        CartUnit.isMeasured(variant.unitType)) {
      return CartUnit.format(variant.unitValue, variant.unitType);
    }
    if (variant != null && variant.label.isNotEmpty) {
      return variant.label;
    }
    final uType = variant != null && variant.unitType.isNotEmpty
        ? variant.unitType
        : product.unitType;
    if (product.isMeasuredProduct && product.unit > 0) {
      return CartUnit.format(product.unit, uType);
    }
    return CartUnit.formatUnitType(uType);
  }
}
