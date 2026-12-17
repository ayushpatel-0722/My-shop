import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/models/cart_item.dart';
import '../../../core/models/company.dart';
import '../../../core/models/product.dart';
import '../../../core/models/product_addon.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/cart_storage.dart';
import '../../../core/services/service_locator.dart';

class CartState {
  /// The lines that can be bought now. Lines of a shop that is closed (or
  /// whose plan has expired), or of a product that is not for sale, are kept
  /// in the saved cart but are not here: see [heldCount].
  final List<CartItem> items;
  final bool isLoading;

  /// How many saved lines are held back for now (shop closed, product not
  /// for sale). They come back by themselves when they can be bought again.
  final int heldCount;

  const CartState({
    this.items = const [],
    this.isLoading = false,
    this.heldCount = 0,
  });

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

  CartState copyWith({
    List<CartItem>? items,
    bool? isLoading,
    int? heldCount,
  }) => CartState(
    items: items ?? this.items,
    isLoading: isLoading ?? this.isLoading,
    heldCount: heldCount ?? this.heldCount,
  );
}

/// Cart state backed by local database (SharedPreferences via [CartStorage]).
///
/// The same product + variant merges into one row (quantity increases), while
/// two variants of one product are two rows. Quantities are always capped by
/// the variant's stock snapshot.
class CartCubit extends Cubit<CartState> {
  final CartStorage _storage;

  /// Every saved line, including the ones held back. The saved cart is this
  /// list: a shop closing never deletes anything from it.
  List<CartItem> _all = const [];

  /// Shops that cannot be bought from now (closed, or plan expired).
  Set<String> _heldShops = {};

  /// Lines of a product that is not for sale now (`companyId|cartKey`).
  Set<String> _heldProducts = {};

  StreamSubscription<List<Company>>? _shopsSub;
  bool _checking = false;
  List<Company>? _pendingShops;

  CartCubit([CartStorage? storage])
    : _storage = storage ?? CartStorage(),
      super(const CartState()) {
    loadFromStorage();
    ensureShopSync();
  }

  @override
  Future<void> close() {
    _shopsSub?.cancel();
    return super.close();
  }

  static String _hold(CartItem e) => '${e.companyId}|${e.cartKey}';

  /// Publishes what can be bought now out of everything saved.
  void _publish() {
    if (isClosed) return;
    final visible = [
      for (final e in _all)
        if (!_heldShops.contains(e.companyId) &&
            !_heldProducts.contains(_hold(e)))
          e,
    ];
    emit(
      state.copyWith(items: visible, heldCount: _all.length - visible.length),
    );
  }

  /// Saves [all] (held lines included) and publishes the buyable ones.
  void _commit(List<CartItem> all) {
    _all = all;
    _persist(all);
    _publish();
  }

  /// Restores cart lines saved in local persistent storage.
  Future<void> loadFromStorage() async {
    try {
      final saved = await _storage.loadCart();
      if (saved.isNotEmpty && _all.isEmpty && state.items.isEmpty) {
        _all = saved;
        _publish();
        // What was saved may be stale: check the shops and products now.
        unawaited(revalidate());
      }
    } catch (_) {}
  }

  void _persist(List<CartItem> items) {
    _storage.saveCart(items);
  }

  // ------------------------------------------------- Shop / product checks --

  /// Starts following the shops' publish status, so a shop closing or
  /// reopening changes the cart at once, wherever the user is in the app.
  /// Safe to call again.
  void ensureShopSync() {
    if (_shopsSub != null || isClosed) return;
    try {
      _shopsSub = repo
          .companies(includeHidden: true)
          .listen(_onShops, onError: (_) {});
    } catch (_) {
      // No repository yet: tried again the next time a screen asks.
    }
  }

  void _onShops(List<Company> shops) {
    if (_checking) {
      _pendingShops = shops; // handled as soon as the running check ends
      return;
    }
    unawaited(_apply(shops, verifyAll: false));
  }

  /// Reads the shops and products again and brings the cart in line:
  ///  * a closed shop's lines are held (kept, not shown, not buyable);
  ///  * a reopened shop's lines come back if their product still exists;
  ///  * a line whose product no longer exists is removed for good.
  /// Valid lines of other shops are never touched. Without a connection or
  /// with an unreadable shop list nothing is changed.
  Future<void> revalidate() async {
    if (_all.isEmpty) return;
    ensureShopSync();
    List<Company> shops;
    try {
      shops = await repo.companies(includeHidden: true).first;
    } catch (_) {
      return;
    }
    await _apply(shops, verifyAll: true);
  }

  Future<void> _apply(List<Company> shops, {required bool verifyAll}) async {
    if (_checking || isClosed) return;
    _checking = true;
    try {
      final byId = {for (final c in shops) c.id: c};
      final inCart = {for (final e in _all) e.companyId};
      final held = <String>{};
      final toVerify = <String>[];
      for (final id in inCart) {
        final shop = byId[id];
        if (shop == null) continue; // unknown shop: left as it is
        if (!shop.isVisibleToShoppers()) {
          held.add(id);
        } else if (verifyAll || _heldShops.contains(id)) {
          toVerify.add(id);
        }
      }
      _heldShops = held;
      _publish();
      for (final id in toVerify) {
        await _verifyProducts(id);
      }
    } finally {
      _checking = false;
      final next = _pendingShops;
      _pendingShops = null;
      if (next != null && !isClosed) unawaited(_apply(next, verifyAll: false));
    }
  }

