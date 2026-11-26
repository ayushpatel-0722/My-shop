import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/models/cart_item.dart';
import '../../../core/models/company.dart';
import '../../../core/models/product.dart';
import '../../../core/models/product_addon.dart';
import '../../../core/services/cart_storage.dart';

class CartState {
  final List<CartItem> items;
  final bool isLoading;

  const CartState({this.items = const [], this.isLoading = false});

  int get totalItems => items.fold(0, (sum, e) => sum + e.qty);
  double get totalAmount => items.fold(0.0, (sum, e) => sum + e.lineTotal);

  /// Items grouped by company (Section 3 / multi-company cart).
  Map<String, List<CartItem>> get byCompany {
    final map = <String, List<CartItem>>{};
    for (final item in items) {
      map.putIfAbsent(item.companyId, () => []).add(item);
    }
    return map;
  }

  CartState copyWith({List<CartItem>? items, bool? isLoading}) => CartState(
    items: items ?? this.items,
    isLoading: isLoading ?? this.isLoading,
  );
}

/// Cart state backed by local database (SharedPreferences via [CartStorage]).
///
/// The same product + variant merges into one row (quantity increases), while
/// two variants of one product are two rows. Quantities are always capped by
/// the variant's stock snapshot.
class CartCubit extends Cubit<CartState> {
  final CartStorage _storage;

  CartCubit([CartStorage? storage])
    : _storage = storage ?? CartStorage(),
      super(const CartState()) {
    loadFromStorage();
  }

  /// Restores cart lines saved in local persistent storage.
  Future<void> loadFromStorage() async {
    try {
      final saved = await _storage.loadCart();
      if (saved.isNotEmpty && state.items.isEmpty) {
        emit(state.copyWith(items: saved));
      }
    } catch (_) {}
  }

  void _persist(List<CartItem> items) {
    _storage.saveCart(items);
  }

  void add(
    Product product, {
    ProductVariant? variant,
    String? companyId,
    String? companyName,
    int qty = 1,
    Company? company,
    List<AddOnSnapshot> addOns = const [],
  }) {
    final items = [...state.items];
    final resolvedCompanyId = companyId ?? company?.id ?? product.companyId;
    final resolvedCompanyName = companyName ?? company?.name ?? '';

    final line = CartItem.fromSelection(
      companyId: resolvedCompanyId,
      companyName: resolvedCompanyName,
      product: product,
      selectedVariant: variant,
      qty: qty,
      addOns: addOns,
    );

    // Prevent adding to cart if item is out of stock (available stock < minimum quantity).
    if (!line.isInStock) {
      return;
    }

    final i = items.indexWhere(
      (e) => e.cartKey == line.cartKey && e.companyId == resolvedCompanyId,
    );
    if (i != -1) {
      // Same product + same variant: grow the quantity instead of duplicating.
      final existing = items[i];
      final maxQty = existing.maxQty;
      final next = existing.qty + qty;
      items[i] = existing.copyWith(qty: next > maxQty ? maxQty : next);
    } else {
      final maxQty = line.maxQty;
      items.add(line.copyWith(qty: qty > maxQty ? maxQty : qty));
    }
    _persist(items);
    emit(state.copyWith(items: items));
  }

  /// True when [cartKey] is not already a row of the cart.
  bool contains(String cartKey) => state.items.any((e) => e.cartKey == cartKey);

  CartItem? byKey(String cartKey) {
    for (final e in state.items) {
      if (e.cartKey == cartKey) return e;
    }
    return null;
  }

  /// +1 (clamped to the variant's stock).
  void incrementByCartKey(String cartKey) {
    final items = state.items
        .map(
          (e) => e.cartKey == cartKey && e.qty < e.maxQty
              ? e.copyWith(qty: e.qty + 1)
              : e,
        )
        .toList();
    _persist(items);
    emit(state.copyWith(items: items));
  }

