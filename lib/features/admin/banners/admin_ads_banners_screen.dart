import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/cache/app_images.dart';
import '../../../core/config/environment.dart';
import '../../../core/models/banner.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/image_picker_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/supabase_storage_service.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/submission_loading_overlay.dart';
import '../storefront_lock/locked_admin_shell.dart';
import 'widgets/admin_banner_list_view.dart';

/// Home Screen Ads Banner manager: the banners shown in the carousel at the
/// top of every shopper's home screen (platform-wide, not one shop's offers).
///
/// Same format as the shop's offer banners: a 16:9 picture and what a tap does,
/// arranged in the display order shoppers see. Password-protected like the
/// other storefront sections: it opens locked.
class AdminAdsBannersScreen extends StatefulWidget {
  const AdminAdsBannersScreen({super.key});

  @override
  State<AdminAdsBannersScreen> createState() => _AdminAdsBannersScreenState();
}

class _AdminAdsBannersScreenState extends State<AdminAdsBannersScreen> {
  late final Stream<List<AdBanner>> _banners = repo.adBanners(shopId: _shopId);
  List<AdBanner> _latestBanners = const <AdBanner>[];
  List<AdBanner>? _optimisticBanners;
  bool _isReordering = false;

  String get _shopId => AuthSession.currentUser?.companyId ?? '';

  void _openSheet({AdBanner? banner}) {
    final shopId = _shopId;
    final existing = _optimisticBanners ?? _latestBanners;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _AdsBannerSheet(
        banner: banner,
        shopId: shopId,
        existingBanners: existing,
      ),
    );
  }

  Future<void> _reorderBanners(List<AdBanner> reordered) async {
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
      await repo.reorderAdBanners(reordered);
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

  Future<void> _confirmDelete(AdBanner banner) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adsBannerDeleteTitle),
        content: Text(l10n.adsBannerDeleteBody),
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
      await repo.deleteBanner(banner.id);
      messenger.showAppToast(SnackBar(content: Text(l10n.adsBannerDeleted)));
    } catch (e) {
      messenger.showAppToast(
        SnackBar(
          content: Text('Failed to delete banner: $e'),
          backgroundColor: AppColors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return LockedAdminShell(
      showBack: true,
      backRoute: AppRoutes.admin,
      title: l10n.adsBannerTitle,
      actions: [
        IconButton(
          key: const Key('ads-banner-add'),
          icon: const Icon(Icons.add),
          tooltip: l10n.adsBannerAdd,
          onPressed: _isReordering ? null : () => _openSheet(),
        ),
      ],
      child: StreamBuilder<List<AdBanner>>(
        stream: _banners,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final sorted = AdBanner.sortList(snap.data ?? const <AdBanner>[]);
          _latestBanners = sorted;
          final list = _optimisticBanners ?? sorted;
          if (list.isEmpty) {
            return Center(
              key: const Key('ads-banner-empty'),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.campaign_outlined,
                      size: 64,
                      color: AppColors.grey.shade400,
                    ),
                    AppSpacing.v16,
                    Text(
                      l10n.adsBannerEmptyTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: AppColors.grey.shade700,
                      ),
                    ),
                    AppSpacing.v8,
                    Text(
                      l10n.adsBannerEmptyBody,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.grey),
                    ),
                    AppSpacing.v16,
                    FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: Text(l10n.adsBannerCreateFirst),
                      onPressed: () => _openSheet(),
                    ),
                  ],
                ),
              ),
            );
          }
          return AdminBannerListView<AdBanner>(
            listKey: const Key('ads-banner-list'),
            overlayKey: const Key('ads-banner-reorder-overlay'),
            isReordering: _isReordering,
            onReorderList: _reorderBanners,
            onEdit: (banner) => _openSheet(banner: banner),
            onDelete: _confirmDelete,
            items: [
              for (final banner in list)
                AdminBannerListItem<AdBanner>(
                  value: banner,
                  id: banner.id,
                  imageUrl: banner.image,
                  actionLabel: banner.actionTypeWire.toUpperCase(),
                  targetLabel: banner.actionTarget.trim().isNotEmpty
                      ? 'Target: ${banner.actionTarget.trim()}'
                      : null,
                  cardKey: Key('ads-banner-card-${banner.id}'),
                  dragHandleKey: Key('ads-banner-drag-${banner.id}'),
                  moveUpKey: Key('ads-banner-move-up-${banner.id}'),
                  moveDownKey: Key('ads-banner-move-down-${banner.id}'),
                  editKey: Key('ads-banner-edit-${banner.id}'),
                  deleteKey: Key('ads-banner-delete-${banner.id}'),
                  editTooltip: 'Edit',
                  deleteTooltip: 'Delete',
                ),
            ],
          );
        },
      ),
    );
  }
}

