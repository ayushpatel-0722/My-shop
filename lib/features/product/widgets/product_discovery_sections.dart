import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/models/category.dart';
import '../../../core/models/company.dart';
import '../../../core/models/home_trending_item.dart';
import '../../../core/models/product.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/replay_stream_builder.dart';
import '../../marketplace/widgets/product_card.dart';

/// What to look at next, under a product: the same kinds of rows as Home.
///
///  1. **More from this category** – side-scrolling row;
///  2. **Recommended for you**     – side-scrolling row (as on Home);
///  3. **Trending Now**            – a grid, two products per row on a phone
///                                   (more on wider screens), shown a page at
///                                   a time.
///
/// The product being viewed never appears in any of them, and out-of-stock
/// products are left out. A row with nothing to show is not drawn.
class ProductDiscoverySections extends StatefulWidget {
  const ProductDiscoverySections({
    super.key,
    required this.product,
    this.company,
  });

  final Product product;
  final Company? company;

  @override
  State<ProductDiscoverySections> createState() =>
      _ProductDiscoverySectionsState();
}

class _ProductDiscoverySectionsState extends State<ProductDiscoverySections> {
  /// Products of the trending grid built at first, and added per "Show more".
  static const int _page = 10;

  // Opened once (see SharedStreams): a rebuild must not open them again.
  late final Stream<List<Product>> _category = repo.products(
    companyId: widget.product.companyId,
    categoryId: widget.product.categoryId,
  );
  late final Stream<List<Product>> _allProducts = repo.products();
  late final Stream<List<Category>> _categoryList = repo.categories(
    companyId: widget.product.companyId,
  );
  late final Future<List<Product>> _recommended = repo.recommendations();
  late final Stream<List<HomeTrendingItem>> _trendingItems = repo
      .homeTrendingNow(shopId: widget.product.companyId, activeOnly: true);
  late final Stream<List<Product>> _shopProducts = repo.products(
    companyId: widget.product.companyId,
  );

  int _trendingShown = _page;

