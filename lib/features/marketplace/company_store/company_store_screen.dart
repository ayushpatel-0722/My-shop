import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';
import 'package:myshop/core/widgets/store_voucher_card.dart';
import 'package:myshop/core/widgets/voucher_copy.dart';
import 'package:myshop/features/product/widgets/add_on_sheet.dart';

import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/cache/app_images.dart';
import '../../../core/domain/catalog.dart';
import '../../../core/domain/category_tree.dart';
import '../../../core/domain/store_profile.dart';
import '../../../core/models/banner.dart';
import '../../../core/models/category.dart';
import '../../../core/models/company.dart';
import '../../../core/models/order.dart';
import '../../../core/models/product.dart';
import '../../../core/models/voucher.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/cart_notification.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/back_to_admin_button.dart';
import '../../../core/widgets/category_image.dart';
import '../../../core/widgets/modern_shimmer.dart';
import '../../../core/widgets/replay_stream_builder.dart';
import '../../../core/widgets/shop_map.dart';
import '../../../core/widgets/shop_phone.dart';
import '../../auth/widgets/auth_bottom_sheet.dart';
import '../../checkout/cart/cart_cubit.dart';
import '../widgets/common_carousel.dart';
import '../widgets/location_picker_sheet.dart';
import '../widgets/marketplace_bottom_nav.dart';
import '../widgets/product_card.dart';
import '../widgets/web_header.dart';

/// Company micro-storefront, restructured into clear "aisles":
///
///   App Bar (transparent, overlays the header)
///     → Shop Details (banner, logo, rating, open/closed pill, follow)
///     → Offer Banner Carousel (this store's own promotions)
///     → one product shelf per category the store sells in ("See All →")
///     → Trending Now (this store's own order velocity)
///     → All Products grid (Price / Rating / In-Stock pills, paginated)
///
/// Everything is live Firestore data — no invented ratings, coupons or
/// delivery times. Reviews are shown only on each product's own details
/// screen, never on the shop page.
class CompanyStoreScreen extends StatefulWidget {
  final String slug;

  /// Shown inside another page (Home, when it is the only shop): just the
  /// shop's content, with no app bar, bottom bar or back handling of its own,
  /// and no scrolling of its own - the page around it scrolls.
  final bool embedded;

  /// The scroll controller of the page around an [embedded] store, so the
  /// All Products grid keeps loading more as that page scrolls.
  final ScrollController? scrollController;

  const CompanyStoreScreen({
    super.key,
    required this.slug,
    this.embedded = false,
    this.scrollController,
  });

  @override
  State<CompanyStoreScreen> createState() => _CompanyStoreScreenState();
}

class _CompanyStoreScreenState extends State<CompanyStoreScreen> {
  Company? _company;
  bool _loadingStore = true;

  /// Selected category filter chip above shelves (null means 'All').
  String? _selectedCategoryId;

  // All Products grid controls.
  ProductSort _sort = ProductSort.relevance;
  bool _onlyInStock = false;
  int _visibleCount = 12;

  /// Length of the filtered grid in the last build, so pagination stops once
  /// everything is on screen.
  int _filteredCount = 0;

  final PageController _carouselCtrl = PageController();
  int _carouselIndex = 0;

  late final ScrollController _scrollCtrl =
      widget.scrollController ?? ScrollController();

  // The store's streams are opened once, when the store is resolved. Calling
  // repo.*() inside build() would hand every StreamBuilder a new stream on
  // each rebuild (scroll pagination, filters), resubscribing and flickering.
  Stream<List<Product>>? _productsStream;
  Stream<List<Category>>? _categoriesStream;
  Stream<List<OfferBanner>>? _bannersStream;
  Stream<List<Voucher>>? _vouchersStream;
  Stream<List<Order>>? _ordersStream;
  final Set<String> _claimedVoucherIds = <String>{};

  @override
  void initState() {
    super.initState();
    _resolveCompany();
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _carouselCtrl.dispose();
    _scrollCtrl.removeListener(_onScroll);
    if (widget.scrollController == null) _scrollCtrl.dispose();
    super.dispose();
  }

