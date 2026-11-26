import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Legacy product image keys that must NOT exist in standard Firebase product documents.
const List<String> kLegacyProductImageKeys = [
  'imageUrl',
  'imageUrls',
  'image',
  'productImage',
  'photoUrl',
  'thumbnailUrl',
  'picture',
];

/// Result of evaluating a product document's image fields.
class ProductMigrationPlan {
  final List<String> finalImages;
  final List<String> legacyKeysToRemove;
  final bool changed;
  final String status; // 'already_migrated', 'migrated', 'empty_preserved'
  final String? error;

  const ProductMigrationPlan({
    required this.finalImages,
    required this.legacyKeysToRemove,
    required this.changed,
    required this.status,
    this.error,
  });

  @override
  String toString() =>
      'ProductMigrationPlan(status: $status, changed: $changed, images: ${finalImages.length}, removeKeys: $legacyKeysToRemove)';
}

/// Detail report for a single product document.
class ProductMigrationDetail {
  final String docPath;
  final String productId;
  final String productName;
  final String companyId;
  final List<String> originalImages;
  final Map<String, dynamic> legacyValuesFound;
  final List<String> finalImages;
  final bool changed;
  final String status;
  final String? error;

  const ProductMigrationDetail({
    required this.docPath,
    required this.productId,
    required this.productName,
    required this.companyId,
    required this.originalImages,
    required this.legacyValuesFound,
    required this.finalImages,
    required this.changed,
    required this.status,
    this.error,
  });
}

/// Overall migration summary report.
class ProductImageMigrationResult {
  final bool isDryRun;
  final int totalScanned;
  final int migrated;
  final int alreadyMigrated;
  final int failed;
  final List<String> logs;
  final List<ProductMigrationDetail> details;

  const ProductImageMigrationResult({
    required this.isDryRun,
    required this.totalScanned,
    required this.migrated,
    required this.alreadyMigrated,
    required this.failed,
    required this.logs,
    required this.details,
  });

  String toReport() {
    final buffer = StringBuffer();
    buffer.writeln('=== Product Images Migration Report ===');
    buffer.writeln(
      'Mode: ${isDryRun ? "DRY-RUN (No writes)" : "PRODUCTION / LIVE EXECUTION"}',
    );
    buffer.writeln('Total Documents Scanned: $totalScanned');
    buffer.writeln('Migrated / Changed: $migrated');
    buffer.writeln('Already Clean / Unchanged: $alreadyMigrated');
    buffer.writeln('Failures: $failed');
    buffer.writeln('---------------------------------------');
    if (details.isNotEmpty) {
      for (final d in details) {
        if (d.changed || d.error != null) {
          buffer.writeln(
            '[${d.status.toUpperCase()}] ${d.productName.isEmpty ? d.productId : d.productName} (${d.docPath})',
          );
          if (d.legacyValuesFound.isNotEmpty) {
            buffer.writeln(
              '  Legacy fields found: ${d.legacyValuesFound.keys.join(", ")}',
            );
          }
          buffer.writeln('  Final images count: ${d.finalImages.length}');
          if (d.error != null) {
            buffer.writeln('  Error: ${d.error}');
          }
        }
      }
    }
    return buffer.toString();
  }
}

