import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_theme.dart';
import '../config/environment.dart';
import '../services/image_picker_service.dart';
import 'app_product_image.dart';
import 'app_toast.dart';
import 'full_screen_image_viewer.dart';
import 'image_manager_helpers.dart';

/// Represents a media item in the product gallery:
/// either an already uploaded network URL or a newly picked local image pending upload.
class ProductMediaItem {
  final String? url;
  final AppPickedImage? pickedImage;

  const ProductMediaItem.url(this.url) : pickedImage = null;
  const ProductMediaItem.picked(this.pickedImage) : url = null;

  bool get isLocal => pickedImage != null;
  bool get isRemote => url != null && url!.isNotEmpty;

  String get displayName =>
      isLocal ? (pickedImage?.name ?? 'Local image') : (url ?? '');
}

/// An interactive, responsive image manager for products.
/// Supports:
/// - Multi-image gallery picking from device
/// - Camera capture
/// - Manual HTTP/HTTPS image URL input
/// - Primary / Hero image indicator (first image is always primary)
/// - Reordering / "Set as Hero" to promote any image to index 0
/// - Deletion of images
/// - Local file size badge and format validation (<= 3MB, .jpg, .png, .webp)
/// - Fullscreen preview on tap
class ProductImageManager extends StatefulWidget {
  static const int defaultMaxImages = 5;

  final List<String> initialUrls;
  final ValueChanged<List<ProductMediaItem>> onMediaChanged;
  final bool isUploading;
  final double? uploadProgress;
  final String? uploadStatusText;
  final int maxImages;

  const ProductImageManager({
    super.key,
    this.initialUrls = const [],
    required this.onMediaChanged,
    this.isUploading = false,
    this.uploadProgress,
    this.uploadStatusText,
    this.maxImages = defaultMaxImages,
  });

  @override
  State<ProductImageManager> createState() => _ProductImageManagerState();
}

class _ProductImageManagerState extends State<ProductImageManager> {
  final List<ProductMediaItem> _items = [];
  final TextEditingController _urlCtrl = TextEditingController();
  bool _showUrlInput = false;
  bool _isPicking = false;

  @override
  void initState() {
    super.initState();
    for (final url in widget.initialUrls) {
      if (url.trim().isNotEmpty) {
        _items.add(ProductMediaItem.url(url.trim()));
      }
    }
  }