  bool _usable(Product item) => item.id != widget.product.id && item.isInStock;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    if (p.categoryId.isEmpty && p.companyId.isEmpty) {
      return const SizedBox.shrink();
    }
    final isDesktop = context.isDesktop;
    return Padding(
      padding: EdgeInsets.only(top: 24, bottom: isDesktop ? 48 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 24),
          _moreFromCategory(context),
          _recommendedRow(context),
          _trendingGrid(context),
        ],
      ),
    );
  }

  /// "See all" of More from this category: that category's page.
  Future<void> _openCategory() async {
    final id = widget.product.categoryId;
    if (id.isEmpty) return;
    var name = '';
    try {
      final all = await _categoryList.first;
      name = all.where((c) => c.id == id).firstOrNull?.name ?? '';
    } catch (_) {}
    if (!mounted) return;
    context.push(
      '${AppRoutes.categoryPath(id)}?name=${Uri.encodeComponent(name)}',
    );
  }

  /// "See all" of Recommended for you: the shop's storefront when known,
  /// else the search page (every product).
  void _openRecommended() {
    final slug = widget.company?.slug ?? '';
    context.push(
      slug.isNotEmpty ? AppRoutes.companyPath(slug) : AppRoutes.search,
    );
  }

  // ------------------------------------------------------------------ 1 ----

  Widget _moreFromCategory(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ReplayStreamBuilder<List<Product>>(
      stream: _category,
      builder: (context, snap) {
        final items = (snap.data ?? const <Product>[]).where(_usable).toList();
        if (items.isEmpty) return const SizedBox.shrink();
        return _section(
          context,
          key: const Key('discovery-category'),
          title: l10n.moreFromThisCategory,
          count: items.length,
          onSeeAll: _openCategory,
          child: _horizontal(context, items),
        );
      },
    );
  }

  // ------------------------------------------------------------------ 2 ----

  Widget _recommendedRow(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ReplayStreamBuilder<List<Product>>(
      stream: _allProducts,
      builder: (context, all) {
        return FutureBuilder<List<Product>>(
          future: _recommended,
          builder: (context, recs) {
            // As on Home: the shop's recommendations, else everything.
            final picked = recs.data ?? const <Product>[];
            final source = picked.isNotEmpty
                ? picked
                : (all.data ?? const <Product>[]);
            final items = source.where(_usable).take(20).toList();
            if (items.isEmpty) return const SizedBox.shrink();
            return _section(
              context,
              key: const Key('discovery-recommended'),
              title: l10n.recommendedForYou,
              onSeeAll: _openRecommended,
              child: _horizontal(context, items),
            );
          },
        );
      },
    );
  }

  // ------------------------------------------------------------------ 3 ----

  Widget _trendingGrid(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ReplayStreamBuilder<List<Product>>(
      stream: _shopProducts,
      builder: (context, shop) {
        return ReplayStreamBuilder<List<HomeTrendingItem>>(
          stream: _trendingItems,
          builder: (context, trending) {
            final products = shop.data ?? const <Product>[];
            final byId = {for (final p in products) p.id: p};
            // The shop's own Trending Now picks when it set any, else its
            // products.
            final picks = <Product>[
              for (final t in trending.data ?? const <HomeTrendingItem>[])
                if (t.isProduct &&
                    t.productId != null &&
                    byId[t.productId] != null)
                  byId[t.productId]!,
            ];
            final source = picks.isNotEmpty ? picks : products;
            final all = source.where(_usable).toList();
            if (all.isEmpty) return const SizedBox.shrink();
            final shown = all.take(_trendingShown).toList();
            final hasMore = all.length > shown.length;

            return _section(
              context,
              key: const Key('discovery-trending'),
              title: l10n.trendingNow2,
              child: Column(
                children: [
                  _grid(context, shown),
                  if (hasMore)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: OutlinedButton(
                        key: const Key('discovery-trending-more'),
                        onPressed: () =>
                            setState(() => _trendingShown += _page),
                        child: Text(l10n.showMoreProducts),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ---------------------------------------------------------- building ----

  Widget _section(
    BuildContext context, {
    required Key key,
    required String title,
    required Widget child,
    int? count,
    VoidCallback? onSeeAll,
  }) {
    final isDesktop = context.isDesktop;
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Title (and count) take the free width, so "See All" sits at
              // the far right.
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: isDesktop ? 22 : 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (count != null) ...[
                      AppSpacing.h10,
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$count',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onSeeAll != null)
                TextButton(
                  key: ValueKey('${(key as ValueKey<String>).value}-see-all'),
                  onPressed: onSeeAll,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    visualDensity: VisualDensity.compact,
                    // No right padding: the arrow lines up with the cards'
                    // right edge.
                    padding: const EdgeInsets.only(left: 8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        AppLocalizations.of(context).seeAll,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                ),
            ],
          ),
          AppSpacing.v14,
          child,
        ],
      ),
    );
  }

  /// Columns for a grid [width] pixels wide (shared by the grid and the rows,
  /// so a card is the same size in both).
  static int _columnsFor(double width) => width < 600
      ? 2
      : width < 900
      ? 3
      : width < 1200
      ? 4
      : width < 1600
      ? 5
      : 6;

  /// A side-scrolling row of product cards.
  ///
  /// On a phone a card is a fixed 172 wide. On wider screens it is sized like
  /// a card of the grid below, so the desktop type fits and names are not cut.
  Widget _horizontal(BuildContext context, List<Product> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final double cardWidth;
        final double ratio;
        if (width < 600) {
          cardWidth = 172;
          ratio = ResponsiveGrid.calculateProductAspectRatio(
            cardWidth * 2 + 12,
            2,
            showBrand: true,
          );
        } else {
          final columns = _columnsFor(width);
          cardWidth = (width - 12 * (columns - 1)) / columns;
          ratio = ResponsiveGrid.calculateProductAspectRatio(
            width,
            columns,
            showBrand: true,
          );
        }
        return SizedBox(
          height: cardWidth / ratio,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => AppSpacing.h12,
            itemBuilder: (context, i) => SizedBox(
              width: cardWidth,
              child: ProductCard(
                product: items[i],
                company: widget.company,
                onTap: () => context.push(AppRoutes.productPath(items[i].id)),
              ),
            ),
          ),
        );
      },
    );
  }

  /// A grid of product cards: two per row on a phone.
  Widget _grid(BuildContext context, List<Product> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = _columnsFor(width);
        final ratio = ResponsiveGrid.calculateProductAspectRatio(
          width,
          columns,
          showBrand: true,
        );
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            childAspectRatio: ratio,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) => ProductCard(
            product: items[i],
            company: widget.company,
            onTap: () => context.push(AppRoutes.productPath(items[i].id)),
          ),
        );
      },
    );
  }
}
