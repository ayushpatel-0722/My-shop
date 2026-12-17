import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/environment.dart';
import 'image_picker_service.dart';

/// Progress callback reporting current image index, total images, and overall progress ratio (0.0 to 1.0).
typedef ImageUploadProgressCallback = void Function({
  required int completedCount,
  required int totalCount,
  required double progressRatio,
  String? currentFileName,
});

/// Centralized service for uploading and managing files in Supabase Storage.
class SupabaseStorageService {
  static SupabaseStorageService? _instance;
  static SupabaseStorageService get instance =>
      _instance ??= SupabaseStorageService();

  final Uuid _uuid = const Uuid();
  bool _isInitialized = false;

  bool get isInitialized => _isInitialized;

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Initializes Supabase Flutter client with environment-aware credentials.
  /// Never throws: fails gracefully if offline, misconfigured, or running in mock tests.
  Future<void> init({String? url, String? anonKey}) async {
    final effectiveUrl = url ?? EnvironmentConfig.getSupabaseUrl();
    final effectiveKey = anonKey ?? EnvironmentConfig.getSupabaseKey();

    if (effectiveUrl.isEmpty || effectiveKey.isEmpty) {
      debugPrint(
        'ℹ️ [SupabaseStorageService] Skipping init: URL or Anon Key empty.',
      );
      _isInitialized = false;
      return;
    }

    try {
      // Check if already initialized
      if (_client != null) {
        _isInitialized = true;
        return;
      }

      await Supabase.initialize(
        url: effectiveUrl,
        publishableKey: effectiveKey,
        debug: kDebugMode,
      );
      _isInitialized = true;
      if (!EnvironmentConfig.isSupabaseConfigured) {
        debugPrint(
          '⚠️ [SupabaseStorageService] Warning: Supabase Anon Key is using placeholder ("$effectiveKey"). '
          'Uploads to Supabase Storage will fail with "Invalid Compact JWS" until a valid project anon key (JWT starting with eyJ...) '
          'is configured in EnvironmentConfig or via --dart-define=SUPABASE_ANON_KEY=...',
        );
      } else {
        debugPrint(
          '✅ [SupabaseStorageService] Initialized for ${EnvironmentConfig.current.name.toUpperCase()} environment ($effectiveUrl).',
        );
      }
    } catch (e) {
      debugPrint('⚠️ [SupabaseStorageService] Init warning: $e');
      _isInitialized = false;
    }
  }

  /// Uploads a single [AppPickedImage] to the specified bucket and returns its public URL.
  Future<String> uploadPickedImage({
    required AppPickedImage image,
    required String bucket,
    required String folder,
    void Function(double progress)? onProgress,
  }) => uploadImage(
    bytes: image.bytes,
    fileName: image.name,
    bucket: bucket,
    folder: folder,
    mimeType: image.mimeType,
    onProgress: onProgress,
  );

  /// Uploads a shop/company image (logo, banner, front/storefront) following the
  /// recommended folder structure: `companies/{companyId}/{logo|banner|front}/`.
  Future<String> uploadCompanyImage({
    required String companyId,
    required StorageType type,
    required AppPickedImage image,
    void Function(double progress)? onProgress,
  }) {
    final subFolder = switch (type) {
      StorageType.shopLogo => 'logo',
      StorageType.shopBanner => 'banner',
      StorageType.shopFront => 'front',
      _ => 'images',
    };
    final effectiveCompanyId = companyId.trim().isNotEmpty
        ? companyId.trim()
        : 'new_company';
    return uploadPickedImage(
      image: image,
      bucket: EnvironmentConfig.shopBucket,
      folder: 'companies/$effectiveCompanyId/$subFolder',
      onProgress: onProgress,
    );
  }

