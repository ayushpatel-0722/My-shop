import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/domain/addon_rules.dart';
import '../../../core/domain/order_pricing.dart';
import '../../../core/domain/product_pricing.dart';
import '../../../core/domain/voucher_evaluator.dart';
import '../../../core/models/cart_item.dart';
import '../../../core/models/company.dart';
import '../../../core/models/customer.dart';
import '../../../core/models/order.dart';
import '../../../core/models/voucher.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/delivery_quote_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/addon_lines.dart';
import '../../../core/widgets/app_product_image.dart';
import '../../auth/auth_cubit.dart';
import '../cart/cart_cubit.dart';
import '../tracking/orders_screen.dart';
import 'widgets/address_selector.dart';
import 'widgets/customer_details_card.dart';
import 'widgets/delivery_widgets.dart';

/// Lifecycle states for a checkout submission attempt.
enum CheckoutSubmitState { idle, loading, success, error }

/// "Place Order" screen — used both for the cart checkout and for a direct
/// "Buy Now" order ([directItems]).
///
/// What it guarantees:
///  * one order document PER SHOP (shop-wise bills and delivery types);
///  * customer details are read-only snapshots from the user's profile;
///  * delivery address comes from the saved addresses (max 3) and is only
///    required when at least one shop uses Home Delivery;
///  * a shop that does not allow home delivery auto-selects Self Pickup and
///    shows a "Pickup From" card instead of an address;
///  * prices/stock are re-validated against the catalogue before the order
///    is written (price changes update the cart, short stock reduces the
///    quantity, deleted variants are excluded as "Unavailable");
///  * every order stores a variant snapshot per item.
class CheckoutScreen extends StatefulWidget {
  final List<CartItem>? directItems;
  const CheckoutScreen({super.key, this.directItems});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  /// Voucher code typed per store.
  final Map<String, TextEditingController> _voucherCtrls =
      <String, TextEditingController>{};

  /// Accepted voucher per store.
  final Map<String, Voucher?> _applied = <String, Voucher?>{};

  /// Why a code was rejected (per store), shown under the field.
  final Map<String, String> _voucherError = <String, String>{};

  /// Delivery fee per store: by road distance when the shop has set distance
  /// slabs, else the older per-pincode fee.
  final Map<String, double> _deliveryCharges = <String, double>{};

  /// Road distance (km) each fee was worked out from, per store.
  final Map<String, double> _deliveryDistances = <String, double>{};

  /// Why a store cannot deliver to the chosen address, per store.
  final Map<String, DeliveryQuoteStatus> _deliveryIssues =
      <String, DeliveryQuoteStatus>{};

  /// Stores whose delivery fee is being worked out right now.
  final Set<String> _quoting = <String>{};

  /// What each store's last quote was for (shop, address, slabs), so an
  /// unchanged address is not looked up again.
  final Map<String, String> _quoteKeys = <String, String>{};

  /// Delivery type per store.
  final Map<String, String> _deliveryTypes = <String, String>{};

  /// Shop documents, keyed by company id.
  final Map<String, Company> _companies = <String, Company>{};

  List<AddressEntry> _addresses = const [];
  String? _selectedAddressId;

  /// Cart lines that failed re-validation (deleted product/variant).
  final Set<String> _unavailable = <String>{};

  /// Local, mutable copy for direct ("Buy Now") orders.
  List<CartItem>? _directItems;

  CheckoutSubmitState _submitState = CheckoutSubmitState.idle;
  String? _submitError;
  String? _checkoutRequestKey;
  bool _loading = true;
  int _previousOrderCount = 0;

  bool get _placing => _submitState == CheckoutSubmitState.loading;

  bool get _isDirectBuy =>
      widget.directItems != null && widget.directItems!.isNotEmpty;

  AuthCubit get _auth => context.read<AuthCubit>();

  AppUserSnapshot get _profile {
    final user = _auth.currentUser ?? AuthSession.currentUser;
    return AppUserSnapshot(
      id: user?.id ?? 'guest',
      name: user?.name ?? '',
      email: user?.email ?? '',
      mobile: (user?.phone.isNotEmpty ?? false)
          ? user!.phone
          : (user?.mobileNumber ?? ''),
    );
  }

  @override
  void initState() {
    super.initState();
    if (_isDirectBuy) {
      _directItems = List<CartItem>.from(widget.directItems!);
    }
    _loadAddresses();
    _bootstrap();
  }