/// Pure function to evaluate and generate a migration plan for a product document's map.
/// Does not depend on Firestore connection or UI.
ProductMigrationPlan planProductImageMigration(Map<String, dynamic> data) {
  // 1. Inspect existing `images`
  final existingImages = <String>[];
  final rawImages = data['images'];
  if (rawImages is List) {
    for (final item in rawImages) {
      if (item == null) continue;
      final str = item.toString().trim();
      if (str.isNotEmpty && str != 'null' && !existingImages.contains(str)) {
        existingImages.add(str);
      }
    }
  } else if (rawImages is String) {
    final trimmed = rawImages.trim();
    if (trimmed.isNotEmpty && trimmed != 'null') {
      if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is List) {
            for (final item in decoded) {
              if (item == null) continue;
              final str = item.toString().trim();
              if (str.isNotEmpty &&
                  str != 'null' &&
                  !existingImages.contains(str)) {
                existingImages.add(str);
              }
            }
          }
        } catch (_) {}
      }
      if (existingImages.isEmpty && !trimmed.startsWith('[')) {
        existingImages.add(trimmed);
      }
    }
  }

  // 2. Inspect all legacy fields
  final legacyKeysFound = <String>[];
  final legacyCollectedUrls = <String>[];

  void addLegacyUrl(dynamic val) {
    if (val == null) return;
    if (val is Iterable) {
      for (final item in val) {
        addLegacyUrl(item);
      }
    } else if (val is String) {
      final trimmed = val.trim();
      if (trimmed.isEmpty || trimmed == 'null') return;
      if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Iterable) {
            for (final d in decoded) {
              addLegacyUrl(d);
            }
            return;
          }
        } catch (_) {}
      }
      if (!legacyCollectedUrls.contains(trimmed)) {
        legacyCollectedUrls.add(trimmed);
      }
    }
  }

  for (final key in kLegacyProductImageKeys) {
    if (data.containsKey(key)) {
      legacyKeysFound.add(key);
      addLegacyUrl(data[key]);
    }
  }

  // 3. Determine final image list
  final List<String> finalImages;
  if (existingImages.isNotEmpty) {
    // Rule: Preserve existing images if already valid
    finalImages = List<String>.unmodifiable(existingImages);
  } else if (legacyCollectedUrls.isNotEmpty) {
    // Rule: Migrate from legacy keys in canonical order
    finalImages = List<String>.unmodifiable(legacyCollectedUrls);
  } else {
    // Both were empty
    finalImages = const <String>[];
  }

  // 4. Determine if document needs update
  // Changed if:
  // - legacy keys need deletion
  // - or `images` was updated from legacy fields
  // - or `images` was previously not a valid List format (e.g. was a raw String)
  final rawWasValidList =
      rawImages is List &&
      listEquals(
        rawImages.map((e) => e?.toString().trim()).toList(),
        finalImages,
      );

  final bool changed =
      legacyKeysFound.isNotEmpty ||
      (!rawWasValidList && finalImages.isNotEmpty);

  return ProductMigrationPlan(
    finalImages: finalImages,
    legacyKeysToRemove: legacyKeysFound,
    changed: changed,
    status: changed
        ? 'migrated'
        : (finalImages.isEmpty ? 'empty_preserved' : 'already_migrated'),
  );
}

/// Service to execute safe one-time migrations for product documents in Firestore.
class ProductImageMigrationService {
  final FirebaseFirestore _db;

  ProductImageMigrationService({FirebaseFirestore? db})
    : _db = db ?? FirebaseFirestore.instance;