  /// −1 (no-op at minimum quantity — removing is an explicit action).
  void decrementByCartKey(String cartKey) {
    final items = state.items
        .map(
          (e) => e.cartKey == cartKey && e.qty > e.minQty
              ? e.copyWith(qty: e.qty - 1)
              : e,
        )
        .toList();
    _persist(items);
    emit(state.copyWith(items: items));
  }

  /// Manually updates line quantity clamped between minQty and maxQty.
  void updateQuantityByCartKey(String cartKey, int quantity) {
    final items = state.items.map((e) {
      if (e.cartKey == cartKey) {
        final minQ = e.minQty;
        final maxQ = e.maxQty;
        var valid = quantity < minQ ? minQ : quantity;
        if (valid > maxQ) valid = maxQ;
        return e.copyWith(qty: valid);
      }
      return e;
    }).toList();
    _persist(items);
    emit(state.copyWith(items: items));
  }

  void removeByCartKey(String cartKey) {
    final remaining = state.items.where((e) => e.cartKey != cartKey).toList();
    _persist(remaining);
    emit(state.copyWith(items: remaining));
  }

  /// Replaces the line keyed [oldKey] with [updated] — used by the checkout
  /// price/stock re-validation to sync the cart with the latest catalogue.
  ///
  /// [oldKey] is the key the line had before the change; it differs from
  /// `updated.cartKey` when add-ons were dropped. If that makes the line
  /// identical to another one, the two are merged (quantity capped by stock).
  void replaceItem(String oldKey, CartItem updated) {
    final items = [...state.items];
    final i = items.indexWhere((e) => e.cartKey == oldKey);
    if (i == -1) return;
    final twin = items.indexWhere(
      (e) =>
          e.cartKey == updated.cartKey &&
          e.companyId == updated.companyId &&
          !identical(e, items[i]),
    );
    if (twin != -1) {
      final merged = items[twin].qty + updated.qty;
      items[twin] = items[twin].copyWith(
        qty: merged > updated.maxQty ? updated.maxQty : merged,
        variant: updated.variant,
        addOns: updated.addOns,
      );
      items.removeAt(i);
    } else {
      items[i] = updated;
    }
    _persist(items);
    emit(state.copyWith(items: items));
  }

  void increment(
    String companyId,
    String productId, {
    String variantSku = '',
    String variantTitle = '',
  }) {
    final key = _resolveKey(companyId, productId, variantSku, variantTitle);
    if (key != null) incrementByCartKey(key);
  }

  void decrement(
    String companyId,
    String productId, {
    String variantSku = '',
    String variantTitle = '',
  }) {
    final key = _resolveKey(companyId, productId, variantSku, variantTitle);
    if (key != null) decrementByCartKey(key);
  }

  void remove(
    String companyId,
    String productId, {
    String variantSku = '',
    String variantTitle = '',
  }) {
    final key = _resolveKey(companyId, productId, variantSku, variantTitle);
    if (key != null) {
      removeByCartKey(key);
    } else {
      // Fallback: remove every row of that product in the company.
      final remaining = state.items
          .where(
            (e) => !(e.companyId == companyId && e.product.id == productId),
          )
          .toList();
      _persist(remaining);
      emit(state.copyWith(items: remaining));
    }
  }

  String? _resolveKey(
    String companyId,
    String productId,
    String variantSku,
    String variantTitle,
  ) {
    for (final e in state.items) {
      if (e.companyId != companyId || e.product.id != productId) continue;
      if (variantSku.isEmpty && variantTitle.isEmpty) return e.cartKey;
      final id = e.variant?.variantId ?? '';
      final label = e.variant?.label ?? '';
      if ((variantSku.isEmpty || id == variantSku) &&
          (variantTitle.isEmpty || label == variantTitle)) {
        return e.cartKey;
      }
    }
    return null;
  }

  void clear() {
    _storage.clearCart();
    emit(const CartState());
  }
}
