import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';

/// Formats an amount in Indian Rupees using the Indian numbering system
/// (e.g. `100000` -> `₹1,00,000`).
String formatInr(num amount, {String symbol = '₹'}) {
  final formatter = NumberFormat('#,##,##0.##', 'en_IN');
  return '$symbol${formatter.format(amount)}';
}

/// Safely normalizes dynamic Firebase RTDB values into ordered maps/lists.
class RtdbValueParser {
  RtdbValueParser._();

  static num? toNum(Object? value) {
    if (value == null) return null;
    if (value is num) return value;
    if (value is String) {
      final cleaned = value.trim().replaceAll(',', '');
      if (cleaned.isEmpty) return null;
      return num.tryParse(cleaned);
    }
    return null;
  }

  static int? toInt(Object? value) => toNum(value)?.round();

  static bool toBool(Object? value, {bool fallback = false}) {
    if (value is bool) return value;
    if (value is String) {
      final lower = value.trim().toLowerCase();
      if (lower == 'true') return true;
      if (lower == 'false') return false;
    }
    if (value is num) return value != 0;
    return fallback;
  }

  static String toStr(Object? value, {String fallback = ''}) {
    if (value == null) return fallback;
    final s = value.toString().trim();
    return s.isEmpty ? fallback : s;
  }

  static Map<String, Object?> toStringKeyMap(Object? value) {
    if (value is! Map) return const {};
    final out = <String, Object?>{};
    value.forEach((k, v) {
      if (k != null) out[k.toString()] = v;
    });
    return out;
  }

  /// Preserves RTDB list order, or sorts numeric map keys (`"0"`, `"1"`, ...)
  /// in ascending numeric order when RTDB serializes sparse arrays as maps.
  static List<Object?> toOrderedList(Object? value) {
    if (value == null) return const [];
    if (value is List) {
      return [for (final item in value) ?item];
    }
    if (value is Map) {
      final entries = value.entries.toList();
      final allNumeric = entries.every(
        (e) => int.tryParse(e.key.toString()) != null,
      );
      if (allNumeric) {
        entries.sort(
          (a, b) =>
              int.parse(a.key.toString())
                  .compareTo(int.parse(b.key.toString())),
        );
      }
      return [for (final e in entries) ?e.value];
    }
    return const [];
  }
}

/// One monthly-sales tier inside `subscriptionPlans/orderBased`.
class OrderSubscriptionSlab extends Equatable {
  const OrderSubscriptionSlab({
    required this.id,
    required this.minSales,
    this.maxSales,
    required this.salesLabel,
    required this.monthlyFee,
  });

  final String id;
  final num minSales;
  final num? maxSales;
  final String salesLabel;
  final num monthlyFee;

  factory OrderSubscriptionSlab.fromDynamic(
    Object? raw, {
    int index = 0,
    String currencySymbol = '₹',
  }) {
    final map = RtdbValueParser.toStringKeyMap(raw);
    final minSales = RtdbValueParser.toNum(map['minSales'] ?? map['min']) ?? 0;
    final maxSales = RtdbValueParser.toNum(map['maxSales'] ?? map['max']);
    final monthlyFee =
        RtdbValueParser.toNum(
          map['monthlyFee'] ?? map['fee'] ?? map['price'],
        ) ??
        0;
    final explicitLabel = RtdbValueParser.toStr(
      map['salesLabel'] ?? map['label'] ?? map['range'],
    );
    final label = explicitLabel.isNotEmpty
        ? explicitLabel
        : (maxSales == null
              ? '${formatInr(minSales, symbol: currencySymbol)}+'
              : '${formatInr(minSales, symbol: currencySymbol)} – ${formatInr(maxSales, symbol: currencySymbol)}');

    return OrderSubscriptionSlab(
      id: RtdbValueParser.toStr(map['id'], fallback: 'order_${index + 1}'),
      minSales: minSales,
      maxSales: maxSales,
      salesLabel: label,
      monthlyFee: monthlyFee,
    );
  }

  @override
  List<Object?> get props => [id, minSales, maxSales, salesLabel, monthlyFee];
}

