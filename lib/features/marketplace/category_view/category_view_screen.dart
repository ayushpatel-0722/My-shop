import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/domain/catalog.dart';
import '../../../core/domain/category_tree.dart';
import '../../../core/models/category.dart';
import '../../../core/models/company.dart';
import '../../../core/models/product.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/back_to_admin_button.dart';
import '../../../core/widgets/modern_shimmer.dart';
import '../../auth/widgets/auth_bottom_sheet.dart';
import '../../checkout/cart/cart_cubit.dart';
import '../widgets/product_card.dart';
import '../widgets/web_header.dart';

/// Category explorer screen.
///
/// Features:
///  * Scoped to specific store (`companyId`) when navigated from Company Storefront "See All",
///    or marketplace-wide when navigated from Home / Categories.
///  * Matches products by category ID, name, slug, type, productList, and descendant hierarchy.
///  * Sub-category filter pills if parent category has children.
///  * Sorting and "In stock only" switch.
///  * Clean white AppBar with search and live cart badge.
class CategoryViewScreen extends StatefulWidget {
  final String categoryId;
  final String categoryName;

  /// When set, the explorer lists only this store's products — the company
  /// storefront's "See All" links land here pre-filtered.
  final String companyId;

  const CategoryViewScreen({
    super.key,
    required this.categoryId,
    this.categoryName = '',
    this.companyId = '',
  });

  @override
  State<CategoryViewScreen> createState() => _CategoryViewScreenState();
}

class _CategoryViewScreenState extends State<CategoryViewScreen> {
  ProductSort _sort = ProductSort.relevance;
  bool _inStockOnly = false;
  String? _selectedSubCatId;
  Company? _company;

  @override
  void initState() {
    super.initState();
    if (widget.companyId.isNotEmpty) {
      repo.company(widget.companyId).then((comp) {
        if (mounted && comp != null) {
          setState(() => _company = comp);
        }
      });
    }
  }