  /// Uploads a single image to the specified bucket and returns its public URL.
  ///
  /// [bucket]: e.g. `uat_products`, `prod_products`, `uat_categories`, etc.
  /// [folder]: e.g. `products/prod_123`, `categories/cat_456`, `banners/ban_789`
  Future<String> uploadImage({
    required Uint8List bytes,
    required String fileName,
    required String bucket,
    required String folder,
    String? mimeType,
    int maxSizeBytes = EnvironmentConfig.productMaxImageSize,
    void Function(double progress)? onProgress,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError('Image file "$fileName" is empty.');
    }
    final validationError = ImagePickerService.validateImage(
      fileName: fileName,
      sizeInBytes: bytes.length,
      maxSizeBytes: maxSizeBytes,
    );
    if (validationError != null) {
      throw ArgumentError(validationError);
    }

    final client = _client;
    final cleanFolder = folder.replaceAll(RegExp(r'^/|/$'), '');
    final uniqueId = _uuid.v4().substring(0, 8);
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    // Sanitize file extension
    final rawExt = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : 'jpg';
    final ext = EnvironmentConfig.allowedExtensions.contains(rawExt)
        ? rawExt
        : 'jpg';
    final objectName = '${timestamp}_$uniqueId.$ext';
    final storagePath = '$cleanFolder/$objectName';

    final effectiveMime =
        mimeType ?? ImagePickerService.resolveMimeType(fileName);

    if (client == null) {
      // Offline / Mock / Unit test fallback
      debugPrint(
        'ℹ️ [SupabaseStorageService] Client null - generating simulated URL for $storagePath',
      );
      onProgress?.call(1.0);
      return '${EnvironmentConfig.getSupabaseUrl()}/storage/v1/object/public/$bucket/$storagePath';
    }

    try {
      onProgress?.call(0.2);

      await client.storage
          .from(bucket)
          .uploadBinary(
            storagePath,
            bytes,
            fileOptions: FileOptions(contentType: effectiveMime, upsert: false),
          );

      onProgress?.call(0.9);
      final publicUrl = getPublicImageUrl(bucket: bucket, path: storagePath);
      onProgress?.call(1.0);
      return publicUrl;
    } catch (e) {
      final errStr = e.toString();
      debugPrint(
        '❌ [SupabaseStorageService] Upload failed for $storagePath: $e',
      );
      if (errStr.contains('Invalid Compact JWS')) {
        throw Exception(
          'Supabase Storage authentication failed (Invalid Compact JWS): '
          'The Supabase anon key is currently set to placeholder ("${EnvironmentConfig.getSupabaseKey()}"). '
          'Please set your real "anon public" key from Supabase Dashboard > Project Settings > API.',
        );
      }
      rethrow;
    }
  }

  /// Uploads multiple images sequentially to the specified bucket.
  /// Reports aggregate progress via [onProgress].
  Future<List<String>> uploadMultipleImages({
    required List<AppPickedImage> images,
    required String bucket,
    required String folder,
    int maxImages = 5,
    int maxSizeBytes = EnvironmentConfig.productMaxImageSize,
    ImageUploadProgressCallback? onProgress,
  }) async {
    if (images.isEmpty) return const [];
    if (images.length > maxImages) {
      throw ArgumentError(
        'Maximum $maxImages images can be uploaded at once.',
      );
    }

    for (final img in images) {
      if (img.bytes.isEmpty) {
        throw ArgumentError('Image file "${img.name}" is empty.');
      }
      final validationError = ImagePickerService.validateImage(
        fileName: img.name,
        sizeInBytes: img.bytes.length,
        maxSizeBytes: maxSizeBytes,
      );
      if (validationError != null) {
        throw ArgumentError(validationError);
      }
    }

    final uploadedUrls = <String>[];
    final total = images.length;

    for (int i = 0; i < total; i++) {
      final img = images[i];
      onProgress?.call(
        completedCount: i,
        totalCount: total,
        progressRatio: (i / total),
        currentFileName: img.name,
      );

      try {
        final url = await uploadImage(
          bytes: img.bytes,
          fileName: img.name,
          bucket: bucket,
          folder: folder,
          mimeType: img.mimeType,
        );
        uploadedUrls.add(url);
      } catch (e) {
        // If an upload fails midway, optionally clean up already uploaded images if desired
        debugPrint(
          '⚠️ [SupabaseStorageService] Error uploading item ${i + 1}/$total: $e',
        );
        rethrow;
      }
    }

    onProgress?.call(
      completedCount: total,
      totalCount: total,
      progressRatio: 1.0,
      currentFileName: null,
    );

    return uploadedUrls;
  }

