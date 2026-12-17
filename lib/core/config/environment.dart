import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:myshop/core/constants/app_constants.dart';

import '../../firebase_options_prod.dart';
import '../../firebase_options_uat.dart';

/// The two environments the app can run under.
enum AppEnvironment { uat, prod }

/// Centralised, runtime-immutable environment configuration.
///
/// Call [EnvironmentConfig.init] **once** in the flavour-specific entry point
/// (`main_uat.dart` / `main_prod.dart`) before `runApp`.
class EnvironmentConfig {
  EnvironmentConfig._();

  /// Defaults to [AppEnvironment.uat] so that running `lib/main.dart` directly
  /// (without a flavour entry-point) falls back to the safer UAT environment.
  static AppEnvironment _current = AppEnvironment.uat;

  /// The active environment.
  static AppEnvironment get current => _current;

  /// Set the active environment. Must be called before [Firebase.initializeApp].
  static void init(AppEnvironment env) => _current = env;

  // ── Convenience getters ──────────────────────────────────────────────

  static bool get isUat => _current == AppEnvironment.uat;
  static bool get isProd => _current == AppEnvironment.prod;

  /// Human-readable label shown in the UI / app title.
  static String get appName => isUat
      ? '${AppConstants.appName} ${AppConstants.uatSuffix}'
      : AppConstants.appName;

  /// Returns the correct [FirebaseOptions] for the active environment.
  static FirebaseOptions get firebaseOptions {
    switch (_current) {
      case AppEnvironment.uat:
        return UatFirebaseOptions.currentPlatform;
      case AppEnvironment.prod:
        return ProdFirebaseOptions.currentPlatform;
    }
  }

  /// Canonical public domain for shareable deep links and QR codes.
  static String get publicDomain {
    switch (_current) {
      case AppEnvironment.uat:
        return 'https://myshop-8bd4d.web.app';
      case AppEnvironment.prod:
        return 'https://mega-basket-hub.web.app';
    }
  }

  /// Support contact email configured per environment via `--dart-define`.
  /// Falls back to environment-specific non-personal defaults.
  static String get supportEmail {
    const globalEmail = String.fromEnvironment('SUPPORT_EMAIL');
    if (globalEmail.isNotEmpty) return globalEmail;

    switch (_current) {
      case AppEnvironment.uat:
        return const String.fromEnvironment(
          'SUPPORT_EMAIL_UAT',
          defaultValue: 'support-uat@myshop-8bd4d.web.app',
        );
      case AppEnvironment.prod:
        return const String.fromEnvironment(
          'SUPPORT_EMAIL_PROD',
          defaultValue: 'support@mega-basket-hub.web.app',
        );
    }
  }

  // ── Google Sign-In Configuration ─────────────────────────────────────

  /// OAuth 2.0 Web Client ID required by `google_sign_in` v7+ on Android
  /// (`serverClientId`) when retrieving an ID token for Firebase Auth.
  static String? get googleServerClientId {
    const globalId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
    if (globalId.isNotEmpty) return globalId;

    switch (_current) {
      case AppEnvironment.uat:
        const uatId = String.fromEnvironment(
          'GOOGLE_SERVER_CLIENT_ID_UAT',
          defaultValue: '563228964842-u9k3psjdqmptp4r77c25suf1c0ggsj97.apps.googleusercontent.com',
        );
        return uatId.isEmpty ? null : uatId;
      case AppEnvironment.prod:
        const prodId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID_PROD');
        return prodId.isEmpty ? null : prodId;
    }
  }

  // ── Supabase Configuration ──────────────────────────────────────────

  /// Supabase project URL for the active environment.
  /// Overridable at compile-time with:
  /// `--dart-define=SUPABASE_URL_UAT=...` or `--dart-define=SUPABASE_URL_PROD=...`
  /// or simply `--dart-define=SUPABASE_URL=...`.
  static String get supabaseUrl {
    const defaultUrl = 'https://ulroxhcngufjxcjasqhd.supabase.co';
    const globalUrl = String.fromEnvironment('SUPABASE_URL');
    if (globalUrl.isNotEmpty) return globalUrl;

    switch (_current) {
      case AppEnvironment.uat:
        return const String.fromEnvironment(
          'SUPABASE_URL_UAT',
          defaultValue: defaultUrl,
        );
      case AppEnvironment.prod:
        // Never fall back to UAT URL in Production.
        return const String.fromEnvironment('SUPABASE_URL_PROD');
    }
  }

