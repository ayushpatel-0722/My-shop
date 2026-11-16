import 'package:flutter/material.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_theme.dart';
import '../services/image_picker_service.dart';
import 'app_product_image.dart';
import 'app_toast.dart';
import 'full_screen_image_viewer.dart';

/// Single image state containing either a remote URL or a picked local file.
class SingleImageState {
  final String? url;
  final AppPickedImage? pickedImage;

  const SingleImageState.url(this.url) : pickedImage = null;
  const SingleImageState.picked(this.pickedImage) : url = null;
  const SingleImageState.empty() : url = null, pickedImage = null;

  bool get isEmpty => (url == null || url!.isEmpty) && pickedImage == null;
  bool get isLocal => pickedImage != null;
  bool get isRemote => url != null && url!.isNotEmpty;
}

/// Reusable widget for managing a single image (e.g. Category icon, Banner graphic).
/// Provides Gallery selection, Camera capture, and manual URL entry with live preview.
class SingleImageManager extends StatefulWidget {
  final String? initialUrl;
  final ValueChanged<SingleImageState> onChanged;
  final double aspectRatio;
  final int maxSizeInBytes;
  final String title;
  final String subtitle;
  final bool isUploading;
  final double? uploadProgress;

  const SingleImageManager({
    super.key,
    this.initialUrl,
    required this.onChanged,
    this.aspectRatio = 16 / 9,
    required this.maxSizeInBytes,
    required this.title,
    required this.subtitle,
    this.isUploading = false,
    this.uploadProgress,
  });

  @override
  State<SingleImageManager> createState() => _SingleImageManagerState();
}

class _SingleImageManagerState extends State<SingleImageManager> {
  SingleImageState _state = const SingleImageState.empty();
  final TextEditingController _urlCtrl = TextEditingController();
  bool _showUrlInput = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null && widget.initialUrl!.trim().isNotEmpty) {
      _state = SingleImageState.url(widget.initialUrl!.trim());
      _urlCtrl.text = widget.initialUrl!.trim();
    }
  }

  @override
  void didUpdateWidget(covariant SingleImageManager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialUrl != oldWidget.initialUrl && _state.isEmpty) {
      if (widget.initialUrl != null && widget.initialUrl!.trim().isNotEmpty) {
        _state = SingleImageState.url(widget.initialUrl!.trim());
        _urlCtrl.text = widget.initialUrl!.trim();
      }
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  void _notify(SingleImageState state) {
    setState(() => _state = state);
    widget.onChanged(state);
  }

  Future<void> _pickFromGallery() async {
    try {
      final picked = await ImagePickerService.instance.pickFromGallery(
        maxSizeInBytes: widget.maxSizeInBytes,
      );
      if (picked == null) return;
      _notify(SingleImageState.picked(picked));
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
        maxSizeInBytes: widget.maxSizeInBytes,
      );
      if (picked == null) return;
      _notify(SingleImageState.picked(picked));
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

  void _applyManualUrl() {
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) {
      _notify(const SingleImageState.empty());
      setState(() => _showUrlInput = false);
      return;
    }
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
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
    _notify(SingleImageState.url(raw));
    setState(() => _showUrlInput = false);
  }

  void _clearImage() {
    _urlCtrl.clear();
    _notify(const SingleImageState.empty());
  }

  void _previewFullscreen() {
    if (_state.isRemote && _state.url != null) {
      showFullScreenImages(context, urls: [_state.url!], initialIndex: 0);
    } else if (_state.isLocal && _state.pickedImage != null) {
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
                  _state.pickedImage!.bytes,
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
        Text(
          widget.title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          widget.subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: isDark
                ? AppTheme.textSecondaryDark
                : AppTheme.textSecondaryLight,
          ),
        ),
        const SizedBox(height: 12),

        // Action Buttons Row
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              key: const Key('single-image-gallery-btn'),
              onPressed: widget.isUploading ? null : _pickFromGallery,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text('From Gallery'),
            ),
            FilledButton.tonalIcon(
              key: const Key('single-image-camera-btn'),
              onPressed: widget.isUploading ? null : _captureFromCamera,
              icon: const Icon(Icons.camera_alt_outlined, size: 18),
              label: const Text('Take Photo'),
            ),
            OutlinedButton.icon(
              key: const Key('single-image-url-toggle-btn'),
              onPressed: widget.isUploading
                  ? null
                  : () => setState(() => _showUrlInput = !_showUrlInput),
              icon: Icon(_showUrlInput ? Icons.close : Icons.link, size: 18),
              label: Text(_showUrlInput ? 'Cancel URL' : 'Enter URL'),
            ),
            if (!_state.isEmpty)
              TextButton.icon(
                onPressed: widget.isUploading ? null : _clearImage,
                icon: const Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: Colors.red,
                ),
                label: const Text(
                  'Remove',
                  style: TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),

        // Manual URL Input Field
        if (_showUrlInput) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _urlCtrl,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).imageUrl,
                    hintText: 'https://...',
                    prefixIcon: const Icon(Icons.link),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  onFieldSubmitted: (_) => _applyManualUrl(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('single-image-apply-url-btn'),
                onPressed: _applyManualUrl,
                child: const Text('Apply'),
              ),
            ],
          ),
        ],

        // Upload progress
        if (widget.isUploading) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: widget.uploadProgress),
        ],

        const SizedBox(height: 14),

        // Preview Box
        AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? AppTheme.surfaceDark : AppTheme.surfaceLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
              ),
            ),
            child: _state.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.image_outlined,
                          size: 40,
                          color: isDark
                              ? Colors.grey.shade600
                              : Colors.grey.shade400,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'No image selected',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDark
                                ? AppTheme.textSecondaryDark
                                : AppTheme.textSecondaryLight,
                          ),
                        ),
                      ],
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        onTap: _previewFullscreen,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: _state.isLocal
                                ? Image.memory(
                                    _state.pickedImage!.bytes,
                                    fit: BoxFit.cover,
                                  )
                                : AppProductImage(
                                    url: _state.url,
                                    fit: BoxFit.cover,
                                    fallback: Container(
                                      color: isDark
                                          ? Colors.grey.shade800
                                          : Colors.grey.shade200,
                                      child: const Center(
                                        child: Icon(
                                          Icons.broken_image,
                                          size: 36,
                                          color: Colors.grey,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _state.isLocal
                                ? '${_state.pickedImage!.extension.toUpperCase()} • ${_state.pickedImage!.formattedSize}'
                                : 'CLOUD / URL',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
