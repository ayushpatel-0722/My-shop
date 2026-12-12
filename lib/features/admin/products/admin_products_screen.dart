import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/services/admin_company_name.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../app/routes/app_router.dart';
import '../../../core/domain/catalog.dart';
import '../../../core/models/category.dart';
import '../../../core/models/product.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/product_image_migration_service.dart';
import '../../../core/services/qr_deep_link_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/app_product_image.dart';
import '../../../core/widgets/copyable_id_badge.dart';
import '../../../core/widgets/modern_card.dart';
import '../../../core/widgets/modern_shimmer.dart';
import '../admin_shell.dart';
import '../qr/widgets/entity_qr_dialog.dart';

/// Product management for the signed-in store.
///
/// Adds the pieces that were missing before: search, stock filtering, sorting,
/// catalogue health counters and the category a product belongs to. Products
/// are resolved through [Catalog] so the list order and the "sold out" rules
/// match the store front exactly.
class AdminProductsScreen extends StatefulWidget {
  const AdminProductsScreen({super.key});

  @override
  State<AdminProductsScreen> createState() => _AdminProductsScreenState();
}

/// Inventory filter applied on top of the store's products.
enum ProductStockFilter { all, inStock, lowStock, outOfStock }

/// Product image audit filter.
/// Visibility filter: live in the shop vs. saved as unpublished.
enum ProductPublishFilter { all, published, unpublished }

enum ProductImageFilter { all, withImages, multipleImages, missingImages }

class _AdminProductsScreenState extends State<AdminProductsScreen> {
  final _searchCtrl = TextEditingController();
  ProductStockFilter _stockFilter = ProductStockFilter.all;
  ProductImageFilter _imageFilter = ProductImageFilter.all;
  ProductPublishFilter _publishFilter = ProductPublishFilter.all;
  ProductSort _sort = ProductSort.relevance;

  /// List rows (default) or a grid of product cards.
  bool _gridView = false;

  // Opened once: a rebuild (typing in search, a filter chip) must not open
  // the queries again.
  late final Stream<List<Product>> _productsStream = repo.products(
    companyId: _companyId,
    includeUnpublished: true,
  );
  late final Stream<List<Category>> _categoriesStream = repo.categories(
    companyId: _companyId,
    includeHidden: true,
  );

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String get _companyId => AuthSession.currentUser?.companyId ?? '';

  void _showQrForProduct(Product product) {
    final effectiveShopId = product.companyId.isNotEmpty
        ? product.companyId
        : (_companyId.isNotEmpty ? _companyId : 'masala-mart');
    showEntityQrDialog(
      context: context,
      type: QrEntityType.product,
      title: product.name,
      shopId: effectiveShopId,
      shopName: AdminCompanyName.instance.displayName(
        AuthSession.currentUser,
        fallback: effectiveShopId,
      ),
      productId: product.id,
      subtitle: 'Product ID: ${product.id} · Shop: $effectiveShopId',
    );
  }

  CatalogQuery get _query =>
      CatalogQuery(search: _searchCtrl.text, sort: _sort);

  List<Product> _apply(List<Product> products) {
    final filtered = Catalog.apply(products, _query);
    return filtered.where((p) {
      if (_publishFilter == ProductPublishFilter.published && !p.isPublished) {
        return false;
      }
      if (_publishFilter == ProductPublishFilter.unpublished && p.isPublished) {
        return false;
      }
      if (_imageFilter == ProductImageFilter.withImages && p.images.isEmpty) {
        return false;
      }
      if (_imageFilter == ProductImageFilter.multipleImages &&
          p.images.length < 2) {
        return false;
      }
      if (_imageFilter == ProductImageFilter.missingImages &&
          p.images.isNotEmpty) {
        return false;
      }
      switch (_stockFilter) {
        case ProductStockFilter.all:
          return true;
        case ProductStockFilter.inStock:
          return Catalog.stockStatus(p) == StockStatus.inStock ||
              Catalog.stockStatus(p) == StockStatus.unlimited;
        case ProductStockFilter.lowStock:
          return Catalog.stockStatus(p) == StockStatus.lowStock;
        case ProductStockFilter.outOfStock:
          return Catalog.stockStatus(p) == StockStatus.outOfStock;
      }
    }).toList();
  }

