import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../config/environment.dart';

/// Represents a validated local image chosen by the user (from Gallery or Camera).
class AppPickedImage {
  final String name;
  final Uint8List bytes;
  final int sizeInBytes;
  final String mimeType;
  final String extension;
  final String? localPath;

  const AppPickedImage({
    required this.name,
    required this.bytes,
    required this.sizeInBytes,
    required this.mimeType,
    required this.extension,
    this.localPath,
  });

  /// Human-readable file size (e.g., "1.4 MB", "420 KB").
  String get formattedSize {
    if (sizeInBytes < 1024) return '$sizeInBytes B';
    if (sizeInBytes < 1024 * 1024) {
      return '${(sizeInBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeInBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  String toString() => 'AppPickedImage($name, $formattedSize, $mimeType)';
}

/// Service to pick images from Gallery or Camera with format and size validation.
class ImagePickerService {
  final ImagePicker _picker;

  ImagePickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  static ImagePickerService? _instance;
  static ImagePickerService get instance => _instance ??= ImagePickerService();

  /// Resolves MIME type from filename extension or XFile.
  static String resolveMimeType(String fileName, [String? explicitMime]) {
    if (explicitMime != null &&
        explicitMime.isNotEmpty &&
        explicitMime.startsWith('image/')) {
      return explicitMime.toLowerCase();
    }
    final ext = p.extension(fileName).toLowerCase().replaceAll('.', '');
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'jpg':
      case 'jpeg':
      default:
        return 'image/jpeg';
    }
  }

  /// Validates format (JPEG, PNG, WebP) and size against [maxSizeBytes].
  /// Returns null if valid; returns an error description if invalid.
  static String? validateImage({
    required String fileName,
    required int sizeInBytes,
    required int maxSizeBytes,
    String? mimeType,
  }) {
    if (sizeInBytes <= 0) {
      return 'Selected image file "$fileName" is empty.';
    }
    var ext = p.extension(fileName).toLowerCase().replaceAll('.', '');
    if (ext.isEmpty && mimeType != null && mimeType.isNotEmpty) {
      final m = mimeType.toLowerCase();
      if (m.contains('png')) {
        ext = 'png';
      } else if (m.contains('webp')) {
        ext = 'webp';
      } else if (m.contains('jpeg') || m.contains('jpg')) {
        ext = 'jpg';
      }
    }
    if (!EnvironmentConfig.allowedExtensions.contains(ext)) {
      return 'Unsupported file format (${ext.isEmpty ? 'unknown' : ext}). Please select a JPEG, PNG, or WebP image.';
    }

    if (sizeInBytes > maxSizeBytes) {
      final maxMb = (maxSizeBytes / (1024 * 1024)).toStringAsFixed(1);
      final currentMb = (sizeInBytes / (1024 * 1024)).toStringAsFixed(2);
      return 'File size ($currentMb MB) exceeds the maximum allowed limit of $maxMb MB.';
    }

    return null;
  }

  /// Picks a single image from the device photo gallery.
  Future<AppPickedImage?> pickFromGallery({
    int? maxSizeBytes,
    int? maxSizeInBytes,
    int? imageQuality = 90,
  }) async {
    final effectiveMax =
        maxSizeInBytes ?? maxSizeBytes ?? EnvironmentConfig.productMaxImageSize;
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: imageQuality,
      );
      if (file == null) return null;
      return await _processXFile(file, maxSizeBytes: effectiveMax);
    } catch (e) {
      debugPrint('⚠️ [ImagePickerService] Error picking from gallery: $e');
      rethrow;
    }
  }

  /// Picks multiple images from the device photo gallery.
  Future<List<AppPickedImage>> pickMultipleFromGallery({
    int? maxSizeBytes,
    int? maxSizeInBytes,
    int? maxImages,
    int? imageQuality = 90,
    void Function(String rejectedFileName, String reason)? onRejected,
  }) async {
    final effectiveMax =
        maxSizeInBytes ?? maxSizeBytes ?? EnvironmentConfig.productMaxImageSize;
    try {
      final List<XFile> files = await _picker.pickMultiImage(
        limit: maxImages,
        imageQuality: imageQuality,
      );
      if (files.isEmpty) return const [];

      final pickedList = <AppPickedImage>[];
      for (final file in files) {
        try {
          final processed = await _processXFile(
            file,
            maxSizeBytes: effectiveMax,
          );
          if (processed != null) {
            pickedList.add(processed);
          }
        } catch (e) {
          debugPrint(
            '⚠️ [ImagePickerService] Skipping invalid file ${file.name}: $e',
          );
          onRejected?.call(file.name, e.toString());
        }
      }
      return pickedList;
    } catch (e) {
      debugPrint(
        '⚠️ [ImagePickerService] Error picking multiple from gallery: $e',
      );
      rethrow;
    }
  }

  /// Captures a new photo using the device camera.
  Future<AppPickedImage?> captureFromCamera({
    int? maxSizeBytes,
    int? maxSizeInBytes,
    int? imageQuality = 90,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
  }) async {
    final effectiveMax =
        maxSizeInBytes ?? maxSizeBytes ?? EnvironmentConfig.productMaxImageSize;
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: preferredCameraDevice,
        imageQuality: imageQuality,
      );
      if (file == null) return null;
      return await _processXFile(file, maxSizeBytes: effectiveMax);
    } catch (e) {
      debugPrint('⚠️ [ImagePickerService] Error capturing from camera: $e');
      rethrow;
    }
  }

  /// Internal helper to read bytes and validate.
  Future<AppPickedImage?> _processXFile(
    XFile file, {
    required int maxSizeBytes,
  }) async {
    final bytes = await file.readAsBytes();
    final name = file.name.isNotEmpty
        ? file.name
        : 'image_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final ext = p.extension(name).toLowerCase().replaceAll('.', '').isNotEmpty
        ? p.extension(name).toLowerCase().replaceAll('.', '')
        : 'jpg';

    final validationError = validateImage(
      fileName: name,
      sizeInBytes: bytes.lengthInBytes,
      maxSizeBytes: maxSizeBytes,
      mimeType: file.mimeType,
    );

    if (validationError != null) {
      throw FormatException(validationError);
    }

    final mime = resolveMimeType(name, file.mimeType);

    return AppPickedImage(
      name: name,
      bytes: bytes,
      sizeInBytes: bytes.lengthInBytes,
      mimeType: mime,
      extension: ext,
      localPath: kIsWeb ? null : file.path,
    );
  }
}