  /// Checks the lines of [companyId] against the shop's catalogue: a product
  /// that is gone is removed from the saved cart; one that exists but is not
  /// for sale is held; the rest are shown.
  Future<void> _verifyProducts(String companyId) async {
    List<Product> catalogue;
    try {
      catalogue = await repo
          .products(companyId: companyId, includeUnpublished: true)
          .first
          .timeout(const Duration(seconds: 12));
    } catch (e) {
      debugPrint('[CartCubit] catalogue of $companyId not readable: $e');
      return; // cannot tell: nothing is removed
    }
    final byId = {for (final p in catalogue) p.id: p};
    final mine = _all.where((e) => e.companyId == companyId).toList();
    if (mine.isEmpty) return;

    final gone = <CartItem>[];
    for (final e in mine) {
      if (byId.containsKey(e.product.id)) continue;
      if (catalogue.isEmpty) {
        // An empty list could also be a failed read: ask for the product
        // itself before deleting anything.
        try {
          if (await repo.product(e.product.id) != null) continue;
        } catch (_) {
          continue;
        }
      }
      gone.add(e);
    }

    final heldProducts = {
      ..._heldProducts.where((k) => !k.startsWith('$companyId|')),
    };
    for (final e in mine) {
      final p = byId[e.product.id];
      if (p != null && !p.isPublished) heldProducts.add(_hold(e));
    }
    _heldProducts = heldProducts;

    if (gone.isEmpty) {
      _publish();
      return;
    }
    final goneKeys = {for (final e in gone) _hold(e)};
    // Removed for good: only lines whose product no longer exists.
    _commit([
      for (final e in _all)
        if (!goneKeys.contains(_hold(e))) e,
    ]);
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
    if (AuthSession.isAdmin || AuthSession.isEmployee) return;
    final items = [..._all];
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
      final next = existing.qty + line.qty;
      items[i] = existing.copyWith(qty: next > maxQty ? maxQty : next);
    } else {
      final maxQty = line.maxQty;
      items.add(line.copyWith(qty: line.qty > maxQty ? maxQty : line.qty));
    }
    _commit(items);
  }

  /// True when [cartKey] is not already a row of the cart.
  bool contains(String cartKey) => _all.any((e) => e.cartKey == cartKey);

  CartItem? byKey(String cartKey) {
    for (final e in _all) {
      if (e.cartKey == cartKey) return e;
    }
    return null;
  }

  /// +1 (clamped to the variant's stock).
  void incrementByCartKey(String cartKey) {
    if (AuthSession.isAdmin || AuthSession.isEmployee) return;
    final items = _all
        .map(
          (e) => e.cartKey == cartKey && e.qty < e.maxQty
              ? e.copyWith(qty: e.qty + 1)
              : e,
        )
        .toList();
    _commit(items);
  }

  /// −1 (no-op at minimum quantity — removing is an explicit action).
  void decrementByCartKey(String cartKey) {
    if (AuthSession.isAdmin || AuthSession.isEmployee) return;
    final items = _all
        .map(
          (e) => e.cartKey == cartKey && e.qty > e.minQty
              ? e.copyWith(qty: e.qty - 1)
              : e,
        )
        .toList();
    _commit(items);
  }

  /// Manually updates line quantity clamped between minQty and maxQty.
  void updateQuantityByCartKey(String cartKey, int quantity) {
    final items = _all.map((e) {
      if (e.cartKey == cartKey) {
        final minQ = e.minQty;
        final maxQ = e.maxQty;
        var valid = quantity < minQ ? minQ : quantity;
        if (valid > maxQ) valid = maxQ;
        return e.copyWith(qty: valid);
      }
      return e;
    }).toList();
    _commit(items);
  }

  void removeByCartKey(String cartKey) {
    final remaining = _all.where((e) => e.cartKey != cartKey).toList();
    _commit(remaining);
  }

  /// Replaces the line keyed [oldKey] with [updated] — used by the checkout
  /// price/stock re-validation to sync the cart with the latest catalogue.
  ///
  /// [oldKey] is the key the line had before the change; it differs from
  /// `updated.cartKey` when add-ons were dropped. If that makes the line
  /// identical to another one, the two are merged (quantity capped by stock).
  void replaceItem(String oldKey, CartItem updated) {
    final items = [..._all];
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
    _commit(items);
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
      final remaining = _all
          .where(
            (e) => !(e.companyId == companyId && e.product.id == productId),
          )
          .toList();
      _commit(remaining);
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

  /// Empties the whole saved cart, held lines included (sign-out, switching
  /// account or role).
  void clear() {
    _all = const [];
    _heldShops = {};
    _heldProducts = {};
    _storage.clearCart();
    emit(const CartState());
  }

  /// After an order: removes what was bought (the lines that can be bought)
  /// and keeps the lines held back for a closed shop, so they are still there
  /// when it reopens.
  void clearAvailable() {
    final keep = [
      for (final e in _all)
        if (_heldShops.contains(e.companyId) ||
            _heldProducts.contains(_hold(e)))
          e,
    ];
    if (keep.isEmpty) {
      clear();
    } else {
      _commit(keep);
    }
  }
}
