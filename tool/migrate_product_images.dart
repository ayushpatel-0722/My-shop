// ignore_for_file: avoid_print
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:myshop/core/config/environment.dart';
import 'package:myshop/core/services/product_image_migration_service.dart';

/// Command-line tool to run product image migration for UAT or PROD.
///
/// Usage:
///   dart run tool/migrate_product_images.dart --flavor=uat --dry-run
///   dart run tool/migrate_product_images.dart --flavor=uat --execute
///   dart run tool/migrate_product_images.dart --flavor=prod --dry-run
///   dart run tool/migrate_product_images.dart --flavor=prod --execute
void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final isProd = args.contains('--flavor=prod');
  final execute = args.contains('--execute');
  final dryRun = !execute || args.contains('--dry-run');

  final targetEnv = isProd ? AppEnvironment.prod : AppEnvironment.uat;
  EnvironmentConfig.init(targetEnv);

  final flavorName = isProd ? 'PRODUCTION' : 'UAT';
  print('==================================================');
  print('Product Images Firebase Migration Tool');
  print('Flavor: $flavorName');
  print('Mode: ${dryRun ? "DRY-RUN (No writes)" : "LIVE EXECUTION (Destructive write to Firebase)"}');
  print('==================================================');

  if (!dryRun) {
    print('WARNING: Live execution will permanently remove legacy image keys');
    print('from product documents in Firebase $flavorName.');
  }

  await Firebase.initializeApp(options: EnvironmentConfig.firebaseOptions);

  final service = ProductImageMigrationService();
  final result = await service.runMigration(
    dryRun: dryRun,
    onProgress: (msg) => print('[Progress] $msg'),
  );

  print('\n${result.toReport()}');
  print('==================================================');
}