  /// Retrieves the public image URL for a file stored at [path] within [bucket].
  String getPublicImageUrl({required String bucket, required String path}) {
    final client = _client;
    final cleanPath = path.replaceAll(RegExp(r'^/'), '');
    if (client != null) {
      return client.storage.from(bucket).getPublicUrl(cleanPath);
    }
    return '${EnvironmentConfig.getSupabaseUrl()}/storage/v1/object/public/$bucket/$cleanPath';
  }

  /// Checks whether [url] is a Supabase Storage URL belonging to the active project.
  bool isSupabaseStorageUrl(String url) {
    if (url.isEmpty) return false;
    final domain = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final projectUrl =
        Uri.tryParse(EnvironmentConfig.getSupabaseUrl())?.host.toLowerCase() ??
        '';
    return (domain.isNotEmpty && domain == projectUrl) ||
        url.contains('/storage/v1/object/public/');
  }

  /// Extracts the object path inside [bucket] from a full public Supabase URL.
  /// Example:
  /// `https://...supabase.co/storage/v1/object/public/uat_products/products/p1/img.jpg`
  /// -> `products/p1/img.jpg`
  String? extractPathFromUrl(String url, {required String bucket}) {
    if (!isSupabaseStorageUrl(url)) return null;

    final marker = '/storage/v1/object/public/$bucket/';
    final idx = url.indexOf(marker);
    if (idx != -1) {
      return url.substring(idx + marker.length);
    }

    // Secondary fallback in case of query parameters or encoded URLs
    try {
      final uri = Uri.parse(url);
      final segments = uri.pathSegments;
      final bucketIdx = segments.indexOf(bucket);
      if (bucketIdx != -1 && bucketIdx < segments.length - 1) {
        return segments.sublist(bucketIdx + 1).join('/');
      }
    } catch (_) {}

    return null;
  }

  /// Safely deletes a single image from Supabase Storage.
  /// If [pathOrUrl] is a remote URL that does NOT belong to this bucket, it is ignored safely.
  Future<bool> deleteImage({
    required String bucket,
    required String pathOrUrl,
  }) async {
    final client = _client;
    final path =
        pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')
        ? extractPathFromUrl(pathOrUrl, bucket: bucket)
        : pathOrUrl;

    if (path == null || path.trim().isEmpty) {
      // Not a Supabase storage object in this bucket; nothing to delete
      return false;
    }

    if (client == null) {
      debugPrint(
        'ℹ️ [SupabaseStorageService] Client null - skipping delete for $path',
      );
      return true;
    }

    try {
      final cleanPath = path.replaceAll(RegExp(r'^/'), '');
      await client.storage.from(bucket).remove([cleanPath]);
      debugPrint(
        '🗑️ [SupabaseStorageService] Successfully deleted $cleanPath from $bucket',
      );
      return true;
    } catch (e) {
      debugPrint(
        '⚠️ [SupabaseStorageService] Delete image failed for $path: $e',
      );
      return false;
    }
  }

  /// Safely deletes multiple images from Supabase Storage.
  Future<void> deleteMultipleImages({
    required String bucket,
    required List<String> pathsOrUrls,
  }) async {
    final client = _client;
    final validPaths = <String>[];

    for (final item in pathsOrUrls) {
      final path = item.startsWith('http://') || item.startsWith('https://')
          ? extractPathFromUrl(item, bucket: bucket)
          : item;
      if (path != null && path.trim().isNotEmpty) {
        validPaths.add(path.replaceAll(RegExp(r'^/'), ''));
      }
    }

    if (validPaths.isEmpty) return;

    if (client == null) {
      debugPrint(
        'ℹ️ [SupabaseStorageService] Client null - skipping delete of ${validPaths.length} objects',
      );
      return;
    }

    try {
      await client.storage.from(bucket).remove(validPaths);
      debugPrint(
        '🗑️ [SupabaseStorageService] Deleted ${validPaths.length} objects from $bucket',
      );
    } catch (e) {
      debugPrint(
        '⚠️ [SupabaseStorageService] Delete multiple images failed: $e',
      );
    }
  }
}