/// Full configuration loaded from `subscriptionPlans/orderBased`.
class OrderSubscriptionPlanConfig extends Equatable {
  const OrderSubscriptionPlanConfig({
    required this.title,
    required this.currency,
    required this.billingCycle,
    required this.isActive,
    required this.plans,
  });

  const OrderSubscriptionPlanConfig.empty()
    : title = 'Order Subscription Plan',
      currency = 'INR',
      billingCycle = 'monthly',
      isActive = false,
      plans = const [];

  final String title;
  final String currency;
  final String billingCycle;
  final bool isActive;
  final List<OrderSubscriptionSlab> plans;

  String get currencySymbol => currency.toUpperCase() == 'INR' ? '₹' : currency;

  factory OrderSubscriptionPlanConfig.fromDynamic(Object? raw) {
    if (raw == null) return const OrderSubscriptionPlanConfig.empty();
    final map = RtdbValueParser.toStringKeyMap(raw);
    if (map.isEmpty) return const OrderSubscriptionPlanConfig.empty();

    final currency = RtdbValueParser.toStr(map['currency'], fallback: 'INR');
    final symbol = currency.toUpperCase() == 'INR' ? '₹' : currency;
    final rawPlans = RtdbValueParser.toOrderedList(
      map['plans'] ?? map['slabs'],
    );
    final parsed = <OrderSubscriptionSlab>[];
    for (var i = 0; i < rawPlans.length; i++) {
      parsed.add(
        OrderSubscriptionSlab.fromDynamic(
          rawPlans[i],
          index: i,
          currencySymbol: symbol,
        ),
      );
    }

    return OrderSubscriptionPlanConfig(
      title: RtdbValueParser.toStr(
        map['title'],
        fallback: 'Order Subscription Plan',
      ),
      currency: currency,
      billingCycle: RtdbValueParser.toStr(
        map['billingCycle'],
        fallback: 'monthly',
      ),
      isActive: RtdbValueParser.toBool(map['isActive'], fallback: true),
      plans: List.unmodifiable(parsed),
    );
  }

  @override
  List<Object?> get props => [title, currency, billingCycle, isActive, plans];
}

/// One product-count or category-count slab inside `productCategoryBased`.
class CountSubscriptionSlab extends Equatable {
  const CountSubscriptionSlab({
    required this.id,
    required this.minCount,
    this.maxCount,
    required this.label,
    required this.monthlyFee,
    this.description = '',
  });

  final String id;
  final int minCount;
  final int? maxCount;
  final String label;
  final num monthlyFee;
  final String description;

  bool matches(int count) {
    if (count < minCount) return false;
    if (maxCount != null && count > maxCount!) return false;
    return true;
  }

  String get rangeLabel =>
      maxCount == null ? '$minCount+' : '$minCount – $maxCount';

  factory CountSubscriptionSlab.fromDynamic(
    Object? raw, {
    required String defaultIdPrefix,
    int index = 0,
  }) {
    final map = RtdbValueParser.toStringKeyMap(raw);
    final minCount =
        RtdbValueParser.toInt(
          map['minProducts'] ??
              map['minCategories'] ??
              map['minCount'] ??
              map['min'],
        ) ??
        0;
    final maxCount = RtdbValueParser.toInt(
      map['maxProducts'] ??
          map['maxCategories'] ??
          map['maxCount'] ??
          map['max'],
    );
    final monthlyFee =
        RtdbValueParser.toNum(
          map['monthlyFee'] ?? map['fee'] ?? map['price'] ?? map['amount'],
        ) ??
        0;
    final explicitLabel = RtdbValueParser.toStr(
      map['label'] ?? map['name'] ?? map['title'] ?? map['planName'],
    );
    final range = maxCount == null ? '$minCount+' : '$minCount – $maxCount';

    return CountSubscriptionSlab(
      id: RtdbValueParser.toStr(
        map['id'],
        fallback: '${defaultIdPrefix}_${index + 1}',
      ),
      minCount: minCount,
      maxCount: maxCount,
      label: explicitLabel.isNotEmpty ? explicitLabel : range,
      monthlyFee: monthlyFee,
      description: RtdbValueParser.toStr(map['description']),
    );
  }

  @override
  List<Object?> get props => [
    id,
    minCount,
    maxCount,
    label,
    monthlyFee,
    description,
  ];
}

