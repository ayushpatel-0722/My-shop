import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/cache/app_images.dart';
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
import '../../auth/auth_cubit.dart';
import '../admin_shell.dart';

/// Offer banner manager — upload graphics, preview 16:9 images,
/// configure action targets, and delete/manage banners (Section 13.1).
class AdminBannersScreen extends StatelessWidget {
  const AdminBannersScreen({super.key});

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
          onPressed: () => _showCreateSheet(context, companyId),
        ),
      ],
      child: StreamBuilder<List<OfferBanner>>(
        stream: repo.offerBanners(companyId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final list = snap.data ?? const <OfferBanner>[];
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

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                scrollCacheExtent: const ScrollCacheExtent.pixels(800),
                itemCount: list.length,
                separatorBuilder: (_, _) => AppSpacing.v16,
                itemBuilder: (context, i) {
                  final banner = list[i];
                  return _BannerCard(
                    banner: banner,
                    companyId: companyId,
                    onEdit: () =>
                        _showCreateSheet(context, companyId, banner: banner),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  void _showCreateSheet(
    BuildContext context,
    String companyId, {
    OfferBanner? banner,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _CreateBannerSheet(companyId: companyId, initial: banner),
    );
  }
}

class _BannerCard extends StatelessWidget {
  final OfferBanner banner;
  final String companyId;
  final VoidCallback onEdit;

  const _BannerCard({
    required this.banner,
    required this.companyId,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 16:9 Banner Image Preview
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.4,
              ),
              child: banner.image.isNotEmpty
                  ? AppNetworkImage(
                      banner.image,
                      fit: BoxFit.cover,
                      decodeWidth: 800,
                      placeholder: const Center(
                        child: CircularProgressIndicator(),
                      ),
                      errorBuilder: (ctx, error, stackTrace) => Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.broken_image_outlined,
                              size: 40,
                              color: AppColors.grey,
                            ),
                            AppSpacing.v6,
                            Text(
                              'Failed to load image',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : const Center(
                      child: Icon(
                        Icons.image_not_supported_outlined,
                        size: 48,
                        color: AppColors.grey,
                      ),
                    ),
            ),
          ),

          // Metadata & Actions
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer
                                  .withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Action: ${banner.actionType.name.toUpperCase()}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                          AppSpacing.h8,
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.grey.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Priority: ${banner.priority}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.v6,
                      if (banner.targetProdId != null &&
                          banner.targetProdId!.isNotEmpty)
                        Text(
                          'Target Product: ${banner.targetProdId}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.grey.shade700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      else if (banner.targetCatId != null &&
                          banner.targetCatId!.isNotEmpty)
                        Text(
                          'Target Category: ${banner.targetCatId}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.grey.shade700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('edit-banner-${banner.id}'),
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'Edit Banner',
                  onPressed: onEdit,
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    color: theme.colorScheme.error,
                  ),
                  tooltip: 'Delete Banner',
                  onPressed: () => _confirmDelete(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context) async {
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

    if (confirmed != true) return;

    try {
      await repo.deleteBanner(banner.id, companyId: companyId);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        const SnackBar(content: Text('Banner deleted successfully.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text('Failed to delete banner: $e'),
          backgroundColor: AppColors.red,
        ),
      );
    }
  }
}

class _CreateBannerSheet extends StatefulWidget {
  final String companyId;

  /// The banner being edited; null creates a new one.
  final OfferBanner? initial;
  const _CreateBannerSheet({required this.companyId, this.initial});

  @override
  State<_CreateBannerSheet> createState() => _CreateBannerSheetState();
}

class _CreateBannerSheetState extends State<_CreateBannerSheet> {
  final _imageUrlCtrl = TextEditingController();
  final _priorityCtrl = TextEditingController(text: '0');
  String _actionType = 'product';
  String? _targetProdId;
  String? _targetCatId;
  bool _isSaving = false;
  AppPickedImage? _pickedImage;
  final _targetCtrl = TextEditingController();

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final b = widget.initial;
    if (b == null) return;
    _imageUrlCtrl.text = b.image;
    _priorityCtrl.text = '${b.priority}';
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
    _priorityCtrl.dispose();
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

    return Padding(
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
                  onPressed: () => Navigator.pop(context),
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

            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<String>(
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
                    onChanged: (v) =>
                        setState(() => _actionType = v ?? 'product'),
                  ),
                ),
                AppSpacing.h10,
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _priorityCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Priority',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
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
              onPressed: _isSaving ? null : _saveBanner,
              child: _isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.white,
                      ),
                    )
                  : Text(AppLocalizations.of(context).save),
            ),
          ],
        ),
      ),
    );
  }

  void _saveBanner() async {
    var url = _imageUrlCtrl.text.trim();
    if (url.isEmpty && _pickedImage == null) {
      ScaffoldMessenger.of(context).showAppToast(
        const SnackBar(content: Text('Please select or enter a valid image.')),
      );
      return;
    }

    final priority = int.tryParse(_priorityCtrl.text.trim()) ?? 0;

    setState(() => _isSaving = true);
    try {
      if (_pickedImage != null) {
        final uploaded = await SupabaseStorageService.instance.uploadPickedImage(
          bucket: EnvironmentConfig.bannerBucket,
          folder:
              'banners/${widget.companyId.isNotEmpty ? widget.companyId : "global"}',
          image: _pickedImage!,
        );
        url = uploaded;
      }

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
          priority: priority,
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
      if (mounted) setState(() => _isSaving = false);
    }
  }
}
