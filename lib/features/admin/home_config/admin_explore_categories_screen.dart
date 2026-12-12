import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../core/models/category.dart';
import '../../../core/models/company.dart';
import '../../../core/models/home_explore_category.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/widgets/category_cover_builder.dart';
import '../../../core/widgets/submission_loading_overlay.dart';
import '../admin_shell.dart';
import '../storefront_lock/locked_admin_shell.dart';
import 'widgets/shop_selector_bar.dart';

/// Admin screen to manage category cards displayed in the user home screen's
/// "Explore Categories" section for a specific shop.
class AdminExploreCategoriesScreen extends StatefulWidget {
  const AdminExploreCategoriesScreen({super.key});

  @override
  State<AdminExploreCategoriesScreen> createState() =>
      _AdminExploreCategoriesScreenState();
}

class _AdminExploreCategoriesScreenState
    extends State<AdminExploreCategoriesScreen> {
  Company? _selectedShop;
  bool _isLoadingShop = true;
  bool _isSaving = false;
  String? _savingMessage;

  Future<void> _runMutation(
    String message,
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _savingMessage = message;
    });
    try {
      await action();
      if (!mounted) return;
      if (successMessage != null) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(successMessage),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text('Failed to update Explore Categories: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _savingMessage = null;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _initShop();
  }

  Future<void> _initShop() async {
    final user = AuthSession.currentUser;
    final adminCompanyId = user?.companyId ?? '';

    final shops = await repo.companies(includeHidden: true).first;
    if (!mounted) return;

    if (adminCompanyId.isNotEmpty) {
      final found = shops.where((s) => s.id == adminCompanyId).firstOrNull;
      setState(() {
        _selectedShop =
            found ??
            Company(
              id: adminCompanyId,
              slug: adminCompanyId,
              name: user?.companyName.isNotEmpty == true
                  ? user!.companyName
                  : adminCompanyId,
            );
        _isLoadingShop = false;
      });
    } else if (shops.isNotEmpty) {
      // Default to Masala Mart if available, else first shop
      final masala = shops
          .where(
            (s) =>
                s.id == 'masala-mart' ||
                s.name.toLowerCase().contains('masala'),
          )
          .firstOrNull;
      setState(() {
        _selectedShop = masala ?? shops.first;
        _isLoadingShop = false;
      });
    } else {
      setState(() {
        _isLoadingShop = false;
      });
    }
  }

  void _onShopChanged(Company shop) {
    setState(() {
      _selectedShop = shop;
    });
  }

  void _showAddCategorySheet(
    BuildContext context,
    Company shop,
    List<HomeExploreCategory> existing,
  ) {
    final existingCategoryIds = existing.map((e) => e.categoryId).toSet();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.category_rounded,
                      color: AppColors.primary,
                    ),
                    AppSpacing.h10,
                    Expanded(
                      child: Text(
                        'Add Category to Explore (${shop.name})',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                AppSpacing.v12,
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.60,
                  ),
                  child: CategoryCoverBuilder(
                    companyId: shop.id,
                    builder: (context, coverFor) =>
                        StreamBuilder<List<Category>>(
                          stream: repo.categories(
                            companyId: shop.id,
                            includeHidden: true,
                          ),
                          builder: (context, snap) {
                            if (snap.connectionState ==
                                    ConnectionState.waiting &&
                                !snap.hasData) {
                              return const SizedBox(
                                height: 200,
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            }

                            final categories = snap.data ?? const <Category>[];
                            if (categories.isEmpty) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 40),
                                child: Center(
                                  child: Text(
                                    'No categories found for this shop.\nPlease add categories first in Category Management.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: AppColors.slate500),
                                  ),
                                ),
                              );
                            }

                            return ListView.separated(
                              shrinkWrap: true,
                              itemCount: categories.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final cat = categories[i];
                                final isAlreadyConfigured = existingCategoryIds
                                    .contains(cat.id);

                                return ListTile(
                                  leading: Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: AppColors.slate100,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: _buildCategoryIcon(
                                        cat,
                                        coverFor(cat),
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    cat.name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isAlreadyConfigured
                                          ? AppColors.slate400
                                          : AppColors.textPrimary,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'ID: ${cat.id}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: isAlreadyConfigured
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.slate200,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: const Text(
                                            'Already Added',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.slate500,
                                            ),
                                          ),
                                        )
                                      : ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.primary,
                                            foregroundColor: AppColors.white,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 6,
                                            ),
                                          ),
                                          onPressed: () async {
                                            Navigator.pop(ctx);
                                            await _addCategory(
                                              shop,
                                              cat,
                                              existing.length,
                                            );
                                          },
                                          child: const Text('Add'),
                                        ),
                                );
                              },
                            );
                          },
                        ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _addCategory(Company shop, Category cat, int nextOrder) async {
    final entry = HomeExploreCategory(
      id: '${shop.id}_${cat.id}',
      shopId: shop.id,
      shopName: shop.name,
      categoryId: cat.id,
      categoryName: cat.name,
      isActive: true,
      displayOrder: nextOrder,
      createdAt: DateTime.now(),
      createdBy: AuthSession.currentUser?.id ?? '',
    );

    await _runMutation(
      'Adding category...',
      () => repo.saveHomeExploreCategory(entry),
      successMessage: 'Added "${cat.name}" to Explore Categories.',
    );
  }

  Future<void> _deleteCategory(HomeExploreCategory entry) async {
    if (_isSaving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Category?'),
        content: Text(
          'Remove "${entry.categoryName.isNotEmpty ? entry.categoryName : entry.categoryId}" from Explore Categories on the home screen?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _runMutation(
        'Removing category...',
        () => repo.deleteHomeExploreCategory(entry.id),
        successMessage: 'Removed category from Explore Categories.',
      );
    }
  }

  /// The category's own image, else the photo of its first product that has
  /// one ([coverUrl]), else its emoji / a generic icon.
  Widget _buildCategoryIcon(Category cat, String? coverUrl) {
    final isImageIcon =
        cat.iconUrl.startsWith('http://') || cat.iconUrl.startsWith('https://');
    final image = isImageIcon ? cat.iconUrl : (coverUrl ?? '');
    if (image.isNotEmpty) {
      return Image.network(
        image,
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallbackCategoryIcon(cat),
      );
    }
    return _fallbackCategoryIcon(cat);
  }

  Widget _fallbackCategoryIcon(Category cat) {
    if (cat.iconUrl.isNotEmpty && cat.iconUrl.runes.length <= 4) {
      return Center(
        child: Text(cat.iconUrl, style: const TextStyle(fontSize: 22)),
      );
    }
    return const Center(
      child: Icon(Icons.category_rounded, color: AppColors.primary, size: 24),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingShop) {
      return const AdminShell(
        title: 'Home Explore Categories',
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final shop = _selectedShop;
    if (shop == null) {
      return AdminShell(
        title: 'Home Explore Categories',
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.storefront, size: 56, color: AppColors.grey),
              AppSpacing.v12,
              const Text('No authorized shop found.'),
              AppSpacing.v12,
              ElevatedButton(onPressed: _initShop, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: !_isSaving,
      child: SubmissionLoadingOverlay(
        overlayKey: const Key('explore-categories-saving-overlay'),
        isLoading: _isSaving,
        title: _savingMessage ?? 'Saving changes...',
        subtitle: 'Please wait while we update Explore Categories.',
        child: LockedAdminShell(
          title: 'Home Explore Categories',
          actions: [
            IconButton(
              icon: const Icon(Icons.help_outline),
              tooltip: 'Help',
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Explore Categories'),
                    content: const Text(
                      'Configure the categories that appear on the customer home screen in the "Explore Categories" section.\n\n'
                      '• Toggle the switch to activate/deactivate an item.\n'
                      '• Reorder using drag-and-drop or the Up/Down buttons.\n'
                      '• Delete an item to remove it from this shop\'s home screen section.\n'
                      '• If no categories are configured, the screen falls back to the default catalogue.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Got it'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.white,
            icon: const Icon(Icons.add),
            label: const Text('Add Category'),
            onPressed: () async {
              final entries = await repo
                  .homeExploreCategories(shopId: shop.id)
                  .first;
              if (context.mounted) {
                _showAddCategorySheet(context, shop, entries);
              }
            },
          ),
          child: Column(
            children: [
              ShopSelectorBar(
                selectedShop: shop,
                onShopChanged: _onShopChanged,
              ),
              Expanded(
                child: StreamBuilder<List<HomeExploreCategory>>(
                  stream: repo.homeExploreCategories(shopId: shop.id),
                  builder: (context, configSnap) {
                    if (configSnap.connectionState == ConnectionState.waiting &&
                        !configSnap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final entries =
                        configSnap.data ?? const <HomeExploreCategory>[];

                    return CategoryCoverBuilder(
                      companyId: shop.id,
                      builder: (context, coverFor) => StreamBuilder<List<Category>>(
                        stream: repo.categories(
                          companyId: shop.id,
                          includeHidden: true,
                        ),
                        builder: (context, catSnap) {
                          final categories = catSnap.data ?? const <Category>[];
                          final catMap = {for (final c in categories) c.id: c};

                          if (entries.isEmpty) {
                            return _buildEmptyState(context, shop, entries);
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  6,
                                  16,
                                  6,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      '${entries.length} Configured Categories',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: AppColors.slate600,
                                      ),
                                    ),
                                    const Spacer(),
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.primary,
                                        foregroundColor: AppColors.white,
                                        elevation: 0,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 8,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      icon: const Icon(Icons.add, size: 18),
                                      label: const Text('Add Category'),
                                      onPressed: () => _showAddCategorySheet(
                                        context,
                                        shop,
                                        entries,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              AppSpacing.v6,
                              Expanded(
                                child: ReorderableListView.builder(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    4,
                                    16,
                                    80,
                                  ),
                                  itemCount: entries.length,
                                  onReorderItem: (oldIndex, target) async {
                                    final list = List<HomeExploreCategory>.from(
                                      entries,
                                    );
                                    final moved = list.removeAt(oldIndex);
                                    list.insert(target, moved);
                                    await _runMutation(
                                      'Saving category order...',
                                      () => repo.reorderHomeExploreCategories(
                                        list,
                                      ),
                                    );
                                  },
                                  itemBuilder: (context, index) {
                                    final entry = entries[index];
                                    final resolvedCat =
                                        catMap[entry.categoryId];
                                    final displayName =
                                        resolvedCat?.name ??
                                        (entry.categoryName.isNotEmpty
                                            ? entry.categoryName
                                            : entry.categoryId);

                                    return Container(
                                      key: ValueKey(entry.id),
                                      margin: const EdgeInsets.only(bottom: 10),
                                      decoration: BoxDecoration(
                                        color: AppColors.white,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: entry.isActive
                                              ? AppColors.slate200
                                              : AppColors.slate300,
                                        ),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color.fromRGBO(
                                              0,
                                              0,
                                              0,
                                              0.02,
                                            ),
                                            blurRadius: 4,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: ListTile(
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 4,
                                            ),
                                        leading: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 26,
                                              height: 26,
                                              decoration: BoxDecoration(
                                                color: AppColors.slate100,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Center(
                                                child: Text(
                                                  '#${index + 1}',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: AppColors.slate500,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            AppSpacing.h10,
                                            Container(
                                              width: 44,
                                              height: 44,
                                              decoration: BoxDecoration(
                                                color: AppColors.primarySoft,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                child: resolvedCat != null
                                                    ? _buildCategoryIcon(
                                                        resolvedCat,
                                                        coverFor(resolvedCat),
                                                      )
                                                    : const Icon(
                                                        Icons.category_outlined,
                                                        color:
                                                            AppColors.primary,
                                                      ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        title: Text(
                                          displayName,
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: entry.isActive
                                                ? AppColors.textPrimary
                                                : AppColors.slate400,
                                          ),
                                        ),
                                        subtitle: Text(
                                          'Category ID: ${entry.categoryId}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppColors.slate500,
                                          ),
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Switch.adaptive(
                                              value: entry.isActive,
                                              activeThumbColor:
                                                  AppColors.primary,
                                              onChanged: (val) => _runMutation(
                                                'Updating category status...',
                                                () => repo
                                                    .saveHomeExploreCategory(
                                                      entry.copyWith(
                                                        isActive: val,
                                                      ),
                                                    ),
                                              ),
                                            ),
                                            IconButton(
                                              icon: const Icon(
                                                Icons.delete_outline,
                                                color: AppColors.danger,
                                                size: 20,
                                              ),
                                              tooltip: 'Remove',
                                              onPressed: () =>
                                                  _deleteCategory(entry),
                                            ),
                                            const Icon(
                                              Icons.drag_handle,
                                              color: AppColors.slate400,
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    Company shop,
    List<HomeExploreCategory> entries,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.grid_view_rounded,
                size: 48,
                color: AppColors.primary,
              ),
            ),
            AppSpacing.v18,
            Text(
              'No Explore Categories for ${shop.name}',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            AppSpacing.v8,
            const Text(
              'Configure the category order shown on the customer home screen. If none are configured, the home screen displays the shop\'s default categories.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.slate500),
            ),
            AppSpacing.v20,
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add Category to Explore'),
              onPressed: () => _showAddCategorySheet(context, shop, entries),
            ),
          ],
        ),
      ),
    );
  }
}