  /// Supabase anon / publishable key for the active environment.
  /// Overridable at compile-time with:
  /// `--dart-define=SUPABASE_ANON_KEY_UAT=...` or `--dart-define=SUPABASE_ANON_KEY_PROD=...`
  /// or `--dart-define=SUPABASE_ANON_KEY=...`.
  ///
  /// Can also be pasted directly as the defaultValue below from your Supabase Dashboard:
  /// Project Settings > API > Project API Keys > `anon` `public` (JWT starting with eyJ...).
  static String get supabaseAnonKey {
    const globalKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    if (globalKey.isNotEmpty) return globalKey;

    switch (_current) {
      case AppEnvironment.uat:
        return const String.fromEnvironment(
          'SUPABASE_ANON_KEY_UAT',
          defaultValue: 'sb_publishable_HFhZOKjVi03mMMNtNhbozA_KNo2xhPy',
        );
      case AppEnvironment.prod:
        // Never fall back to UAT key in Production.
        return const String.fromEnvironment('SUPABASE_ANON_KEY_PROD');
    }
  }

  /// Validates that Production builds never silently connect to UAT services.
  /// Throws [StateError] if Production Supabase configuration is missing or points to UAT.
  static void validateProductionConfig() {
    if (!isProd) return;
    final url = supabaseUrl;
    final key = supabaseAnonKey;
    if (url.isEmpty || key.isEmpty) {
      throw StateError(
        'Production build is missing SUPABASE_URL_PROD or SUPABASE_ANON_KEY_PROD. '
        'Pass them via --dart-define.',
      );
    }
    if (url.contains('ulroxhcngufjxcjasqhd')) {
      throw StateError(
        'Production build cannot use the UAT Supabase URL.',
      );
    }
  }

  /// Whether a real Supabase Anon/Publishable Key has been provided (not the default placeholder).
  static bool get isSupabaseConfigured {
    final key = supabaseAnonKey;
    return key.isNotEmpty &&
        key != 'sb_publishable_anon_key_uat' &&
        key != 'sb_publishable_anon_key_prod';
  }

  // ── Storage Buckets ─────────────────────────────────────────────────

  /// Supabase Storage bucket for product images.
  /// UAT: `uat_products` | Prod: `prod_products`
  static String get productBucket => isUat ? 'uat_products' : 'prod_products';

  /// Supabase Storage bucket for category icons/images.
  /// UAT: `uat_categories` | Prod: `prod_categories`
  static String get categoryBucket =>
      isUat ? 'uat_categories' : 'prod_categories';

  /// Supabase Storage bucket for promotional/offer banners.
  /// UAT: `uat_banners` | Prod: `prod_banners`
  static String get bannerBucket => isUat ? 'uat_banners' : 'prod_banners';

  /// Supabase Storage bucket for shop/company images (logo, banner, storefront).
  /// UAT: `uat_shop` | Prod: `prod_shop`
  static String get shopBucket => isUat ? 'uat_shop' : 'prod_shop';

  // ── Storage Constraints ─────────────────────────────────────────────

  /// Product image size limit: 3 MB
  static const int productMaxImageSize = 3 * 1024 * 1024;

  /// Category image size limit: 3 MB
  static const int categoryMaxImageSize = 3 * 1024 * 1024;

  /// Banner image size limit: 5 MB
  static const int bannerMaxImageSize = 5 * 1024 * 1024;

  /// Shop / Company image size limit: 5 MB
  static const int shopMaxImageSize = 5 * 1024 * 1024;

  /// Allowed MIME types across all buckets.
  static const List<String> allowedMimeTypes = [
    'image/jpeg',
    'image/png',
    'image/webp',
  ];

  /// Allowed file extensions.
  static const List<String> allowedExtensions = ['jpg', 'jpeg', 'png', 'webp'];

  /// Centralized bucket resolution by [StorageType] and optional [AppEnvironment].
  static String getBucket(StorageType type, [AppEnvironment? environment]) {
    final env = environment ?? _current;
    final isUatTarget = env == AppEnvironment.uat;
    switch (type) {
      case StorageType.product:
        return isUatTarget ? 'uat_products' : 'prod_products';
      case StorageType.category:
        return isUatTarget ? 'uat_categories' : 'prod_categories';
      case StorageType.banner:
        return isUatTarget ? 'uat_banners' : 'prod_banners';
      case StorageType.shopLogo:
      case StorageType.shopBanner:
      case StorageType.shopFront:
        return isUatTarget ? 'uat_shop' : 'prod_shop';
    }
  }

  /// Getters matching architecture specification
  static String getSupabaseUrl() => supabaseUrl;
  static String getSupabaseKey() => supabaseAnonKey;
  static String getProductBucket() => productBucket;
  static String getCategoryBucket() => categoryBucket;
  static String getBannerBucket() => bannerBucket;
  static String getShopBucket() => shopBucket;
}

/// Logical types of media files managed through Supabase Storage.
enum StorageType { product, category, banner, shopLogo, shopBanner, shopFront }
