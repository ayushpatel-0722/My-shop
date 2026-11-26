import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/config/environment.dart';
import 'package:myshop/core/models/banner.dart';
import 'package:myshop/core/models/category.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/services/image_picker_service.dart';
import 'package:myshop/core/services/supabase_storage_service.dart';
import 'package:myshop/core/widgets/product_image_manager.dart';

void main() {
  group('Supabase Storage & Environment Configuration Tests', () {
    test('EnvironmentConfig resolves correct buckets based on environment', () {
      // By default test runs in UAT flavor unless overridden
      expect(
        EnvironmentConfig.productBucket,
        anyOf(equals('uat_products'), equals('prod_products')),
      );
      expect(
        EnvironmentConfig.categoryBucket,
        anyOf(equals('uat_categories'), equals('prod_categories')),
      );
      expect(
        EnvironmentConfig.bannerBucket,
        anyOf(equals('uat_banners'), equals('prod_banners')),
      );
      expect(
        EnvironmentConfig.shopBucket,
        anyOf(equals('uat_shop'), equals('prod_shop')),
      );

      expect(EnvironmentConfig.productMaxImageSize, equals(3 * 1024 * 1024));
      expect(EnvironmentConfig.categoryMaxImageSize, equals(3 * 1024 * 1024));
      expect(EnvironmentConfig.bannerMaxImageSize, equals(5 * 1024 * 1024));
      expect(EnvironmentConfig.shopMaxImageSize, equals(5 * 1024 * 1024));

      expect(
        EnvironmentConfig.allowedExtensions,
        containsAll(['jpg', 'jpeg', 'png', 'webp']),
      );
      expect(
        EnvironmentConfig.allowedMimeTypes,
        containsAll(['image/jpeg', 'image/png', 'image/webp']),
      );
    });

    test('EnvironmentConfig bucket getters work consistently', () {
      expect(
        EnvironmentConfig.getProductBucket(),
        equals(EnvironmentConfig.productBucket),
      );
      expect(
        EnvironmentConfig.getCategoryBucket(),
        equals(EnvironmentConfig.categoryBucket),
      );
      expect(
        EnvironmentConfig.getBannerBucket(),
        equals(EnvironmentConfig.bannerBucket),
      );
      expect(
        EnvironmentConfig.getShopBucket(),
        equals(EnvironmentConfig.shopBucket),
      );
      expect(EnvironmentConfig.getSupabaseUrl(), isNotEmpty);
      expect(EnvironmentConfig.getSupabaseKey(), isNotEmpty);
    });

    test(
      'EnvironmentConfig.getBucket maps all StorageTypes for UAT and Prod',
      () {
        // UAT
        expect(
          EnvironmentConfig.getBucket(StorageType.product, AppEnvironment.uat),
          equals('uat_products'),
        );
        expect(
          EnvironmentConfig.getBucket(StorageType.category, AppEnvironment.uat),
          equals('uat_categories'),
        );
        expect(
          EnvironmentConfig.getBucket(StorageType.banner, AppEnvironment.uat),
          equals('uat_banners'),
        );
        expect(
          EnvironmentConfig.getBucket(StorageType.shopLogo, AppEnvironment.uat),
          equals('uat_shop'),
        );
        expect(
          EnvironmentConfig.getBucket(
            StorageType.shopBanner,
            AppEnvironment.uat,
          ),
          equals('uat_shop'),
        );
        expect(
          EnvironmentConfig.getBucket(
            StorageType.shopFront,
            AppEnvironment.uat,
          ),
          equals('uat_shop'),
        );

        // Prod
        expect(
          EnvironmentConfig.getBucket(StorageType.product, AppEnvironment.prod),
          equals('prod_products'),
        );
        expect(
          EnvironmentConfig.getBucket(
            StorageType.category,
            AppEnvironment.prod,
          ),
          equals('prod_categories'),
        );
        expect(
          EnvironmentConfig.getBucket(StorageType.banner, AppEnvironment.prod),
          equals('prod_banners'),
        );
        expect(
          EnvironmentConfig.getBucket(
            StorageType.shopLogo,
            AppEnvironment.prod,
          ),
          equals('prod_shop'),
        );
        expect(
          EnvironmentConfig.getBucket(
            StorageType.shopBanner,
            AppEnvironment.prod,
          ),
          equals('prod_shop'),
        );
        expect(
          EnvironmentConfig.getBucket(
            StorageType.shopFront,
            AppEnvironment.prod,
          ),
          equals('prod_shop'),
        );
      },
    );
  });

  group('ImagePickerService and AppPickedImage Model Tests', () {
    test('MIME type resolution matches expected specifications', () {
      expect(
        ImagePickerService.resolveMimeType('photo.jpg'),
        equals('image/jpeg'),
      );
      expect(
        ImagePickerService.resolveMimeType('photo.jpeg'),
        equals('image/jpeg'),
      );
      expect(
        ImagePickerService.resolveMimeType('graphic.png'),
        equals('image/png'),
      );
      expect(
        ImagePickerService.resolveMimeType('banner.webp'),
        equals('image/webp'),
      );
      expect(
        ImagePickerService.resolveMimeType('unknown.xyz'),
        equals('image/jpeg'),
      );
    });

    test('AppPickedImage correctly calculates formatted size', () {
      final imgBytes = Uint8List(1024 * 500); // 500 KB
      final picked = AppPickedImage(
        name: 'sample_spice.jpg',
        bytes: imgBytes,
        sizeInBytes: imgBytes.length,
        mimeType: 'image/jpeg',
        extension: 'jpg',
      );

      expect(picked.formattedSize, contains('KB'));
      expect(picked.extension, equals('jpg'));
      expect(picked.mimeType, equals('image/jpeg'));
    });
  });

  group('SupabaseStorageService Logic & URL Safety Tests', () {
    final storage = SupabaseStorageService.instance;

    test('isSupabaseStorageUrl detects supabase URLs and rejects foreign URLs', () {
      const supabaseUrl =
          'https://ulroxhcngufjxcjasqhd.supabase.co/storage/v1/object/public/uat_products/products/p1/img.jpg';
      const unsplashUrl =
          'https://images.unsplash.com/photo-123456?auto=format';
      const customCdnUrl = 'https://cdn.example.com/assets/spice.png';

      expect(storage.isSupabaseStorageUrl(supabaseUrl), isTrue);
      expect(storage.isSupabaseStorageUrl(unsplashUrl), isFalse);
      expect(storage.isSupabaseStorageUrl(customCdnUrl), isFalse);
      expect(storage.isSupabaseStorageUrl(''), isFalse);
    });

    test('extractPathFromUrl extracts relative object path', () {
      const validUrl =
          'https://ulroxhcngufjxcjasqhd.supabase.co/storage/v1/object/public/uat_products/products/123/banner_01.jpg';
      final path = storage.extractPathFromUrl(validUrl, bucket: 'uat_products');

      expect(path, equals('products/123/banner_01.jpg'));
    });

    test('extractPathFromUrl returns null for non-supabase URLs', () {
      const foreignUrl = 'https://images.unsplash.com/photo-sample.jpg';
      final path = storage.extractPathFromUrl(
        foreignUrl,
        bucket: 'uat_products',
      );

      expect(path, isNull);
    });

    test('uploadPickedImage falls back gracefully when client is not initialized in test', () async {
      final imgBytes = Uint8List.fromList([1, 2, 3, 4]);
      final picked = AppPickedImage(
        name: 'test.png',
        bytes: imgBytes,
        sizeInBytes: imgBytes.length,
        mimeType: 'image/png',
        extension: 'png',
      );

      final url = await storage.uploadPickedImage(
        image: picked,
        bucket: EnvironmentConfig.productBucket,
        folder: 'products/test_1',
      );

      expect(url, contains('supabase.co'));
      expect(url, contains(EnvironmentConfig.productBucket));
      expect(url, contains('products/test_1'));
      expect(url, endsWith('.png'));
    });

    test('uploadCompanyImage generates correct folder hierarchy for logo, banner, and front', () async {
      final img = AppPickedImage(
        name: 'logo.png',
        bytes: Uint8List.fromList([1, 2, 3]),
        sizeInBytes: 3,
        mimeType: 'image/png',
        extension: 'png',
      );

      final logoUrl = await storage.uploadCompanyImage(
        companyId: 'woodnest',
        type: StorageType.shopLogo,
        image: img,
      );
      expect(logoUrl, contains('/storage/v1/object/public/'));
      expect(logoUrl, contains('companies/woodnest/logo/'));

      final bannerUrl = await storage.uploadCompanyImage(
        companyId: 'woodnest',
        type: StorageType.shopBanner,
        image: img,
      );
      expect(bannerUrl, contains('companies/woodnest/banner/'));

      final frontUrl = await storage.uploadCompanyImage(
        companyId: 'woodnest',
        type: StorageType.shopFront,
        image: img,
      );
      expect(frontUrl, contains('companies/woodnest/front/'));
    });

    test(
      'deleteMultipleImages safely skips non-Supabase URLs without throwing',
      () async {
        final mixedUrls = [
          'https://images.unsplash.com/photo-test',
          'https://example.com/image.png',
          'https://ulroxhcngufjxcjasqhd.supabase.co/storage/v1/object/public/uat_products/products/test/img.jpg',
        ];

        // Should not throw any exception when given foreign or simulated URLs
        await expectLater(
          storage.deleteMultipleImages(
            bucket: 'uat_products',
            pathsOrUrls: mixedUrls,
          ),
          completes,
        );
      },
    );
  });

  group('Product Model Image Standardization Tests', () {
    test('Product.fromMap reads canonical images list', () {
      final prod = Product.fromMap('prod-1', {
        'companyId': 'comp-1',
        'name': 'Turmeric Powder',
        'images': ['https://images.unsplash.com/turmeric.jpg'],
      });

      expect(prod.images, equals(['https://images.unsplash.com/turmeric.jpg']));
      expect(
        prod.images.first,
        equals('https://images.unsplash.com/turmeric.jpg'),
      );
    });

    test(
      'Product handles multi-image array with first item as primary image',
      () {
        const multiProd = Product(
          id: 'multi-1',
          companyId: 'comp-1',
          name: 'Chaat Masala',
          images: [
            'https://supabase.co/img1.jpg',
            'https://supabase.co/img2.jpg',
          ],
        );

        expect(multiProd.images.first, equals('https://supabase.co/img1.jpg'));
        expect(multiProd.images.length, equals(2));
        expect(multiProd.images.first, equals('https://supabase.co/img1.jpg'));
        expect(multiProd.images.last, equals('https://supabase.co/img2.jpg'));
      },
    );

    test('Product.toMap serializes only images and never writes legacy imageUrl key', () {
      const prod = Product(
        id: 'prod-42',
        companyId: 'comp-1',
        name: 'Coriander Seeds',
        images: [
          'https://supabase.co/coriander_hero.jpg',
          'https://supabase.co/coriander_detail.jpg',
        ],
      );

      final map = prod.toMap();
      expect(map.containsKey('imageUrl'), isFalse);
      expect(map.containsKey('imageUrls'), isFalse);
      expect(
        map['images'],
        equals([
          'https://supabase.co/coriander_hero.jpg',
          'https://supabase.co/coriander_detail.jpg',
        ]),
      );
    });
  });

  group('Category and Banner Model Integration Tests', () {
    test('Category iconUrl accepts both emoji and Supabase image URL', () {
      const emojiCategory = Category(
        id: 'cat-1',
        name: 'Spices',
        iconUrl: '🌶️',
      );
      expect(emojiCategory.iconUrl, equals('🌶️'));

      const imageCategory = Category(
        id: 'cat-2',
        name: 'Oils',
        iconUrl: 'https://ulroxhcngufjxcjasqhd.supabase.co/storage/v1/object/public/uat_categories/categories/cat-2/icon.png',
      );
      expect(imageCategory.iconUrl, contains('uat_categories'));
    });

    test('OfferBanner and AdBanner store Supabase image URL', () {
      const banner = OfferBanner(
        id: 'ban-1',
        companyId: 'comp-1',
        image: 'https://ulroxhcngufjxcjasqhd.supabase.co/storage/v1/object/public/uat_banners/banners/global/banner.webp',
        actionType: BannerActionType.externalUrl,
      );
      expect(banner.image, contains('uat_banners'));

      const adBanner = AdBanner(
        id: 'ad-1',
        image: 'https://ulroxhcngufjxcjasqhd.supabase.co/storage/v1/object/public/prod_banners/banners/global/ad.webp',
        actionType: BannerActionType.product,
      );
      expect(adBanner.image, contains('prod_banners'));
    });
  });

  group('ProductImageManager Widget Tests', () {
    testWidgets(
      'renders initial URLs, hero badge, and allows promotion to hero',
      (tester) async {
        final initial = [
          'https://example.com/img1.jpg',
          'https://example.com/img2.jpg',
        ];

        List<ProductMediaItem> currentItems = [];

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProductImageManager(
                  initialUrls: initial,
                  onMediaChanged: (items) {
                    currentItems = items;
                  },
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        // Check thumbnails rendered
        expect(find.byKey(const Key('product-image-thumb-0')), findsOneWidget);
        expect(find.byKey(const Key('product-image-thumb-1')), findsOneWidget);

        // Check Hero / Main badge and Make Hero button
        expect(find.text('Hero / Main'), findsOneWidget);
        expect(find.text('Make Hero'), findsOneWidget);

        // Tap "Make Hero" on second thumbnail
        await tester.tap(find.text('Make Hero'));
        await tester.pumpAndSettle();

        // State updated: order is swapped
        expect(currentItems.length, equals(2));
        expect(currentItems.first.url, equals('https://example.com/img2.jpg'));
        expect(currentItems.last.url, equals('https://example.com/img1.jpg'));
      },
    );

    testWidgets('allows manual URL entry and updates items list', (
      tester,
    ) async {
      List<ProductMediaItem> currentItems = [];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProductImageManager(
                initialUrls: const [],
                onMediaChanged: (items) {
                  currentItems = items;
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap "Enter URL" button
      await tester.tap(find.byKey(const Key('btn-toggle-url')));
      await tester.pumpAndSettle();

      // Enter manual URL
      await tester.enterText(
        find.byType(TextFormField),
        'https://images.unsplash.com/photo-spice.jpg',
      );
      await tester.pumpAndSettle();

      // Tap "Add" button
      await tester.tap(find.byKey(const Key('btn-add-manual-url')));
      await tester.pumpAndSettle();

      expect(currentItems.length, equals(1));
      expect(
        currentItems.first.url,
        equals('https://images.unsplash.com/photo-spice.jpg'),
      );
    });
  });
}
