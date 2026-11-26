import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';

import '../services/image_picker_service.dart';
import 'app_toast.dart';

/// Shows an image-picker failure as a red toast, stripping the
/// `Exception: ` prefix so users see a clean message.
void showImagePickError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showAppToast(
    SnackBar(
      content: Text(error.toString().replaceAll('Exception: ', '')),
      backgroundColor: AppColors.red.shade700,
    ),
  );
}

/// Opens a dialog previewing a locally picked image.
/// When [showCaption] is true the file name and size are shown below it.
void showLocalImagePreview(
  BuildContext context,
  AppPickedImage image, {
  bool showCaption = false,
}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: AppColors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.memory(image.bytes, fit: BoxFit.contain),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: AppColors.black54),
              icon: const Icon(Icons.close, color: AppColors.white),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ),
          if (showCaption)
            Positioned(
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.black87,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${image.name} (${image.formattedSize})',
                  style: const TextStyle(color: AppColors.white, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
