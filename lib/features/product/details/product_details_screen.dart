import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/utils/favorite_actions.dart';
import 'package:myshop/core/utils/product_share.dart';
import 'package:myshop/core/widgets/quantity_input_dialog.dart';
import 'package:myshop/features/product/widgets/add_on_sheet.dart';
import 'package:myshop/features/product/widgets/product_discovery_sections.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/domain/product_pricing.dart';
import '../../../core/domain/quantity_validator.dart';
import '../../../core/domain/store_profile.dart';
import '../../../core/models/cart_item.dart';
import '../../../core/models/company.dart';
import '../../../core/models/product.dart';
import '../../../core/models/review.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/cart_notification.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/app_product_image.dart';
import '../../../core/widgets/back_to_admin_button.dart';
import '../../../core/widgets/collapsible_section.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/modern_shimmer.dart';
import '../../auth/widgets/auth_bottom_sheet.dart';
import '../../checkout/cart/cart_cubit.dart';
import '../../checkout/cart/wishlist_cubit.dart';
import '../../marketplace/widgets/web_header.dart';
import '../../reviews/widgets/product_reviews_list.dart';

/// Product Detail Page (Section 17.3).
///
/// Layout (top to bottom): gallery, name, price, stock label, SKU,
/// Select Variant, quantity, collapsible Highlights, collapsible
/// All Details sections and the add-to-cart / buy-now bar. Every details
/// block is collapsed by default and the selected variant drives the price,
/// stock label and SKU shown above it.
class ProductDetailsScreen extends StatefulWidget {
  final String productId;
  final String? shopId;
  const ProductDetailsScreen({super.key, required this.productId, this.shopId});

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  Product? _product;
  Company? _company;
  bool _mismatchedShop = false;
  int _qty = 1;
  bool _loading = true;
  int _selectedImageIndex = 0;
  int _selectedVariantIndex = -1;