  /// Runs the migration over all products or products of a single company.
  /// When [dryRun] is true, no writes or deletions are made to Firestore.
  Future<ProductImageMigrationResult> runMigration({
    bool dryRun = true,
    String? companyId,
    void Function(String progress)? onProgress,
  }) async {
    final logs = <String>[];
    final details = <ProductMigrationDetail>[];

    void log(String msg) {
      logs.add(msg);
      debugPrint('[ProductImageMigration] $msg');
      onProgress?.call(msg);
    }

    log(
      'Starting product image migration (dryRun: $dryRun, companyId: $companyId)',
    );

    final scannedDocRefs = <DocumentReference<Map<String, dynamic>>>[];
    final scannedDocs = <DocumentSnapshot<Map<String, dynamic>>>[];

    try {
      if (companyId != null && companyId.trim().isNotEmpty) {
        log('Querying subcollection /companies/$companyId/products...');
        final snap = await _db
            .collection('companies')
            .doc(companyId.trim())
            .collection('products')
            .get();
        for (final doc in snap.docs) {
          scannedDocRefs.add(doc.reference);
          scannedDocs.add(doc);
        }
      } else {
        log('Querying all products via collectionGroup("products")...');
        try {
          final groupSnap = await _db.collectionGroup('products').get();
          for (final doc in groupSnap.docs) {
            scannedDocRefs.add(doc.reference);
            scannedDocs.add(doc);
          }
        } catch (e) {
          log(
            'collectionGroup query failed ($e). Falling back to root /products and active companies...',
          );
        }

        // Also check root /products if any legacy root documents exist
        try {
          final rootSnap = await _db.collection('products').get();
          for (final doc in rootSnap.docs) {
            if (!scannedDocRefs.any((r) => r.path == doc.reference.path)) {
              scannedDocRefs.add(doc.reference);
              scannedDocs.add(doc);
            }
          }
        } catch (e) {
          log('Root products query note: $e');
        }
      }
    } catch (e) {
      log('Failed to fetch product documents: $e');
      return ProductImageMigrationResult(
        isDryRun: dryRun,
        totalScanned: 0,
        migrated: 0,
        alreadyMigrated: 0,
        failed: 1,
        logs: logs,
        details: details,
      );
    }

    int migratedCount = 0;
    int alreadyMigratedCount = 0;
    int failureCount = 0;

    log('Found ${scannedDocs.length} total product documents to evaluate.');

    // Process documents in batches of 300 to stay well under the 500 batch limit
    WriteBatch? currentBatch = dryRun ? null : _db.batch();
    int batchOperations = 0;

    for (int i = 0; i < scannedDocs.length; i++) {
      final doc = scannedDocs[i];
      final data = doc.data() ?? {};
      final docPath = doc.reference.path;
      final productId = doc.id;
      final productName = data['name']?.toString() ?? '';
      final docCompanyId = data['companyId']?.toString() ?? '';

      final legacyFound = <String, dynamic>{};
      for (final k in kLegacyProductImageKeys) {
        if (data.containsKey(k)) {
          legacyFound[k] = data[k];
        }
      }

      final originalImages = <String>[];
      if (data['images'] is List) {
        for (final item in data['images'] as List) {
          if (item != null && item.toString().trim().isNotEmpty) {
            originalImages.add(item.toString().trim());
          }
        }
      }

      try {
        final plan = planProductImageMigration(data);

        details.add(
          ProductMigrationDetail(
            docPath: docPath,
            productId: productId,
            productName: productName,
            companyId: docCompanyId,
            originalImages: originalImages,
            legacyValuesFound: legacyFound,
            finalImages: plan.finalImages,
            changed: plan.changed,
            status: plan.status,
          ),
        );

        if (plan.changed) {
          migratedCount++;
          log(
            'Product "$productName" ($productId): Migrating images (${plan.finalImages.length} URLs). '
            'Removing legacy keys: ${plan.legacyKeysToRemove.join(", ")}',
          );

          if (!dryRun) {
            final updateData = <String, dynamic>{
              'images': plan.finalImages,
              for (final k in plan.legacyKeysToRemove) k: FieldValue.delete(),
            };
            currentBatch!.update(doc.reference, updateData);
            batchOperations++;

            if (batchOperations >= 300) {
              log('Committing batch of $batchOperations updates...');
              await currentBatch.commit();
              currentBatch = _db.batch();
              batchOperations = 0;
            }
          }
        } else {
          alreadyMigratedCount++;
        }
      } catch (e) {
        failureCount++;
        log('Error evaluating/migrating document $docPath: $e');
        details.add(
          ProductMigrationDetail(
            docPath: docPath,
            productId: productId,
            productName: productName,
            companyId: docCompanyId,
            originalImages: originalImages,
            legacyValuesFound: legacyFound,
            finalImages: originalImages,
            changed: false,
            status: 'failed',
            error: e.toString(),
          ),
        );
      }
    }

    if (!dryRun && batchOperations > 0 && currentBatch != null) {
      log('Committing final batch of $batchOperations updates...');
      try {
        await currentBatch.commit();
      } catch (e) {
        log('Error committing final batch: $e');
        failureCount++;
      }
    }

    log(
      'Migration finished! Total: ${scannedDocs.length}, '
      'Changed: $migratedCount, Unchanged: $alreadyMigratedCount, Failures: $failureCount',
    );

    return ProductImageMigrationResult(
      isDryRun: dryRun,
      totalScanned: scannedDocs.length,
      migrated: migratedCount,
      alreadyMigrated: alreadyMigratedCount,
      failed: failureCount,
      logs: logs,
      details: details,
    );
  }
}