  @override
  void didUpdateWidget(covariant ProductImageManager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialUrls != oldWidget.initialUrls && _items.isEmpty) {
      for (final url in widget.initialUrls) {
        if (url.trim().isNotEmpty) {
          _items.add(ProductMediaItem.url(url.trim()));
        }
      }
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  void _notifyChanged() {
    widget.onMediaChanged(List.unmodifiable(_items));
  }

  bool get _isAtLimit => _items.length >= widget.maxImages;
  int get _remainingSlots => (widget.maxImages - _items.length).clamp(0, widget.maxImages);

  void _showLimitMessage([String? customMessage]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showAppToast(
        SnackBar(
          content: Text(
            customMessage ?? 'Maximum ${widget.maxImages} images allowed.',
          ),
          backgroundColor: AppColors.orange.shade800,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _pickFromGallery() async {
    if (_isPicking) return;
    if (_isAtLimit) {
      _showLimitMessage();
      return;
    }
    setState(() => _isPicking = true);
    try {
      final remaining = _remainingSlots;
      final picked = await ImagePickerService.instance.pickMultipleFromGallery(
        maxSizeInBytes: EnvironmentConfig.productMaxImageSize,
        maxImages: remaining,
      );
      if (picked.isEmpty) return;

      final accepted = picked.take(remaining).toList();
      final rejectedCount = picked.length - accepted.length;

      setState(() {
        for (final img in accepted) {
          if (_items.length < widget.maxImages) {
            _items.add(ProductMediaItem.picked(img));
          }
        }
      });
      _notifyChanged();

      if (rejectedCount > 0) {
        _showLimitMessage(
          'Maximum ${widget.maxImages} images allowed. $rejectedCount extra image(s) were not added.',
        );
      }
    } catch (e) {
      if (mounted) showImagePickError(context, e);
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  Future<void> _captureFromCamera() async {
    if (_isPicking) return;
    if (_isAtLimit) {
      _showLimitMessage();
      return;
    }
    setState(() => _isPicking = true);
    try {
      final picked = await ImagePickerService.instance.captureFromCamera(
        maxSizeInBytes: EnvironmentConfig.productMaxImageSize,
      );
      if (picked == null) return;
      if (_items.length >= widget.maxImages) {
        _showLimitMessage();
        return;
      }

      setState(() {
        _items.add(ProductMediaItem.picked(picked));
      });
      _notifyChanged();
    } catch (e) {
      if (mounted) showImagePickError(context, e);
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  Future<void> _replaceItem(int index) async {
    if (index < 0 || index >= _items.length || _isPicking || widget.isUploading) {
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('replace-from-gallery'),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Replace from Gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              key: const Key('replace-from-camera'),
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take New Photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;

    setState(() => _isPicking = true);
    try {
      final AppPickedImage? picked = source == ImageSource.gallery
          ? await ImagePickerService.instance.pickFromGallery(
              maxSizeInBytes: EnvironmentConfig.productMaxImageSize,
            )
          : await ImagePickerService.instance.captureFromCamera(
              maxSizeInBytes: EnvironmentConfig.productMaxImageSize,
            );
      if (picked == null || !mounted) return;
      setState(() {
        _items[index] = ProductMediaItem.picked(picked);
      });
      _notifyChanged();
    } catch (e) {
      if (mounted) showImagePickError(context, e);
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  void _addManualUrl() {
    if (_isAtLimit) {
      _showLimitMessage();
      return;
    }
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) return;

    final urls = raw
        .split(',')
        .map((e) => e.trim())
        .where(
          (e) =>
              e.isNotEmpty &&
              (e.startsWith('http://') || e.startsWith('https://')),
        )
        .toList();

    if (urls.isEmpty) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).pleaseEnterAValidHttpOrHttpsImageUrl,
          ),
          backgroundColor: AppColors.orange.shade800,
        ),
      );
      return;
    }

    final remaining = _remainingSlots;
    final accepted = urls.take(remaining).toList();
    final rejectedCount = urls.length - accepted.length;

    setState(() {
      for (final u in accepted) {
        if (_items.length < widget.maxImages) {
          _items.add(ProductMediaItem.url(u));
        }
      }
      _urlCtrl.clear();
      _showUrlInput = false;
    });
    _notifyChanged();

    if (rejectedCount > 0) {
      _showLimitMessage(
        'Maximum ${widget.maxImages} images allowed. $rejectedCount extra URL(s) were ignored.',
      );
    }
  }

  void _removeItem(int index) {
    if (index < 0 || index >= _items.length) return;
    setState(() {
      _items.removeAt(index);
    });
    _notifyChanged();
  }

  void _setAsHero(int index) {
    if (index <= 0 || index >= _items.length) return;
    setState(() {
      final item = _items.removeAt(index);
      _items.insert(0, item);
    });
    _notifyChanged();
  }

  void _moveItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _items.length) return;
    if (newIndex < 0 || newIndex >= _items.length) return;
    setState(() {
      final item = _items.removeAt(oldIndex);
      _items.insert(newIndex, item);
    });
    _notifyChanged();
  }

  void _previewImage(ProductMediaItem item, int index) {
    if (item.isRemote && item.url != null) {
      final remoteUrls = _items
          .where((e) => e.isRemote)
          .map((e) => e.url!)
          .toList();
      final targetIndex = remoteUrls.indexOf(item.url!);
      showFullScreenImages(
        context,
        urls: remoteUrls,
        initialIndex: targetIndex >= 0 ? targetIndex : 0,
      );
    } else if (item.isLocal && item.pickedImage != null) {
      showLocalImagePreview(context, item.pickedImage!, showCaption: true);
    }
  }

  Widget _loadingTile(
    bool isDark, {
    required double height,
    required double width,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
        ),
      ),
      child: const Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Row(
          children: [
            Expanded(
              child: Text(
                AppLocalizations.of(context).productGallery,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _isAtLimit
                    ? AppColors.orange.withValues(alpha: 0.14)
                    : theme.colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${_items.length}/${widget.maxImages} Images',
                key: const Key('product-images-count-badge'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _isAtLimit
                      ? AppColors.orange.shade800
                      : theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        AppSpacing.v6,
        Text(
          AppLocalizations.of(
            context,
          ).addMultipleImageUrlsTheFirstImageWillAutomaticallyActAsTheHeroMainProductImage,
          style: theme.textTheme.bodySmall?.copyWith(
            color: isDark
                ? AppTheme.textSecondaryDark
                : AppTheme.textSecondaryLight,
          ),
        ),
        AppSpacing.v16,

        // Action Buttons Row (Gallery, Camera, Manual URL)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              key: const Key('btn-pick-gallery'),
              onPressed: (widget.isUploading || _isPicking || _isAtLimit)
                  ? null
                  : _pickFromGallery,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text('Add from Gallery'),
            ),
            FilledButton.tonalIcon(
              key: const Key('btn-pick-camera'),
              onPressed: (widget.isUploading || _isPicking || _isAtLimit)
                  ? null
                  : _captureFromCamera,
              icon: const Icon(Icons.camera_alt_outlined, size: 18),
              label: const Text('Take Photo'),
            ),
            OutlinedButton.icon(
              key: const Key('btn-toggle-url'),
              onPressed: (widget.isUploading || (_isAtLimit && !_showUrlInput))
                  ? null
                  : () => setState(() => _showUrlInput = !_showUrlInput),
              icon: Icon(_showUrlInput ? Icons.close : Icons.link, size: 18),
              label: Text(_showUrlInput ? 'Cancel URL' : 'Enter URL'),
            ),
          ],
        ),

        if (_isAtLimit) ...[
          AppSpacing.v10,
          Container(
            key: const Key('product-images-limit-banner'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.orange.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.orange.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: AppColors.orange.shade800,
                ),
                AppSpacing.h8,
                Expanded(
                  child: Text(
                    'Maximum ${widget.maxImages} images allowed.',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.orange.shade900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Optional Manual URL Input Row
        if (_showUrlInput) ...[
          AppSpacing.v12,
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _urlCtrl,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).imageUrl,
                    hintText: AppLocalizations.of(context)
                        .httpsImagesUnsplashCom,
                    prefixIcon: const Icon(Icons.link),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  onFieldSubmitted: (_) => _addManualUrl(),
                ),
              ),
              AppSpacing.h8,
              FilledButton.icon(
                key: const Key('btn-add-manual-url'),
                onPressed: _addManualUrl,
                icon: const Icon(Icons.add, size: 18),
                label: Text(AppLocalizations.of(context).add),
              ),
            ],
          ),
        ],

        // Upload progress bar if active
        if (widget.isUploading) ...[
          AppSpacing.v16,
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: theme.colorScheme.primary.withValues(alpha: 0.4),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        value: widget.uploadProgress,
                      ),
                    ),
                    AppSpacing.h10,
                    Expanded(
                      child: Text(
                        widget.uploadStatusText ??
                            'Uploading images to Supabase Storage...',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (widget.uploadProgress != null)
                      Text(
                        '${((widget.uploadProgress ?? 0) * 100).toInt()}%',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
                if (widget.uploadProgress != null) ...[
                  AppSpacing.v8,
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: widget.uploadProgress,
                      minHeight: 6,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],

        // Empty state vs Image Gallery previews
        AppSpacing.v16,
        if (_items.isEmpty && _isPicking)
          _loadingTile(isDark, height: 130, width: double.infinity)
        else if (_items.isEmpty)
          GestureDetector(
            onTap: (widget.isUploading || _isPicking) ? null : _pickFromGallery,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.surfaceDark : AppTheme.surfaceLight,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
                  style: BorderStyle.solid,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_upload_outlined,
                    size: 40,
                    color: theme.colorScheme.primary.withValues(alpha: 0.7),
                  ),
                  AppSpacing.v10,
                  Text(
                    'No product images added yet',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  AppSpacing.v4,
                  Text(
                    'Tap to choose photos from gallery, take a picture, or add image URLs.\nMax file size: 3MB (JPG, PNG, WebP)',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isDark
                          ? AppTheme.textSecondaryDark
                          : AppTheme.textSecondaryLight,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          SizedBox(
            height: 130,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _items.length + (_isPicking ? 1 : 0),
              separatorBuilder: (context, index) => AppSpacing.h12,
              itemBuilder: (context, idx) {
                if (idx >= _items.length) {
                  return _loadingTile(isDark, height: 130, width: 120);
                }
                final item = _items[idx];
                final isHero = idx == 0;

                final tile = SizedBox(
                  width: 120,
                  height: 130,
                  child: Stack(
                    children: [
                      // Image Thumbnail with tap to view full screen
                      GestureDetector(
                        key: Key('product-image-thumb-$idx'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _previewImage(item, idx),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 120,
                              height: 130,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: isHero
                                      ? theme.colorScheme.primary
                                      : (isDark
                                            ? AppTheme.borderDark
                                            : AppTheme.borderLight),
                                  width: isHero ? 2.5 : 1,
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: item.isLocal
                                  ? Image.memory(
                                      item.pickedImage!.bytes,
                                      width: 120,
                                      height: 130,
                                      fit: BoxFit.cover,
                                      frameBuilder: (c, child, frame, sync) =>
                                          (sync || frame != null)
                                          ? child
                                          : _loadingTile(
                                              isDark,
                                              height: 130,
                                              width: 120,
                                            ),
                                    )
                                  : AppProductImage(
                                      url: item.url,
                                      width: 120,
                                      height: 130,
                                      fit: BoxFit.cover,
                                      borderRadius: BorderRadius.circular(12),
                                      fallback: Container(
                                        width: 120,
                                        height: 130,
                                        color: isDark
                                            ? AppColors.grey.shade800
                                            : AppColors.grey.shade200,
                                        child: const Icon(
                                          Icons.broken_image,
                                          color: AppColors.grey,
                                          size: 28,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),

                      // Reorder controls (left / right)
                      if (_items.length > 1)
                        Positioned(
                          top: 4,
                          left: 4,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (idx > 0)
                                InkWell(
                                  onTap: () => _moveItem(idx, idx - 1),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: AppColors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.chevron_left,
                                      size: 14,
                                      color: AppColors.white,
                                    ),
                                  ),
                                ),
                              if (idx < _items.length - 1) ...[
                                AppSpacing.h2,
                                InkWell(
                                  onTap: () => _moveItem(idx, idx + 1),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: AppColors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.chevron_right,
                                      size: 14,
                                      color: AppColors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                      // Replace & Remove buttons (top right)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              key: Key('btn-replace-image-$idx'),
                              onTap: () => _replaceItem(idx),
                              child: Tooltip(
                                message: 'Replace image',
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: AppColors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.swap_horiz_rounded,
                                    size: 14,
                                    color: AppColors.white,
                                  ),
                                ),
                              ),
                            ),
                            AppSpacing.h4,
                            InkWell(
                              key: Key('btn-remove-image-$idx'),
                              onTap: () => _removeItem(idx),
                              child: Tooltip(
                                message: 'Remove image',
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: AppColors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close,
                                    size: 14,
                                    color: AppColors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Source / Size Badge (Local vs Remote)
                      Positioned(
                        bottom: 28,
                        left: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.black87,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            item.isLocal
                                ? '${item.pickedImage!.extension.toUpperCase()} • ${item.pickedImage!.formattedSize}'
                                : 'CLOUD',
                            style: const TextStyle(
                              color: AppColors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),

                      // Hero Badge or Set as Hero button
                      Positioned(
                        bottom: 4,
                        left: 4,
                        child: isHero
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.star,
                                      size: 10,
                                      color: AppColors.white,
                                    ),
                                    AppSpacing.h3,
                                    Text(
                                      AppLocalizations.of(context).heroMain,
                                      style: const TextStyle(
                                        color: AppColors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : InkWell(
                                onTap: () => _setAsHero(idx),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.black54,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    AppLocalizations.of(context).makeHero,
                                    style: const TextStyle(
                                      color: AppColors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                );

                return DragTarget<int>(
                  onWillAcceptWithDetails: (details) =>
                      details.data != idx && !widget.isUploading,
                  onAcceptWithDetails: (details) => _moveItem(details.data, idx),
                  builder: (context, candidateData, rejectedData) {
                    return LongPressDraggable<int>(
                      data: idx,
                      feedback: Material(
                        color: Colors.transparent,
                        child: Opacity(opacity: 0.85, child: tile),
                      ),
                      childWhenDragging: Opacity(opacity: 0.35, child: tile),
                      child: tile,
                    );
                  },
                );
              },
            ),
          ),
      ],
    );
  }
}