  /// Loads more of the All Products grid as the shopper nears the bottom.
  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    if (_visibleCount >= _filteredCount) return;
    final position = _scrollCtrl.position;
    if (position.maxScrollExtent - position.pixels < 400) {
      setState(() => _visibleCount += 12);
    }
  }

  Future<void> _resolveCompany() async {
    final list = await repo.companies().first;
    final c =
        list.where((c) => c.slug == widget.slug).firstOrNull ??
        list.where((c) => c.id == widget.slug).firstOrNull ??
        list
            .where((c) => c.name.toLowerCase() == widget.slug.toLowerCase())
            .firstOrNull;
    if (mounted) {
      if (c != null) {
        _productsStream = repo.products(companyId: c.id);
        _categoriesStream = repo.categories(companyId: c.id);
        _bannersStream = repo.offerBanners(c.id);
        _vouchersStream = repo.vouchers(c.id);
        _ordersStream = repo.orders(companyId: c.id);
      }
      setState(() {
        _company = c;
        _loadingStore = false;
      });
    }
  }

  void _handleAddToCart(BuildContext context, Product product) {
    Future<void> doAdd() async {
      final cart = context.read<CartCubit>();
      final choice = await AddOnSheet.pick(
        context,
        product: product,
        symbol: _company?.currencySymbol ?? '₹',
      );
      if (choice == null || !context.mounted) return;
      cart.add(
        product,
        company: _company,
        qty: choice.qty,
        addOns: choice.addOns,
      );
      showAddToCartNotification(context, productName: product.name);
    }

    if (AuthSession.currentUser == null) {
      AuthBottomSheet.show(context, onAuthenticated: doAdd);
    } else {
      doAdd();
    }
  }

  Future<void> _handleClaimVoucher(
    BuildContext context,
    String code, {
    String? voucherId,
  }) async {
    final l10n = AppLocalizations.of(context);
    final copied = await copyVoucherCode(context, Voucher.normalizeCode(code));
    if (!copied || !context.mounted) return;
    if (voucherId != null && voucherId.isNotEmpty) {
      setState(() {
        _claimedVoucherIds
          ..clear()
          ..add(voucherId);
      });
    }
    ScaffoldMessenger.of(context).showAppToast(
      const SnackBar(
        content: Text('Coupon code copied!'),
        backgroundColor: AppColors.success,
      ),
    );
    if (!mounted) return;
    if (l10n.offersFromThisStore.isEmpty) return;
  }

  void _refreshVouchers() {
    final c = _company;
    if (c == null) return;
    setState(() {
      _vouchersStream = repo.vouchers(c.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildEmbedded(context);
    if (!_loadingStore && _company == null) {
      return Scaffold(
        backgroundColor: AppTheme.backgroundLight,
        appBar: AppBar(
          backgroundColor: AppColors.white,
          elevation: 0,
          leading: BackButton(
            color: AppColors.textPrimary,
            onPressed: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                context.go(AppRoutes.home);
              }
            },
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.store_mall_directory_outlined,
                  size: 64,
                  color: AppColors.grey,
                ),
                AppSpacing.v16,
                const Text(
                  'Store Unavailable',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                AppSpacing.v8,
                Text(
                  'The requested store could not be found or is temporarily unavailable.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.grey.shade600,
                  ),
                ),
                AppSpacing.v24,
                ElevatedButton(
                  onPressed: () => context.go(AppRoutes.home),
                  child: const Text('Explore Other Stores'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_company == null) {
      return Scaffold(
        backgroundColor: AppTheme.backgroundLight,
        appBar: AppBar(
          backgroundColor: AppColors.white,
          elevation: 0,
          leading: BackButton(
            color: AppColors.textPrimary,
            onPressed: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                context.go(AppRoutes.home);
              }
            },
          ),
        ),
        body: const SafeArea(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSpacing.v12,
                M3BannerSkeleton(),
                AppSpacing.v18,
                M3CategoryRailSkeleton(),
                AppSpacing.v18,
                M3ProductGridSkeleton(itemCount: 4),
              ],
            ),
          ),
        ),
      );
    }
    final company = _company!;

    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(AppRoutes.home);
          }
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.backgroundLight,
        appBar: context.isDesktop
            ? const PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: WebHeader(currentIndex: 0),
              )
            : _buildAppBar(context, company),
        bottomNavigationBar: context.isDesktop
            ? null
            : const MarketplaceBottomNav(currentIndex: 0),
        body: _storeStreams(),
      ),
    );
  }

  /// The store's content, following its streams (shared by the full screen
  /// and the [embedded] one).
  Widget _storeStreams() {
    final company = _company!;
    return StreamBuilder<List<Product>>(
      stream: _productsStream,
      builder: (context, productSnap) {
        if (productSnap.connectionState == ConnectionState.waiting &&
            !productSnap.hasData) {
          return const SafeArea(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSpacing.v12,
                  M3BannerSkeleton(),
                  AppSpacing.v18,
                  M3CategoryRailSkeleton(),
                  AppSpacing.v18,
                  M3ProductGridSkeleton(itemCount: 4),
                ],
              ),
            ),
          );
        }
        final allProducts = productSnap.data ?? const <Product>[];
        return StreamBuilder<List<Category>>(
          stream: _categoriesStream,
          builder: (context, catSnap) {
            // Admin-defined category order (Category.sortOrder per level).
            final categories = CategoryHierarchy.sortedByOrder(
              catSnap.data ?? const <Category>[],
            );
            return StreamBuilder<List<OfferBanner>>(
              stream: _bannersStream,
              builder: (context, bannerSnap) {
                final offerBanners = OfferBanner.sortList(
                  bannerSnap.data ?? const <OfferBanner>[],
                );
                return ReplayStreamBuilder<List<Voucher>>(
                  stream: _vouchersStream,
                  builder: (context, voucherSnap) {
                    final now = DateTime.now();
                    final activeVouchers =
                        (voucherSnap.data ?? const <Voucher>[])
                            .where((v) => v.isLiveAt(now) && !v.isExhausted)
                            .toList();
                    return StreamBuilder<List<Order>>(
                      stream: _ordersStream,
                      builder: (context, orderSnap) {
                        final orders = orderSnap.data ?? const <Order>[];
                        return _buildContent(
                          context,
                          company,
                          allProducts,
                          categories,
                          offerBanners,
                          activeVouchers,
                          voucherSnap,
                          orders,
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  /// The store as a part of another page: the content only.
  Widget _buildEmbedded(BuildContext context) {
    if (_company == null) {
      // Loading, or the shop went away: nothing to add to the page around it.
      return _loadingStore
          ? const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  M3BannerSkeleton(),
                  AppSpacing.v18,
                  M3CategoryRailSkeleton(),
                  AppSpacing.v18,
                  M3ProductGridSkeleton(itemCount: 4),
                ],
              ),
            )
          : const SizedBox.shrink();
    }
    return _storeStreams();
  }

  // ---------------------------------------------------------------------------
  // 1. Top App Bar — clean white app bar with search and cart
  // ---------------------------------------------------------------------------
  PreferredSizeWidget _buildAppBar(BuildContext context, Company company) {
    return AppBar(
      backgroundColor: AppColors.white,
      surfaceTintColor: AppColors.transparent,
      elevation: 0.5,
      shadowColor: const Color.fromRGBO(0, 0, 0, 0.08),
      automaticallyImplyLeading: false,
      titleSpacing: 0,
      leading: IconButton(
        icon: const Icon(
          Icons.arrow_back_rounded,
          color: AppColors.textPrimary,
        ),
        tooltip: AppLocalizations.of(context).back,
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(AppRoutes.home);
          }
        },
      ),
      title: Text(
        company.name,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: AppColors.textPrimary,
        ),
      ),
      actions: [
        const BackToAdminButton(),
        IconButton(
          icon: const Icon(Icons.search, color: AppColors.textPrimary),
          tooltip: AppLocalizations.of(context).searchInThisStore,
          onPressed: () => context.push(
            '${AppRoutes.search}?companyId=${company.id}&name=${Uri.encodeComponent(company.name)}',
          ),
        ),
        BlocBuilder<CartCubit, CartState>(
          builder: (context, state) {
            final count = state.totalItems;
            return IconButton(
              icon: Badge(
                isLabelVisible: count > 0,
                label: Text(
                  '$count',
                  style: const TextStyle(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 10,
                  ),
                ),
                backgroundColor: AppColors.primary,
                child: const Icon(
                  Icons.shopping_cart_outlined,
                  color: AppColors.textPrimary,
                ),
              ),
              tooltip: AppLocalizations.of(context).cart,
              onPressed: () async {
                if (AuthSession.currentUser == null) {
                  final ok = await AuthBottomSheet.show(context);
                  if (ok && context.mounted) context.push(AppRoutes.cart);
                  return;
                }
                context.push(AppRoutes.cart);
              },
            );
          },
        ),
        AppSpacing.h6,
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Main Content Builder
  // ---------------------------------------------------------------------------
  Widget _buildContent(
    BuildContext context,
    Company company,
    List<Product> allProducts,
    List<Category> categories,
    List<OfferBanner> offerBanners,
    List<Voucher> vouchers,
    AsyncSnapshot<List<Voucher>> voucherSnap,
    List<Order> orders,
  ) {
    final children = <Widget>[
      if (context.isDesktop && !widget.embedded)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
          child: Row(
            children: [
              InkWell(
                onTap: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(AppRoutes.home);
                  }
                },
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_rounded,
                      size: 16,
                      color: AppColors.slate500,
                    ),
                    AppSpacing.h4,
                    Text(
                      'Back',
                      style: TextStyle(
                        color: AppColors.slate500,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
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
                child: const Text(
                  'Home',
                  style: TextStyle(
                    color: AppColors.slate500,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  Icons.chevron_right,
                  size: 15,
                  color: AppColors.slate400,
                ),
              ),
              Text(
                company.name,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: () => context.push(
                  '${AppRoutes.search}?companyId=${company.id}&name=${Uri.encodeComponent(company.name)}',
                ),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.slate100,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.slate200),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.search,
                        size: 16,
                        color: AppColors.primary,
                      ),
                      AppSpacing.h6,
                      Text(
                        'Search in ${company.name}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.slate500,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

      // 1. Shop details block (banner + logo + meta).
      _ShopDetailsBlock(
        company: company,
        bannerImage: _bannerImage(company, offerBanners),
      ),

      AppSpacing.v16,

      // 2. Company offer banner carousel.
      if (offerBanners.any((b) => b.image.trim().isNotEmpty) ||
          vouchers.isNotEmpty) ...[
        _OfferCarousel(
          banners: offerBanners
              .where((b) => b.image.trim().isNotEmpty)
              .toList(),
          vouchers: vouchers,
          controller: _carouselCtrl,
          page: _carouselIndex,
          // The carousel paints its own dots; no need to rebuild the whole page.
          onPageChanged: (i) => _carouselIndex = i,
          onClaimVoucher: (code) => _handleClaimVoucher(context, code),
          onBannerTap: (banner) => _openBannerTarget(context, banner),
        ),
        AppSpacing.v16,
      ],

      // 3. Offers from this store coupon section (loading, error, empty, or deals).
      _StoreCouponsSection(
        vouchers: vouchers,
        isLoading:
            voucherSnap.connectionState == ConnectionState.waiting &&
            !voucherSnap.hasData,
        hasError: voucherSnap.hasError && !voucherSnap.hasData,
        claimedVoucherIds: _claimedVoucherIds,
        onRetry: _refreshVouchers,
        onVoucherCopied: (v) {
          setState(() {
            _claimedVoucherIds
              ..clear()
              ..add(v.id);
          });
        },
      ),
      AppSpacing.v16,

      // 4. Horizontal category filter pills row (All, Category 1, Category 2, ...).
      _buildCategoryChips(context, categories, allProducts),

      // 5. Category shelves (one shelf per category this store sells in).
      _buildCategoryShelves(context, company, categories, allProducts),

      // 6. Trending Now — this store's own order velocity.
      _buildTrendingShelf(context, company, allProducts, orders),

      // 7. All Products grid with filter pills.
      _buildAllProducts(context, company, allProducts),
    ];
    if (widget.embedded) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
    }
    return ListView(
      controller: _scrollCtrl,
      scrollCacheExtent: const ScrollCacheExtent.pixels(1000),
      padding: const EdgeInsets.only(bottom: 24),
      children: children,
    );
  }

  String? _bannerImage(Company company, List<OfferBanner> banners) {
    if (company.bannerImage.isNotEmpty) return company.bannerImage;
    for (final b in banners) {
      final image = b.image.trim();
      if (image.isNotEmpty) return image;
    }
    return null;
  }

  void _openBannerTarget(BuildContext context, OfferBanner banner) {
    if (banner.targetProdId != null && banner.targetProdId!.isNotEmpty) {
      context.push(AppRoutes.productPath(banner.targetProdId!));
    } else if (banner.targetCatId != null && banner.targetCatId!.isNotEmpty) {
      context.push(
        '${AppRoutes.categoryPath(banner.targetCatId!)}?companyId=${_company?.id ?? ''}',
      );
    }
  }

  static bool _productMatchesCategory(Product p, Category cat) {
    final catId = p.categoryId.trim();
    if (catId.isNotEmpty) {
      if (catId == cat.id) return true;
      if (catId.toLowerCase() == cat.id.toLowerCase()) return true;
      if (catId.toLowerCase() == cat.name.toLowerCase()) return true;
      if (catId.replaceAll(' ', '-').toLowerCase() == cat.id.toLowerCase()) {
        return true;
      }
      if (catId.replaceAll('-', ' ').toLowerCase() == cat.name.toLowerCase()) {
        return true;
      }
    }
    if (cat.productList.contains(p.id)) return true;
    return false;
  }

  // ---------------------------------------------------------------------------
  // 3. Horizontal category filter chips row (All, Cat 1, Cat 2, ...)
  // ---------------------------------------------------------------------------
  Widget _buildCategoryChips(
    BuildContext context,
    List<Category> categories,
    List<Product> allProducts,
  ) {
    // Only show categories that have at least 1 product matching in this store
    final activeCategories = categories.where((cat) {
      return allProducts.any((p) => _productMatchesCategory(p, cat));
    }).toList();

    if (activeCategories.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            physics: const BouncingScrollPhysics(),
            itemCount: activeCategories.length + 1,
            separatorBuilder: (_, _) => AppSpacing.h8,
            itemBuilder: (context, index) {
              if (index == 0) {
                final isSelected = _selectedCategoryId == null;
                return _CategoryChip(
                  key: const Key('category-chip-all'),
                  label: AppLocalizations.of(context).all3,
                  isSelected: isSelected,
                  onTap: () => setState(() => _selectedCategoryId = null),
                );
              }
              final cat = activeCategories[index - 1];
              final isSelected = _selectedCategoryId == cat.id;
              return _CategoryChip(
                key: Key('category-chip-${cat.id}'),
                label: cat.name,
                isSelected: isSelected,
                onTap: () => setState(() {
                  _selectedCategoryId = isSelected ? null : cat.id;
                }),
              );
            },
          ),
        ),
        AppSpacing.v16,
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Per-category product shelves
  // ---------------------------------------------------------------------------
  Widget _buildCategoryShelves(
    BuildContext context,
    Company company,
    List<Category> categories,
    List<Product> allProducts,
  ) {
    // For each category, collect all products that match. Categories with 0
    // products are skipped so empty headers or placeholders are not shown.
    final categoryEntries = <MapEntry<Category, List<Product>>>[];
    for (final cat in categories) {
      final prods = allProducts
          .where((p) => _productMatchesCategory(p, cat))
          .toList();
      if (prods.isNotEmpty) {
        if (_selectedCategoryId == null || _selectedCategoryId == cat.id) {
          categoryEntries.add(MapEntry(cat, prods));
        }
      }
    }

    if (categoryEntries.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in categoryEntries)
          _CategoryShelf(
            key: Key('store-shelf-${entry.key.id}'),
            category: entry.key,
            products: entry.value,
            company: company,
            onAddToCart: (p) => _handleAddToCart(context, p),
            onSeeAll: () => context.push(
              '${AppRoutes.categoryPath(entry.key.id)}?name=${Uri.encodeComponent(entry.key.name)}&companyId=${company.id}',
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Trending Now — from this store's own order velocity
  // ---------------------------------------------------------------------------
  Widget _buildTrendingShelf(
    BuildContext context,
    Company company,
    List<Product> allProducts,
    List<Order> orders,
  ) {
    // How often each product was bought recently in THIS store. Orders arrive
    // newest-first, so the most recent 30 are the head of the list.
    final score = <String, int>{};
    for (final order in orders.take(30)) {
      if (order.isCancelled) continue;
      for (final line in order.items) {
        score[line.productId] = (score[line.productId] ?? 0) + line.qty;
      }
    }

    final byId = {for (final p in allProducts) p.id: p};
    final trending =
        score.entries
            .map((e) => MapEntry(byId[e.key], e.value))
            .where((e) => e.key != null)
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));

    var products = trending.map((e) => e.key!).toList();
    if (products.isEmpty) {
      // Fresh store with no history yet: the recommended picks stand in.
      products = allProducts.where((p) => p.isRecommended).toList();
      if (products.isEmpty) products = allProducts.take(6).toList();
    } else {
      products = products.take(10).toList();
    }

    if (products.isEmpty) return const SizedBox.shrink();

    return Column(
      key: const Key('trending-shelf'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Icon(
                Icons.local_fire_department_rounded,
                color: Color(0xFFE8590C),
                size: 20,
              ),
              AppSpacing.h6,
              Text(
                AppLocalizations.of(context).trendingNow,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              AppSpacing.h6,
              Flexible(
                child: Text(
                  AppLocalizations.of(context).msgIn(company.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF6C757D),
                  ),
                ),
              ),
            ],
          ),
        ),
        AppSpacing.v12,
        if (context.isDesktop)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final crossAxisCount = ResponsiveGrid.calculateCrossAxisCount(
                  width,
                  maxCardWidth: 290,
                  maxCount: 5,
                );
                final childAspectRatio =
                    ResponsiveGrid.calculateProductAspectRatio(
                      width,
                      crossAxisCount,
                      showBrand: false,
                    );
                final preview = products.take(crossAxisCount).toList();
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    childAspectRatio: childAspectRatio,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: preview.length,
                  itemBuilder: (context, i) => ProductCard(
                    product: preview[i],
                    company: company,
                    showBrand: false,
                    onTap: () =>
                        context.push(AppRoutes.productPath(preview[i].id)),
                  ),
                );
              },
            ),
          )
        else
          SizedBox(
            height: 285,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: products.length,
              separatorBuilder: (_, _) => AppSpacing.h14,
              itemBuilder: (context, i) => SizedBox(
                width: 165,
                child: ProductCard(
                  product: products[i],
                  company: company,
                  showBrand: false,
                  onTap: () =>
                      context.push(AppRoutes.productPath(products[i].id)),
                ),
              ),
            ),
          ),
        AppSpacing.v24,
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 5. All Products grid (filter pills + responsive catalog grid)
  // ---------------------------------------------------------------------------
  Widget _buildAllProducts(
    BuildContext context,
    Company company,
    List<Product> allProducts,
  ) {
    final filtered = Catalog.apply(
      allProducts,
      CatalogQuery(
        companyIds: {company.id},
        inStockOnly: _onlyInStock,
        sort: _sort,
      ),
    );
    _filteredCount = filtered.length;
    final visible = filtered.take(_visibleCount).toList();

    return Column(
      key: const Key('all-products-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            AppLocalizations.of(context).allProducts('${filtered.length}'),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        AppSpacing.v10,

        // Filter pills — same chip style as the Category Explorer.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              _FilterPill(
                key: const Key('filter-pill-price'),
                label: _priceSortLabel(),
                active:
                    _sort == ProductSort.priceAsc ||
                    _sort == ProductSort.priceDesc,
                onTap: () => setState(() {
                  _sort = _sort == ProductSort.priceAsc
                      ? ProductSort.priceDesc
                      : ProductSort.priceAsc;
                }),
              ),
              AppSpacing.h8,
              _FilterPill(
                key: const Key('filter-pill-rating'),
                label: AppLocalizations.of(context).rating,
                active: _sort == ProductSort.rating,
                onTap: () => setState(
                  () => _sort = _sort == ProductSort.rating
                      ? ProductSort.relevance
                      : ProductSort.rating,
                ),
              ),
              AppSpacing.h8,
              _FilterPill(
                key: const Key('filter-pill-instock'),
                label: AppLocalizations.of(context).inStock3,
                active: _onlyInStock,
                onTap: () => setState(() => _onlyInStock = !_onlyInStock),
              ),
            ],
          ),
        ),
        AppSpacing.v14,

        if (allProducts.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: Text(
                AppLocalizations.of(context).thisStoreHasNoProductsYet,
                style: const TextStyle(color: AppColors.slate400),
              ),
            ),
          )
        else if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: Text(
                AppLocalizations.of(context).noProductsMatchTheseFilters,
                style: const TextStyle(color: AppColors.slate400),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final isDesktop = context.isDesktop;
                final crossAxisCount = ResponsiveGrid.calculateCrossAxisCount(
                  width,
                  maxCardWidth: isDesktop ? 290 : 250,
                  maxCount: isDesktop ? 5 : 8,
                );
                final childAspectRatio =
                    ResponsiveGrid.calculateProductAspectRatio(
                      width,
                      crossAxisCount,
                      showBrand: false,
                    );
                return GridView.builder(
                  key: const Key('all-products-grid'),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    childAspectRatio: childAspectRatio,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, i) => ProductCard(
                    product: visible[i],
                    company: company,
                    showBrand: false,
                    onTap: () =>
                        context.push(AppRoutes.productPath(visible[i].id)),
                  ),
                );
              },
            ),
          ),

        if (filtered.length > visible.length)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(
              child: Text(
                AppLocalizations.of(context)
                    .scrollForMoreLeft('${filtered.length - visible.length}'),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.slate400,
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _priceSortLabel() => _sort == ProductSort.priceDesc
      ? AppLocalizations.of(context).price3
      : _sort == ProductSort.priceAsc
      ? AppLocalizations.of(context).price4
      : AppLocalizations.of(context).price5;
}

// =============================================================================
// Building blocks
// =============================================================================

/// Location (with Directions) and call of a shop, as tappable rows.
class _ShopInfoCard extends StatelessWidget {
  final Company company;

  const _ShopInfoCard({required this.company});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final address = company.address.trim();
    final phone = company.phone.trim();
    final hasMap = shopMapUrl(company) != null;
    const labelStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppColors.slate700,
    );
    final actionStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.primary,
    );

    Widget row({
      required Key key,
      required IconData icon,
      required Widget label,
      required Widget trailing,
      required VoidCallback? onTap,
    }) => InkWell(
      key: key,
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.slate600),
            AppSpacing.h10,
            Expanded(child: label),
            AppSpacing.h8,
            trailing,
          ],
        ),
      ),
    );

    final rows = <Widget>[
      if (hasMap)
        row(
          key: const Key('store-location-row'),
          icon: Icons.place_outlined,
          label: Text(
            address.isNotEmpty ? address : l10n.shopDirections,
            key: const Key('store-address'),
            style: labelStyle,
          ),
          trailing: Text(
            l10n.shopDirections,
            key: const Key('store-directions-button'),
            style: actionStyle,
          ),
          onTap: () => openShopMap(context, company),
        )
      else if (address.isNotEmpty)
        row(
          key: const Key('store-location-row'),
          icon: Icons.place_outlined,
          label: Text(
            address,
            key: const Key('store-address'),
            style: labelStyle,
          ),
          trailing: const SizedBox.shrink(),
          onTap: null,
        ),
      if (phone.isNotEmpty)
        row(
          key: const Key('store-phone-row'),
          icon: Icons.phone_outlined,
          label: Text(
            phone,
            key: const Key('store-phone-number'),
            style: labelStyle,
          ),
          trailing: Text(l10n.shopCallShop, style: actionStyle),
          onTap: () => callShop(context, phone),
        ),
    ];

    return Container(
      key: const Key('store-info-card'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.slate200),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: rows),
    );
  }
}