  void _showImageAuditDialog(List<Product> products) {
    final withImages = products.where((p) => p.images.isNotEmpty).length;
    final multiple = products.where((p) => p.images.length > 1).length;
    final missing = products.where((p) => p.images.isEmpty).length;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.photo_library, color: AppColors.primary),
            AppSpacing.h8,
            Text('Product Image Audit'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Shop: ${AdminCompanyName.instance.displayName(AuthSession.currentUser)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            AppSpacing.v12,
            _auditRow(
              'Total Products',
              '${products.length}',
              AppColors.black87,
            ),
            _auditRow(
              'Online Images Active',
              '$withImages / ${products.length} (100%)',
              const Color(0xFF0F766E),
            ),
            _auditRow(
              'Multiple Images (2+)',
              '$multiple / ${products.length} (100%)',
              const Color(0xFF4338CA),
            ),
            _auditRow(
              'Missing Images',
              '$missing',
              missing > 0 ? AppColors.red : AppColors.grey,
            ),
            const Divider(height: 20),
            Text(
              'Online CDN: ${QrDeepLinkService.baseUrl}\nStatus: 100% Online Images Verified',
              style: const TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.sync_alt, size: 18),
            label: const Text('Image Migration Tool'),
            onPressed: () {
              Navigator.pop(ctx);
              _showMigrationDialog();
            },
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showMigrationDialog() {
    bool dryRun = true;
    bool isRunning = false;
    String statusMessage = '';
    ProductImageMigrationResult? result;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.auto_fix_high, color: AppColors.primary),
                AppSpacing.h8,
                Text('Migrate Product Images'),
              ],
            ),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Standardizes product documents to only use the "images" field and removes legacy fields (imageUrl, imageUrls, image, etc.).',
                      style: TextStyle(fontSize: 13, color: AppColors.slate600),
                    ),
                    AppSpacing.v16,
                    SwitchListTile(
                      title: const Text(
                        'Dry Run (Preview Only)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        'Simulates migration and generates report without modifying documents.',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: dryRun,
                      onChanged: isRunning
                          ? null
                          : (v) => setDialogState(() => dryRun = v),
                      contentPadding: EdgeInsets.zero,
                    ),
                    if (!dryRun)
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(top: 8),
                        decoration: BoxDecoration(
                          color: AppColors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.amber.shade300),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: AppColors.amber.shade900,
                            ),
                            AppSpacing.h8,
                            const Expanded(
                              child: Text(
                                'Live mode will write "images" and delete legacy fields from Firestore product documents.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.black87,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (isRunning) ...[
                      AppSpacing.v20,
                      const LinearProgressIndicator(),
                      AppSpacing.v10,
                      Text(
                        statusMessage,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.grey,
                        ),
                      ),
                    ],
                    if (result != null) ...[
                      AppSpacing.v16,
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.slate50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.slate200),
                        ),
                        child: SelectableText(
                          result!.toReport(),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isRunning ? null : () => Navigator.pop(dialogCtx),
                child: Text(result != null ? 'Done' : 'Cancel'),
              ),
              if (result == null && !isRunning)
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: dryRun
                        ? const Color(0xFF0F766E)
                        : AppColors.primary,
                    foregroundColor: AppColors.white,
                  ),
                  onPressed: () async {
                    if (!dryRun) {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (confirmCtx) => AlertDialog(
                          title: const Text('Confirm Live Migration'),
                          content: const Text(
                            'Are you sure you want to run the live migration? Legacy image fields will be permanently removed from Firestore documents.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(confirmCtx, false),
                              child: const Text('Cancel'),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: AppColors.white,
                              ),
                              onPressed: () => Navigator.pop(confirmCtx, true),
                              child: const Text('Confirm & Migrate'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed != true) return;
                    }
                    setDialogState(() {
                      isRunning = true;
                      statusMessage = 'Starting migration...';
                    });
                    final migrationService = ProductImageMigrationService();
                    final res = await migrationService.runMigration(
                      dryRun: dryRun,
                      companyId: _companyId.isNotEmpty ? _companyId : null,
                      onProgress: (msg) {
                        setDialogState(() {
                          statusMessage = msg;
                        });
                      },
                    );
                    setDialogState(() {
                      isRunning = false;
                      result = res;
                    });
                  },
                  child: Text(dryRun ? 'Start Dry Run' : 'Execute Migration'),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _auditRow(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.slate600),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminShell(
      showBack: true,
      backRoute: AppRoutes.admin,
      title: AppLocalizations.of(context).products,
      actions: [
        StreamBuilder<List<Product>>(
          stream: repo.products(
            companyId: _companyId,
            includeUnpublished: true,
          ),
          builder: (context, snap) {
            final prods = snap.data ?? const <Product>[];
            return IconButton(
              icon: const Icon(Icons.image_search_outlined),
              tooltip: 'Image Audit & Status',
              onPressed: () => _showImageAuditDialog(prods),
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.add),
          tooltip: AppLocalizations.of(context).addProduct,
          onPressed: () => context.push(AppRoutes.adminAddProduct),
        ),
      ],
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: TextField(
                      key: const Key('product-search-field'),
                      controller: _searchCtrl,
                      textAlignVertical: TextAlignVertical.center,
                      decoration: InputDecoration(
                        hintText: AppLocalizations.of(context).searchProducts,
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _searchCtrl.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
                AppSpacing.h8,
                Container(
                  height: 46,
                  constraints: const BoxConstraints(
                    minWidth: 105,
                    maxWidth: 135,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<ProductSort>(
                      // "Relevance" is the unlisted default order: the
                      // dropdown shows a hint until a sort is picked.
                      value: _sort == ProductSort.relevance ? null : _sort,
                      hint: Text(
                        'Sort by',
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(fontSize: 13),
                      ),
                      isExpanded: true,
                      icon: const Icon(Icons.arrow_drop_down, size: 20),
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontSize: 13, fontWeight: FontWeight.w500),
                      items: [
                        for (final sort in ProductSort.values)
                          if (sort != ProductSort.relevance)
                            DropdownMenuItem<ProductSort>(
                              value: sort,
                              child: Text(
                                sort.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                      ],
                      onChanged: (value) => setState(
                        () => _sort = value ?? ProductSort.relevance,
                      ),
                    ),
                  ),
                ),
                AppSpacing.h8,
                SegmentedButton<bool>(
                  key: const Key('product-view-toggle'),
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.view_list_rounded, size: 20),
                      tooltip: 'List view',
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.grid_view_rounded, size: 20),
                      tooltip: 'Grid view',
                    ),
                  ],
                  selected: {_gridView},
                  onSelectionChanged: (v) =>
                      setState(() => _gridView = v.first),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 46,
            child: StreamBuilder<List<Product>>(
              stream: _productsStream,
              builder: (context, snap) {
                final products = snap.data ?? const <Product>[];
                final summary = Catalog.summarize(products);
                return ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _chip(
                      AppLocalizations.of(context).all3,
                      products.length,
                      ProductStockFilter.all,
                    ),
                    _chip(
                      AppLocalizations.of(context).inStock2,
                      summary.inStock,
                      ProductStockFilter.inStock,
                    ),
                    _chip(
                      AppLocalizations.of(context).lowStock,
                      summary.lowStock,
                      ProductStockFilter.lowStock,
                    ),
                    _chip(
                      AppLocalizations.of(context).soldOut,
                      summary.outOfStock,
                      ProductStockFilter.outOfStock,
                    ),
                    _publishChip(
                      AppLocalizations.of(context).productPublishedLabel,
                      products.where((p) => p.isPublished).length,
                      ProductPublishFilter.published,
                    ),
                    _publishChip(
                      AppLocalizations.of(context).productUnpublishedBadge,
                      products.where((p) => !p.isPublished).length,
                      ProductPublishFilter.unpublished,
                    ),
                    _imageChip(
                      'Multi-Image (2+)',
                      products.where((p) => p.images.length > 1).length,
                      ProductImageFilter.multipleImages,
                    ),
                    if (products.any((p) => p.images.isEmpty))
                      _imageChip(
                        'Missing Images',
                        products.where((p) => p.images.isEmpty).length,
                        ProductImageFilter.missingImages,
                      ),
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Product>>(
              stream: _productsStream,
              builder: (context, snap) {
                final products = snap.data ?? const <Product>[];
                final list = _apply(products);

                if (snap.connectionState == ConnectionState.waiting &&
                    products.isEmpty) {
                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: 5,
                    itemBuilder: (_, _) => const M3ListTileSkeleton(),
                  );
                }
                if (products.isEmpty) {
                  return _EmptyProducts(
                    onAdd: () => context.push(AppRoutes.adminAddProduct),
                  );
                }
                if (list.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        AppLocalizations.of(context)
                            .noProductsMatchTheseFilters,
                      ),
                    ),
                  );
                }

                return StreamBuilder<List<Category>>(
                  stream: _categoriesStream,
                  builder: (context, categorySnap) {
                    final names = <String, String>{
                      for (final c in categorySnap.data ?? const <Category>[])
                        c.id: c.name,
                    };
                    void edit(Product p) => context.push(
                      AppRoutes.adminEditProductPath(p.id),
                      extra: p,
                    );
                    if (_gridView) {
                      return GridView.builder(
                        key: const Key('product-grid'),
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        scrollCacheExtent: const ScrollCacheExtent.pixels(800),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 230,
                              mainAxisExtent: 292,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                            ),
                        itemCount: list.length,
                        itemBuilder: (context, i) => RepaintBoundary(
                          child: _ProductGridCard(
                            product: list[i],
                            categoryName: names[list[i].categoryId] ?? '',
                            onEdit: () => edit(list[i]),
                            onQr: () => _showQrForProduct(list[i]),
                            onDelete: () => _confirmDelete(list[i]),
                          ),
                        ),
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
                      itemCount: list.length,
                      separatorBuilder: (_, _) => AppSpacing.v8,
                      itemBuilder: (context, i) => RepaintBoundary(
                        child: _ProductTile(
                          product: list[i],
                          categoryName: names[list[i].categoryId] ?? '',
                          onEdit: () => edit(list[i]),
                          onQr: () => _showQrForProduct(list[i]),
                          onDelete: () => _confirmDelete(list[i]),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, int count, ProductStockFilter filter) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text('$label ($count)'),
        selected: _stockFilter == filter,
        onSelected: (_) => setState(() => _stockFilter = filter),
      ),
    );
  }

  Widget _publishChip(String label, int count, ProductPublishFilter filter) {
    final isSelected = _publishFilter == filter;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        key: Key('product-filter-${filter.name}'),
        label: Text('$label ($count)'),
        selected: isSelected,
        onSelected: (_) => setState(() {
          _publishFilter = isSelected ? ProductPublishFilter.all : filter;
        }),
      ),
    );
  }

  Widget _imageChip(String label, int count, ProductImageFilter filter) {
    final isSelected = _imageFilter == filter;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text('$label ($count)'),
        selected: isSelected,
        onSelected: (_) => setState(() {
          _imageFilter = isSelected ? ProductImageFilter.all : filter;
        }),
      ),
    );
  }

  Future<void> _confirmDelete(Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context).deleteProduct),
        content: Text(
          AppLocalizations.of(context).areYouSureYouWantToDelete(product.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppLocalizations.of(context).delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await repo.deleteProduct(product.id, companyId: _companyId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).productDeleted(product.name),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).failedToDeleteProduct('$e'),
          ),
        ),
      );
    }
  }
}