  @override
  void dispose() {
    for (final c in _voucherCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    // The saved cart is checked against the shops and products first.
    if (!_isDirectBuy && mounted) {
      try {
        await context.read<CartCubit>().revalidate();
      } catch (_) {}
    }
    final initialItems = _effectiveItems(
      _isDirectBuy
          ? CartState(items: widget.directItems!)
          : (mounted ? context.read<CartCubit>().state : const CartState()),
    );
    await _loadCompanies(initialItems);
    await _revalidate(initialItems);
    final user = _auth.currentUser ?? AuthSession.currentUser;
    _loadOrderHistory(user?.id ?? '');
    if (mounted) setState(() => _loading = false);
  }

  void _loadAddresses() {
    final user = _auth.currentUser ?? AuthSession.currentUser;
    final addresses = List<AddressEntry>.from(user?.addresses ?? const []);
    final defaultAddr = addresses.firstWhereOrNull((a) => a.isDefault);
    setState(() {
      _addresses = addresses;
      _selectedAddressId = (defaultAddr ?? addresses.firstOrNull)?.id;
    });
    _syncAddressesFromAccount();
    // The name and mobile number shown here come from the user's account.
    _auth.refreshProfile();
  }

  /// The saved addresses are read again from the account: what this device
  /// remembered may be older than what was saved.
  Future<void> _syncAddressesFromAccount() async {
    try {
      await _auth.refreshAddresses();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final user = _auth.currentUser ?? AuthSession.currentUser;
    final fresh = List<AddressEntry>.from(user?.addresses ?? const []);
    final same =
        fresh.length == _addresses.length &&
        [for (final a in fresh) a.id].join('|') ==
            [for (final a in _addresses) a.id].join('|');
    if (same) return;
    setState(() {
      _addresses = fresh;
      if (!fresh.any((a) => a.id == _selectedAddressId)) {
        _selectedAddressId =
            (fresh.firstWhereOrNull((a) => a.isDefault) ?? fresh.firstOrNull)
                ?.id;
      }
    });
    _lookupDelivery(
      _companiesOf(
        CartState(items: _effectiveItems(context.read<CartCubit>().state)),
      ),
    );
  }

  List<CartItem> _effectiveItems(CartState state) {
    final source = _isDirectBuy ? (_directItems ?? const []) : state.items;
    return source.where((e) => !_unavailable.contains(e.cartKey)).toList();
  }

  CartState _effectiveCartState(CartState cubitState) =>
      CartState(items: _effectiveItems(cubitState));

  Future<void> _loadCompanies(List<CartItem> items) async {
    final companies = await repo.companies(includeHidden: true).first;
    if (!mounted) return;
    setState(() {
      for (final c in companies) {
        _companies[c.id] = c;
      }
      for (final item in items) {
        _deliveryTypes.putIfAbsent(item.companyId, () {
          final company = _companies[item.companyId];
          if (company != null && !company.allowsHomeDelivery) {
            return DeliveryType.selfPickup;
          }
          return DeliveryType.homeDelivery;
        });
      }
    });
    final addr = _selectedAddress();
    if (addr != null && addr.pincode.isNotEmpty) {
      await _lookupDelivery(_companiesOf(CartState(items: items)));
    }
  }

  Future<void> _loadOrderHistory(String userId) async {
    if (userId.isEmpty) return;
    try {
      final previous = await repo.orders(userId: userId).first;
      if (!mounted) return;
      setState(() => _previousOrderCount = previous.length);
    } catch (e) {
      debugPrint('[CheckoutScreen] Failed to load order history: $e');
    }
  }

  AddressEntry? _selectedAddress() =>
      _addresses.firstWhereOrNull((a) => a.id == _selectedAddressId);

  List<String> _companiesOf(CartState? state) =>
      state?.byCompany.keys.toList() ?? const <String>[];

  Future<void> _lookupDelivery(
    List<String> companyIds, {
    bool force = false,
  }) async {
    final address = _selectedAddress();
    for (final companyId in companyIds) {
      if (_deliveryTypes[companyId] != DeliveryType.homeDelivery ||
          address == null) {
        _clearQuote(companyId, charge: 0);
        continue;
      }
      // The shop is read afresh: slabs the admin has just changed apply now.
      final fresh = await repo.company(companyId);
      if (!mounted) return;
      // What the screen decides from (distance rows or not) is the same
      // fresh shop the price is worked out from, never an older copy.
      if (fresh != null) setState(() => _companies[companyId] = fresh);
      final company = fresh ?? _companies[companyId];
      if (company == null || company.deliverySlabs.isEmpty) {
        // No distance slabs set: the older per-pincode fee.
        final charge = await repo.deliveryCharge(address.pincode, companyId);
        if (!mounted) return;
        _clearQuote(companyId, charge: charge?.charge ?? 0);
        continue;
      }
      await _quoteByDistance(company, address, force: force);
      if (!mounted) return;
    }
  }

  void _clearQuote(String companyId, {required double charge}) {
    setState(() {
      _deliveryCharges[companyId] = charge;
      _deliveryDistances.remove(companyId);
      _deliveryIssues.remove(companyId);
      _quoteKeys.remove(companyId);
      _quoting.remove(companyId);
    });
  }

  Future<void> _quoteByDistance(
    Company company,
    AddressEntry address, {
    required bool force,
  }) async {
    final id = company.id;
    final key = [
      id,
      address.id,
      address.lat,
      address.lng,
      address.pincode,
      address.address,
      company.deliverySlabs.map((e) => '${e.distanceKm}:${e.charge}').join('|'),
    ].join('~');
    if (!force && _quoteKeys[id] == key && !_deliveryIssues.containsKey(id)) {
      return; // Same shop, address and prices: nothing to ask again.
    }
    setState(() {
      _quoting.add(id);
      _quoteKeys[id] = key;
    });
    final result = await DeliveryQuoteService.instance.quote(
      company: company,
      address: address,
    );
    if (!mounted || _quoteKeys[id] != key) return; // The address moved on.
    setState(() {
      _quoting.remove(id);
      if (result.isOk) {
        _deliveryCharges[id] = result.charge;
        _deliveryDistances[id] = result.distanceKm!;
        _deliveryIssues.remove(id);
      } else {
        _deliveryCharges[id] = 0;
        if (result.distanceKm != null) {
          _deliveryDistances[id] = result.distanceKm!;
        } else {
          _deliveryDistances.remove(id);
        }
        _deliveryIssues[id] = result.status;
        // A failure is not remembered: asking again must try again.
        if (result.status != DeliveryQuoteStatus.outOfRange) {
          _quoteKeys.remove(id);
        }
      }
    });
  }

  /// Why delivery cannot go ahead for these stores, or null when it can.
  String? _deliveryBlock(Iterable<String> companyIds, AppLocalizations l10n) {
    for (final id in companyIds) {
      if (_deliveryTypes[id] != DeliveryType.homeDelivery) continue;
      if (_quoting.contains(id)) return l10n.deliveryCalculating;
      final issue = _deliveryIssues[id];
      if (issue != null) return _issueText(issue, _deliveryDistances[id], l10n);
    }
    return null;
  }

  String _issueText(
    DeliveryQuoteStatus issue,
    double? km,
    AppLocalizations l10n,
  ) => switch (issue) {
    DeliveryQuoteStatus.outOfRange => l10n.deliveryOutOfRange(
      (km ?? 0).toStringAsFixed(1),
    ),
    DeliveryQuoteStatus.noShopLocation => l10n.deliveryNoShopLocation,
    DeliveryQuoteStatus.noCustomerLocation => l10n.deliveryNoCustomerLocation,
    DeliveryQuoteStatus.routeUnavailable => l10n.deliveryRouteUnavailable,
    DeliveryQuoteStatus.ok => '',
  };

  /// A note under the delivery type while the delivery charge is being worked
  /// out, or when delivery cannot go ahead (and why). Nothing when all is
  /// well, and nothing for self pickup or for shops still priced by pincode.
  /// The charge itself is part of the bill rows and the total.
  Widget? _storeDeliveryDetails(
    String id,
    OrderBill? bill,
    AppLocalizations l10n,
  ) {
    if (_deliveryTypes[id] != DeliveryType.homeDelivery) return null;
    if (_quoting.contains(id)) {
      return _deliveryNote(
        key: Key('checkout-delivery-calculating-$id'),
        text: l10n.deliveryCalculating,
      );
    }
    final issue = _deliveryIssues[id];
    if (issue == null) return null;
    return _deliveryNote(
      key: Key('checkout-delivery-issue-$id'),
      text: _issueText(issue, _deliveryDistances[id], l10n),
      isError: true,
      onRetry: (_placing || issue == DeliveryQuoteStatus.outOfRange)
          ? null
          : () => _lookupDelivery([id], force: true),
    );
  }

  Widget _deliveryNote({
    required Key key,
    required String text,
    bool isError = false,
    VoidCallback? onRetry,
  }) {
    final color = isError ? AppColors.redAccent : AppColors.slate500;
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.info_outline : Icons.hourglass_bottom_rounded,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12.5, color: color)),
          ),
          if (onRetry != null)
            TextButton(
              key: const Key('checkout-delivery-retry'),
              onPressed: onRetry,
              child: Text(AppLocalizations.of(context).tryAgain),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------- Re-validation --

  /// Pulls the latest price/stock for every line before checkout and before
  /// the order is placed (Fix 5).
  Future<void> _revalidate(List<CartItem> items) async {
    final l10n = AppLocalizations.of(context);
    final messages = <String>[];
    // Changed lines, keyed by the cart key they had BEFORE the change (the
    // key itself moves when add-ons are dropped).
    final updates = <String, CartItem>{};

    for (final item in items) {
      final latest = await repo.product(item.product.id);
      if (latest == null) {
        _unavailable.add(item.cartKey);
        messages.add(l10n.isUnavailable(item.product.name));
        continue;
      }

      // Add-ons are re-checked against the live catalogue too: a disabled or
      // deleted one is dropped, prices follow the shop's current prices.
      final freshAddOns = AddOnRules.refresh(latest, item.addOns);
      if (freshAddOns.removedTitles.isNotEmpty) {
        messages.add(
          l10n.addOnsRemovedNotice(
            freshAddOns.removedTitles.join(', '),
            item.product.name,
          ),
        );
      }
      if (freshAddOns.priceChanged) {
        messages.add(l10n.addOnsPriceUpdatedNotice(item.product.name));
      }

      final vid = item.variant?.variantId ?? '';
      if (vid.isNotEmpty) {
        final v = latest.variants.firstWhereOrNull(
          (v) => v.variantId == vid || v.sku == vid,
        );
        if (v == null) {
          _unavailable.add(item.cartKey);
          messages.add(
            l10n.isUnavailable2(item.product.name, item.variantLabel),
          );
          continue;
        }
        final snap = VariantSnapshot.fromVariant(latest, v);
        final minQ = latest.minimumQuantity > 0 ? latest.minimumQuantity : 1;
        if (!snap.isUnlimitedStock && snap.stock < minQ) {
          _unavailable.add(item.cartKey);
          messages.add(
            '${item.product.name} is unavailable for minimum required quantity ($minQ).',
          );
          continue;
        }
        var qty = item.qty;
        if (qty < minQ) {
          qty = minQ;
          messages.add(
            'Adjusted ${item.product.name} quantity to minimum required ($minQ).',
          );
        }
        if (!snap.isUnlimitedStock && snap.stock < qty) {
          qty = snap.stock < 0 ? 0 : snap.stock;
          if (qty < minQ) {
            _unavailable.add(item.cartKey);
            messages.add(
              '${item.product.name} is unavailable for minimum required quantity ($minQ).',
            );
            continue;
          }
          messages.add(
            l10n.quantityReducedToStock(item.product.name, qty.toString()),
          );
        }
        if ((snap.price - item.effectivePrice).abs() > 0.001) {
          messages.add(l10n.priceUpdatedFor(item.product.name));
        }
        if (qty != item.qty ||
            freshAddOns.changed ||
            (snap.price - item.effectivePrice).abs() > 0.001) {
          updates[item.cartKey] = item.copyWith(
            qty: qty,
            variant: snap,
            addOns: freshAddOns.addOns,
          );
        }
      } else {
        final snap = VariantSnapshot.fromProduct(latest);
        final minQ = ProductPricing.effectiveMinQty(
          minQty: latest.minimumQuantity,
        );
        if (!snap.isUnlimitedStock && snap.stock < minQ) {
          _unavailable.add(item.cartKey);
          messages.add(
            '${item.product.name} is unavailable for minimum required quantity ($minQ).',
          );
          continue;
        }
        var qty = item.qty;
        if (qty < minQ) {
          qty = minQ;
          messages.add(
            'Adjusted ${item.product.name} quantity to minimum required ($minQ).',
          );
        }
        if (!snap.isUnlimitedStock && snap.stock < qty) {
          qty = snap.stock < 0 ? 0 : snap.stock;
          if (qty < minQ) {
            _unavailable.add(item.cartKey);
            messages.add(
              '${item.product.name} is unavailable for minimum required quantity ($minQ).',
            );
            continue;
          }
          messages.add(
            l10n.quantityReducedToStock(item.product.name, qty.toString()),
          );
        }
        final expectedUnitPrice = ProductPricing.effectiveUnitPriceForQty(
          latest,
          qty,
        );
        final tiersChanged =
            latest.discountTiers.length != item.product.discountTiers.length ||
            !List.generate(
              latest.discountTiers.length,
              (i) => latest.discountTiers[i] == item.product.discountTiers[i],
            ).every((e) => e);
        final priceChanged =
            (expectedUnitPrice - item.effectivePrice).abs() > 0.001 ||
            (latest.amount - item.product.amount).abs() > 0.001;
        if (priceChanged) {
          messages.add(l10n.priceUpdatedFor(item.product.name));
        }
        if (qty != item.qty ||
            freshAddOns.changed ||
            priceChanged ||
            tiersChanged ||
            (snap.unitValue - item.unitValue).abs() > 0.001) {
          updates[item.cartKey] = item.copyWith(
            product: latest,
            qty: qty,
            variant: snap,
            addOns: freshAddOns.addOns,
          );
        }
      }
    }

    if (!mounted) return;
    if (updates.isNotEmpty) {
      if (_isDirectBuy) {
        setState(() {
          _directItems = [
            for (final e in _directItems ?? const <CartItem>[])
              updates[e.cartKey] ?? e,
          ];
        });
      } else {
        final cart = context.read<CartCubit>();
        updates.forEach(cart.replaceItem);
      }
    }
    if (messages.isNotEmpty) {
      setState(() {});
      _snack(messages.join(' · '));
    }
  }

  // ------------------------------------------------------------- Vouchers --

  Future<void> _applyVoucher(String companyId, List<CartItem> items) async {
    final controller = _voucherCtrls[companyId];
    final code = controller?.text.trim() ?? '';
    final l10n = AppLocalizations.of(context);

    if (code.isEmpty) {
      setState(() {
        _applied[companyId] = null;
        _voucherError[companyId] = AppLocalizations.of(context)
            .enterAVoucherCode;
      });
      return;
    }

    final userId = _profile.id;
    final voucher = await repo.voucherByCode(companyId, code);
    if (!mounted) return;

    final evaluation = const VoucherEvaluator().evaluate(
      voucher: voucher,
      items: items,
      context: VoucherContext(
        now: DateTime.now(),
        userId: userId,
        previousOrderCount: _previousOrderCount,
      ),
      deliveryCharge: _deliveryCharges[companyId] ?? 0,
    );

    if (!mounted) return;

    if (!evaluation.isAccepted) {
      setState(() {
        _applied[companyId] = null;
        _voucherError[companyId] = voucher == null
            ? l10n.invalidCode
            : evaluation.message;
      });
      return;
    }

    setState(() {
      _applied[companyId] = voucher;
      _voucherError.remove(companyId);
    });
    ScaffoldMessenger.of(context)
        .showAppToast(SnackBar(content: Text(l10n.voucherApplied)));
  }

  void _removeVoucher(String companyId) {
    setState(() {
      _applied[companyId] = null;
      _voucherCtrls[companyId]?.clear();
    });
  }

  // ---------------------------------------------------------------- Bills --

  /// Builds one bill per store from the current items + state.
  Map<String, OrderBill> _bills(CartState state) {
    final bills = <String, OrderBill>{};
    for (final entry in state.byCompany.entries) {
      final items = entry.value;
      bills[entry.key] = const OrderPricer().price(
        companyId: entry.key,
        companyName: items.isNotEmpty ? items.first.companyName : '',
        items: items,
        voucher: _applied[entry.key],
        deliveryCharge: _deliveryCharges[entry.key] ?? 0,
        deliveryRequired:
            _deliveryTypes[entry.key] == DeliveryType.homeDelivery,
        context: VoucherContext(
          now: DateTime.now(),
          userId: _profile.id,
          previousOrderCount: _previousOrderCount,
        ),
      );
    }
    return bills;
  }

  // ------------------------------------------------------------ Placing ---

  static String _safeIdSegment(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return cleaned.isEmpty ? 'store' : cleaned;
  }

  String _ensureRequestKey(String userId) {
    return _checkoutRequestKey ??=
        'chk_${_safeIdSegment(userId)}_${DateTime.now().microsecondsSinceEpoch}';
  }

  void _failSubmit(String message) {
    if (!mounted) return;
    setState(() {
      _submitState = CheckoutSubmitState.error;
      _submitError = message;
    });
    _snack(message);
  }

  Future<void> _placeOrder(CartState state) async {
    final l10n = AppLocalizations.of(context);
    if (state.items.isEmpty || _placing) return;

    final profile = _profile;
    final address = _selectedAddress();

    // 1. Fast synchronous validation before entering loading state.
    if (profile.name.trim().isEmpty || profile.mobile.trim().isEmpty) {
      _snack(
        AppLocalizations.of(context)
            .pleaseCompleteYourProfileNameMobileBeforePlacingAnOrder,
      );
      return;
    }

    final effectiveName = profile.name.trim();
    final effectiveMobile = profile.mobile.trim();

    // 2. Address is required only for shops with Home Delivery.
    final needsAddress = state.byCompany.keys.any(
      (companyId) => _deliveryTypes[companyId] == DeliveryType.homeDelivery,
    );
    if (needsAddress && address == null) {
      _snack(AppLocalizations.of(context).pleaseSelectADeliveryAddress);
      return;
    }

    // Enter loading state IMMEDIATELY before any asynchronous operation so
    // the loader appears with zero delay and duplicate taps / edits are blocked.
    setState(() {
      _submitState = CheckoutSubmitState.loading;
      _submitError = null;
    });
    final requestKey = _ensureRequestKey(profile.id);

    try {
      // Home delivery has to be priced (and possible) before the order goes in.
      // Re-checked now: the shop's slabs or the address may have changed since
      // (an unchanged address and prices cost no new request).
      await _lookupDelivery(state.byCompany.keys.toList());
      if (!mounted) return;
      final blocked = _deliveryBlock(state.byCompany.keys, l10n);
      if (blocked != null) {
        _failSubmit(blocked);
        return;
      }

      // Critical write: refuse to continue when the device is offline.
      final isOnline = await connectivity.isOnline();
      if (!mounted) return;
      if (!isOnline) {
        _failSubmit(l10n.noInternet);
        return;
      }

      // 2b. Shop status, read afresh: nothing from a shop that is closed (or
      // whose plan has expired) can be ordered, for the cart and for a direct
      // buy alike. A status that changed while this screen was open is caught
      // here, and the cart is brought in line before the shopper tries again.
      for (final id in {for (final e in state.items) e.companyId}) {
        final shop = await repo.company(id);
        if (!mounted) return;
        if (shop != null && !shop.isVisibleToShoppers()) {
          if (!_isDirectBuy) await context.read<CartCubit>().revalidate();
          if (!mounted) return;
          _failSubmit(l10n.checkoutShopClosed);
          return;
        }
      }
      if (!_isDirectBuy) {
        // Products removed from the shop meanwhile leave the cart too.
        final cart = context.read<CartCubit>();
        final before = {for (final e in state.items) e.cartKey};
        await cart.revalidate();
        if (!mounted) return;
        final after = {for (final e in cart.state.items) e.cartKey};
        if (!after.containsAll(before)) {
          _failSubmit(l10n.checkoutCartChanged);
          return;
        }
      }

      // 3. Re-check prices/stock and the shop delivery settings at submit.
      await _revalidate(state.items);
      if (!mounted) return;
      final latestItems = _effectiveItems(state);
      if (latestItems.isEmpty) {
        _failSubmit(l10n.noOrderItemsAreAvailable);
        return;
      }

      for (final item in latestItems) {
        if (item.qty < item.minQty) {
          _failSubmit(
            '${item.product.name} requires a minimum quantity of ${item.minQty}.',
          );
          return;
        }
        if (!item.isUnlimitedStock && item.stock < item.minQty) {
          _failSubmit(
            '${item.product.name} is unavailable for minimum required quantity (${item.minQty}).',
          );
          return;
        }
      }

      final bills = _bills(CartState(items: latestItems));
      final placed = <Order>[];

      // Validate minimum order value for delivery per shop before placing orders
      for (final entry in CartState(items: latestItems).byCompany.entries) {
        final companyId = entry.key;
        final bill = bills[companyId];
        if (bill == null || bill.lines.isEmpty) continue;

        final company = await repo.company(companyId) ?? _companies[companyId];
        if (!mounted) return;
        var deliveryType =
            _deliveryTypes[companyId] ?? DeliveryType.homeDelivery;
        if (deliveryType == DeliveryType.homeDelivery &&
            company != null &&
            !company.allowsHomeDelivery) {
          deliveryType = DeliveryType.selfPickup;
        }

        if (deliveryType == DeliveryType.homeDelivery &&
            company != null &&
            company.minOrderAmount > 0 &&
            bill.subtotal < company.minOrderAmount) {
          _failSubmit(
            'Minimum order value for delivery is ₹${company.minOrderAmount.toInt()}. Please add more products to continue.',
          );
          return;
        }
      }

      for (final entry in CartState(items: latestItems).byCompany.entries) {
        final companyId = entry.key;
        final bill = bills[companyId];
        if (bill == null || bill.lines.isEmpty) continue;

        // The shop may have changed its delivery settings since load.
        final company = await repo.company(companyId) ?? _companies[companyId];
        if (!mounted) return;
        var deliveryType =
            _deliveryTypes[companyId] ?? DeliveryType.homeDelivery;
        if (deliveryType == DeliveryType.homeDelivery &&
            company != null &&
            !company.allowsHomeDelivery) {
          deliveryType = DeliveryType.selfPickup;
        }

        final isHome = deliveryType == DeliveryType.homeDelivery;
        final pickupCard = isHome
            ? null
            : (company != null
                  ? PickupShopCard.fromCompany(company)
                  : PickupShopCard(
                      shopName: bill.companyName,
                      address: '',
                      phone: '',
                      timings: '',
                    ));

        final order = Order(
          id: '${requestKey}_${_safeIdSegment(companyId)}',
          userId: profile.id,
          customerName: effectiveName,
          customerEmail: profile.email,
          customerPhone: effectiveMobile,
          companyId: companyId,
          companyName: bill.companyName,
          items: bill.lines
              .map(
                (line) => OrderItem(
                  productId: line.productId,
                  qty: line.qty,
                  unitPrice: line.unitPrice,
                  name: line.name,
                  image: line.image,
                  variantTitle: line.variantTitle,
                  variantSku: line.variantSku,
                  variantLabel: line.displayLabel,
                  unitValue: line.unitValue,
                  unitType: line.unitType,
                  mrp: line.mrp,
                  addOns: line.addOns,
                ),
              )
              .toList(),
          subtotal: bill.subtotal,
          discountAmount: bill.discount,
          deliveryCharge: bill.deliveryCharge,
          deliveryDistanceKm: isHome ? _deliveryDistances[companyId] : null,
          totalAmount: bill.total,
          // Address snapshot for home delivery; nothing for self pickup.
          address: isHome ? (address?.formattedAddress ?? '') : '',
          pincode: isHome ? (address?.pincode ?? '') : '',
          pickupShop: pickupCard?.toSnapshot(),
          voucherId: bill.voucher?.id,
          voucherCode: bill.voucher?.code ?? '',
          paymentStatus: PaymentStatus.pending,
          orderStatus: OrderStatus.pending,
          deliveryType: deliveryType,
          paymentMethod: '',
          transactionRef: null,
        );
        placed.add(order);
      }

      if (placed.isEmpty) {
        _failSubmit(l10n.noOrderItemsAreAvailable);
        return;
      }

      // One write for every shop's order — never a half-saved checkout.
      final saved = await repo.placeOrders(placed);
      if (!mounted) return;
      if (saved.length != placed.length) {
        _failSubmit('Could not confirm all store orders. Please try again.');
        return;
      }

      _checkoutRequestKey = null;

      // Ensure the user's Order List state/stream reflects the newly created
      // orders before navigating away; recover non-fatally if a refresh errors.
      if (profile.id.isNotEmpty && profile.id != 'guest') {
        try {
          await repo
              .orders(userId: profile.id)
              .first
              .timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
      OrdersScreen.notifyOrdersUpdated();

      if (!mounted) return;
      if (!_isDirectBuy) {
        // What was bought leaves the cart; lines held for a closed shop stay.
        context.read<CartCubit>().clearAvailable();
      }
      setState(() => _submitState = CheckoutSubmitState.success);

      ScaffoldMessenger.of(context)
          .showAppToast(SnackBar(content: Text(l10n.orderPlaced)));
      if (saved.length == 1) {
        context.go(
          AppRoutes.orderPath(saved.first.id, companyId: saved.first.companyId),
        );
      } else {
        context.go(AppRoutes.orders);
      }
    } on TimeoutException {
      _failSubmit(
        'Request timed out while placing your order. You can safely tap Confirm & Place Order to retry without duplicate orders.',
      );
    } catch (e) {
      if (!mounted) return;
      _failSubmit(AppLocalizations.of(context).couldNotPlaceTheOrder('$e'));
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showAppToast(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------- UI ----

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return BlocListener<CartCubit, CartState>(
      listener: (_, _) {
        if (!_placing) {
          _checkoutRequestKey = null;
        }
      },
      child: PopScope(
        canPop: !_placing && context.canPop(),
        onPopInvokedWithResult: (didPop, result) {
          if (_placing || didPop) return;
          context.go(AppRoutes.cart);
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(AppLocalizations.of(context).placeOrder),
            leading: BackButton(
              onPressed: _placing
                  ? null
                  : () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go(AppRoutes.cart);
                      }
                    },
            ),
          ),
          body: BlocBuilder<CartCubit, CartState>(
            builder: (context, cubitState) {
              if (_loading) {
                return const Center(child: CircularProgressIndicator());
              }
              final cartState = _effectiveCartState(cubitState);
              if (cartState.items.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.shopping_cart_outlined, size: 56),
                      AppSpacing.v12,
                      Text(AppLocalizations.of(context).yourCartIsEmpty),
                      AppSpacing.v12,
                      FilledButton(
                        onPressed: () => context.go(AppRoutes.home),
                        child: Text(l10n.home),
                      ),
                    ],
                  ),
                );
              }

              final companies = _companiesOf(cartState);
              for (final companyId in companies) {
                _voucherCtrls.putIfAbsent(companyId, TextEditingController.new);
              }
              final bills = _bills(cartState);
              final profile = _profile;

              final subtotal = bills.values.fold<double>(
                0,
                (sum, b) => sum + b.subtotal,
              );
              final discount = bills.values.fold<double>(
                0,
                (sum, b) => sum + b.discount,
              );
              final delivery = bills.values.fold<double>(
                0,
                (sum, b) => sum + b.deliveryCharge,
              );
              final total = bills.values.fold<double>(
                0,
                (sum, b) => sum + b.total,
              );

              final anyHomeDelivery = companies.any(
                (id) => _deliveryTypes[id] == DeliveryType.homeDelivery,
              );
              final anyUnavailable =
                  cartState.items.any(
                    (e) => _unavailable.contains(e.cartKey),
                  ) ||
                  _unavailable.isNotEmpty;

              final Widget content;
              if (context.screenWidth >= 1024) {
                content = _buildDesktopLayout(
                  context: context,
                  cartState: cartState,
                  companies: companies,
                  bills: bills,
                  profile: profile,
                  subtotal: subtotal,
                  discount: discount,
                  delivery: delivery,
                  total: total,
                  anyHomeDelivery: anyHomeDelivery,
                  anyUnavailable: anyUnavailable,
                  l10n: l10n,
                );
              } else if (context.screenWidth >= 600) {
                content = _buildTabletLayout(
                  context: context,
                  cartState: cartState,
                  companies: companies,
                  bills: bills,
                  profile: profile,
                  subtotal: subtotal,
                  discount: discount,
                  delivery: delivery,
                  total: total,
                  anyHomeDelivery: anyHomeDelivery,
                  anyUnavailable: anyUnavailable,
                  l10n: l10n,
                );
              } else {
                content = _buildMobileLayout(
                  context: context,
                  cartState: cartState,
                  companies: companies,
                  bills: bills,
                  profile: profile,
                  subtotal: subtotal,
                  discount: discount,
                  delivery: delivery,
                  total: total,
                  anyHomeDelivery: anyHomeDelivery,
                  anyUnavailable: anyUnavailable,
                  l10n: l10n,
                );
              }

              return Stack(
                children: [
                  AbsorbPointer(absorbing: _placing, child: content),
                  if (_placing)
                    Positioned.fill(
                      key: const Key('checkout-loading-overlay'),
                      child: ColoredBox(
                        color: AppColors.black.withValues(alpha: 0.32),
                        child: Center(
                          child: Card(
                            elevation: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 32),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 28,
                                vertical: 24,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(),
                                  AppSpacing.v16,
                                  Text(
                                    'Placing your order...',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  AppSpacing.v6,
                                  Text(
                                    'Please wait while we confirm your items.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.slate500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _sectionHeading({
    required BuildContext context,
    required String step,
    required String title,
    IconData? icon,
    String? badge,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              shape: BoxShape.circle,
            ),
            child: Text(
              step,
              style: const TextStyle(
                color: AppColors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
          AppSpacing.h10,
          if (icon != null) ...[
            Icon(icon, size: 20, color: theme.colorScheme.primary),
            AppSpacing.h8,
          ],
          Flexible(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (badge != null) ...[
            AppSpacing.h10,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDesktopLayout({
    required BuildContext context,
    required CartState cartState,
    required List<String> companies,
    required Map<String, OrderBill> bills,
    required AppUserSnapshot profile,
    required double subtotal,
    required double discount,
    required double delivery,
    required double total,
    required bool anyHomeDelivery,
    required bool anyUnavailable,
    required AppLocalizations l10n,
  }) {
    final isUltrawide = context.screenWidth >= 1440;
    final hPad = isUltrawide
        ? 48.0
        : (context.screenWidth >= 1200 ? 32.0 : 24.0);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1600),
        child: ListView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 24),
          children: [
            // Breadcrumbs
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                children: [
                  InkWell(
                    onTap: _placing ? null : () => context.go(AppRoutes.home),
                    child: Text(
                      l10n.home,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  AppSpacing.h8,
                  const Icon(
                    Icons.chevron_right,
                    size: 14,
                    color: AppColors.grey,
                  ),
                  AppSpacing.h8,
                  InkWell(
                    onTap: _placing ? null : () => context.go(AppRoutes.cart),
                    child: Text(
                      AppLocalizations.of(context).cart,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  AppSpacing.h8,
                  const Icon(
                    Icons.chevron_right,
                    size: 14,
                    color: AppColors.grey,
                  ),
                  AppSpacing.h8,
                  Text(
                    AppLocalizations.of(context).placeOrder,
                    style: const TextStyle(
                      color: AppColors.grey,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),

            // Page Title & Item Count
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Row(
                children: [
                  Text(
                    l10n.placeOrder,
                    style: TextStyle(
                      fontSize: isUltrawide ? 30 : 26,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.5,
                    ),
                  ),
                  AppSpacing.h14,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      '${cartState.items.length} ${cartState.items.length == 1 ? 'item' : 'items'}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left Column: Customer details, Address, Store checkout cards, Payment method
                Expanded(
                  flex: isUltrawide ? 8 : 7,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Section 1: Customer Details & Delivery Address
                      _sectionHeading(
                        context: context,
                        step: '1',
                        title: anyHomeDelivery
                            ? l10n.deliveryAddress
                            : AppLocalizations.of(context).customerDetails,
                        icon: anyHomeDelivery
                            ? Icons.location_on_outlined
                            : Icons.person_pin_outlined,
                      ),
                      CustomerDetailsCard(
                        name: profile.name,
                        email: profile.email,
                        mobile: profile.mobile,
                      ),
                      if (anyHomeDelivery) ...[
                        AppSpacing.v14,
                        AddressSelector(
                          addresses: _addresses,
                          selectedAddressId: _selectedAddressId,
                          enabled: !_placing,
                          onSelected: (address) {
                            setState(() => _selectedAddressId = address.id);
                            _lookupDelivery(companies);
                          },
                          onEdit: (address) async {
                            await showAddressForm(context, initial: address);
                            if (!mounted) return;
                            _loadAddresses();
                          },
                          onAddNew: () async {
                            await showAddressForm(context);
                            if (!mounted) return;
                            _loadAddresses();
                          },
                        ),
                      ],
                      AppSpacing.v28,

                      // Section 2: Store Items & Offers
                      _sectionHeading(
                        context: context,
                        step: '2',
                        title: AppLocalizations.of(context)
                            .reviewOrderedItemsDelivery,
                        icon: Icons.shopping_bag_outlined,
                        badge:
                            '${cartState.items.length} items from ${companies.length} ${companies.length == 1 ? 'store' : 'stores'}',
                      ),
                      for (final companyId in companies) ...[
                        _StoreCheckoutCard(
                          key: Key('checkout-store-card-$companyId'),
                          companyId: companyId,
                          company: _companies[companyId],
                          items:
                              cartState.byCompany[companyId] ??
                              const <CartItem>[],
                          bill: bills[companyId],
                          enabled: !_placing,
                          deliveryDetails: _storeDeliveryDetails(
                            companyId,
                            bills[companyId],
                            l10n,
                          ),
                          deliveryType:
                              _deliveryTypes[companyId] ??
                              DeliveryType.homeDelivery,
                          onDeliveryTypeChanged: (type) {
                            setState(() => _deliveryTypes[companyId] = type);
                            _lookupDelivery([companyId]);
                          },
                          unavailableKeys: _unavailable,
                          voucherCtrl: _voucherCtrls[companyId]!,
                          voucherError: _voucherError[companyId],
                          onApply: () => _applyVoucher(
                            companyId,
                            cartState.byCompany[companyId] ??
                                const <CartItem>[],
                          ),
                          onRemove: () => _removeVoucher(companyId),
                          applyLabel: l10n.applyVoucher,
                        ),
                        AppSpacing.v16,
                      ],
                      if (anyUnavailable)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            AppLocalizations.of(context)
                                .unavailableItemsAreExcludedFromTheTotal,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      AppSpacing.v20,

                      // Section 3: Payment
                      _sectionHeading(
                        context: context,
                        step: '3',
                        title: AppLocalizations.of(context).paymentTitle,
                        icon: Icons.payments_outlined,
                      ),
                      _buildPaymentNoticeCard(context),
                    ],
                  ),
                ),
                SizedBox(width: isUltrawide ? 36 : 24),

                // Right Column: Order Summary card
                SizedBox(
                  width: isUltrawide ? 420 : 380,
                  child: Column(
                    children: [
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: AppColors.slate200),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppLocalizations.of(context).orderSummaryTitle,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                    ),
                              ),
                              AppSpacing.v18,
                              _summaryRow(
                                l10n.subtotal,
                                formatCurrency(subtotal),
                              ),
                              if (discount > 0)
                                _summaryRow(
                                  l10n.discount,
                                  '− ${formatCurrency(discount)}',
                                  color: AppColors.green.shade700,
                                ),
                              _summaryRow(
                                l10n.deliveryCharge,
                                delivery == 0
                                    ? 'FREE'
                                    : formatCurrency(delivery),
                                color: delivery == 0
                                    ? AppColors.green.shade700
                                    : null,
                              ),
                              const Divider(height: 24),
                              _summaryRow(
                                l10n.totalAmount,
                                formatCurrency(total),
                                bold: true,
                              ),
                              _buildSubmitErrorBanner(context),
                              AppSpacing.v22,
                              _buildPlaceOrderButton(
                                context,
                                cartState,
                                total,
                                height: 48,
                                fontSize: 15,
                              ),
                              AppSpacing.v20,
                              _buildTrustBadges(context),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            AppSpacing.v40,
          ],
        ),
      ),
    );
  }

  Widget _buildTabletLayout({
    required BuildContext context,
    required CartState cartState,
    required List<String> companies,
    required Map<String, OrderBill> bills,
    required AppUserSnapshot profile,
    required double subtotal,
    required double discount,
    required double delivery,
    required double total,
    required bool anyHomeDelivery,
    required bool anyUnavailable,
    required AppLocalizations l10n,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          children: [
            // Breadcrumbs
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                children: [
                  InkWell(
                    onTap: _placing ? null : () => context.go(AppRoutes.home),
                    child: Text(
                      l10n.home,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  AppSpacing.h8,
                  const Icon(
                    Icons.chevron_right,
                    size: 14,
                    color: AppColors.grey,
                  ),
                  AppSpacing.h8,
                  InkWell(
                    onTap: _placing ? null : () => context.go(AppRoutes.cart),
                    child: Text(
                      AppLocalizations.of(context).cart,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  AppSpacing.h8,
                  const Icon(
                    Icons.chevron_right,
                    size: 14,
                    color: AppColors.grey,
                  ),
                  AppSpacing.h8,
                  Text(
                    AppLocalizations.of(context).placeOrder,
                    style: const TextStyle(
                      color: AppColors.grey,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),

            // Page Title
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Row(
                children: [
                  Text(
                    l10n.placeOrder,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  AppSpacing.h12,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      '${cartState.items.length} ${cartState.items.length == 1 ? 'item' : 'items'}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Step 1: Delivery Address & Customer Details
            _sectionHeading(
              context: context,
              step: '1',
              title: anyHomeDelivery
                  ? l10n.deliveryAddress
                  : AppLocalizations.of(context).customerDetails,
              icon: anyHomeDelivery
                  ? Icons.location_on_outlined
                  : Icons.person_pin_outlined,
            ),
            CustomerDetailsCard(
              name: profile.name,
              email: profile.email,
              mobile: profile.mobile,
            ),
            if (anyHomeDelivery) ...[
              AppSpacing.v14,
              AddressSelector(
                addresses: _addresses,
                selectedAddressId: _selectedAddressId,
                enabled: !_placing,
                onSelected: (address) {
                  setState(() => _selectedAddressId = address.id);
                  _lookupDelivery(companies);
                },
                onEdit: (address) async {
                  await showAddressForm(context, initial: address);
                  if (!mounted) return;
                  _loadAddresses();
                },
                onAddNew: () async {
                  await showAddressForm(context);
                  if (!mounted) return;
                  _loadAddresses();
                },
              ),
            ],
            AppSpacing.v24,

            // Step 2: Review Ordered Items & Store Delivery
            _sectionHeading(
              context: context,
              step: '2',
              title: AppLocalizations.of(context).reviewOrderedItemsDelivery,
              icon: Icons.shopping_bag_outlined,
              badge: '${cartState.items.length} items',
            ),
            for (final companyId in companies) ...[
              _StoreCheckoutCard(
                key: Key('checkout-store-card-$companyId'),
                companyId: companyId,
                company: _companies[companyId],
                items: cartState.byCompany[companyId] ?? const <CartItem>[],
                bill: bills[companyId],
                enabled: !_placing,
                deliveryDetails: _storeDeliveryDetails(
                  companyId,
                  bills[companyId],
                  l10n,
                ),
                deliveryType:
                    _deliveryTypes[companyId] ?? DeliveryType.homeDelivery,
                onDeliveryTypeChanged: (type) {
                  setState(() => _deliveryTypes[companyId] = type);
                  _lookupDelivery([companyId]);
                },
                unavailableKeys: _unavailable,
                voucherCtrl: _voucherCtrls[companyId]!,
                voucherError: _voucherError[companyId],
                onApply: () => _applyVoucher(
                  companyId,
                  cartState.byCompany[companyId] ?? const <CartItem>[],
                ),
                onRemove: () => _removeVoucher(companyId),
                applyLabel: l10n.applyVoucher,
              ),
              AppSpacing.v14,
            ],

            if (anyUnavailable)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  AppLocalizations.of(context)
                      .unavailableItemsAreExcludedFromTheTotal,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            AppSpacing.v20,

            // Step 3: Payment
            _sectionHeading(
              context: context,
              step: '3',
              title: AppLocalizations.of(context).paymentTitle,
              icon: Icons.payments_outlined,
            ),
            _buildPaymentNoticeCard(context),
            AppSpacing.v24,

            // Tablet Order Summary Card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.slate200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.of(context).orderSummaryTitle,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                    AppSpacing.v16,
                    _summaryRow(l10n.subtotal, formatCurrency(subtotal)),
                    if (discount > 0)
                      _summaryRow(
                        l10n.discount,
                        '− ${formatCurrency(discount)}',
                        color: AppColors.green.shade700,
                      ),
                    _summaryRow(
                      l10n.deliveryCharge,
                      delivery == 0 ? 'FREE' : formatCurrency(delivery),
                      color: delivery == 0 ? AppColors.green.shade700 : null,
                    ),
                    const Divider(height: 24),
                    _summaryRow(
                      l10n.totalAmount,
                      formatCurrency(total),
                      bold: true,
                    ),
                    _buildSubmitErrorBanner(context),
                    AppSpacing.v20,
                    _buildPlaceOrderButton(
                      context,
                      cartState,
                      total,
                      height: 48,
                      fontSize: 15,
                    ),
                    AppSpacing.v16,
                    _buildTrustBadges(context),
                  ],
                ),
              ),
            ),
            AppSpacing.v32,
          ],
        ),
      ),
    );
  }

  Widget _buildMobileLayout({
    required BuildContext context,
    required CartState cartState,
    required List<String> companies,
    required Map<String, OrderBill> bills,
    required AppUserSnapshot profile,
    required double subtotal,
    required double discount,
    required double delivery,
    required double total,
    required bool anyHomeDelivery,
    required bool anyUnavailable,
    required AppLocalizations l10n,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: context.isDesktop ? 24 : 16,
            vertical: 16,
          ),
          children: [
            // ------------------------------------------- Customer details
            CustomerDetailsCard(
              name: profile.name,
              email: profile.email,
              mobile: profile.mobile,
            ),
            AppSpacing.v16,

            // --------------------------------------------- Saved addresses
            if (anyHomeDelivery) ...[
              AddressSelector(
                addresses: _addresses,
                selectedAddressId: _selectedAddressId,
                enabled: !_placing,
                onSelected: (address) {
                  setState(() => _selectedAddressId = address.id);
                  _lookupDelivery(companies);
                },
                onEdit: (address) async {
                  await showAddressForm(context, initial: address);
                  if (!mounted) return;
                  _loadAddresses();
                },
                onAddNew: () async {
                  await showAddressForm(context);
                  if (!mounted) return;
                  _loadAddresses();
                },
              ),
              AppSpacing.v16,
            ],

            // ------------------------------------------- Shop-wise blocks
            for (final companyId in companies) ...[
              _StoreCheckoutCard(
                key: Key('checkout-store-card-$companyId'),
                companyId: companyId,
                company: _companies[companyId],
                items: cartState.byCompany[companyId] ?? const <CartItem>[],
                bill: bills[companyId],
                enabled: !_placing,
                deliveryDetails: _storeDeliveryDetails(
                  companyId,
                  bills[companyId],
                  l10n,
                ),
                deliveryType:
                    _deliveryTypes[companyId] ?? DeliveryType.homeDelivery,
                onDeliveryTypeChanged: (type) {
                  setState(() => _deliveryTypes[companyId] = type);
                  _lookupDelivery([companyId]);
                },
                unavailableKeys: _unavailable,
                voucherCtrl: _voucherCtrls[companyId]!,
                voucherError: _voucherError[companyId],
                onApply: () => _applyVoucher(
                  companyId,
                  cartState.byCompany[companyId] ?? const <CartItem>[],
                ),
                onRemove: () => _removeVoucher(companyId),
                applyLabel: l10n.applyVoucher,
              ),
              AppSpacing.v12,
            ],

            if (anyUnavailable)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  AppLocalizations.of(context)
                      .unavailableItemsAreExcludedFromTheTotal,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),

            // --------------------------------------------------- Summary
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    _summaryRow(l10n.subtotal, formatCurrency(subtotal)),
                    if (discount > 0)
                      _summaryRow(
                        l10n.discount,
                        '− ${formatCurrency(discount)}',
                        color: AppColors.green.shade700,
                      ),
                    _summaryRow(l10n.deliveryCharge, formatCurrency(delivery)),
                    const Divider(height: 20),
                    _summaryRow(
                      l10n.totalAmount,
                      formatCurrency(total),
                      bold: true,
                    ),
                  ],
                ),
              ),
            ),
            AppSpacing.v14,
            _buildPaymentNoticeCard(context),
            _buildSubmitErrorBanner(context),
            AppSpacing.v20,
            _buildPlaceOrderButton(
              context,
              cartState,
              total,
              height: 46,
              fontSize: 14.5,
            ),
            AppSpacing.v24,
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentNoticeCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.grey.shade300),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.teal.shade50,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.payments_outlined,
              color: AppColors.teal.shade800,
              size: 22,
            ),
          ),
          AppSpacing.h12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.of(context).payOnDeliveryPickup,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                AppSpacing.v3,
                Text(
                  AppLocalizations.of(context).payOnDeliveryNote,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.grey.shade700,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrustBadges(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest
            .withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 16,
                color: AppColors.green.shade700,
              ),
              AppSpacing.h8,
              Expanded(
                child: Text(
                  AppLocalizations.of(context).safeSecureCheckout,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.v6,
          Row(
            children: [
              Icon(
                Icons.local_shipping_outlined,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
              AppSpacing.h8,
              Expanded(
                child: Text(
                  AppLocalizations.of(context).trackableDelivery,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.v6,
          Row(
            children: [
              const Icon(
                Icons.store_outlined,
                size: 16,
                color: AppColors.secondary,
              ),
              AppSpacing.h8,
              Expanded(
                child: Text(
                  AppLocalizations.of(context).verifiedQualityProducts,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitErrorBanner(BuildContext context) {
    if (_submitState != CheckoutSubmitState.error || _submitError == null) {
      return const SizedBox.shrink();
    }
    final errColor = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        key: const Key('checkout-error-banner'),
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: errColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: errColor.withValues(alpha: 0.3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 18, color: errColor),
            AppSpacing.h8,
            Expanded(
              child: Text(
                _submitError!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: errColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceOrderButton(
    BuildContext context,
    CartState cartState,
    double total, {
    required double height,
    required double fontSize,
  }) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: FilledButton(
        key: const Key('checkout-place-order-button'),
        onPressed: _placing ? null : () => _placeOrder(cartState),
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: _placing
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: AppColors.white,
                    ),
                  ),
                  AppSpacing.h10,
                  Flexible(
                    child: Text(
                      'Placing your order...',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: fontSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              )
            : Text(
                _isDirectBuy
                    ? AppLocalizations.of(context)
                          .placeDirectOrder(formatCurrency(total))
                    : AppLocalizations.of(context)
                          .confirmPlaceOrder(formatCurrency(total)),
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.bold,
                ),
              ),
      ),
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    bool bold = false,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Lightweight profile snapshot used while ordering.
class AppUserSnapshot {
  final String id;
  final String name;
  final String email;
  final String mobile;

  const AppUserSnapshot({
    required this.id,
    required this.name,
    required this.email,
    required this.mobile,
  });
}

/// One store's items, delivery type, voucher box and bill.
class _StoreCheckoutCard extends StatelessWidget {
  final String companyId;
  final Company? company;
  final List<CartItem> items;
  final OrderBill? bill;
  final String deliveryType;
  final ValueChanged<String> onDeliveryTypeChanged;
  final bool enabled;
  final Set<String> unavailableKeys;
  final TextEditingController voucherCtrl;
  final String? voucherError;
  final VoidCallback onApply;
  final VoidCallback onRemove;
  final String applyLabel;

  /// Distance and charge of the delivery (home delivery by distance only).
  final Widget? deliveryDetails;

  const _StoreCheckoutCard({
    super.key,
    required this.companyId,
    required this.company,
    required this.items,
    required this.bill,
    required this.deliveryType,
    required this.onDeliveryTypeChanged,
    this.enabled = true,
    required this.unavailableKeys,
    required this.voucherCtrl,
    required this.onApply,
    required this.onRemove,
    required this.applyLabel,
    this.deliveryDetails,
    this.voucherError,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final resolvedBill = bill;
    final storeName = items.isNotEmpty && items.first.companyName.isNotEmpty
        ? items.first.companyName
        : (company?.name.isNotEmpty == true
              ? company!.name
              : AppLocalizations.of(context).store2);
    final isHome = deliveryType == DeliveryType.homeDelivery;
    final isDesktop = context.screenWidth >= 600;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.8),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(isDesktop ? 18 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: (company?.logoUrl.trim().isNotEmpty ?? false)
                        ? Image.network(
                            company!.logoUrl.trim(),
                            width: 34,
                            height: 34,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.storefront,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                          )
                        : Icon(
                            Icons.storefront,
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                  ),
                ),
                AppSpacing.h10,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        storeName,
                        key: Key('checkout-store-name-$companyId'),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: isDesktop ? 16 : 14,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${items.length} ${items.length == 1 ? 'item' : 'items'}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            for (final item in items) _itemRow(context, item),
            AppSpacing.v12,

            // Per-shop delivery type, honouring the shop's settings.
            DeliveryTypeSelector(
              company: company,
              value: deliveryType,
              enabled: enabled,
              onChanged: onDeliveryTypeChanged,
            ),
            if (isHome &&
                company != null &&
                company!.minOrderAmount > 0 &&
                resolvedBill != null &&
                resolvedBill.subtotal < company!.minOrderAmount) ...[
              AppSpacing.v8,
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    AppSpacing.h8,
                    Expanded(
                      child: Text(
                        AppLocalizations.of(context).minOrderValueMsg(
                          '${company!.minOrderAmount.toInt()}',
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onErrorContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (isHome && deliveryDetails != null) ...[
              AppSpacing.v8,
              deliveryDetails!,
            ],
            AppSpacing.v12,

            // Self pickup: no address needed — where to collect instead.
            if (!isHome && company != null)
              PickupShopCard.fromCompany(company!)
            else if (!isHome)
              PickupShopCard(
                shopName: AppLocalizations.of(context).store2,
                address: '',
                phone: '',
                timings: '',
              ),
            if (!isHome) AppSpacing.v12,

            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: Key('checkout-voucher-field-$companyId'),
                    controller: voucherCtrl,
                    enabled: enabled,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: applyLabel,
                      isDense: true,
                      border: const OutlineInputBorder(),
                      errorText: voucherError,
                    ),
                  ),
                ),
                AppSpacing.h8,
                FilledButton.tonal(
                  key: Key('checkout-apply-$companyId'),
                  onPressed: enabled ? onApply : null,
                  child: Text(AppLocalizations.of(context).apply),
                ),
              ],
            ),
            if (resolvedBill?.voucher != null) ...[
              AppSpacing.v8,
              Chip(
                avatar: const Icon(Icons.local_offer, size: 16),
                label: Text(
                  '${resolvedBill!.voucher!.normalizedCode} · '
                  '− ${formatCurrency(resolvedBill.discount)}',
                ),
                deleteIcon: const Icon(Icons.close, size: 16),
                onDeleted: enabled ? onRemove : null,
                backgroundColor: AppColors.green.withValues(alpha: 0.12),
              ),
            ],
            if (resolvedBill != null) ...[
              AppSpacing.v10,
              _row(
                AppLocalizations.of(context).items4,
                formatCurrency(resolvedBill.subtotal),
              ),
              if (resolvedBill.discount > 0)
                _row(
                  AppLocalizations.of(context).discount,
                  '− ${formatCurrency(resolvedBill.discount)}',
                  color: AppColors.green.shade700,
                ),
              _row(
                AppLocalizations.of(context).delivery,
                formatCurrency(resolvedBill.deliveryCharge),
              ),
              const Divider(height: 14),
              _row(
                AppLocalizations.of(context).storeTotal,
                formatCurrency(resolvedBill.total),
                bold: true,
                color: theme.colorScheme.primary,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// One order line: image, name, variant/unit label, unit price, discount,
  /// add-ons, and line subtotal.
  Widget _itemRow(BuildContext context, CartItem item) {
    final unavailable = unavailableKeys.contains(item.cartKey);
    final isDesktop = context.screenWidth >= 600;
    final imageSize = isDesktop ? 56.0 : 42.0;
    final label = item.variantLabel.isNotEmpty
        ? '${item.variantLabel} × ${item.qty}'
        : (item.product.unitType.isNotEmpty && !item.isMeasuredLine
              ? '${item.qty} ${item.formattedUnitType}'
              : '× ${item.qty}');
    final unitSuffix = item.unitPriceLine == 'each'
        ? '/ ${item.formattedUnitType}'
        : item.unitPriceLine;
    final hasDiscount = item.lineDiscount > 0.009;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: isDesktop ? 6 : 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: imageSize,
              height: imageSize,
              child: AppProductImage.product(
                product: item.product,
                fit: BoxFit.cover,
                fallback: Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.shopping_bag_outlined,
                    size: 20,
                    color: AppColors.grey,
                  ),
                ),
              ),
            ),
          ),
          AppSpacing.h12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.product.name,
                  style: TextStyle(
                    fontSize: isDesktop ? 15 : 13.5,
                    fontWeight: FontWeight.w600,
                    decoration: unavailable ? TextDecoration.lineThrough : null,
                  ),
                ),
                AppSpacing.v3,
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      key: Key('checkout-item-variant-${item.cartKey}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: isDesktop ? 12 : 11.5,
                          color: Theme.of(context).colorScheme.onSurface
                              .withValues(alpha: 0.75),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      '${formatCurrency(item.effectivePrice)} $unitSuffix',
                      key: Key('checkout-item-unit-price-${item.cartKey}'),
                      style: TextStyle(
                        fontSize: isDesktop ? 12 : 11.5,
                        color: Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.6),
                      ),
                    ),
                    if (hasDiscount)
                      Container(
                        key: Key('checkout-item-discount-${item.cartKey}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.green.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'Save ${formatCurrency(item.lineDiscount)}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.green.shade800,
                          ),
                        ),
                      ),
                  ],
                ),
                if (item.addOns.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: AddOnLines(addOns: item.addOns),
                  ),
                if (unavailable)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      AppLocalizations.of(context).unavailable,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          AppSpacing.h12,
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatCurrency(item.lineTotal),
                key: Key('checkout-item-total-${item.cartKey}'),
                style: TextStyle(
                  fontSize: isDesktop ? 15 : 13.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (hasDiscount)
                Text(
                  formatCurrency(item.lineMrpTotal),
                  style: TextStyle(
                    fontSize: 11,
                    decoration: TextDecoration.lineThrough,
                    color: Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: 0.45),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