class _AdsBannerSheet extends StatefulWidget {
  const _AdsBannerSheet({
    this.banner,
    this.shopId = '',
    this.existingBanners = const <AdBanner>[],
  });

  /// The shop the new banner belongs to.
  final String shopId;

  /// The banner being edited; null when adding a new one.
  final AdBanner? banner;

  /// Existing banners used to append newly created banners to the end of the
  /// arranged list.
  final List<AdBanner> existingBanners;

  @override
  State<_AdsBannerSheet> createState() => _AdsBannerSheetState();
}

class _AdsBannerSheetState extends State<_AdsBannerSheet> {
  late final _imageUrl = TextEditingController(text: widget.banner?.image);
  late final _target = TextEditingController(text: widget.banner?.actionTarget);
  late String _actionType = widget.banner?.actionTypeWire ?? 'product';
  bool _saving = false;
  bool _uploadingImage = false;
  AppPickedImage? _pickedImage;

  /// Why the last save failed, shown inside the sheet (a toast would sit
  /// behind it).
  String? _error;

  @override
  void dispose() {
    _imageUrl.dispose();
    _target.dispose();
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
          _imageUrl.text = img.name;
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
          _imageUrl.text = img.name;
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

  BannerActionType get _action => switch (_actionType) {
    'category' => BannerActionType.category,
    'external_url' => BannerActionType.externalUrl,
    _ => BannerActionType.product,
  };

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    var url = _imageUrl.text.trim();
    if (_pickedImage == null &&
        !(url.startsWith('http://') || url.startsWith('https://'))) {
      messenger.showAppToast(
        const SnackBar(
          content: Text(
            'Please select an image or enter a valid URL (http or https).',
          ),
        ),
      );
      return;
    }
    setState(() {
      _saving = true;
      _uploadingImage = _pickedImage != null;
      _error = null;
    });
    try {
      final shopId = widget.banner?.shopId ?? widget.shopId;
      if (_pickedImage != null) {
        final uploaded = await SupabaseStorageService.instance
            .uploadPickedImage(
              bucket: EnvironmentConfig.bannerBucket,
              folder: 'banners/${shopId.isNotEmpty ? shopId : "global"}',
              image: _pickedImage!,
            );
        url = uploaded;
        if (mounted) {
          setState(() => _uploadingImage = false);
        }
      }

      if (widget.banner == null &&
          widget.existingBanners.any((b) => b.displayOrder == null)) {
        await repo.reorderAdBanners(widget.existingBanners);
      }

      final displayOrder =
          widget.banner?.displayOrder ??
          nextBannerDisplayOrder(
            widget.existingBanners.map((b) => b.displayOrder).toList(),
          );

      await repo.saveAdBanner(
        AdBanner(
          id: widget.banner?.id ?? '',
          image: url,
          actionType: _action,
          actionTarget: _target.text.trim(),
          displayOrder: displayOrder,
          priority: widget.banner?.priority ?? 0,
          shopId: shopId,
        ),
      );

      final originalUrl = widget.banner?.image.trim() ?? '';
      if (originalUrl.isNotEmpty && originalUrl != url) {
        try {
          await SupabaseStorageService.instance.deleteImage(
            bucket: EnvironmentConfig.bannerBucket,
            pathOrUrl: originalUrl,
          );
        } catch (e) {
          debugPrint(
            '[AdminAdsBannersScreen] Failed to delete replaced banner image: $e',
          );
        }
      }

      if (!mounted) return;
      nav.pop();
      messenger.showAppToast(SnackBar(content: Text(l10n.adsBannerSaved)));
    } catch (e) {
      if (!mounted) return;
      final denied = e.toString().contains('permission-denied');
      setState(
        () => _error = denied
            ? 'You do not have permission to save banners for this shop.'
            : 'Failed to save banner: $e',
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _uploadingImage = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final preview = _imageUrl.text.trim();
    return PopScope(
      canPop: !_saving,
      child: SubmissionLoadingOverlay(
        overlayKey: const Key('ads-banner-saving-overlay'),
        isLoading: _saving,
        title: _uploadingImage
            ? 'Uploading banner image...'
            : 'Saving banner...',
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
                      widget.banner != null
                          ? 'Edit ads banner'
                          : l10n.adsBannerCreateTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: _saving ? null : () => Navigator.pop(context),
                    ),
                  ],
                ),
                AppSpacing.v12,
                Container(
                  height: 140,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.4,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _pickedImage != null
                      ? Image.memory(_pickedImage!.bytes, fit: BoxFit.cover)
                      : (preview.isNotEmpty
                            ? AppNetworkImage(
                                preview,
                                fit: BoxFit.cover,
                                decodeWidth: 600,
                                errorBuilder: (_, _, _) => Center(
                                  child: Text(
                                    'Invalid or inaccessible image URL',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.grey.shade600,
                                    ),
                                  ),
                                ),
                              )
                            : Center(
                                child: Text(
                                  'Select an image from gallery/camera or enter URL below',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.grey.shade600,
                                  ),
                                ),
                              )),
                ),
                AppSpacing.v10,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      key: const Key('ads-banner-gallery-btn'),
                      onPressed: _saving ? null : _pickFromGallery,
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('From Gallery'),
                    ),
                    FilledButton.tonalIcon(
                      key: const Key('ads-banner-camera-btn'),
                      onPressed: _saving ? null : _captureFromCamera,
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text('Take Photo'),
                    ),
                    if (_pickedImage != null)
                      TextButton.icon(
                        onPressed: () => setState(() {
                          _pickedImage = null;
                          _imageUrl.clear();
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
                  key: const Key('ads-banner-image-field'),
                  controller: _imageUrl,
                  decoration: InputDecoration(
                    labelText: l10n.imageUrl,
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
                    labelText: l10n.tapAction,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'product',
                      child: Text(l10n.product),
                    ),
                    DropdownMenuItem(
                      value: 'category',
                      child: Text(l10n.category),
                    ),
                    DropdownMenuItem(
                      value: 'external_url',
                      child: Text(l10n.externalUrl),
                    ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _actionType = v ?? 'product'),
                ),
                AppSpacing.v12,
                TextField(
                  key: const Key('ads-banner-target-field'),
                  controller: _target,
                  decoration: InputDecoration(
                    labelText: _actionType == 'category'
                        ? l10n.categoryId
                        : _actionType == 'product'
                        ? l10n.productId
                        : l10n.url,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (_error != null) ...[
                  AppSpacing.v12,
                  Text(
                    _error!,
                    key: const Key('ads-banner-error'),
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 13,
                    ),
                  ),
                ],
                AppSpacing.v20,
                FilledButton(
                  key: const Key('ads-banner-save'),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? SubmissionButtonContent(
                          label: _uploadingImage ? 'Uploading...' : 'Saving...',
                        )
                      : Text(l10n.save),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