/// Unified tier pairing a product-count slab and category-count slab (e.g. Basic, Silver, Golden).
class CombinedSubscriptionTier extends Equatable {
  const CombinedSubscriptionTier({
    required this.label,
    this.productSlab,
    this.categorySlab,
    required this.monthlyFee,
  });

  final String label;
  final CountSubscriptionSlab? productSlab;
  final CountSubscriptionSlab? categorySlab;
  final num monthlyFee;

  String get productRangeLabel => productSlab?.rangeLabel ?? '—';
  String get categoryRangeLabel {
    final c = categorySlab;
    if (c == null) return '—';
    if (c.maxCount != null && c.minCount == c.maxCount) {
      return '${c.minCount}';
    }
    return c.rangeLabel;
  }

  @override
  List<Object?> get props => [label, productSlab, categorySlab, monthlyFee];
}

/// Full configuration loaded from `subscriptionPlans/productCategoryBased`.
class ProductCategorySubscriptionConfig extends Equatable {
  const ProductCategorySubscriptionConfig({
    required this.title,
    required this.currency,
    required this.billingCycle,
    this.pricingMode = 'sum',
    required this.isActive,
    required this.productPlans,
    required this.categoryPlans,
  });

  const ProductCategorySubscriptionConfig.empty()
    : title = 'Product & Category Subscription Plan',
      currency = 'INR',
      billingCycle = 'monthly',
      pricingMode = 'sum',
      isActive = false,
      productPlans = const [],
      categoryPlans = const [];

  final String title;
  final String currency;
  final String billingCycle;
  final String pricingMode;
  final bool isActive;
  final List<CountSubscriptionSlab> productPlans;
  final List<CountSubscriptionSlab> categoryPlans;

  String get currencySymbol => currency.toUpperCase() == 'INR' ? '₹' : currency;

  /// Combines [productPlans] and [categoryPlans] into unified plan tiers
  /// (e.g. Basic Plan, Silver Plan, Golden Plan).
  List<CombinedSubscriptionTier> get combinedTiers {
    final len = productPlans.length > categoryPlans.length
        ? productPlans.length
        : categoryPlans.length;
    if (len == 0) return const [];

    final remainingCats = List<CountSubscriptionSlab>.from(categoryPlans);
    final tiers = <CombinedSubscriptionTier>[];

    for (var i = 0; i < productPlans.length; i++) {
      final p = productPlans[i];
      CountSubscriptionSlab? matchedCat;
      final normP = p.label.trim().toLowerCase();
      final byNameIdx = remainingCats.indexWhere(
        (c) => c.label.trim().toLowerCase() == normP,
      );
      if (byNameIdx != -1) {
        matchedCat = remainingCats.removeAt(byNameIdx);
      } else if (i < categoryPlans.length &&
          remainingCats.contains(categoryPlans[i])) {
        matchedCat = categoryPlans[i];
        remainingCats.remove(matchedCat);
      }

      final pFee = p.monthlyFee;
      final cFee = matchedCat?.monthlyFee ?? 0;
      final mode = pricingMode.toLowerCase();
      final fee = (mode == 'highest' || mode == 'max')
          ? (pFee >= cFee ? pFee : cFee)
          : (matchedCat != null && pFee == cFee ? pFee : pFee + cFee);

      tiers.add(
        CombinedSubscriptionTier(
          label: p.label,
          productSlab: p,
          categorySlab: matchedCat,
          monthlyFee: fee,
        ),
      );
    }

    for (final c in remainingCats) {
      tiers.add(
        CombinedSubscriptionTier(
          label: c.label,
          productSlab: null,
          categorySlab: c,
          monthlyFee: c.monthlyFee,
        ),
      );
    }

    return List.unmodifiable(tiers);
  }

  CountSubscriptionSlab? matchProductSlab(int totalProducts) {
    for (final slab in productPlans) {
      if (slab.matches(totalProducts)) return slab;
    }
    return null;
  }

  CountSubscriptionSlab? matchCategorySlab(int totalCategories) {
    for (final slab in categoryPlans) {
      if (slab.matches(totalCategories)) return slab;
    }
    return null;
  }