  late PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _selectedImageIndex);
    _load();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ProductDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId ||
        oldWidget.shopId != widget.shopId) {
      _selectedImageIndex = 0;
      _selectedVariantIndex = -1;
      _qty = 1;
      _loading = true;
      _pageController.dispose();
      _pageController = PageController(initialPage: 0);
      _load();
    }
  }

  Future<void> _load() async {
    var p = await repo.product(widget.productId);
    // An unpublished product is hidden from shoppers, even by direct link
    // (only the shop's own admin may open it, to check it).
    if (p != null && !p.isPublished) {
      final me = AuthSession.currentUser;
      final ownAdmin = me != null && me.isAdmin && me.companyId == p.companyId;
      if (!ownAdmin) p = null;
    }
    // The same for a product of a closed shop or of a shop whose plan has
    // expired: not shown to shoppers, even by direct link.
    final c = p == null ? null : await repo.company(p.companyId);
    if (p != null && c != null && !c.isVisibleToShoppers()) {
      final me = AuthSession.currentUser;
      final ownAdmin = me != null && me.isAdmin && me.companyId == p.companyId;
      if (!ownAdmin) p = null;
    }
    final needsShopCheck =
        widget.shopId != null && widget.shopId!.trim().isNotEmpty;
    if (p != null && !needsShopCheck && mounted) {
      // Nothing to verify against the store: draw the product now and let
      // the store name arrive after, instead of waiting for both in turn.
      final shown = p;
      setState(() {
        _product = shown;
        _applyProductDefaults(shown);
        _loading = false;
      });
    }
    bool mismatched = false;
    if (p != null) {
      if (widget.shopId != null && widget.shopId!.trim().isNotEmpty) {
        final targetShop = widget.shopId!.trim();
        final matches =
            p.companyId == targetShop ||
            (c != null && (c.id == targetShop || c.slug == targetShop));
        if (!matches) {
          mismatched = true;
        }
      }
    }
    if (mounted) {
      setState(() {
        _product = p;
        _company = c;
        _mismatchedShop = mismatched;
        if (p != null && (needsShopCheck || _loading)) {
          _applyProductDefaults(p);
        }
        _loading = false;
      });
    }
  }

  /// Starting quantity and pre-selected pack size of a freshly loaded product.
  void _applyProductDefaults(Product p) {
    if (p.variants.isNotEmpty && _selectedVariantIndex == -1) {
      // Pre-select the product's own pack size ("1 kg" of a 1 kg
      // product) — never an arbitrary first chip.
      _selectedVariantIndex = p.defaultVariantIndex;
    }
    _qty = ProductPricing.effectiveMinQty(minQty: p.minimumQuantity);
  }

  void _selectVariantIndex(Product p, int index) {
    setState(() {
      _selectedVariantIndex = index;
      final effMin = ProductPricing.effectiveMinQty(minQty: p.minimumQuantity);
      if (_qty < effMin) {
        _qty = effMin;
      }
    });
  }

  ProductVariant? get _selectedVariant {
    final p = _product;
    if (p == null || p.variants.isEmpty) return null;
    if (_selectedVariantIndex >= 0 &&
        _selectedVariantIndex < p.variants.length) {
      return p.variants[_selectedVariantIndex];
    }
    return p.variants.first;
  }

  @override
  Widget build(BuildContext context) {
    void handleBack() {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else if (_company != null && _company!.slug.isNotEmpty) {
        context.go(AppRoutes.companyPath(_company!.slug));
      } else {
        context.go(AppRoutes.home);
      }
    }

    Widget wrapWithPopScope(Widget child) {
      final canPop = Navigator.of(context).canPop();
      return PopScope(
        canPop: canPop,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) {
            handleBack();
          }
        },
        child: child,
      );
    }

    if (_loading) {
      return wrapWithPopScope(
        Scaffold(
          backgroundColor: AppColors.white,
          appBar: AppBar(leading: BackButton(onPressed: handleBack)),
          body: const M3ProductDetailSkeleton(),
        ),
      );
    }

    if (_mismatchedShop) {
      return wrapWithPopScope(
        Scaffold(
          appBar: AppBar(leading: BackButton(onPressed: handleBack)),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.store_mall_directory_outlined,
                    size: 56,
                    color: AppColors.orange,
                  ),
                  AppSpacing.v12,
                  Text(
                    AppLocalizations.of(context).productNotAtStore,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  AppSpacing.v8,
                  Text(
                    AppLocalizations.of(context).productOtherMerchant,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.grey.shade600,
                    ),
                  ),
                  AppSpacing.v16,
                  ElevatedButton(
                    onPressed: handleBack,
                    child: Text(AppLocalizations.of(context).backToStore),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_product == null) {
      return wrapWithPopScope(
        Scaffold(
          appBar: AppBar(leading: BackButton(onPressed: handleBack)),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 56,
                    color: AppColors.grey,
                  ),
                  AppSpacing.v12,
                  Text(
                    AppLocalizations.of(context).productNotFound,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  AppSpacing.v8,
                  Text(
                    AppLocalizations.of(context).productNoLongerAvailable,
                    key: const Key('product-unavailable-message'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.grey.shade600,
                    ),
                  ),
                  AppSpacing.v8,
                  TextButton(
                    onPressed: handleBack,
                    child: Text(AppLocalizations.of(context).goBack),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final p = _product!;
    final symbol = _company?.currencySymbol ?? '₹';
    final selectedVariant = _selectedVariant;
    final unitSellingPrice = ProductPricing.effectiveUnitPriceForQty(
      p,
      _qty,
      selectedVariant,
    );
    final unitMrpPrice = ProductPricing.unitMrp(p, selectedVariant);
    final effectivePrice = ProductPricing.totalForProductQuantity(
      p,
      _qty,
      selectedVariant,
    );
    final effectiveMrp = ProductPricing.totalForQuantity(
      unitPrice: unitMrpPrice,
      qty: _qty,
    );
    final activeDiscountTier = ProductPricing.applicableTier(
      p,
      _qty,
      selectedVariant,
    );
    final showDiscountTiers =
        p.discountTiers.isNotEmpty &&
        (selectedVariant == null || selectedVariant.priceOverride <= 0);
    final trackedStock = selectedVariant != null
        ? (selectedVariant.isUnlimitedStock ? null : selectedVariant.stockQty)
        : (p.isUnlimitedStock ? null : p.stockQty);
    final effectiveMaxQty = ProductPricing.maxPurchasableQty(
      trackedStock: trackedStock,
      minQty: p.minimumQuantity,
      cap: p.discountTiers.fold<int>(
        999,
        (maxVal, t) => t.minQty > maxVal ? t.minQty : maxVal,
      ),
    );
    final unitDisplay = _variantDisplay(selectedVariant, p);
    final unitText = _unitTextOf(selectedVariant, p);
    final skuText = _skuOf(selectedVariant, p);
    final uType =
        (selectedVariant != null && selectedVariant.unitType.isNotEmpty)
        ? selectedVariant.unitType
        : p.unitType;
    final perUnitNote = (!p.isMeasuredProduct && uType.isNotEmpty)
        ? (_qty > 1
              ? '${formatCurrency(unitSellingPrice, symbol: symbol)} / '
                    '${CartUnit.singularUnitType(uType)} '
                    '• Total for $_qty ${CartUnit.formatUnitType(uType)}'
              : '${formatCurrency(unitSellingPrice, symbol: symbol)} / '
                    '${CartUnit.singularUnitType(uType)}')
        : '';
    final effectiveMinQty = ProductPricing.effectiveMinQty(
      minQty: p.minimumQuantity,
    );
    final isDesktop = context.isDesktop;

    return wrapWithPopScope(
      Scaffold(
        appBar: isDesktop
            ? const PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: WebHeader(currentIndex: -1),
              )
            : AppBar(
                leading: BackButton(onPressed: handleBack),
                backgroundColor: AppColors.white,
                elevation: 0,
                actions: [
                  _shareButton(p),
                  // Like / unlike, right where the shopper is looking.
                  FavoriteButton(product: p),
                  const BackToAdminButton(),
                ],
              ),
        body: isDesktop
            ? SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 20,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Breadcrumbs
                    _buildBreadcrumbs(context, p),
                    AppSpacing.v18,

                    // 2-Column Responsive Layout
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left Column: Product Gallery
                        Expanded(flex: 5, child: _desktopGallery(p)),
                        AppSpacing.h36,

                        // Right Column: Product Information & Purchase Box
                        Expanded(
                          flex: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // 2. Name
                              Text(
                                p.name,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                              ),
                              if (_company != null &&
                                  _company!.name.isNotEmpty) ...[
                                AppSpacing.v4,
                                Text(
                                  AppLocalizations.of(context)
                                      .soldByLabel(_company!.name),
                                  key: const Key(
                                    'product-sold-by-company-desktop',
                                  ),
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                              AppSpacing.v8,

                              // Rating and Reviews
                              _buildRatingRow(context, p),
                              AppSpacing.v14,

                              // 3. Price
                              _PriceRow(
                                price: effectivePrice,
                                mrp: effectiveMrp,
                                symbol: symbol,
                              ),
                              if (perUnitNote.isNotEmpty) ...[
                                AppSpacing.v4,
                                KeyedSubtree(
                                  key: const Key('product-per-unit-price'),
                                  child: Text(
                                    perUnitNote,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                  ),
                                ),
                              ],
                              if (showDiscountTiers) ...[
                                AppSpacing.v8,
                                _QuantityDiscountTiersSection(
                                  tiers: p.discountTiers,
                                  activeTier: activeDiscountTier,
                                  unitMrp: unitMrpPrice,
                                  unitType: uType,
                                  symbol: symbol,
                                  minQty: effectiveMinQty,
                                  maxQty: effectiveMaxQty,
                                  onSelectTierQty: (q) =>
                                      setState(() => _qty = q),
                                ),
                              ],
                              if (unitText.isNotEmpty ||
                                  skuText.isNotEmpty) ...[
                                AppSpacing.v6,
                                Row(
                                  children: [
                                    if (unitText.isNotEmpty)
                                      KeyedSubtree(
                                        key: const Key('product-unit-type'),
                                        child: Text(
                                          unitText,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.grey.shade700,
                                          ),
                                        ),
                                      ),
                                    if (unitText.isNotEmpty &&
                                        skuText.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        child: Text(
                                          '•',
                                          style: TextStyle(
                                            color: AppColors.grey.shade400,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    if (skuText.isNotEmpty)
                                      KeyedSubtree(
                                        key: const Key('product-sku'),
                                        child: Text(
                                          AppLocalizations.of(context)
                                              .sku3(skuText),
                                          style: TextStyle(
                                            color: AppColors.grey.shade600,
                                            fontSize: 13,
                                            fontFamily: 'monospace',
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                              AppSpacing.v12,

                              // 4. Stock label
                              _StockLabel(
                                key: ValueKey('stock-$unitDisplay'),
                                inStock: selectedVariant != null
                                    ? selectedVariant.isAvailableForMinQty(
                                        effectiveMinQty,
                                      )
                                    : QuantityValidator.isProductAvailable(p),
                                isUnlimited:
                                    selectedVariant?.isUnlimitedStock ??
                                    p.isUnlimitedStock,
                                stock: selectedVariant?.stockQty ?? p.stockQty,
                                minQuantity: effectiveMinQty,
                              ),

                              // 5. Select Variant
                              if (p.variants.isNotEmpty) ...[
                                AppSpacing.v18,
                                _VariantPicker(
                                  product: p,
                                  symbol: symbol,
                                  selectedIndex: _selectedVariantIndex,
                                  onSelected: (i) => _selectVariantIndex(p, i),
                                ),
                              ],

                              // Desktop Buy Box Card
                              AppSpacing.v20,
                              Card(
                                elevation: 0,
                                color:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? AppColors.slate800
                                    : AppColors.slate50,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color:
                                        Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppColors.slate700
                                        : AppColors.slate200,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: _desktopBuyBox(
                                    p,
                                    symbol,
                                    selectedVariant,
                                  ),
                                ),
                              ),
                              AppSpacing.v18,

                              // 6. Highlights (collapsible)
                              ..._highlightsBlocks(p),

                              // 9. All Details (each collapsible)
                              ..._allDetailsBlocks(p),

                              // Spec tables & policy
                              ..._specAndPolicyBlocks(p),
                            ],
                          ),
                        ),
                      ],
                    ),

                    // Related Products: More from this Category
                    _buildRelatedProductsSection(p),
                  ],
                ),
              )
            : Column(
                children: [
                  Expanded(
                    child: ListView(
                      scrollCacheExtent: const ScrollCacheExtent.pixels(1000),
                      children: [
                        _gallery(p),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // ------------------------------------------------ 2. Name
                              Text(
                                p.name,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              if (_company != null &&
                                  _company!.name.isNotEmpty) ...[
                                AppSpacing.v4,
                                Text(
                                  AppLocalizations.of(context)
                                      .soldByLabel(_company!.name),
                                  key: const Key(
                                    'product-sold-by-company-mobile',
                                  ),
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                              AppSpacing.v10,

                              // ----------------------------------------------- 3. Price
                              _PriceRow(
                                price: effectivePrice,
                                mrp: effectiveMrp,
                                symbol: symbol,
                              ),
                              if (perUnitNote.isNotEmpty) ...[
                                AppSpacing.v4,
                                KeyedSubtree(
                                  key: const Key('product-per-unit-price'),
                                  child: Text(
                                    perUnitNote,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                  ),
                                ),
                              ],
                              if (showDiscountTiers) ...[
                                AppSpacing.v8,
                                _QuantityDiscountTiersSection(
                                  tiers: p.discountTiers,
                                  activeTier: activeDiscountTier,
                                  unitMrp: unitMrpPrice,
                                  unitType: uType,
                                  symbol: symbol,
                                  minQty: effectiveMinQty,
                                  maxQty: effectiveMaxQty,
                                  onSelectTierQty: (q) =>
                                      setState(() => _qty = q),
                                ),
                              ],
                              if (unitText.isNotEmpty ||
                                  skuText.isNotEmpty) ...[
                                AppSpacing.v6,
                                Row(
                                  children: [
                                    if (unitText.isNotEmpty)
                                      KeyedSubtree(
                                        key: const Key('product-unit-type'),
                                        child: Text(
                                          unitText,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.grey.shade700,
                                          ),
                                        ),
                                      ),
                                    if (unitText.isNotEmpty &&
                                        skuText.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        child: Text(
                                          '•',
                                          style: TextStyle(
                                            color: AppColors.grey.shade400,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    if (skuText.isNotEmpty)
                                      KeyedSubtree(
                                        key: const Key('product-sku'),
                                        child: Text(
                                          AppLocalizations.of(context)
                                              .sku3(skuText),
                                          style: TextStyle(
                                            color: AppColors.grey.shade600,
                                            fontSize: 12.5,
                                            fontFamily: 'monospace',
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                              AppSpacing.v10,

                              // ------------------------------------------ 4. Stock label
                              _StockLabel(
                                key: ValueKey('stock-$unitDisplay'),
                                inStock: selectedVariant != null
                                    ? selectedVariant.isAvailableForMinQty(
                                        effectiveMinQty,
                                      )
                                    : QuantityValidator.isProductAvailable(p),
                                isUnlimited:
                                    selectedVariant?.isUnlimitedStock ??
                                    p.isUnlimitedStock,
                                stock: selectedVariant?.stockQty ?? p.stockQty,
                                minQuantity: effectiveMinQty,
                              ),

                              // ------------------------------------- 5. Select Variant
                              if (p.variants.isNotEmpty) ...[
                                AppSpacing.v18,
                                _VariantPicker(
                                  product: p,
                                  symbol: symbol,
                                  selectedIndex: _selectedVariantIndex,
                                  onSelected: (i) => _selectVariantIndex(p, i),
                                ),
                              ],

                              // -------------------------- 6. Highlights (collapsible)
                              ..._highlightsBlocks(p),

                              // --------------------- 9. All Details (each collapsible)
                              ..._allDetailsBlocks(p),

                              // Spec tables & policy, folded into the same collapsible
                              // treatment so nothing dominates the page.
                              ..._specAndPolicyBlocks(p),

                              // What other customers said about this product.
                              AppSpacing.v8,
                              Text(
                                AppLocalizations.of(context)
                                    .customerReviewsTitle,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              AppSpacing.v8,
                              ProductReviewsList(
                                key: ValueKey('reviews-${p.id}'),
                                productId: p.id,
                                companyId: p.companyId,
                              ),
                              AppSpacing.v16,

                              // Related Products (Mobile)
                              _buildRelatedProductsSection(p),
                              AppSpacing.v24,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ------------------------------------------ 10. Add to cart / Buy now
                  _bottomBar(p, symbol, selectedVariant),
                ],
              ),
      ),
    );
  }

  // -------------------------------------------------------------- Helpers --

  String _variantDisplay(ProductVariant? variant, Product p) {
    if (variant != null) {
      if (variant.title.isNotEmpty) return variant.title;
      if (variant.size.isNotEmpty) return variant.size;
      if (variant.attributes.isNotEmpty) {
        return variant.attributes.values.join(' / ');
      }
    }
    if (p.unitType.isNotEmpty) {
      return ProductPricing.displayUnitLabel(p);
    }
    return p.name;
  }

  String _unitTextOf(ProductVariant? variant, Product p) {
    return ProductPricing.displayUnitLabel(p, variant);
  }

  String _skuOf(ProductVariant? variant, Product p) {
    final vs = variant?.sku.trim() ?? '';
    return vs.isNotEmpty ? vs : p.sku.trim();
  }

  // ------------------------------------------------- Highlights & details --

  List<Widget> _highlightsBlocks(Product p) {
    // Rows with a value render even without a title (migrated legacy
    // highlights land as value-only rows).
    final highlights = p.sortedHighlights.where((h) => h.isUsable).toList();
    final legacy = p.subDetails.trim();

    // Legacy fallback: old products only carry a highlights string.
    if (highlights.isEmpty && legacy.isEmpty) return const [];

    final content = highlights.isEmpty
        ? Text(legacy, style: const TextStyle(fontSize: 13.5, height: 1.45))
        : Column(
            children: [
              for (final h in highlights)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(
                          h.title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.grey.shade600,
                          ),
                        ),
                      ),
                      AppSpacing.h12,
                      Expanded(
                        flex: 3,
                        child: Text(
                          h.value,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );

    return [
      AppSpacing.v8,
      CollapsibleSection(
        title: AppLocalizations.of(context).highlights,
        child: content,
      ),
    ];
  }

  List<Widget> _allDetailsBlocks(Product p) {
    var sections = p.sortedAllDetails.where((s) => !s.isEmptyContent).toList();

    // Legacy fallback: a plain description becomes one text section.
    if (sections.isEmpty && p.details.trim().isNotEmpty) {
      sections = [
        DetailSection(
          title: AppLocalizations.of(context).description,
          type: DetailSectionType.text,
          text: p.details.trim(),
        ),
      ];
    }
    if (sections.isEmpty) return const [];

    return [
      AppSpacing.v4,
      for (final section in sections) ...[
        CollapsibleSection(
          title: section.title.isEmpty
              ? AppLocalizations.of(context).details
              : section.title,
          child: section.isKeyValue
              ? KeyValueTable(
                  rows: [
                    for (final item in section.sortedItems)
                      (title: item.title, value: item.value),
                  ],
                )
              : ExpandableText(text: section.text.trim()),
        ),
      ],
    ];
  }

  List<Widget> _specAndPolicyBlocks(Product p) {
    final blocks = <Widget>[];

    if (p.specifications.isNotEmpty) {
      blocks
        ..add(AppSpacing.v4)
        ..add(
          CollapsibleSection(
            title: AppLocalizations.of(context).specifications,
            child: KeyValueTable(
              rows: [
                for (final s in p.specifications)
                  (title: s.key, value: s.value),
              ],
            ),
          ),
        );
    }

    if (p.policy.trim().isNotEmpty) {
      blocks
        ..add(AppSpacing.v4)
        ..add(
          CollapsibleSection(
            title: AppLocalizations.of(context).deliveryPolicies,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.local_shipping_outlined,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                AppSpacing.h10,
                Expanded(
                  child: Text(
                    p.policy,
                    style: const TextStyle(fontSize: 13.5, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
        );
    }

    return blocks;
  }

  // ---------------------------------------------------------------- Gallery --

  Widget _gallery(Product p) => RepaintBoundary(child: _galleryBody(p));

  Widget _galleryBody(Product p) {
    final scheme = Theme.of(context).colorScheme;
    final images = p.images.isEmpty ? [''] : p.images;
    final isMultiple = images.length > 1;
    final maxCarouselHeight = MediaQuery.of(context).size.height * 0.7;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        children: [
          // Main Carousel Card with Rounded Border (16:9 ratio, max 70% height)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxCarouselHeight),
            child: Container(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: AspectRatio(
                  aspectRatio: 3 / 2,
                  child: Stack(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => FullScreenGallery(
                              images: images,
                              initialIndex: _selectedImageIndex,
                            ),
                            fullscreenDialog: true,
                          ),
                        ),
                        child: PageView.builder(
                          itemCount: images.length,
                          controller: _pageController,
                          onPageChanged: (i) =>
                              setState(() => _selectedImageIndex = i),
                          itemBuilder: (context, i) {
                            final url = images[i].trim();
                            if (url.isEmpty) {
                              return Center(
                                child: Icon(
                                  Icons.image_outlined,
                                  size: 72,
                                  color: scheme.primary.withValues(alpha: 0.5),
                                ),
                              );
                            }
                            return AppProductImage(
                              url: url,
                              fit: BoxFit.cover,
                              fallback: Center(
                                child: Icon(
                                  Icons.broken_image,
                                  size: 64,
                                  color: scheme.outlineVariant,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      if (isMultiple)
                        Positioned(
                          bottom: 10,
                          right: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '${_selectedImageIndex + 1}/${images.length}',
                              style: const TextStyle(
                                color: AppColors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Thumbnail List underneath
          if (isMultiple) ...[
            AppSpacing.v10,
            SizedBox(
              height: 58,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: images.length,
                separatorBuilder: (context, index) => AppSpacing.h8,
                itemBuilder: (context, i) {
                  final url = images[i].trim();
                  final isSelected = _selectedImageIndex == i;
                  return GestureDetector(
                    onTap: () {
                      _pageController.animateToPage(
                        i,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeInOut,
                      );
                      setState(() => _selectedImageIndex = i);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 58,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: isSelected
                              ? scheme.primary
                              : scheme.outlineVariant.withValues(alpha: 0.4),
                          width: isSelected ? 2.5 : 1,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        color: scheme.surface,
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: scheme.primary.withValues(alpha: 0.25),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: url.isEmpty
                          ? const Icon(
                              Icons.image_outlined,
                              color: AppColors.grey,
                              size: 20,
                            )
                          : AppProductImage(
                              url: url,
                              fit: BoxFit.cover,
                              borderRadius: BorderRadius.circular(8),
                              fallback: const Icon(
                                Icons.broken_image,
                                size: 18,
                                color: AppColors.grey,
                              ),
                            ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------- Bottom bar --

  Widget _bottomBar(Product p, String symbol, ProductVariant? selectedVariant) {
    final l10n = AppLocalizations.of(context);
    final activeVariant = _selectedVariant ?? selectedVariant;
    final minQty = ProductPricing.effectiveMinQty(minQty: p.minimumQuantity);
    final inStock = activeVariant != null
        ? activeVariant.isAvailableForMinQty(minQty)
        : QuantityValidator.isProductAvailable(p);
    final canPurchase = inStock;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        boxShadow: const [
          BoxShadow(
            color: AppColors.black12,
            blurRadius: 8,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        // Admin Shopper Preview Mode: read-only experience, no purchase actions.
        child: AuthSession.isAdminPreview
            ? Container(
                key: const Key('admin-preview-readonly-banner'),
                height: _bottomBarControlHeight,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.visibility_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Admin Preview Mode (Read-Only)',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : SizedBox(
                height: _bottomBarControlHeight,
                child: Row(
                  children: [
                    _qtyPicker(
                      enabled: canPurchase,
                      height: _bottomBarControlHeight,
                      compact: true,
                    ),
                    AppSpacing.h10,
                    Expanded(
                      child: OutlinedButton(
                        style: _bottomBarButtonStyle(),
                        onPressed: canPurchase
                            ? () {
                                Future<void> doAddToCart() async {
                                  final currentVariant =
                                      _selectedVariant ?? selectedVariant;
                                  final choice = await AddOnSheet.pick(
                                    context,
                                    product: p,
                                    variant: currentVariant,
                                    qty: _qty,
                                    symbol: symbol,
                                  );
                                  if (choice == null || !mounted) return;
                                  context.read<CartCubit>().add(
                                    p,
                                    variant: currentVariant,
                                    company: _company,
                                    qty: choice.qty,
                                    addOns: choice.addOns,
                                  );
                                  final label = currentVariant?.label ?? '';
                                  showAddToCartNotification(
                                    context,
                                    productName: p.name,
                                    variantLabel: label,
                                  );
                                }

                                if (AuthSession.currentUser == null) {
                                  AuthBottomSheet.show(
                                    context,
                                    onAuthenticated: doAddToCart,
                                  );
                                } else {
                                  doAddToCart();
                                }
                              }
                            : null,
                        child: _bottomBarLabel(
                          !canPurchase ? l10n.outOfStock2 : l10n.addToCart,
                        ),
                      ),
                    ),
                    AppSpacing.h8,
                    Expanded(
                      child: FilledButton(
                        style: _bottomBarButtonStyle(),
                        onPressed: canPurchase
                            ? () {
                                Future<void> doBuyNow() async {
                                  final currentVariant =
                                      _selectedVariant ?? selectedVariant;
                                  final choice = await AddOnSheet.pick(
                                    context,
                                    product: p,
                                    variant: currentVariant,
                                    qty: _qty,
                                    symbol: symbol,
                                    action: AddOnAction.buyNow,
                                  );
                                  if (choice == null || !mounted) return;
                                  // Direct order carries the SELECTED variant snapshot.
                                  final directItem = CartItem.fromSelection(
                                    companyId: _company?.id ?? p.companyId,
                                    companyName: _company?.name ?? '',
                                    product: p,
                                    selectedVariant: currentVariant,
                                    qty: choice.qty,
                                    addOns: choice.addOns,
                                  );
                                  context.push(
                                    AppRoutes.checkout,
                                    extra: directItem,
                                  );
                                }

                                if (AuthSession.currentUser == null) {
                                  AuthBottomSheet.show(
                                    context,
                                    onAuthenticated: doBuyNow,
                                  );
                                } else {
                                  doBuyNow();
                                }
                              }
                            : null,
                        child: _bottomBarLabel(l10n.buyNow),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  /// Height shared by the quantity box and the two buttons of the bottom bar.
  static const double _bottomBarControlHeight = 52;

  ButtonStyle _bottomBarButtonStyle() => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(0, _bottomBarControlHeight)),
    maximumSize: const WidgetStatePropertyAll(
      Size(double.infinity, _bottomBarControlHeight),
    ),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );

  /// A button label that stays on one line: it shrinks a little before it
  /// would wrap.
  Widget _bottomBarLabel(String text) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    ),
  );

  Widget _qtyPicker({
    bool enabled = true,
    double? height,
    bool compact = false,
  }) {
    final p = _product;
    final activeVariant = _selectedVariant;
    final minQty = ProductPricing.effectiveMinQty(
      minQty: p?.minimumQuantity ?? 1,
    );
    final int? maxStock = activeVariant != null
        ? (activeVariant.isUnlimitedStock ? null : activeVariant.stockQty)
        : (p != null && !p.isUnlimitedStock ? p.stock : null);
    final unitLabel = p != null ? CartUnit.formatUnitType(p.unitType) : 'Unit';

    final borderColor = enabled
        ? AppColors.grey.shade300
        : AppColors.grey.shade200;
    final bgColor = enabled ? null : AppColors.grey.shade100;
    final iconColor = enabled ? null : AppColors.grey.shade400;
    final textColor = enabled ? AppColors.black87 : AppColors.grey.shade400;

    // The compact form (the phone's bottom bar) is a little narrower, so the
    // two buttons beside it keep room for their labels.
    final stepperPadding = compact ? EdgeInsets.zero : null;
    final stepperSize = compact
        ? const BoxConstraints.tightFor(width: 38, height: 38)
        : null;

    return Container(
      height: height,
      alignment: height == null ? null : Alignment.center,
      decoration: BoxDecoration(
        color: bgColor,
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const Key('quantity-decrement-btn'),
            padding: stepperPadding,
            constraints: stepperSize,
            icon: Icon(Icons.remove, color: iconColor),
            onPressed: enabled
                ? () {
                    if (_qty <= minQty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            AppLocalizations.of(context)
                                .minPurchaseQty('$minQty'),
                          ),
                          duration: const Duration(seconds: 2),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      return;
                    }
                    setState(() => _qty--);
                  }
                : null,
          ),
          InkWell(
            key: const Key('quantity-selector-text'),
            borderRadius: BorderRadius.circular(6),
            onTap: enabled
                ? () async {
                    final entered = await QuantityInputDialog.show(
                      context: context,
                      initialQuantity: _qty,
                      minQuantity: minQty,
                      maxStock: maxStock,
                      productName: p?.name,
                      unitLabel: unitLabel,
                    );
                    if (entered != null && mounted) {
                      setState(() => _qty = entered);
                    }
                  }
                : null,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 4 : 10,
                vertical: 8,
              ),
              child: Text(
                '$_qty',
                key: const Key('product-details-qty-value'),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: textColor,
                ),
              ),
            ),
          ),
          IconButton(
            key: const Key('quantity-increment-btn'),
            padding: stepperPadding,
            constraints: stepperSize,
            icon: Icon(Icons.add, color: iconColor),
            onPressed: enabled
                ? () {
                    if (maxStock != null && _qty >= maxStock) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            AppLocalizations.of(context)
                                .qtyExceedsStock('$maxStock'),
                          ),
                          duration: const Duration(seconds: 2),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      return;
                    }
                    setState(() => _qty++);
                  }
                : null,
          ),
        ],
      ),
    );
  }

  Widget _desktopGallery(Product p) {
    final scheme = Theme.of(context).colorScheme;
    final images = p.images.isEmpty ? [''] : p.images;
    final isMultiple = images.length > 1;
    final soldOut = !p.isInStock;

    WishlistCubit? wishlistCubit;
    try {
      wishlistCubit = context.watch<WishlistCubit>();
    } catch (_) {}
    final inWishlist = wishlistCubit?.state.contains(p.id) ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Primary Image Card
        Container(
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
              width: 1.5,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color.fromRGBO(0, 0, 0, 0.04),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: AspectRatio(
            aspectRatio: 1.05,
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => FullScreenGallery(
                        images: images,
                        initialIndex: _selectedImageIndex,
                      ),
                      fullscreenDialog: true,
                    ),
                  ),
                  child: PageView.builder(
                    itemCount: images.length,
                    controller: _pageController,
                    onPageChanged: (i) =>
                        setState(() => _selectedImageIndex = i),
                    itemBuilder: (context, i) {
                      final url = images[i].trim();
                      if (url.isEmpty) {
                        return Center(
                          child: Icon(
                            Icons.image_outlined,
                            size: 80,
                            color: scheme.primary.withValues(alpha: 0.4),
                          ),
                        );
                      }
                      return AppProductImage(
                        url: url,
                        fit: BoxFit.contain,
                        fallback: Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            size: 72,
                            color: scheme.outlineVariant,
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // Wishlist Button (Top Right)
                Positioned(
                  top: 14,
                  right: 14,
                  child: Material(
                    color: AppColors.white.withValues(alpha: 0.92),
                    shape: const CircleBorder(),
                    elevation: 3,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        FavoriteActions.toggle(context, p);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          inWishlist
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: inWishlist
                              ? AppColors.primary
                              : AppColors.slate500,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),

                // Sold Out Veil
                if (soldOut)
                  Positioned.fill(
                    child: Container(
                      color: AppColors.white.withValues(alpha: 0.7),
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.errorDeep,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          AppLocalizations.of(context).outOfStockCaps,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.white,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Thumbnails Strip underneath
        if (isMultiple) ...[
          AppSpacing.v14,
          SizedBox(
            height: 72,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: images.length,
              separatorBuilder: (context, index) => AppSpacing.h10,
              itemBuilder: (context, i) {
                final url = images[i].trim();
                final isSelected = _selectedImageIndex == i;
                return MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () {
                      _pageController.animateToPage(
                        i,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeInOut,
                      );
                      setState(() => _selectedImageIndex = i);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 72,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primary
                              : scheme.outlineVariant.withValues(alpha: 0.4),
                          width: isSelected ? 2.5 : 1,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        color: AppColors.white,
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.25,
                                  ),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: url.isEmpty
                          ? const Center(
                              child: Icon(
                                Icons.image_outlined,
                                size: 24,
                                color: AppColors.grey,
                              ),
                            )
                          : AppProductImage(
                              url: url,
                              fit: BoxFit.cover,
                              fallback: const Center(
                                child: Icon(
                                  Icons.broken_image,
                                  size: 24,
                                  color: AppColors.grey,
                                ),
                              ),
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _desktopBuyBox(
    Product p,
    String symbol,
    ProductVariant? selectedVariant,
  ) {
    final l10n = AppLocalizations.of(context);
    final activeVariant = _selectedVariant ?? selectedVariant;
    final minQty = ProductPricing.effectiveMinQty(minQty: p.minimumQuantity);
    final inStock = activeVariant != null
        ? activeVariant.isAvailableForMinQty(minQty)
        : QuantityValidator.isProductAvailable(p);
    final canPurchase = inStock;

    WishlistCubit? wishlistCubit;
    try {
      wishlistCubit = context.watch<WishlistCubit>();
    } catch (_) {}
    final inWishlist = wishlistCubit?.state.contains(p.id) ?? false;

    if (AuthSession.isAdminPreview) {
      return Container(
        key: const Key('desktop-admin-preview-readonly-banner'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.visibility_outlined, size: 18, color: AppColors.primary),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Admin Preview Mode (Read-Only)',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        _qtyPicker(enabled: canPurchase),
        AppSpacing.h14,
        Expanded(
          child: OutlinedButton(
            key: const Key('desktop-add-to-cart-btn'),
            onPressed: canPurchase
                ? () {
                    Future<void> doAddToCart() async {
                      final currentVariant =
                          _selectedVariant ?? selectedVariant;
                      final choice = await AddOnSheet.pick(
                        context,
                        product: p,
                        variant: currentVariant,
                        qty: _qty,
                        symbol: symbol,
                      );
                      if (choice == null || !mounted) return;
                      context.read<CartCubit>().add(
                        p,
                        variant: currentVariant,
                        company: _company,
                        qty: choice.qty,
                        addOns: choice.addOns,
                      );
                      final label = currentVariant?.label ?? '';
                      showAddToCartNotification(
                        context,
                        productName: p.name,
                        variantLabel: label,
                      );
                    }

                    if (AuthSession.currentUser == null) {
                      AuthBottomSheet.show(
                        context,
                        onAuthenticated: doAddToCart,
                      );
                    } else {
                      doAddToCart();
                    }
                  }
                : null,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(!canPurchase ? l10n.outOfStock2 : l10n.addToCart),
          ),
        ),
        AppSpacing.h10,
        Expanded(
          child: FilledButton.icon(
            key: const Key('desktop-buy-now-btn'),
            onPressed: canPurchase
                ? () {
                    Future<void> doBuyNow() async {
                      final currentVariant =
                          _selectedVariant ?? selectedVariant;
                      final choice = await AddOnSheet.pick(
                        context,
                        product: p,
                        variant: currentVariant,
                        qty: _qty,
                        symbol: symbol,
                        action: AddOnAction.buyNow,
                      );
                      if (choice == null || !mounted) return;
                      final directItem = CartItem.fromSelection(
                        companyId: _company?.id ?? p.companyId,
                        companyName: _company?.name ?? '',
                        product: p,
                        selectedVariant: currentVariant,
                        qty: choice.qty,
                        addOns: choice.addOns,
                      );
                      context.push(AppRoutes.checkout, extra: directItem);
                    }

                    if (AuthSession.currentUser == null) {
                      AuthBottomSheet.show(context, onAuthenticated: doBuyNow);
                    } else {
                      doBuyNow();
                    }
                  }
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.slate800,
              foregroundColor: AppColors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.flash_on_rounded, size: 20),
            label: Text(
              l10n.buyNow,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
        ),
        AppSpacing.h10,
        IconButton.filledTonal(
          onPressed: () {
            FavoriteActions.toggle(context, p);
          },
          icon: Icon(
            inWishlist ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: inWishlist ? AppColors.primary : AppColors.grey.shade700,
          ),
          style: IconButton.styleFrom(
            padding: const EdgeInsets.all(14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ],
    );
  }

  /// Share the product's direct link (same link as the admin QR code).
  Widget _shareButton(Product p) => Builder(
    builder: (ctx) => IconButton(
      key: const Key('product-share-button'),
      tooltip: AppLocalizations.of(ctx).shareProduct,
      icon: const Icon(Icons.share_outlined),
      onPressed: () => ProductShare.share(ctx, p, shopName: _company?.name),
    ),
  );

  Widget _buildBreadcrumbs(BuildContext context, Product p) {
    return Row(
      children: [
        InkWell(
          onTap: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else if (_company != null && _company!.slug.isNotEmpty) {
              context.go(AppRoutes.companyPath(_company!.slug));
            } else {
              context.go(AppRoutes.home);
            }
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.arrow_back_rounded,
                size: 16,
                color: AppColors.slate500,
              ),
              AppSpacing.h4,
              Text(
                AppLocalizations.of(context).back,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.slate500,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 10),
          child: Text('•', style: TextStyle(color: AppColors.slate300)),
        ),
        InkWell(
          onTap: () => context.go(AppRoutes.home),
          child: Text(
            AppLocalizations.of(context).home,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.slate500,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (_company != null && _company!.name.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.chevron_right,
              size: 16,
              color: AppColors.slate400,
            ),
          ),
          InkWell(
            onTap: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                context.go(AppRoutes.companyPath(_company!.slug));
              }
            },
            child: Text(
              _company!.name,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.slate500,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 6),
          child: Icon(Icons.chevron_right, size: 16, color: AppColors.slate400),
        ),
        Text(
          AppLocalizations.of(context).details,
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        _shareButton(p),
      ],
    );
  }

  Widget _buildRatingRow(BuildContext context, Product p) =>
      _ProductRating(key: ValueKey('rating-${p.id}'), product: p);

  /// Under the product: more from its category, recommendations and trending
  /// (see [ProductDiscoverySections]).
  Widget _buildRelatedProductsSection(Product p) => ProductDiscoverySections(
    key: ValueKey('discovery-${p.id}'),
    product: p,
    company: _company,
  );
}

// ---------------------------------------------------------------------------
// Pieces of the product page
// ---------------------------------------------------------------------------

/// Price row: selling price, MRP strikethrough and the discount % chip.
class _QuantityDiscountTiersSection extends StatelessWidget {
  final List<ProductDiscountTier> tiers;
  final ProductDiscountTier? activeTier;
  final double unitMrp;
  final String unitType;
  final String symbol;
  final int minQty;
  final int maxQty;
  final ValueChanged<int> onSelectTierQty;

  const _QuantityDiscountTiersSection({
    required this.tiers,
    required this.activeTier,
    required this.unitMrp,
    required this.unitType,
    required this.symbol,
    required this.minQty,
    required this.maxQty,
    required this.onSelectTierQty,
  });

  @override
  Widget build(BuildContext context) {
    final sorted = [...tiers]..sort((a, b) => a.minQty.compareTo(b.minQty));
    final unitPlural = CartUnit.formatUnitType(unitType);
    final unitSingular = CartUnit.singularUnitType(unitType);
    return KeyedSubtree(
      key: const Key('product-discount-tiers'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Bulk Quantity Discounts',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.grey.shade700,
            ),
          ),
          AppSpacing.v6,
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final tier in sorted)
                Builder(
                  builder: (context) {
                    final isActive =
                        activeTier != null && activeTier!.minQty == tier.minQty;
                    final canSelect = tier.minQty <= maxQty;
                    final targetQty = tier.minQty < minQty
                        ? minQty
                        : tier.minQty;
                    final unitRate = tier.discountedUnitPriceFor(unitMrp);
                    final resolvedPct = tier.resolvedDiscountPercentFor(
                      unitMrp,
                    );
                    final pctText =
                        (resolvedPct - resolvedPct.roundToDouble()).abs() < 1e-4
                        ? '${resolvedPct.round()}'
                        : resolvedPct
                              .toStringAsFixed(2)
                              .replaceFirst(RegExp(r'\.?0+$'), '');
                    return InkWell(
                      onTap: canSelect
                          ? () => onSelectTierQty(targetQty)
                          : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isActive
                              ? AppColors.green.withValues(alpha: 0.12)
                              : AppColors.grey.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isActive
                                ? AppColors.green
                                : AppColors.grey.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          '${tier.minQty}+ $unitPlural: $pctText% OFF (${formatCurrency(unitRate, symbol: symbol)}/$unitSingular)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isActive
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: !canSelect
                                ? AppColors.grey
                                : isActive
                                ? AppColors.green
                                : null,
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  final double price;
  final double mrp;
  final String symbol;

  const _PriceRow({
    required this.price,
    required this.mrp,
    required this.symbol,
  });

  @override
  Widget build(BuildContext context) {
    final discounted = mrp > price + 0.001;
    final percent = ProductPricing.discountPercent(
      originalPrice: mrp,
      sellingPrice: price,
    );
    return Row(
      key: const Key('product-price'),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          formatCurrency(price, symbol: symbol),
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        if (discounted) ...[
          AppSpacing.h8,
          Text(
            formatCurrency(mrp, symbol: symbol),
            style: const TextStyle(
              decoration: TextDecoration.lineThrough,
              color: AppColors.grey,
              fontSize: 15,
            ),
          ),
          AppSpacing.h8,
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.green.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              AppLocalizations.of(context).off3('${percent.round()}'),
              style: TextStyle(
                color: AppColors.green.shade800,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Stock label between the price and the SKU.
///
/// "In Stock" (green) / "Only X left" (orange) / "Out of Stock" (red).
class _StockLabel extends StatelessWidget {
  final bool inStock;
  final bool isUnlimited;
  final int stock;
  final int minQuantity;

  const _StockLabel({
    super.key,
    required this.inStock,
    required this.isUnlimited,
    required this.stock,
    this.minQuantity = 1,
  });

  static const _lowThreshold = 5;

  @override
  Widget build(BuildContext context) {
    final String text;
    final Color color;
    if (!inStock) {
      text = AppLocalizations.of(context).outOfStock2;
      color = AppColors.red.shade700;
    } else if (!isUnlimited && stock <= _lowThreshold) {
      text = AppLocalizations.of(context).onlyLeft('$stock');
      color = AppColors.orange.shade800;
    } else {
      text = AppLocalizations.of(context).inStock;
      color = AppColors.green.shade700;
    }

    final hasInsufficientStockForMin = !isUnlimited && stock < minQuantity;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          key: const Key('stock-label'),
          children: [
            Icon(
              !inStock
                  ? Icons.cancel_outlined
                  : (!isUnlimited && stock <= _lowThreshold)
                  ? Icons.error_outline
                  : Icons.check_circle_outline,
              size: 17,
              color: color,
            ),
            AppSpacing.h6,
            Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
        if (hasInsufficientStockForMin) ...[
          AppSpacing.v6,
          Container(
            key: const Key('stock-min-qty-unavailable-message'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.red.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.red.shade200),
            ),
            child: Text(
              stock > 0
                  ? 'Currently unavailable. Minimum purchase quantity is $minQuantity, but only $stock ${stock == 1 ? 'item is' : 'items are'} available.'
                  : 'Currently unavailable. Out of stock.',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.red.shade800,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// "Select Variant" chips — placed right below the pricing block. Selecting
/// a chip updates the price, stock label and SKU above it immediately.
class _VariantPicker extends StatelessWidget {
  final Product product;
  final String symbol;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _VariantPicker({
    required this.product,
    required this.symbol,
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final selected = selectedIndex >= 0
        ? selectedIndex
        : product.defaultVariantIndex;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              AppLocalizations.of(context).selectVariant,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            if (selected >= 0 && selected < product.variants.length) ...[
              AppSpacing.h8,
              Flexible(
                child: Text(
                  '(${product.variants[selected].label})',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
        AppSpacing.v8,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: List.generate(product.variants.length, (i) {
            final v = product.variants[i];
            final isSelected = selected == i;
            final vPrice = product.priceOf(v);
            final label = v.label.isNotEmpty ? v.label : v.sku;
            return ChoiceChip(
              key: Key('variant-chip-$i'),
              label: Text(
                '$label (${formatCurrency(vPrice, symbol: symbol)})',
                style: TextStyle(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              selected: isSelected,
              onSelected: v.isInStock || isSelected
                  ? (sel) {
                      if (sel) onSelected(i);
                    }
                  : null,
            );
          }),
        ),
      ],
    );
  }
}

class FullScreenGallery extends StatefulWidget {
  final List<String> images;
  final int initialIndex;
  const FullScreenGallery({
    super.key,
    required this.images,
    this.initialIndex = 0,
  });

  @override
  State<FullScreenGallery> createState() => _FullScreenGalleryState();
}

class _FullScreenGalleryState extends State<FullScreenGallery> {
  late PageController _controller;

  @override
  void initState() {
    super.initState();
    _controller = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(backgroundColor: AppColors.black, elevation: 0),
      body: PageView.builder(
        controller: _controller,
        itemCount: images.length,
        itemBuilder: (context, i) {
          final url = images[i].trim();
          return Center(
            child: InteractiveViewer(
              child: url.isEmpty
                  ? const Icon(
                      Icons.image_outlined,
                      size: 120,
                      color: AppColors.white24,
                    )
                  : AppProductImage(
                      url: url,
                      fit: BoxFit.contain,
                      fallback: const Icon(
                        Icons.broken_image,
                        size: 120,
                        color: AppColors.white24,
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

/// The product's real rating: the average and number of shopper reviews, or
/// "No reviews yet".
class _ProductRating extends StatefulWidget {
  final Product product;
  const _ProductRating({super.key, required this.product});

  @override
  State<_ProductRating> createState() => _ProductRatingState();
}

class _ProductRatingState extends State<_ProductRating> {
  late final Future<List<Review>> _reviews = _load();

  Future<List<Review>> _load() async {
    final p = widget.product;
    if (p.companyId.isEmpty) return const <Review>[];
    try {
      return StoreStats.countable(
        await repo.productReviews(p.id, companyId: p.companyId),
      );
    } catch (_) {
      return const <Review>[];
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return FutureBuilder<List<Review>>(
      future: _reviews,
      builder: (context, snap) {
        final reviews = snap.data ?? const <Review>[];
        if (reviews.isEmpty) {
          // Nothing to show while loading; "No reviews yet" once we know.
          if (!snap.hasData) return AppSpacing.v22;
          return Text(
            l10n.productNoReviewsYet,
            key: const Key('product-no-reviews'),
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          );
        }
        final average =
            reviews.fold<int>(0, (sum, r) => sum + r.rating) / reviews.length;
        return Row(
          key: const Key('product-rating-row'),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFE6F7F2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.star_rounded,
                    size: 14,
                    color: Color(0xFF0CA678),
                  ),
                  AppSpacing.h3,
                  Text(
                    average.toStringAsFixed(1),
                    key: const Key('product-rating-average'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0CA678),
                    ),
                  ),
                ],
              ),
            ),
            AppSpacing.h8,
            Text(
              l10n.productRatingsAndReviews(reviews.length),
              key: const Key('product-rating-count'),
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.grey.shade600,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        );
      },
    );
  }
}
