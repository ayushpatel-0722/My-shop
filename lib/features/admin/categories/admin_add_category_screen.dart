import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/config/environment.dart';
import '../../../core/domain/category_limits.dart';
import '../../../core/models/category.dart';
import '../../../core/models/product.dart';
import '../../../core/services/admin_company_name.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/image_picker_service.dart';
import '../../../core/services/qr_deep_link_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/supabase_storage_service.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/full_screen_image_viewer.dart';
import '../../../core/widgets/modern_button.dart';
import '../../../core/widgets/modern_card.dart';
import '../../../core/widgets/submission_loading_overlay.dart';
import '../products/widgets/plan_limit_dialog.dart';
import '../qr/widgets/entity_qr_dialog.dart';
import 'widgets/product_assignment_picker.dart';

/// Screen for creating and editing a Category with dual-panel product assignment.
///
/// Features:
/// - Create mode: fresh form, auto-assigned companyId from session.
/// - Edit mode: pre-filled fields, pre-populated assigned product list.
/// - Required fields validation:
///   - `name`: trimmed, non-empty, unique (case-insensitive) within same company.
///   - `type`: broad classification, required.
///   - `parentId`: nesting hierarchy with cycle prevention (blocks self and descendants).
///   - `iconUrl`: single image link/emoji with visual preview; defaults to '🛍️'.
///   - `companyId`: auto-assigned from admin session, read-only.
///   - `productList`: auto-managed through [ProductAssignmentPicker].
class AdminAddCategoryScreen extends StatefulWidget {
  final Category? category;
  final String? categoryId;

  const AdminAddCategoryScreen({super.key, this.category, this.categoryId});

  @override
  State<AdminAddCategoryScreen> createState() => _AdminAddCategoryScreenState();
}