  num? applicableTotalFee({
    required int totalProducts,
    required int totalCategories,
  }) {
    final prod = matchProductSlab(totalProducts);
    final cat = matchCategorySlab(totalCategories);
    if (prod == null && cat == null) return null;
    final prodFee = prod?.monthlyFee ?? 0;
    final catFee = cat?.monthlyFee ?? 0;
    final mode = pricingMode.toLowerCase();
    if (mode == 'highest' || mode == 'max') {
      return prodFee >= catFee ? prodFee : catFee;
    }
    return prodFee + catFee;
  }

  factory ProductCategorySubscriptionConfig.fromDynamic(Object? raw) {
    if (raw == null) return const ProductCategorySubscriptionConfig.empty();
    final map = RtdbValueParser.toStringKeyMap(raw);
    if (map.isEmpty) return const ProductCategorySubscriptionConfig.empty();

    final rawProducts = RtdbValueParser.toOrderedList(
      map['productPlans'] ?? map['productSlabs'],
    );
    final rawCategories = RtdbValueParser.toOrderedList(
      map['categoryPlans'] ?? map['categorySlabs'],
    );

    return ProductCategorySubscriptionConfig(
      title: RtdbValueParser.toStr(
        map['title'],
        fallback: 'Product & Category Subscription Plan',
      ),
      currency: RtdbValueParser.toStr(map['currency'], fallback: 'INR'),
      billingCycle: RtdbValueParser.toStr(
        map['billingCycle'],
        fallback: 'monthly',
      ),
      pricingMode: RtdbValueParser.toStr(map['pricingMode'], fallback: 'sum'),
      isActive: RtdbValueParser.toBool(map['isActive'], fallback: true),
      productPlans: List.unmodifiable([
        for (var i = 0; i < rawProducts.length; i++)
          CountSubscriptionSlab.fromDynamic(
            rawProducts[i],
            defaultIdPrefix: 'product',
            index: i,
          ),
      ]),
      categoryPlans: List.unmodifiable([
        for (var i = 0; i < rawCategories.length; i++)
          CountSubscriptionSlab.fromDynamic(
            rawCategories[i],
            defaultIdPrefix: 'category',
            index: i,
          ),
      ]),
    );
  }

  @override
  List<Object?> get props => [
    title,
    currency,
    billingCycle,
    pricingMode,
    isActive,
    productPlans,
    categoryPlans,
  ];
}

/// One popular search entry loaded in read-only order from Firebase RTDB.
class PopularSearchKeyword extends Equatable {
  const PopularSearchKeyword({
    required this.keyword,
    required this.order,
    this.category = '',
    this.searchCount,
    this.isActive = true,
  });

  final String keyword;
  final int order;
  final String category;
  final int? searchCount;
  final bool isActive;

  static List<PopularSearchKeyword> listFromDynamic(Object? raw) {
    if (raw == null) return const [];
    Object? target = raw;
    if (raw is Map && raw['keywords'] != null) {
      target = raw['keywords'];
    }
    final items = RtdbValueParser.toOrderedList(target);
    final result = <PopularSearchKeyword>[];
    for (var i = 0; i < items.length; i++) {
      final entry = items[i];
      if (entry is String) {
        final trimmed = entry.trim();
        if (trimmed.isNotEmpty) {
          result.add(PopularSearchKeyword(keyword: trimmed, order: i + 1));
        }
      } else if (entry is Map) {
        final map = RtdbValueParser.toStringKeyMap(entry);
        final kw = RtdbValueParser.toStr(
          map['keyword'] ?? map['term'] ?? map['query'] ?? map['name'],
        );
        if (kw.isNotEmpty) {
          result.add(
            PopularSearchKeyword(
              keyword: kw,
              order:
                  RtdbValueParser.toInt(map['order'] ?? map['priority']) ??
                  (i + 1),
              category: RtdbValueParser.toStr(map['category']),
              searchCount: RtdbValueParser.toInt(
                map['count'] ?? map['searchCount'] ?? map['hits'],
              ),
              isActive: RtdbValueParser.toBool(
                map['isActive'] ?? map['active'],
                fallback: true,
              ),
            ),
          );
        }
      }
    }
    return List.unmodifiable(result);
  }

  @override
  List<Object?> get props => [keyword, order, category, searchCount, isActive];
}