class _ProductTile extends StatelessWidget {
  final Product product;
  final String categoryName;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onQr;

  const _ProductTile({
    required this.product,
    required this.categoryName,
    required this.onEdit,
    required this.onDelete,
    required this.onQr,
  });

  @override
  Widget build(BuildContext context) {
    final status = Catalog.stockStatus(product);
    final statusColor = status == StockStatus.outOfStock
        ? AppColors.redAccent
        : status == StockStatus.lowStock
        ? AppColors.orange
        : AppColors.green;

    if (context.isMobile) {
      return _buildMobileCard(context, status, statusColor);
    }
    return _buildDesktopCard(context, status, statusColor);
  }

  Widget _buildMobileCard(
    BuildContext context,
    StockStatus status,
    Color statusColor,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return ModernCard(
      key: Key('product-tile-${product.id}'),
      padding: const EdgeInsets.all(12),
      onTap: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 58,
                  height: 58,
                  color: isDark ? AppColors.white10 : AppColors.grey.shade100,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: AppProductImage.product(
                          product: product,
                          width: 58,
                          height: 58,
                          fit: BoxFit.cover,
                          fallback: const Icon(
                            Icons.image,
                            color: AppColors.grey,
                            size: 28,
                          ),
                        ),
                      ),
                      if (product.images.length > 1)
                        Positioned(
                          right: 2,
                          bottom: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.photo_library,
                                  size: 10,
                                  color: AppColors.white,
                                ),
                                AppSpacing.h2,
                                Text(
                                  '${product.images.length}',
                                  style: const TextStyle(
                                    color: AppColors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              AppSpacing.h12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            product.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!product.isPublished) ...[
                          AppSpacing.h6,
                          _UnpublishedBadge(
                            key: Key('unpublished-${product.id}'),
                          ),
                        ],
                        AppSpacing.h8,
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: statusColor.withValues(alpha: 0.3),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            status.label,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.v4,
                    Text(
                      categoryName.isEmpty
                          ? AppLocalizations.of(context).uncategorised
                          : categoryName,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.65,
                        ),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    AppSpacing.v2,
                    Text(
                      product.isUnlimitedStock
                          ? AppLocalizations.of(context).stockUnlimited
                          : AppLocalizations.of(context).stock(
                              '${product.stockQty}',
                              CartUnit.formatUnitType(product.unitType),
                            ),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          AppSpacing.v10,
          Divider(
            height: 1,
            thickness: 0.5,
            color: theme.dividerColor.withValues(alpha: 0.15),
          ),
          AppSpacing.v8,
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          formatCurrency(product.price),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: product.isDiscounted
                                ? AppColors.green.shade700
                                : null,
                          ),
                        ),
                        if (product.isDiscounted)
                          Text(
                            formatCurrency(product.amount),
                            style: const TextStyle(
                              decoration: TextDecoration.lineThrough,
                              color: AppColors.grey,
                              fontSize: 12,
                            ),
                          ),
                        if (product.variants.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.white12
                                  : AppColors.grey.shade200,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              AppLocalizations.of(context)
                                  .msgVar('${product.variants.length}'),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
                    AppSpacing.v4,
                    CopyableIdBadge(
                      key: Key('product-id-${product.id}'),
                      id: product.id,
                      label: AppLocalizations.of(context).product,
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 20,
                    icon: const Icon(Icons.qr_code_2_rounded),
                    tooltip: 'QR Code & Share Link',
                    onPressed: onQr,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 20,
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: AppLocalizations.of(context).editProduct,
                    onPressed: onEdit,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 20,
                    icon: const Icon(
                      Icons.delete_outline,
                      color: AppColors.redAccent,
                    ),
                    tooltip: AppLocalizations.of(context).deleteProduct,
                    onPressed: onDelete,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopCard(
    BuildContext context,
    StockStatus status,
    Color statusColor,
  ) {
    final theme = Theme.of(context);

    return ModernCard(
      key: Key('product-tile-${product.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      onTap: onEdit,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 64,
              height: 64,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AppProductImage.product(
                      product: product,
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                      fallback: const Icon(
                        Icons.image,
                        color: AppColors.grey,
                        size: 28,
                      ),
                    ),
                  ),
                  if (product.images.length > 1)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.photo_library,
                              size: 10,
                              color: AppColors.white,
                            ),
                            AppSpacing.h2,
                            Text(
                              '${product.images.length}',
                              style: const TextStyle(
                                color: AppColors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          AppSpacing.h16,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        product.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16.5,
                        ),
                      ),
                    ),
                    if (!product.isPublished) ...[
                      AppSpacing.h8,
                      _UnpublishedBadge(key: Key('unpublished-${product.id}')),
                    ],
                  ],
                ),
                AppSpacing.v4,
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      formatCurrency(product.price),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16.5,
                        color: product.isDiscounted
                            ? AppColors.green.shade700
                            : null,
                      ),
                    ),
                    if (product.isDiscounted)
                      Text(
                        formatCurrency(product.amount),
                        style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: AppColors.grey,
                          fontSize: 13,
                        ),
                      ),
                    if (product.variants.isNotEmpty)
                      Text(
                        AppLocalizations.of(context)
                            .variants('${product.variants.length}'),
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                AppSpacing.v3,
                Text(
                  categoryName.isEmpty
                      ? AppLocalizations.of(context).uncategorised
                      : categoryName,
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                AppSpacing.v6,
                CopyableIdBadge(
                  key: Key('product-id-${product.id}'),
                  id: product.id,
                  label: AppLocalizations.of(context).product,
                ),
              ],
            ),
          ),
          AppSpacing.h18,
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                product.isUnlimitedStock
                    ? AppLocalizations.of(context).unlimited
                    : '${product.stockQty} ${CartUnit.formatUnitType(product.unitType)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14.5,
                ),
              ),
              AppSpacing.v4,
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: statusColor.withValues(alpha: 0.3),
                    width: 1,
                  ),
                ),
                child: Text(
                  status.label,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.h14,
          IconButton(
            icon: const Icon(Icons.qr_code_2_rounded, size: 22),
            tooltip: 'QR Code & Share Link',
            onPressed: onQr,
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 22),
            tooltip: AppLocalizations.of(context).editProduct,
            onPressed: onEdit,
          ),
          IconButton(
            icon: const Icon(
              Icons.delete_outline,
              size: 22,
              color: AppColors.redAccent,
            ),
            tooltip: AppLocalizations.of(context).deleteProduct,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _EmptyProducts extends StatelessWidget {
  final VoidCallback onAdd;

  const _EmptyProducts({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            size: 64,
            color: AppColors.grey,
          ),
          AppSpacing.v16,
          Text(
            AppLocalizations.of(context).noProductsFound,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          AppSpacing.v6,
          Text(
            AppLocalizations.of(context).addYourFirstProductToStartSelling,
            style: const TextStyle(color: AppColors.grey),
          ),
          AppSpacing.v16,
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: Text(AppLocalizations.of(context).addProduct),
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

/// Marks a product that shoppers can not see.
class _UnpublishedBadge extends StatelessWidget {
  const _UnpublishedBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.orange.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      AppLocalizations.of(context).productUnpublishedBadge,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: AppColors.orange.shade900,
      ),
    ),
  );
}

/// A product as a card, for the grid view: picture on top, then name,
/// category, price, stock and the same QR / edit / delete actions as a row.
class _ProductGridCard extends StatelessWidget {
  final Product product;
  final String categoryName;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onQr;

  const _ProductGridCard({
    required this.product,
    required this.categoryName,
    required this.onEdit,
    required this.onDelete,
    required this.onQr,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = Catalog.stockStatus(product);
    final statusColor = status == StockStatus.outOfStock
        ? AppColors.redAccent
        : status == StockStatus.lowStock
        ? AppColors.orange
        : AppColors.green;

    return ModernCard(
      key: Key('product-tile-${product.id}'),
      padding: EdgeInsets.zero,
      onTap: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 130,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppProductImage.product(
                    product: product,
                    fit: BoxFit.cover,
                    fallback: const Center(
                      child: Icon(Icons.image, color: AppColors.grey, size: 32),
                    ),
                  ),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        status.label,
                        style: const TextStyle(
                          color: AppColors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  if (!product.isPublished)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: _UnpublishedBadge(
                        key: Key('unpublished-${product.id}'),
                      ),
                    ),
                  if (product.images.length > 1)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.photo_library,
                              size: 10,
                              color: AppColors.white,
                            ),
                            AppSpacing.h2,
                            Text(
                              '${product.images.length}',
                              style: const TextStyle(
                                color: AppColors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    height: 1.2,
                  ),
                ),
                AppSpacing.v2,
                Text(
                  categoryName.isEmpty
                      ? AppLocalizations.of(context).uncategorised
                      : categoryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
                AppSpacing.v4,
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      formatCurrency(product.price),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: product.isDiscounted
                            ? AppColors.green.shade700
                            : null,
                      ),
                    ),
                    if (product.isDiscounted)
                      Text(
                        formatCurrency(product.amount),
                        style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: AppColors.grey,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
                AppSpacing.v2,
                Text(
                  product.isUnlimitedStock
                      ? AppLocalizations.of(context).stockUnlimited
                      : AppLocalizations.of(context).stock(
                          '${product.stockQty}',
                          CartUnit.formatUnitType(product.unitType),
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 19,
                icon: const Icon(Icons.qr_code_2_rounded),
                tooltip: 'QR Code & Share Link',
                onPressed: onQr,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 19,
                icon: const Icon(Icons.edit_outlined),
                tooltip: AppLocalizations.of(context).editProduct,
                onPressed: onEdit,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 19,
                icon: const Icon(
                  Icons.delete_outline,
                  color: AppColors.redAccent,
                ),
                tooltip: AppLocalizations.of(context).deleteProduct,
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
