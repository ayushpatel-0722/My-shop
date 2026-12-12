import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/config/environment.dart';
import '../../../core/models/banner.dart';
import '../../../core/services/image_picker_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/supabase_storage_service.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/submission_loading_overlay.dart';
import '../../auth/auth_cubit.dart';
import '../admin_shell.dart';
import 'widgets/admin_banner_list_view.dart';

/// Offer banner manager — upload graphics, preview 16:9 images,
/// configure action targets, arrange order, and delete/manage banners
/// (Section 13.1).
class AdminBannersScreen extends StatefulWidget {
  const AdminBannersScreen({super.key});

  @override
  State<AdminBannersScreen> createState() => _AdminBannersScreenState();
}

class _AdminBannersScreenState extends State<AdminBannersScreen> {
  List<OfferBanner> _latestBanners = const <OfferBanner>[];
  List<OfferBanner>? _optimisticBanners;
  bool _isReordering = false;

  void _showCreateSheet(
    BuildContext context,
    String companyId, {
    OfferBanner? banner,
  }) {
    final existing = _optimisticBanners ?? _latestBanners;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _CreateBannerSheet(
        companyId: companyId,
        initial: banner,
        existingBanners: existing,
      ),
    );
  }

  Future<void> _reorderBanners(
    String companyId,
    List<OfferBanner> reordered,
  ) async {
    if (_isReordering) return;
    final normalized = [
      for (var i = 0; i < reordered.length; i++)
        reordered[i].copyWith(displayOrder: i),
    ];
    setState(() {
      _isReordering = true;
      _optimisticBanners = normalized;
    });
    try {
      await repo.reorderOfferBanners(companyId, reordered);
    } catch (e) {
      if (!mounted) return;
      setState(() => _optimisticBanners = null);
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text('Failed to reorder banners: $e'),
          backgroundColor: AppColors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isReordering = false;
          _optimisticBanners = null;
        });
      }
    }
  }

  Future<void> _confirmDelete(OfferBanner banner, String companyId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Banner'),
        content: const Text(
          'Are you sure you want to delete this offer banner? It will no longer be shown to customers.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.deleteBanner(banner.id, companyId: companyId);
      messenger.showAppToast(
        const SnackBar(content: Text('Banner deleted successfully.')),
      );
    } catch (e) {
      messenger.showAppToast(
        SnackBar(
          content: Text('Failed to delete banner: $e'),
          backgroundColor: AppColors.red,
        ),
      );
    }
  }

  String? _targetText(OfferBanner banner) {
    if (banner.targetProdId != null && banner.targetProdId!.isNotEmpty) {
      return 'Target Product: ${banner.targetProdId}';
    }
    if (banner.targetCatId != null && banner.targetCatId!.isNotEmpty) {
      return 'Target Category: ${banner.targetCatId}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final companyId = context.read<AuthCubit>().currentUser?.companyId ?? '';
    final theme = Theme.of(context);

    return AdminShell(
      showBack: true,
      backRoute: AppRoutes.admin,
      title: AppLocalizations.of(context).banners,
      actions: [
        IconButton(
          icon: const Icon(Icons.add),
          tooltip: 'Add Banner',
          onPressed: _isReordering
              ? null
              : () => _showCreateSheet(context, companyId),
        ),
      ],
      child: StreamBuilder<List<OfferBanner>>(
        stream: repo.offerBanners(companyId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final sorted = OfferBanner.sortList(
            snap.data ?? const <OfferBanner>[],
          );
          _latestBanners = sorted;
          final list = _optimisticBanners ?? sorted;
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.image_outlined,
                      size: 64,
                      color: AppColors.grey.shade400,
                    ),
                    AppSpacing.v16,
                    Text(
                      AppLocalizations.of(context).noOfferBanners,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: AppColors.grey.shade700,
                      ),
                    ),
                    AppSpacing.v8,
                    const Text(
                      'Promote seasonal discounts, products, or collections by creating a banner.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.grey),
                    ),
                    AppSpacing.v16,
                    FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Create First Banner'),
                      onPressed: () => _showCreateSheet(context, companyId),
                    ),
                  ],
                ),
              ),
            );
          }

          return AdminBannerListView<OfferBanner>(
            listKey: const Key('offer-banner-list'),
            overlayKey: const Key('offer-banner-reorder-overlay'),
            isReordering: _isReordering,
            onReorderList: (reordered) => _reorderBanners(companyId, reordered),
            onEdit: (banner) =>
                _showCreateSheet(context, companyId, banner: banner),
            onDelete: (banner) => _confirmDelete(banner, companyId),
            items: [
              for (final banner in list)
                AdminBannerListItem<OfferBanner>(
                  value: banner,
                  id: banner.id,
                  imageUrl: banner.image,
                  actionLabel: banner.actionType.name.toUpperCase(),
                  targetLabel: _targetText(banner),
                  cardKey: Key('offer-banner-card-${banner.id}'),
                  dragHandleKey: Key('offer-banner-drag-${banner.id}'),
                  moveUpKey: Key('offer-banner-move-up-${banner.id}'),
                  moveDownKey: Key('offer-banner-move-down-${banner.id}'),
                  editKey: Key('edit-banner-${banner.id}'),
                  deleteKey: Key('offer-banner-delete-${banner.id}'),
                  editTooltip: 'Edit Banner',
                  deleteTooltip: 'Delete Banner',
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CreateBannerSheet extends StatefulWidget {
  final String companyId;

  /// The banner being edited; null creates a new one.
  final OfferBanner? initial;

  /// Existing banners used to append newly created banners to the end of the
  /// arranged list.
  final List<OfferBanner> existingBanners;

  const _CreateBannerSheet({
    required this.companyId,
    this.initial,
    this.existingBanners = const <OfferBanner>[],
  });

  @override
  State<_CreateBannerSheet> createState() => _CreateBannerSheetState();
}

class _CreateBannerSheetState extends State<_CreateBannerSheet> {
  final _imageUrlCtrl = TextEditingController();
  String _actionType = 'product';
  String? _targetProdId;
  String? _targetCatId;
  bool _isSaving = false;
  bool _uploadingImage = false;
  AppPickedImage? _pickedImage;
  final _targetCtrl = TextEditingController();

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final b = widget.initial;
    if (b == null) return;
    _imageUrlCtrl.text = b.image;
    _actionType = b.actionType == BannerActionType.category
        ? 'category'
        : b.actionType == BannerActionType.externalUrl
        ? 'external_url'
        : 'product';
    _targetProdId = b.targetProdId;
    _targetCatId = b.targetCatId;
    _targetCtrl.text = switch (_actionType) {
      'category' => b.targetCatId ?? '',
      'product' => b.targetProdId ?? '',
      _ => '',
    };
  }

  @override
  void dispose() {
    _imageUrlCtrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFromGallery() async {
    try {
      final img = await ImagePickerService.instance.pickFromGallery(
        maxSizeInBytes: EnvironmentConfig.bannerMaxImageSize,
      );
      if (img != null) {
        setState(() {
          _pickedImage = img;
          _imageUrlCtrl.text = img.name;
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

  Future<void> _captureFromCamera() async {
    try {
      final img = await ImagePickerService.instance.captureFromCamera(
        maxSizeInBytes: EnvironmentConfig.bannerMaxImageSize,
      );
      if (img != null) {
        setState(() {
          _pickedImage = img;
          _imageUrlCtrl.text = img.name;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final previewUrl = _imageUrlCtrl.text.trim();

    return PopScope(
      canPop: !_isSaving,
      child: SubmissionLoadingOverlay(
        overlayKey: const Key('offer-banner-saving-overlay'),
        isLoading: _isSaving,
        title: _uploadingImage
            ? 'Uploading banner image...'
            : (_isEditing ? 'Updating banner...' : 'Saving banner...'),
        subtitle: _uploadingImage
            ? 'Please wait while we upload your banner.'
            : 'Please wait while we save this banner.',
        child: Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _isEditing
                          ? 'Edit Offer Banner'
                          : AppLocalizations.of(context).createOfferBanner,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.pop(context),
                    ),
                  ],
                ),
                AppSpacing.v12,

                // Live 16:9 Image Preview
                Container(
                  height: 140,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.4,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _pickedImage != null
                      ? Image.memory(_pickedImage!.bytes, fit: BoxFit.cover)
                      : (previewUrl.isNotEmpty
                            ? Image.network(
                                previewUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Center(
                                  child: Text(
                                    'Invalid or inaccessible image URL',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.grey.shade600,
                                    ),
                                  ),
                                ),
                                loadingBuilder: (ctx, child, progress) {
                                  if (progress == null) return child;
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                },
                              )
                            : Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.add_photo_alternate_outlined,
                                      size: 32,
                                      color: AppColors.grey.shade500,
                                    ),
                                    AppSpacing.v4,
                                    Text(
                                      'Select from gallery, camera, or enter URL below',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.grey.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                              )),
                ),
                AppSpacing.v10,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      key: const Key('banner-gallery-btn'),
                      onPressed: _isSaving ? null : _pickFromGallery,
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('From Gallery'),
                    ),
                    FilledButton.tonalIcon(
                      key: const Key('banner-camera-btn'),
                      onPressed: _isSaving ? null : _captureFromCamera,
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text('Take Photo'),
                    ),
                    if (_pickedImage != null)
                      TextButton.icon(
                        onPressed: () => setState(() {
                          _pickedImage = null;
                          _imageUrlCtrl.clear();
                        }),
                        icon: const Icon(
                          Icons.close,
                          size: 18,
                          color: AppColors.red,
                        ),
                        label: const Text(
                          'Clear Image',
                          style: TextStyle(color: AppColors.red),
                        ),
                      ),
                  ],
                ),
                AppSpacing.v14,

                TextField(
                  controller: _imageUrlCtrl,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).imageUrl,
                    hintText: 'https://example.com/banner.jpg',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                AppSpacing.v12,

                DropdownButtonFormField<String>(
                  initialValue: _actionType,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).tapAction,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'product',
                      child: Text(AppLocalizations.of(context).product),
                    ),
                    DropdownMenuItem(
                      value: 'category',
                      child: Text(AppLocalizations.of(context).category),
                    ),
                    DropdownMenuItem(
                      value: 'external_url',
                      child: Text(AppLocalizations.of(context).externalUrl),
                    ),
                  ],
                  onChanged: _isSaving
                      ? null
                      : (v) => setState(() => _actionType = v ?? 'product'),
                ),
                AppSpacing.v12,

                TextField(
                  controller: _targetCtrl,
                  decoration: InputDecoration(
                    labelText: _actionType == 'category'
                        ? AppLocalizations.of(context).categoryId
                        : _actionType == 'product'
                        ? AppLocalizations.of(context).productId
                        : AppLocalizations.of(context).url,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() {
                    if (_actionType == 'category') {
                      _targetCatId = v.trim();
                    } else if (_actionType == 'product') {
                      _targetProdId = v.trim();
                    }
                  }),
                ),
                AppSpacing.v20,

                FilledButton(
                  key: const Key('offer-banner-save-button'),
                  onPressed: _isSaving ? null : _saveBanner,
                  child: _isSaving
                      ? SubmissionButtonContent(
                          label: _uploadingImage ? 'Uploading...' : 'Saving...',
                        )
                      : Text(AppLocalizations.of(context).save),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _saveBanner() async {
    if (_isSaving) return;
    var url = _imageUrlCtrl.text.trim();
    if (url.isEmpty && _pickedImage == null) {
      ScaffoldMessenger.of(context).showAppToast(
        const SnackBar(content: Text('Please select or enter a valid image.')),
      );
      return;
    }

    setState(() {
      _isSaving = true;
      _uploadingImage = _pickedImage != null;
    });
    try {
      if (_pickedImage != null) {
        final uploaded = await SupabaseStorageService.instance.uploadPickedImage(
          bucket: EnvironmentConfig.bannerBucket,
          folder:
              'banners/${widget.companyId.isNotEmpty ? widget.companyId : "global"}',
          image: _pickedImage!,
        );
        url = uploaded;
        if (mounted) {
          setState(() => _uploadingImage = false);
        }
      }

      if (widget.initial == null &&
          widget.existingBanners.any((b) => b.displayOrder == null)) {
        await repo.reorderOfferBanners(
          widget.companyId,
          widget.existingBanners,
        );
      }

      final displayOrder =
          widget.initial?.displayOrder ??
          nextBannerDisplayOrder(
            widget.existingBanners.map((b) => b.displayOrder).toList(),
          );

      await repo.saveBanner(
        OfferBanner(
          id: widget.initial?.id ?? '',
          companyId: widget.companyId,
          image: url,
          actionType: _actionType == 'category'
              ? BannerActionType.category
              : _actionType == 'external_url'
              ? BannerActionType.externalUrl
              : BannerActionType.product,
          targetCatId: _targetCatId,
          targetProdId: _targetProdId,
          displayOrder: displayOrder,
          priority: widget.initial?.priority ?? 0,
        ),
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showAppToast(
        const SnackBar(content: Text('Banner saved successfully.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showAppToast(SnackBar(content: Text('Failed to save banner: $e')));
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _uploadingImage = false;
        });
      }
    }
  }
}
