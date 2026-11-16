import 'package:flutter/material.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_theme.dart';
import '../config/environment.dart';
import '../services/image_picker_service.dart';
import 'app_product_image.dart';
import 'app_toast.dart';
import 'full_screen_image_viewer.dart';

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
  final List<String> initialUrls;
  final ValueChanged<List<ProductMediaItem>> onMediaChanged;
  final bool isUploading;
  final double? uploadProgress;
  final String? uploadStatusText;

  const ProductImageManager({
    super.key,
    this.initialUrls = const [],
    required this.onMediaChanged,
    this.isUploading = false,
    this.uploadProgress,
    this.uploadStatusText,
  });

  @override
  State<ProductImageManager> createState() => _ProductImageManagerState();
}

class _ProductImageManagerState extends State<ProductImageManager> {
  final List<ProductMediaItem> _items = [];
  final TextEditingController _urlCtrl = TextEditingController();
  bool _showUrlInput = false;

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

  Future<void> _pickFromGallery() async {
    try {
      final picked = await ImagePickerService.instance.pickMultipleFromGallery(
        maxSizeInBytes: EnvironmentConfig.productMaxImageSize,
      );
      if (picked.isEmpty) return;

      setState(() {
        for (final img in picked) {
          _items.add(ProductMediaItem.picked(img));
        }
      });
      _notifyChanged();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  Future<void> _captureFromCamera() async {
    try {
      final picked = await ImagePickerService.instance.captureFromCamera(
        maxSizeInBytes: EnvironmentConfig.productMaxImageSize,
      );
      if (picked == null) return;

      setState(() {
        _items.add(ProductMediaItem.picked(picked));
      });
      _notifyChanged();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  void _addManualUrl() {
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
          backgroundColor: Colors.orange.shade800,
        ),
      );
      return;
    }

    setState(() {
      for (final u in urls) {
        _items.add(ProductMediaItem.url(u));
      }
      _urlCtrl.clear();
      _showUrlInput = false;
    });
    _notifyChanged();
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
      showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(
                  item.pickedImage!.bytes,
                  fit: BoxFit.contain,
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
              Positioned(
                bottom: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${item.pickedImage!.name} (${item.pickedImage!.formattedSize})',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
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
                color: theme.colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                AppLocalizations.of(context).added('${_items.length}'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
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
        const SizedBox(height: 16),

        // Action Buttons Row (Gallery, Camera, Manual URL)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              key: const Key('btn-pick-gallery'),
              onPressed: widget.isUploading ? null : _pickFromGallery,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text('Add from Gallery'),
            ),
            FilledButton.tonalIcon(
              key: const Key('btn-pick-camera'),
              onPressed: widget.isUploading ? null : _captureFromCamera,
              icon: const Icon(Icons.camera_alt_outlined, size: 18),
              label: const Text('Take Photo'),
            ),
            OutlinedButton.icon(
              key: const Key('btn-toggle-url'),
              onPressed: widget.isUploading
                  ? null
                  : () => setState(() => _showUrlInput = !_showUrlInput),
              icon: Icon(_showUrlInput ? Icons.close : Icons.link, size: 18),
              label: Text(_showUrlInput ? 'Cancel URL' : 'Enter URL'),
            ),
          ],
        ),

        // Optional Manual URL Input Row
        if (_showUrlInput) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _urlCtrl,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).imageUrl,
                    hintText: AppLocalizations.of(
                      context,
                    ).httpsImagesUnsplashCom,
                    prefixIcon: const Icon(Icons.link),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  onFieldSubmitted: (_) => _addManualUrl(),
                ),
              ),
              const SizedBox(width: 8),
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
          const SizedBox(height: 16),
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
                    const SizedBox(width: 10),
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
                  const SizedBox(height: 8),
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
        const SizedBox(height: 16),
        if (_items.isEmpty)
          GestureDetector(
            onTap: widget.isUploading ? null : _pickFromGallery,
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
                  const SizedBox(height: 10),
                  Text(
                    'No product images added yet',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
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
              itemCount: _items.length,
              separatorBuilder: (context, index) => const SizedBox(width: 12),
              itemBuilder: (context, idx) {
                final item = _items[idx];
                final isHero = idx == 0;

                return SizedBox(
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
                                            ? Colors.grey.shade800
                                            : Colors.grey.shade200,
                                        child: const Icon(
                                          Icons.broken_image,
                                          color: Colors.grey,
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
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.chevron_left,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              if (idx < _items.length - 1) ...[
                                const SizedBox(width: 2),
                                InkWell(
                                  onTap: () => _moveItem(idx, idx + 1),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.chevron_right,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                      // Remove button
                      Positioned(
                        top: 4,
                        right: 4,
                        child: InkWell(
                          onTap: () => _removeItem(idx),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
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
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            item.isLocal
                                ? '${item.pickedImage!.extension.toUpperCase()} • ${item.pickedImage!.formattedSize}'
                                : 'CLOUD',
                            style: const TextStyle(
                              color: Colors.white,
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
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      AppLocalizations.of(context).heroMain,
                                      style: const TextStyle(
                                        color: Colors.white,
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
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    AppLocalizations.of(context).makeHero,
                                    style: const TextStyle(
                                      color: Colors.white,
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
              },
            ),
          ),
      ],
    );
  }
}