/// Shop details block: banner, overlapping logo, name + verified badge,
/// tappable rating row and open/closed pill.
class _ShopDetailsBlock extends StatelessWidget {
  final Company company;
  final String? bannerImage;

  const _ShopDetailsBlock({required this.company, required this.bannerImage});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final open = StoreHours.isOpenAt(company, now);
    final openLabel = StoreHours.openLabel(company, now);
    final closedLabel = StoreHours.closedLabel(company, now);
    final hasLogo = company.logoUrl.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Backdrop banner (~160 px) with the logo overlapping its bottom-left edge.
        Stack(
          clipBehavior: Clip.none,
          children: [
            SizedBox(
              height: 160,
              width: double.infinity,
              child: bannerImage != null
                  ? AppNetworkImage(
                      bannerImage!,
                      fit: BoxFit.cover,
                      decodeWidth: MediaQuery.sizeOf(context).width,
                      showLoading: true,
                      errorBuilder: (_, _, _) => _bannerFallback(),
                    )
                  : _bannerFallback(),
            ),
            Container(
              height: 160,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.black.withValues(alpha: 0.0),
                    AppColors.black.withValues(alpha: 0.45),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 16,
              bottom: -34,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 82,
                    height: 82,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.white,
                      boxShadow: [
                        BoxShadow(
                          color: Color.fromRGBO(0, 0, 0, 0.15),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(3.5),
                    child: CircleAvatar(
                      key: const Key('store-logo'),
                      backgroundColor: AppColors.primarySoft,
                      child: ClipOval(
                        child: hasLogo
                            ? AppNetworkImage(
                                company.logoUrl.trim(),
                                fit: BoxFit.cover,
                                width: 75,
                                height: 75,
                                showLoading: true,
                                errorBuilder: (_, _, _) => _logoFallback(),
                              )
                            : _logoFallback(),
                      ),
                    ),
                  ),
                  if (company.isVerified)
                    Positioned(
                      right: 0,
                      bottom: 2,
                      child: Container(
                        padding: const EdgeInsets.all(1.5),
                        decoration: const BoxDecoration(
                          color: AppColors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.verified,
                          size: 20,
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        AppSpacing.v42,

        // Name + verified badge (Left-Aligned).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  company.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (company.isVerified) ...[
                AppSpacing.h8,
                Container(
                  key: const Key('verified-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF00796B),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 12,
                        color: AppColors.white,
                      ),
                      AppSpacing.h3,
                      Text(
                        AppLocalizations.of(context).verified,
                        style: const TextStyle(
                          color: AppColors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (company.details.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 3, 16, 0),
            child: Text(
              company.details,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF6C757D)),
            ),
          ),
        AppSpacing.v6,

        // Open/Closed pill (Left-Aligned).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 5,
            children: [
              // Open / Closed pill, driven by weekly hours.
              Container(
                key: const Key('open-closed-pill'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: open ? const Color(0xFFE6F7F2) : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: open
                        ? const Color(0xFFC3EADB)
                        : const Color(0xFFFFD0CB),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      size: 6,
                      color: open
                          ? const Color(0xFF0CA678)
                          : const Color(0xFFE03131),
                    ),
                    AppSpacing.h4,
                    Text(
                      open ? openLabel : closedLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: open
                            ? const Color(0xFF087F5B)
                            : const Color(0xFFC12525),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Delivery / Service info pill (Left-Aligned).
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 16, top: 10),
          child: _buildDeliveryInfoPill(context, company),
        ),

        // Where the shop is, how to reach it, and what shoppers say — all
        // from what the shop admin entered in Shop Settings.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: _ShopInfoCard(company: company),
        ),
      ],
    );
  }

  Widget _buildDeliveryInfoPill(BuildContext context, Company company) {
    final symbol = company.currencySymbol;
    final hasMinOrder = company.minOrderAmount > 0;
    final minOrderFormatted = formatCurrency(
      company.minOrderAmount,
      symbol: symbol,
    );

    final IconData icon;
    final Color iconColor;
    final String label;

    if (company.isSelfPickupOnly ||
        (!company.allowsHomeDelivery && company.allowsSelfPickup)) {
      // Self pickup only
      icon = Icons.storefront_outlined;
      iconColor = const Color(0xFF0F766E);
      label = hasMinOrder
          ? AppLocalizations.of(context)
                .selfPickupOnlyMinOrder(minOrderFormatted)
          : AppLocalizations.of(context).selfPickupOnly;
    } else if (company.allowsHomeDelivery) {
      // Home delivery allowed
      icon = Icons.local_shipping_outlined;
      iconColor = const Color(0xFFE03131);
      label = hasMinOrder
          ? AppLocalizations.of(context)
                .homeDeliveryAvailableMinOrder(minOrderFormatted)
          : AppLocalizations.of(context).homeDeliveryAvailableNoMinOrder;
    } else {
      // Neither or fallback
      icon = Icons.storefront_outlined;
      iconColor = AppColors.slate500;
      label = AppLocalizations.of(context).storefrontService;
    }

    return InkWell(
      onTap: () => LocationPickerSheet.show(context, company: company),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.slate100,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: iconColor, size: 16),
            AppSpacing.h5,
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slate700,
                ),
              ),
            ),
            AppSpacing.h4,
            const Icon(
              Icons.keyboard_arrow_down,
              size: 14,
              color: AppColors.slate500,
            ),
          ],
        ),
      ),
    );
  }

  Widget _bannerFallback() => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFF7A1414), AppColors.errorDeep],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Center(
      child: Icon(
        Icons.storefront,
        size: 44,
        color: AppColors.white.withValues(alpha: 0.6),
      ),
    ),
  );

  Widget _logoFallback() {
    final initial = company.name.isNotEmpty
        ? company.name.substring(0, 1).toUpperCase()
        : 'S';
    return Container(
      color: AppColors.primarySoft,
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: AppColors.errorDeep,
          fontSize: 30,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Full-width auto-scrolling offer carousel with dot pagination.
///
/// Pages come from the store's own uploaded banners; when there are none the
/// store's live vouchers become promo pages, so the block only disappears
/// when the store genuinely has nothing to promote.
class _OfferCarousel extends StatelessWidget {
  final List<OfferBanner> banners;
  final List<Voucher> vouchers;
  final PageController controller;
  final int page;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<String> onClaimVoucher;
  final ValueChanged<OfferBanner> onBannerTap;

  const _OfferCarousel({
    required this.banners,
    required this.vouchers,
    required this.controller,
    required this.page,
    required this.onPageChanged,
    required this.onClaimVoucher,
    required this.onBannerTap,
  });

  int get _pageCount => banners.length + (vouchers.isEmpty ? 0 : 1);

  @override
  Widget build(BuildContext context) {
    final hasBanners = banners.isNotEmpty;
    if (!hasBanners && vouchers.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      key: const Key('store-banner-carousel'),
      child: CommonCarousel.banner(
        itemCount: _pageCount,
        controller: controller,
        initialPage: page,
        onPageChanged: onPageChanged,
        maxHeightFactor: 0.60,
        itemBuilder: (context, i) {
          if (i < banners.length) {
            final banner = banners[i];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _bannerPage(context, banner),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _voucherPage(context, vouchers),
          );
        },
      ),
    );
  }

  Widget _bannerPage(BuildContext context, OfferBanner banner) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => onBannerTap(banner),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AppNetworkImage(
          banner.image.trim(),
          width: double.infinity,
          height: double.infinity,
          fit: BoxFit.cover,
          decodeWidth: MediaQuery.sizeOf(context).width,
          showLoading: true,
          errorBuilder: (_, _, _) => Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF9E1B1B), AppColors.errorDeep],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Center(
              child: Icon(
                Icons.local_offer_outlined,
                size: 44,
                color: AppColors.white70,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One promo page listing the store's live voucher codes.
  Widget _voucherPage(BuildContext context, List<Voucher> vouchers) {
    final top = vouchers.first;
    final title = top.discountType == 'percentage'
        ? AppLocalizations.of(context)
              .flatOff(top.discountValue.toStringAsFixed(0))
        : top.discountType == 'free_shipping'
        ? AppLocalizations.of(context).freeDeliveryOnYourOrder
        : AppLocalizations.of(context)
              .flatOff2(top.discountValue.toStringAsFixed(0));
    final sub = top.minOrderAmt > 0
        ? AppLocalizations.of(context)
              .validOnOrdersOver(top.minOrderAmt.toStringAsFixed(0))
        : AppLocalizations.of(context).storeExclusiveDeal;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          colors: [Color(0xFF8A1414), AppColors.errorDeep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.errorDeep.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    AppLocalizations.of(context).specialOffer,
                    style: const TextStyle(
                      color: AppColors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                AppSpacing.v7,
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                AppSpacing.v3,
                Text(
                  AppLocalizations.of(context)
                      .vouchersPlural11LiveOfferOtherLiveOffers(
                        sub,
                        vouchers.length,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.white70,
                    fontSize: 11.5,
                  ),
                ),
                AppSpacing.v9,
                InkWell(
                  onTap: () => onClaimVoucher(top.code),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      AppLocalizations.of(context).useCode(top.code),
                      style: const TextStyle(
                        color: AppColors.errorDeep,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.h12,
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.local_offer,
              size: 34,
              color: AppColors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// One "aisle": header (category avatar + name + count + See All) +
/// horizontal product rail + a clean divider before the next shelf begins.
class _CategoryShelf extends StatelessWidget {
  final Category category;
  final List<Product> products;
  final Company company;
  final ValueChanged<Product> onAddToCart;
  final VoidCallback onSeeAll;

  const _CategoryShelf({
    super.key,
    required this.category,
    required this.products,
    required this.company,
    required this.onAddToCart,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = context.isDesktop;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Category Header Row (title left-aligned, optional See All on right)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              // The shop's own picture for this category.
              Container(
                width: 44,
                height: 44,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F3F6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CategoryImage(
                    category: category,
                    fallback: (_) => const Icon(
                      Icons.category_outlined,
                      size: 22,
                      color: Color(0xFF8A94A6),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isDesktop ? 18.5 : 16.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? AppColors.white : AppColors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              InkWell(
                key: Key('shelf-see-all-${category.id}'),
                onTap: onSeeAll,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        AppLocalizations.of(context).seeAll,
                        style: TextStyle(
                          fontSize: isDesktop ? 13.5 : 12.5,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFFFF8A80)
                              : AppColors.errorDeep,
                        ),
                      ),
                      AppSpacing.h2,
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: isDesktop ? 15 : 13,
                        color: isDark
                            ? const Color(0xFFFF8A80)
                            : AppColors.errorDeep,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        AppSpacing.v10,

        if (isDesktop)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final crossAxisCount = ResponsiveGrid.calculateCrossAxisCount(
                  width,
                  maxCardWidth: 290,
                  maxCount: 5,
                );
                final childAspectRatio =
                    ResponsiveGrid.calculateProductAspectRatio(
                      width,
                      crossAxisCount,
                      showBrand: false,
                    );
                final previewProducts = products.take(crossAxisCount).toList();
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    childAspectRatio: childAspectRatio,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: previewProducts.length,
                  itemBuilder: (context, i) => ProductCard(
                    product: previewProducts[i],
                    company: company,
                    showBrand: false,
                    onTap: () => context.push(
                      AppRoutes.productPath(previewProducts[i].id),
                    ),
                  ),
                );
              },
            ),
          )
        else
          SizedBox(
            height: 285,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: products.length,
              separatorBuilder: (_, _) => AppSpacing.h14,
              itemBuilder: (context, i) => SizedBox(
                width: 165,
                child: ProductCard(
                  product: products[i],
                  company: company,
                  showBrand: false,
                  onTap: () =>
                      context.push(AppRoutes.productPath(products[i].id)),
                ),
              ),
            ),
          ),

        AppSpacing.v20,
      ],
    );
  }
}

/// Pill-shaped filter button (Price / Rating / In-Stock).
class _FilterPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _FilterPill({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.primarySoft : AppColors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? AppColors.errorDeep : const Color(0xFFE2E6EC),
          ),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.bold : FontWeight.w600,
                color: active ? AppColors.errorDeep : const Color(0xFF495057),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Category pill chip styled like the reference UI (solid red pill for selected,
/// clean outlined white pill for unselected).
class _CategoryChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _CategoryChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.errorDeep : AppColors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? AppColors.errorDeep : AppColors.slate200,
              width: 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppColors.errorDeep.withValues(alpha: 0.28),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const [
                    BoxShadow(
                      color: Color.fromRGBO(0, 0, 0, 0.04),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: isSelected ? AppColors.white : AppColors.textPrimary,
                letterSpacing: -0.1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal store coupons / offers section styled matching the reference design.
class _StoreCouponsSection extends StatelessWidget {
  final List<Voucher> vouchers;
  final bool isLoading;
  final bool hasError;
  final Set<String> claimedVoucherIds;
  final VoidCallback onRetry;
  final ValueChanged<Voucher> onVoucherCopied;

  const _StoreCouponsSection({
    required this.vouchers,
    required this.isLoading,
    required this.hasError,
    required this.claimedVoucherIds,
    required this.onRetry,
    required this.onVoucherCopied,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      key: const Key('store-offers-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Icon(
                Icons.confirmation_number_outlined,
                color: AppColors.primary,
                size: 19,
              ),
              AppSpacing.h8,
              Expanded(
                child: Text(
                  l10n.offersFromThisStore,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.white : AppColors.textPrimary,
                  ),
                ),
              ),
              if (vouchers.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${vouchers.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        AppSpacing.v10,
        if (isLoading)
          const M3VoucherRailSkeleton()
        else if (hasError)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              key: const Key('store-vouchers-error'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.surfaceContainerDark : AppColors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.errorDeep.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: AppColors.errorDeep,
                    size: 20,
                  ),
                  AppSpacing.h10,
                  Expanded(
                    child: Text(
                      'Could not load store offers right now.',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.white70
                            : AppColors.textPrimary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('store-vouchers-retry'),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            ),
          )
        else if (vouchers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              key: const Key('store-vouchers-empty'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: isDark
                    ? AppTheme.surfaceContainerDark
                    : const Color(0xFFFAFAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark ? AppColors.white12 : AppColors.slate200,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.confirmation_number_outlined,
                    size: 20,
                    color: isDark ? AppColors.white38 : AppColors.slate400,
                  ),
                  AppSpacing.h10,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.noVouchersAvailableRightNow,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? AppColors.white
                                : AppColors.textPrimary,
                          ),
                        ),
                        AppSpacing.v2,
                        Text(
                          l10n.checkBackPromotions,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark
                                ? AppColors.white60
                                : AppColors.slate500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ResponsiveVoucherCollection(
            vouchers: vouchers,
            claimedVoucherIds: claimedVoucherIds,
            showShopName: false,
            showToastOnCopy: true,
            singleRowOnWide: false,
            copyLabel: 'Copy Code',
            copiedLabel: l10n.copied,
            onVoucherCopied: onVoucherCopied,
          ),
      ],
    );
  }
}