  Widget _buildDesktopBreadcrumbs(
    BuildContext context, {
    required VoidCallback onBack,
  }) {
    final catTitle = widget.categoryName.isNotEmpty
        ? widget.categoryName
        : AppLocalizations.of(context).category;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(bottom: BorderSide(color: AppColors.slate200, width: 1)),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: onBack,
            borderRadius: BorderRadius.circular(4),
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
          if (widget.companyId.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Icon(
                Icons.chevron_right,
                size: 15,
                color: AppColors.slate400,
              ),
            ),
            InkWell(
              onTap: () {
                final slug = _company?.slug.isNotEmpty == true
                    ? _company!.slug
                    : widget.companyId;
                context.go(AppRoutes.companyPath(slug));
              },
              child: Text(
                _company?.name ?? 'Store',
                style: const TextStyle(
                  color: AppColors.slate500,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.chevron_right,
              size: 15,
              color: AppColors.slate400,
            ),
          ),
          Flexible(
            child: Text(
              catTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.slate800,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    void handleBack() {
      if (context.canPop()) {
        context.pop();
      } else if (widget.companyId.isNotEmpty) {
        context.go(AppRoutes.companyPath(widget.companyId));
      } else {
        context.go(AppRoutes.home);
      }
    }

    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          handleBack();
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.backgroundLight,
        appBar: context.isDesktop
            ? const PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: WebHeader(),
              )
            : AppBar(
                backgroundColor: AppColors.white,
                surfaceTintColor: AppColors.transparent,
                elevation: 0.5,
                shadowColor: const Color.fromRGBO(0, 0, 0, 0.08),
                leading: BackButton(
                  color: AppColors.textPrimary,
                  onPressed: handleBack,
                ),
                title: Text(
                  widget.categoryName.isNotEmpty
                      ? widget.categoryName
                      : AppLocalizations.of(context).category,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                actions: [
                  const BackToAdminButton(),
                  IconButton(
                    icon: const Icon(
                      Icons.search_rounded,
                      color: AppColors.textPrimary,
                    ),
                    tooltip: AppLocalizations.of(context).searchProducts,
                    onPressed: () {
                      if (widget.companyId.isNotEmpty) {
                        context.push(
                          '${AppRoutes.search}?companyId=${widget.companyId}',
                        );
                      } else {
                        context.push(AppRoutes.search);
                      }
                    },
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
                            if (ok && context.mounted) {
                              context.push(AppRoutes.cart);
                            }
                            return;
                          }
                          context.push(AppRoutes.cart);
                        },
                      );
                    },
                  ),
                  AppSpacing.h6,
                ],
              ),
        body: StreamBuilder<List<Category>>(
          stream: widget.companyId.isNotEmpty
              ? repo.categories(companyId: widget.companyId)
              : repo.categories(),
          builder: (context, categorySnap) {
            final categories = categorySnap.data ?? const <Category>[];

            // 1. Resolve active category
            Category? activeCat;
            final targetId = widget.categoryId.trim().toLowerCase();
            final targetName = widget.categoryName.trim().toLowerCase();
            for (final c in categories) {
              if (c.id.toLowerCase() == targetId ||
                  c.id.replaceAll('_', '-').toLowerCase() == targetId ||
                  c.id.replaceAll('-', '_').toLowerCase() == targetId ||
                  c.name.toLowerCase() == targetId ||
                  (targetName.isNotEmpty &&
                      c.name.toLowerCase() == targetName)) {
                activeCat = c;
                break;
              }
            }

            // 2. Collect all matching target IDs / names / descendant IDs
            final descendantIds = activeCat != null
                ? CategoryHierarchy.descendantIds(activeCat.id, categories)
                : const <String>{};

            final targetIds = <String>{
              if (widget.categoryId.isNotEmpty) widget.categoryId,
              if (widget.categoryName.isNotEmpty) widget.categoryName,
              if (activeCat != null) ...[
                activeCat.id,
                activeCat.name,
                ...descendantIds,
              ],
            };

            // 3. Child subcategories for chip filter bar (admin-defined order)
            final subCategories =
                (activeCat != null
                        ? categories
                              .where((c) => c.parentId == activeCat!.id)
                              .toList()
                        : <Category>[])
                    .toList()
                  ..sort(CategoryHierarchy.compareByOrder);

            final effectiveFilterIds = _selectedSubCatId != null
                ? {_selectedSubCatId!}
                : targetIds;

            // Curated product order: the deepest selected category's productList.
            Category? selectedSubCat;
            if (_selectedSubCatId != null) {
              for (final c in categories) {
                if (c.id == _selectedSubCatId) {
                  selectedSubCat = c;
                  break;
                }
              }
            }
            final productOrder =
                (selectedSubCat ?? activeCat)?.productList ?? const <String>[];

            return StreamBuilder<List<Product>>(
              stream: widget.companyId.isNotEmpty
                  ? repo.products(companyId: widget.companyId)
                  : repo.products(),
              builder: (context, productSnap) {
                final loading =
                    productSnap.connectionState == ConnectionState.waiting &&
                    (productSnap.data?.isEmpty ?? true);

                final rawProducts = productSnap.data ?? const <Product>[];

                final products = Catalog.apply(
                  rawProducts,
                  CatalogQuery(
                    categoryIds: effectiveFilterIds,
                    companyIds: widget.companyId.isNotEmpty
                        ? {widget.companyId}
                        : const <String>{},
                    categories: categories,
                    sort: _sort,
                    inStockOnly: _inStockOnly,
                    productOrder: productOrder,
                  ),
                );

                return Column(
                  children: [
                    if (context.isDesktop)
                      _buildDesktopBreadcrumbs(context, onBack: handleBack),

                    // Sub-category filter pills if parent has children
                    if (subCategories.isNotEmpty) ...[
                      Container(
                        height: 44,
                        margin: const EdgeInsets.only(top: 8, bottom: 4),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          physics: const BouncingScrollPhysics(),
                          itemCount: subCategories.length + 1,
                          separatorBuilder: (_, _) => AppSpacing.h8,
                          itemBuilder: (context, idx) {
                            if (idx == 0) {
                              final isSel = _selectedSubCatId == null;
                              return _SubCategoryPill(
                                label: AppLocalizations.of(context).all2(
                                  widget.categoryName.isNotEmpty
                                      ? widget.categoryName
                                      : AppLocalizations.of(context).items4,
                                ),
                                isSelected: isSel,
                                onTap: () =>
                                    setState(() => _selectedSubCatId = null),
                              );
                            }
                            final sub = subCategories[idx - 1];
                            final isSel = _selectedSubCatId == sub.id;
                            return _SubCategoryPill(
                              label: sub.name,
                              isSelected: isSel,
                              onTap: () => setState(() {
                                _selectedSubCatId = isSel ? null : sub.id;
                              }),
                            );
                          },
                        ),
                      ),
                    ],

                    // Toolbar: count, in-stock switch, sort dropdown
                    _Toolbar(
                      count: products.length,
                      sort: _sort,
                      inStockOnly: _inStockOnly,
                      onSortChanged: (value) => setState(
                        () => _sort = value ?? ProductSort.relevance,
                      ),
                      onStockChanged: (value) =>
                          setState(() => _inStockOnly = value),
                    ),

                    // Products Grid / Empty state / Loading
                    Expanded(
                      child: loading
                          ? const SingleChildScrollView(
                              child: Padding(
                                padding: EdgeInsets.only(top: 12),
                                child: M3ProductGridSkeleton(itemCount: 6),
                              ),
                            )
                          : products.isEmpty
                          ? _EmptyCategory(
                              categoryName: widget.categoryName,
                              hasStockFilter: _inStockOnly,
                              onClearStockFilter: () =>
                                  setState(() => _inStockOnly = false),
                            )
                          : LayoutBuilder(
                              builder: (context, constraints) {
                                final width = constraints.maxWidth - 32;
                                final crossAxisCount =
                                    ResponsiveGrid.calculateCrossAxisCount(
                                      width,
                                      maxCardWidth: 280,
                                      maxCount: 5,
                                    );
                                final childAspectRatio =
                                    ResponsiveGrid.calculateProductAspectRatio(
                                      width,
                                      crossAxisCount,
                                      showBrand: true,
                                    );
                                return GridView.builder(
                                  padding: const EdgeInsets.all(16),
                                  physics: const BouncingScrollPhysics(),
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: crossAxisCount,
                                        childAspectRatio: childAspectRatio,
                                        crossAxisSpacing: 12,
                                        mainAxisSpacing: 12,
                                      ),
                                  itemCount: products.length,
                                  itemBuilder: (context, i) => ProductCard(
                                    product: products[i],
                                    onTap: () => context.push(
                                      AppRoutes.productPath(products[i].id),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _SubCategoryPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _SubCategoryPill({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: isSelected ? AppColors.textPrimary : AppColors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isSelected
                    ? AppColors.textPrimary
                    : const Color(0xFFE2E6EC),
                width: 1,
              ),
              boxShadow: isSelected
                  ? const [
                      BoxShadow(
                        color: Color.fromRGBO(0, 0, 0, 0.08),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? AppColors.white : AppColors.gray600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  final int count;
  final ProductSort sort;
  final bool inStockOnly;
  final ValueChanged<ProductSort?> onSortChanged;
  final ValueChanged<bool> onStockChanged;

  const _Toolbar({
    required this.count,
    required this.sort,
    required this.inStockOnly,
    required this.onSortChanged,
    required this.onStockChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.white,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(
        children: [
          Text(
            AppLocalizations.of(context).productCount(count),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.gray500,
            ),
          ),
          const Spacer(),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppLocalizations.of(context).inStock2,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.gray600,
                ),
              ),
              Transform.scale(
                scale: 0.8,
                child: Switch(
                  value: inStockOnly,
                  activeThumbColor: AppColors.primary,
                  onChanged: onStockChanged,
                ),
              ),
            ],
          ),
          AppSpacing.h4,
          PopupMenuButton<ProductSort>(
            icon: const Icon(
              Icons.filter_list_rounded,
              size: 20,
              color: AppColors.gray600,
            ),
            tooltip: 'Filter',
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: onSortChanged,
            itemBuilder: (context) => [
              for (final value in ProductSort.values)
                if (value != ProductSort.relevance &&
                    value != ProductSort.rating)
                  PopupMenuItem<ProductSort>(
                    value: value,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            value.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: value == sort
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: value == sort
                                  ? AppColors.primary
                                  : AppColors.slate800,
                            ),
                          ),
                        ),
                        if (value == sort)
                          const Icon(
                            Icons.check,
                            size: 16,
                            color: AppColors.primary,
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyCategory extends StatelessWidget {
  final String categoryName;
  final bool hasStockFilter;
  final VoidCallback onClearStockFilter;

  const _EmptyCategory({
    this.categoryName = '',
    required this.hasStockFilter,
    required this.onClearStockFilter,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: const BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.category_outlined,
                size: 40,
                color: AppColors.primary,
              ),
            ),
            AppSpacing.v16,
            Text(
              AppLocalizations.of(context).noProductsInThisCategory,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            AppSpacing.v6,
            Text(
              AppLocalizations.of(
                context,
              ).productsAssignedToThisCategoryOrItsSubCategoriesWillShowUpHere,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.gray500, fontSize: 13),
            ),
            if (hasStockFilter) ...[
              AppSpacing.v16,
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(AppLocalizations.of(context).showOutOfStockItems),
                onPressed: onClearStockFilter,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