class _AdminAddCategoryScreenState extends State<AdminAddCategoryScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();
  final _typeCtrl = TextEditingController();
  final _iconCtrl = TextEditingController(text: '🛍️');

  AppPickedImage? _pickedCategoryImage;
  String? _originalIconUrl;
  bool _isUploadingImage = false;

  String _companyId = '';
  String _companyName = '';
  String? _selectedParentId;
  List<String> _selectedProductIds = [];
  bool _isSaving = false;
  bool _awaitingLimitPrompt = false;
  bool _isLoadingCategory = false;
  String? _loadedCategoryId;

  /// Snapshot of the loaded state, used to detect unsaved changes (including
  /// product assignment / ordering) before leaving the screen.
  String _baseline = '';

  bool get _isDirty => _snapshot() != _baseline;

  String _snapshot() => [
    _nameCtrl.text.trim(),
    _detailsCtrl.text.trim(),
    _typeCtrl.text.trim(),
    _iconCtrl.text.trim(),
    _selectedParentId ?? '',
    _selectedProductIds.join(','),
  ].join('|');

  final List<String> _suggestedEmojis = [
    '🛍️',
    '🍎',
    '🥦',
    '🥛',
    '🥩',
    '🍞',
    '📱',
    '💻',
    '👕',
    '👟',
    '🧴',
    '💊',
    '🏠',
    '🎮',
  ];

  List<String> _getSuggestedTypes(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return [
      l10n.grocery,
      l10n.electronics,
      l10n.fashionApparel,
      l10n.healthBeauty,
      l10n.homeKitchen,
      l10n.bakeryDairy,
      'Beverages',
      l10n.personalCare,
      l10n.sportsOutdoors,
      l10n.toysGames,
    ];
  }

  bool get isEditMode => widget.category != null || widget.categoryId != null;

  @override
  void initState() {
    super.initState();

    // Auto-set companyId from logged-in Admin's session, never manual
    final sessionCompanyId = AuthSession.currentUser?.companyId ?? '';
    final sessionCompanyName = AuthSession.currentUser?.companyName ?? '';
    _companyId = sessionCompanyId;
    _companyName = sessionCompanyName;

    if (_companyName.isEmpty && _companyId.isNotEmpty) {
      _loadCompanyName(_companyId);
    }

    if (widget.category != null) {
      _initFromCategory(widget.category!);
    } else if (widget.categoryId != null && widget.categoryId!.isNotEmpty) {
      _loadCategoryById(widget.categoryId!);
    } else {
      _baseline = _snapshot();
    }
  }

  bool _initializedDefaults = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedDefaults) {
      _initializedDefaults = true;
      if (!isEditMode && _typeCtrl.text.isEmpty) {
        _typeCtrl.text = AppLocalizations.of(context).grocery;
        _baseline = _snapshot();
      }
    }
  }

  Future<void> _loadCompanyName(String cid) async {
    try {
      final comp = await repo.company(cid);
      if (comp != null && comp.name.isNotEmpty && mounted) {
        setState(() => _companyName = comp.name);
      }
    } catch (_) {}
  }

  void _initFromCategory(Category cat) {
    _loadedCategoryId = cat.id;
    _nameCtrl.text = cat.name;
    _detailsCtrl.text = cat.details;
    _typeCtrl.text = cat.type.isNotEmpty ? cat.type : 'Grocery';
    _iconCtrl.text = cat.iconUrl.isNotEmpty ? cat.iconUrl : '🛍️';
    _originalIconUrl = cat.iconUrl;
    _pickedCategoryImage = null;
    _selectedParentId = cat.parentId?.isNotEmpty == true ? cat.parentId : null;
    _selectedProductIds = List<String>.from(cat.productList);
    if (cat.companyId.isNotEmpty) {
      _companyId = cat.companyId;
    }
    _baseline = _snapshot();
  }

  Future<void> _loadCategoryById(String id) async {
    setState(() => _isLoadingCategory = true);
    try {
      final cat = await repo.category(id, companyId: _companyId);
      if (cat != null && mounted) {
        _initFromCategory(cat);
      }
    } catch (_) {
      // Ignored; fallback to empty
    } finally {
      if (mounted) setState(() => _isLoadingCategory = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _detailsCtrl.dispose();
    _typeCtrl.dispose();
    _iconCtrl.dispose();
    super.dispose();
  }

  /// Calculates all descendant category IDs of [rootId] to prevent cycle formation.
  Set<String> _getDescendantIds(String rootId, List<Category> allCategories) {
    final descendants = <String>{};
    final queue = <String>[rootId];

    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      for (final cat in allCategories) {
        if (cat.parentId == current && !descendants.contains(cat.id)) {
          descendants.add(cat.id);
          queue.add(cat.id);
        }
      }
    }
    return descendants;
  }

  Future<void> _handleSave(List<Category> existingCategories) async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      // 1. Validate plan category limit before saving a new category so admins
      // at capacity see the limit dialog right away.
      if (!isEditMode && _companyId.trim().isNotEmpty) {
        final shopId = _companyId.trim();
        final company = await repo.company(shopId);
        if (!mounted) return;
        final maxCategories = company?.effectiveMaxCategories;
        if (maxCategories != null) {
          final currentCount = await repo.categoryCount(shopId);
          if (!mounted) return;
          if (!CategoryLimits(maxCategories)
              .canSave(isNew: true, otherTotal: currentCount)) {
            setState(() => _awaitingLimitPrompt = true);
            try {
              await showCategoryLimitDialog(
                context,
                used: currentCount,
                maxCategories: maxCategories,
              );
            } finally {
              if (mounted) setState(() => _awaitingLimitPrompt = false);
            }
            return;
          }
        }
      }

      if (_selectedProductIds.isEmpty) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)
                  .pleaseSelectAtLeastOneProductForTheCategory,
            ),
            backgroundColor: AppColors.orange,
          ),
        );
        return;
      }

      final trimmedName = _nameCtrl.text.trim();
      final trimmedType = _typeCtrl.text.trim();
      final currentCatId =
          _loadedCategoryId ?? widget.category?.id ?? widget.categoryId ?? '';

      // 1. Validate Name uniqueness (case-insensitive) within the same companyId
      final isDuplicate = existingCategories.any((cat) {
        if (currentCatId.isNotEmpty && cat.id == currentCatId) return false;
        final sameCompany =
            cat.companyId == _companyId ||
            (_companyId.isEmpty && cat.companyId.isEmpty);
        return sameCompany &&
            cat.name.trim().toLowerCase() == trimmedName.toLowerCase();
      });

      if (isDuplicate) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)
                  .aCategoryNamedAlreadyExistsInThisCompany(trimmedName),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
        return;
      }

      // 2. Validate parentId cycle prevention
      if (currentCatId.isNotEmpty && _selectedParentId != null) {
        if (_selectedParentId == currentCatId) {
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)
                    .aCategoryCannotHaveItselfAsItsParent,
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
          return;
        }

        final descendants = _getDescendantIds(currentCatId, existingCategories);
        if (descendants.contains(_selectedParentId)) {
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)
                    .invalidParentSelectingADescendantCategoryCreatesACycle,
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
          return;
        }
      }

      // 3. Parent cycle check complete; proceed to upload and save.
      var finalIconUrl = _iconCtrl.text.trim().isEmpty
          ? '🛍️'
          : _iconCtrl.text.trim();

      if (_pickedCategoryImage != null) {
        setState(() => _isUploadingImage = true);
        final uploaded = await SupabaseStorageService.instance
            .uploadPickedImage(
              bucket: EnvironmentConfig.categoryBucket,
              folder: 'categories/$currentCatId',
              image: _pickedCategoryImage!,
            );
        finalIconUrl = uploaded;
        if (mounted) {
          setState(() => _isUploadingImage = false);
        }
      }

      final category = Category(
        id: currentCatId,
        companyId: _companyId,
        name: trimmedName,
        details: _detailsCtrl.text.trim(),
        type: trimmedType,
        parentId: _selectedParentId?.isNotEmpty == true
            ? _selectedParentId
            : null,
        iconUrl: finalIconUrl,
        productList: _selectedProductIds,
      );

      await repo.saveCategory(category);

      if (isEditMode &&
          _originalIconUrl != null &&
          _originalIconUrl!.isNotEmpty &&
          _originalIconUrl != finalIconUrl) {
        try {
          await SupabaseStorageService.instance.deleteImage(
            bucket: EnvironmentConfig.categoryBucket,
            pathOrUrl: _originalIconUrl!,
          );
        } catch (e) {
          debugPrint(
            '[AdminAddCategoryScreen] Failed to delete replaced category image: $e',
          );
        }
      }

      if (!mounted) return;
      _baseline = _snapshot();
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            isEditMode
                ? AppLocalizations.of(context)
                      .categoryUpdatedSuccessfully(category.name)
                : AppLocalizations.of(context)
                      .categoryCreatedSuccessfully(category.name),
          ),
          backgroundColor: AppColors.green.shade700,
        ),
      );

      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.adminCategories);
      }
    } on CategoryLimitException catch (e) {
      if (mounted) {
        setState(() {
          _awaitingLimitPrompt = true;
          _isUploadingImage = false;
        });
        try {
          await showCategoryLimitDialog(
            context,
            used: e.cap,
            maxCategories: e.cap,
          );
        } finally {
          if (mounted) setState(() => _awaitingLimitPrompt = false);
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).failedToSaveCategory('$e'),
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _isUploadingImage = false;
          _awaitingLimitPrompt = false;
        });
      }
    }
  }

  Future<void> _pickCategoryFromGallery() async {
    try {
      final img = await ImagePickerService.instance.pickFromGallery(
        maxSizeInBytes: EnvironmentConfig.categoryMaxImageSize,
      );
      if (img != null) {
        setState(() {
          _pickedCategoryImage = img;
          _iconCtrl.text = img.name;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: AppColors.red.shade700,
          ),
        );
      }
    }
  }

  Future<void> _captureCategoryFromCamera() async {
    try {
      final img = await ImagePickerService.instance.captureFromCamera(
        maxSizeInBytes: EnvironmentConfig.categoryMaxImageSize,
      );
      if (img != null) {
        setState(() {
          _pickedCategoryImage = img;
          _iconCtrl.text = img.name;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: AppColors.red.shade700,
          ),
        );
      }
    }
  }

  Widget _buildIconPreview(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final iconVal = _iconCtrl.text.trim();

    final isHttp =
        iconVal.startsWith('http://') || iconVal.startsWith('https://');

    final preview = Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
        ),
      ),
      child: _pickedCategoryImage != null
          ? ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                _pickedCategoryImage!.bytes,
                width: 64,
                height: 64,
                fit: BoxFit.cover,
              ),
            )
          : (isHttp
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      iconVal,
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const Icon(Icons.broken_image, size: 28),
                    ),
                  )
                : Text(
                    iconVal.isNotEmpty ? iconVal : '🛍️',
                    style: const TextStyle(fontSize: 32),
                  )),
    );

    if (_pickedCategoryImage != null) {
      return GestureDetector(
        key: const Key('category-image-preview'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          showDialog<void>(
            context: context,
            builder: (ctx) => Dialog(
              backgroundColor: AppColors.transparent,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(
                  _pickedCategoryImage!.bytes,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          );
        },
        child: MouseRegion(cursor: SystemMouseCursors.click, child: preview),
      );
    }

    if (!isHttp) return preview;
    // An image icon opens full screen on tap.
    return GestureDetector(
      key: const Key('category-image-preview'),
      behavior: HitTestBehavior.opaque,
      onTap: () => showFullScreenImages(context, urls: [iconVal]),
      child: MouseRegion(cursor: SystemMouseCursors.click, child: preview),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (_isLoadingCategory) {
      return Scaffold(
        appBar: AppBar(
          title: Text(AppLocalizations.of(context).loadingCategory),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return StreamBuilder<List<Category>>(
      stream: repo.categories(companyId: _companyId, includeHidden: true),
      builder: (context, catSnap) {
        final existingCategories = catSnap.data ?? const <Category>[];

        final currentCatId =
            _loadedCategoryId ?? widget.category?.id ?? widget.categoryId ?? '';
        final invalidParentIds = currentCatId.isNotEmpty
            ? ({
                currentCatId,
                ..._getDescendantIds(currentCatId, existingCategories),
              })
            : <String>{};

        // Allowed parent categories (filter out self and any descendants)
        final validParentCategories = existingCategories
            .where((c) => !invalidParentIds.contains(c.id))
            .toList();

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop || _isSaving) return;
            final navigator = Navigator.of(context);
            if (!_isDirty) {
              navigator.pop();
              return;
            }
            // Unsaved assignment/order/field changes: ask before leaving.
            final discard = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(AppLocalizations.of(context).discardChanges),
                content: Text(
                  AppLocalizations.of(context)
                      .youHaveUnsavedChangesLeaveWithoutSaving,
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(AppLocalizations.of(context).keepEditing),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.red,
                    ),
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(AppLocalizations.of(context).discard),
                  ),
                ],
              ),
            );
            if (discard == true && mounted) navigator.pop();
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                isEditMode
                    ? AppLocalizations.of(context).editCategory
                    : AppLocalizations.of(context).addNewCategory,
              ),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _isSaving
                    ? null
                    : () {
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go(AppRoutes.adminCategories);
                        }
                      },
              ),
              actions: [
                if (isEditMode)
                  IconButton(
                    icon: const Icon(Icons.qr_code_2_rounded),
                    tooltip: 'QR Code & Share Link',
                    onPressed: _isSaving
                        ? null
                        : () {
                            final catId =
                                widget.categoryId ?? widget.category?.id ?? '';
                            final catName = _nameCtrl.text.trim().isNotEmpty
                                ? _nameCtrl.text.trim()
                                : (widget.category?.name ?? 'Category');
                            final shopId =
                                widget.category?.companyId.isNotEmpty == true
                                ? widget.category!.companyId
                                : (_companyId.isNotEmpty
                                      ? _companyId
                                      : 'masala-mart');
                            showEntityQrDialog(
                              context: context,
                              type: QrEntityType.category,
                              title: catName,
                              shopId: shopId,
                              shopName: AdminCompanyName.instance.displayName(
                                AuthSession.currentUser,
                                fallback: shopId,
                              ),
                              categoryId: catId,
                              subtitle: 'Category ID: $catId · Shop: $shopId',
                            );
                          },
                  ),
              ],
            ),
            body: SubmissionLoadingOverlay(
              overlayKey: const Key('category-saving-overlay'),
              isLoading: _isSaving && !_awaitingLimitPrompt,
              title: _isUploadingImage
                  ? 'Uploading category image...'
                  : (isEditMode
                        ? 'Updating category...'
                        : 'Creating category...'),
              subtitle: _isUploadingImage
                  ? 'Please wait while we upload your category image.'
                  : 'Please wait while we save your changes.',
              child: Form(
                key: _formKey,
                child: ListView(
                  // Full width of the screen (no max-width cap).
                  padding: EdgeInsets.symmetric(
                    horizontal: context.isMobile
                        ? 14
                        : (MediaQuery.sizeOf(context).width >= 900 ? 32 : 20),
                    vertical: context.isMobile ? 16 : 24,
                  ),
                  children: [
                    // Header Info
                    if (context.isMobile)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isEditMode
                                    ? AppLocalizations.of(context).editCategory
                                    : AppLocalizations.of(context)
                                          .categoryDetails,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              _buildCompanyPill(theme),
                            ],
                          ),
                          AppSpacing.v4,
                          Text(
                            AppLocalizations.of(
                              context,
                            ).configureHierarchyCatalogClassificationAndAssignedProducts,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: isDark
                                  ? AppTheme.textSecondaryDark
                                  : AppTheme.textSecondaryLight,
                            ),
                          ),
                        ],
                      )
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isEditMode
                                      ? AppLocalizations.of(context)
                                            .editCategory
                                      : AppLocalizations.of(context)
                                            .categoryDetails,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                AppSpacing.v4,
                                Text(
                                  AppLocalizations.of(
                                    context,
                                  ).configureHierarchyCatalogClassificationAndAssignedProducts,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: isDark
                                        ? AppTheme.textSecondaryDark
                                        : AppTheme.textSecondaryLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AppSpacing.h16,
                          _buildCompanyPill(theme),
                        ],
                      ),
                    AppSpacing.v20,

                    // Card 1: Core Information (Name, Type, Details)
                    ModernCard(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.label_outline,
                                color: theme.colorScheme.primary,
                                size: 20,
                              ),
                              AppSpacing.h8,
                              Text(
                                AppLocalizations.of(context).basicInformation,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          AppSpacing.v16,
                          TextFormField(
                            controller: _nameCtrl,
                            decoration: InputDecoration(
                              labelText: AppLocalizations.of(context)
                                  .categoryName,
                              hintText: AppLocalizations.of(context)
                                  .eGFreshOrganicVegetables,
                              prefixIcon: const Icon(
                                Icons.drive_file_rename_outline,
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return AppLocalizations.of(context)
                                    .categoryNameIsRequired2;
                              }
                              return null;
                            },
                          ),
                          AppSpacing.v16,
                          TextFormField(
                            controller: _typeCtrl,
                            decoration: InputDecoration(
                              labelText: AppLocalizations.of(context)
                                  .classificationType,
                              hintText: AppLocalizations.of(context)
                                  .eGGroceryElectronics,
                              prefixIcon: const Icon(Icons.category_outlined),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return AppLocalizations.of(context)
                                    .classificationTypeIsRequired;
                              }
                              return null;
                            },
                          ),
                          AppSpacing.v8,
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: _getSuggestedTypes(context).map((type) {
                              final isSelected = _typeCtrl.text.trim() == type;
                              return ChoiceChip(
                                label: Text(
                                  type,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                selected: isSelected,
                                onSelected: (selected) {
                                  if (selected) {
                                    setState(() => _typeCtrl.text = type);
                                  }
                                },
                              );
                            }).toList(),
                          ),
                          AppSpacing.v16,
                          TextFormField(
                            controller: _detailsCtrl,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: AppLocalizations.of(context)
                                  .descriptionDetails,
                              hintText: AppLocalizations.of(context)
                                  .descriptionShownOnTheCategoryHeader,
                              alignLabelWithHint: true,
                            ),
                          ),
                        ],
                      ),
                    ),

                    AppSpacing.v20,

                    // Card 2: Icon & Visual Branding
                    ModernCard(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.palette_outlined,
                                color: theme.colorScheme.primary,
                                size: 20,
                              ),
                              AppSpacing.h8,
                              Text(
                                AppLocalizations.of(context).iconVisuals,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          AppSpacing.v16,
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              _buildIconPreview(context),
                              AppSpacing.h16,
                              Expanded(
                                child: TextFormField(
                                  controller: _iconCtrl,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    labelText: AppLocalizations.of(context)
                                        .categoryIconImageUrlOrEmoji,
                                    hintText: AppLocalizations.of(context)
                                        .enterImageUrlOrEmojiEG,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          AppSpacing.v12,
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.tonalIcon(
                                key: const Key('category-gallery-btn'),
                                onPressed: _isUploadingImage
                                    ? null
                                    : _pickCategoryFromGallery,
                                icon: const Icon(
                                  Icons.photo_library_outlined,
                                  size: 18,
                                ),
                                label: const Text('From Gallery'),
                              ),
                              FilledButton.tonalIcon(
                                key: const Key('category-camera-btn'),
                                onPressed: _isUploadingImage
                                    ? null
                                    : _captureCategoryFromCamera,
                                icon: const Icon(
                                  Icons.camera_alt_outlined,
                                  size: 18,
                                ),
                                label: const Text('Take Photo'),
                              ),
                              if (_pickedCategoryImage != null)
                                TextButton.icon(
                                  onPressed: () => setState(() {
                                    _pickedCategoryImage = null;
                                    _iconCtrl.text = '🛍️';
                                  }),
                                  icon: const Icon(
                                    Icons.close,
                                    size: 18,
                                    color: AppColors.red,
                                  ),
                                  label: const Text(
                                    'Clear Picked Image',
                                    style: TextStyle(color: AppColors.red),
                                  ),
                                ),
                            ],
                          ),
                          if (_isUploadingImage) ...[
                            AppSpacing.v10,
                            const LinearProgressIndicator(),
                          ],
                          AppSpacing.v12,
                          Text(
                            AppLocalizations.of(context).quickSelectEmoji,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.grey,
                            ),
                          ),
                          AppSpacing.v6,
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _suggestedEmojis.map((emoji) {
                              return ActionChip(
                                label: Text(
                                  emoji,
                                  style: const TextStyle(fontSize: 18),
                                ),
                                onPressed: () =>
                                    setState(() => _iconCtrl.text = emoji),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),

                    AppSpacing.v20,

                    // Card 3: Nesting Hierarchy & Cycle Prevention
                    ModernCard(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.account_tree_outlined,
                                color: theme.colorScheme.primary,
                                size: 20,
                              ),
                              AppSpacing.h8,
                              Text(
                                AppLocalizations.of(context).hierarchyNesting,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          AppSpacing.v6,
                          Text(
                            AppLocalizations.of(
                              context,
                            ).assignAnExistingParentCategoryInTheSameCompanyForNestingSelfAndDescendantCategoriesAreAutomaticallyBlockedToPreventHierarchyCycles,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: isDark
                                  ? AppTheme.textSecondaryDark
                                  : AppTheme.textSecondaryLight,
                            ),
                          ),
                          AppSpacing.v16,
                          DropdownButtonFormField<String?>(
                            isExpanded: true,
                            initialValue:
                                validParentCategories.any(
                                  (c) => c.id == _selectedParentId,
                                )
                                ? _selectedParentId
                                : null,
                            decoration: InputDecoration(
                              labelText: AppLocalizations.of(context)
                                  .parentCategory,
                              prefixIcon: const Icon(
                                Icons.subdirectory_arrow_right,
                              ),
                            ),
                            items: [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(
                                  AppLocalizations.of(context)
                                      .noneTopLevelCategory,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ...validParentCategories.map((c) {
                                final prefix = (c.hasIcon && !c.hasImageIcon)
                                    ? '${c.iconUrl} '
                                    : '📁 ';
                                return DropdownMenuItem<String?>(
                                  value: c.id,
                                  child: Text(
                                    '$prefix${c.name}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }),
                            ],
                            onChanged: (val) =>
                                setState(() => _selectedParentId = val),
                          ),
                          if (invalidParentIds.isNotEmpty && isEditMode) ...[
                            AppSpacing.v8,
                            Text(
                              AppLocalizations.of(
                                context,
                              ).noteCategoriesThisCategoryAndItsDescendantsAreBlockedFromBeingChosenAsParent(
                                '${invalidParentIds.length}',
                              ),
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.grey,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    AppSpacing.v20,

                    // Card 4: Interactive Product Assignment Picker
                    StreamBuilder<List<Product>>(
                      stream: repo.products(
                        companyId: _companyId,
                        includeUnpublished: true,
                      ),
                      builder: (context, prodSnap) {
                        final allCompanyProducts =
                            prodSnap.data ?? const <Product>[];

                        return ModernCard(
                          padding: const EdgeInsets.all(20),
                          child: ProductAssignmentPicker(
                            allProducts: allCompanyProducts,
                            selectedProductIds: _selectedProductIds,
                            onSelectedChanged: (updatedList) {
                              setState(() => _selectedProductIds = updatedList);
                            },
                          ),
                        );
                      },
                    ),

                    AppSpacing.v32,

                    // Save Action Button
                    ModernButton(
                      key: const Key('category-save-button'),
                      text: isEditMode
                          ? AppLocalizations.of(context).saveChanges
                          : AppLocalizations.of(context).createCategory,
                      icon: const Icon(Icons.check, size: 20),
                      isLoading: _isSaving && !_awaitingLimitPrompt,
                      loadingText: _isUploadingImage
                          ? 'Uploading image...'
                          : (isEditMode
                                ? 'Updating category...'
                                : 'Creating category...'),
                      height: 52,
                      onPressed: _isSaving
                          ? null
                          : () => _handleSave(existingCategories),
                    ),

                    AppSpacing.v40,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCompanyPill(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.store, size: 15, color: theme.colorScheme.primary),
          AppSpacing.h5,
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              _companyName.isNotEmpty
                  ? _companyName
                  : (_companyId.isNotEmpty
                        ? AppLocalizations.of(context).companyScope
                        : AppLocalizations.of(context).globalScope),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.primary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
