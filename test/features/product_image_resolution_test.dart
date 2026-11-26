import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/models/home_trending_item.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/services/product_image_migration_service.dart';
import 'package:myshop/core/widgets/app_product_image.dart';
import 'package:myshop/features/marketplace/widgets/product_card.dart';

void main() {
  group('Product Image Standardized Model Tests', () {
    test('Product.fromMap reads only images list and trims/deduplicates', () {
      final p = Product.fromMap('p1', {
        'name': 'Apple',
        'images': [
          ' https://example.com/apple.png ',
          'https://example.com/apple.png',
          '',
          '   ',
          'https://example.com/apple2.png',
        ],
      });
      expect(p.images, [
        'https://example.com/apple.png',
        'https://example.com/apple2.png',
      ]);
    });

    test('Product.fromMap handles missing or null images safely', () {
      final p1 = Product.fromMap('p1', {'name': 'Orange'});
      expect(p1.images, isEmpty);

      final p2 = Product.fromMap('p2', {'name': 'Orange', 'images': null});
      expect(p2.images, isEmpty);

      final p3 = Product.fromMap('p3', {
        'name': 'Orange',
        'images': [null, ''],
      });
      expect(p3.images, isEmpty);
    });

    test('Product.fromMap does not read legacy image keys (imageUrl, photoUrl, etc.)', () {
      final p = Product.fromMap('p_legacy', {
        'name': 'Legacy Orange',
        'imageUrl': 'https://example.com/orange.png',
        'imageUrls': ['https://example.com/orange2.png'],
        'image': 'https://example.com/orange3.png',
        'productImage': 'https://example.com/orange4.png',
        'photoUrl': 'https://example.com/orange5.png',
        'thumbnailUrl': 'https://example.com/orange6.png',
        'picture': 'https://example.com/orange7.png',
      });
      // Model only reads 'images'
      expect(p.images, isEmpty);
    });

    test('Product.toMap includes ONLY images and excludes all legacy keys', () {
      const p = Product(
        id: 'p1',
        companyId: 'c1',
        name: 'Grape',
        images: ['https://example.com/grape.png'],
      );
      final map = p.toMap();
      expect(map['images'], ['https://example.com/grape.png']);

      // Strict requirement: No legacy image keys
      for (final key in kLegacyProductImageKeys) {
        expect(
          map.containsKey(key),
          isFalse,
          reason: 'toMap() must not contain legacy key $key',
        );
      }
    });

    test('Product.toMap handles empty images list as []', () {
      const p = Product(
        id: 'p_empty',
        companyId: 'c1',
        name: 'No Image Product',
        images: [],
      );
      final map = p.toMap();
      expect(map['images'], isEmpty);
      expect(map['images'], isA<List>());
      for (final key in kLegacyProductImageKeys) {
        expect(map.containsKey(key), isFalse);
      }
    });

    test(
      'Creating a product with multiple images preserves list and order',
      () {
        const p = Product(
          id: 'p_multi',
          companyId: 'c1',
          name: 'Multi Image Product',
          images: [
            'https://example.com/img1.jpg',
            'https://example.com/img2.jpg',
            'https://example.com/img3.jpg',
          ],
        );
        final map = p.toMap();
        expect(map['images'], [
          'https://example.com/img1.jpg',
          'https://example.com/img2.jpg',
          'https://example.com/img3.jpg',
        ]);
        expect(p.images.first, 'https://example.com/img1.jpg');
      },
    );

    test('Editing a product: removing or reordering images preserves list', () {
      const original = Product(
        id: 'p_edit',
        companyId: 'c1',
        name: 'Editable Product',
        images: [
          'https://example.com/img1.jpg',
          'https://example.com/img2.jpg',
          'https://example.com/img3.jpg',
        ],
      );

      // Remove index 1
      final afterRemove = List<String>.from(original.images)..removeAt(1);
      final updatedRemove = original.copyWith(images: afterRemove);
      expect(updatedRemove.images, [
        'https://example.com/img1.jpg',
        'https://example.com/img3.jpg',
      ]);
      expect(updatedRemove.toMap()['images'], [
        'https://example.com/img1.jpg',
        'https://example.com/img3.jpg',
      ]);

      // Reorder (promote index 1 to hero 0)
      final reordered = [updatedRemove.images[1], updatedRemove.images[0]];
      final updatedReorder = updatedRemove.copyWith(images: reordered);
      expect(updatedReorder.images.first, 'https://example.com/img3.jpg');
    });
  });

  group('Product Image Migration Logic Tests (planProductImageMigration)', () {
    test('Migrates a product that only has imageUrl into canonical images list and marks imageUrl for deletion', () {
      final plan = planProductImageMigration({
        'companyId': 'c1',
        'name': 'Old Legacy 1',
        'imageUrl': 'https://example.com/legacy_single.jpg',
      });
      expect(plan.finalImages, ['https://example.com/legacy_single.jpg']);
      expect(plan.legacyKeysToRemove, contains('imageUrl'));
      expect(plan.changed, isTrue);
    });

    test('Migrates a product that only has imageUrls list', () {
      final plan = planProductImageMigration({
        'companyId': 'c1',
        'name': 'Old Legacy 2',
        'imageUrls': [
          'https://example.com/legacy_a.jpg',
          'https://example.com/legacy_b.jpg',
        ],
      });
      expect(plan.finalImages, [
        'https://example.com/legacy_a.jpg',
        'https://example.com/legacy_b.jpg',
      ]);
      expect(plan.legacyKeysToRemove, contains('imageUrls'));
      expect(plan.changed, isTrue);
    });

    test('Merges multiple legacy fields with imageUrl prioritized first without duplicates', () {
      final plan = planProductImageMigration({
        'companyId': 'c1',
        'name': 'Multi Legacy',
        'imageUrl': 'https://example.com/primary.jpg',
        'imageUrls': [
          'https://example.com/primary.jpg',
          'https://example.com/secondary.jpg',
        ],
        'photoUrl': 'https://example.com/tertiary.jpg',
        'thumbnailUrl': 'https://example.com/primary.jpg',
      });
      expect(plan.finalImages, [
        'https://example.com/primary.jpg',
        'https://example.com/secondary.jpg',
        'https://example.com/tertiary.jpg',
      ]);
      expect(
        plan.legacyKeysToRemove,
        containsAll(['imageUrl', 'imageUrls', 'photoUrl', 'thumbnailUrl']),
      );
      expect(plan.changed, isTrue);
    });

    test(
      'Preserves existing valid images list and only cleans legacy keys',
      () {
        final plan = planProductImageMigration({
          'companyId': 'c1',
          'name': 'Hybrid Product',
          'images': [
            'https://example.com/valid1.jpg',
            'https://example.com/valid2.jpg',
          ],
          'imageUrl': 'https://example.com/old_deprecated.jpg',
        });
        expect(plan.finalImages, [
          'https://example.com/valid1.jpg',
          'https://example.com/valid2.jpg',
        ]);
        expect(plan.legacyKeysToRemove, ['imageUrl']);
        expect(plan.changed, isTrue);
      },
    );

    test('Idempotent on already-migrated clean document', () {
      final plan = planProductImageMigration({
        'companyId': 'c1',
        'name': 'Clean Product',
        'images': [
          'https://example.com/valid1.jpg',
          'https://example.com/valid2.jpg',
        ],
      });
      expect(plan.finalImages, [
        'https://example.com/valid1.jpg',
        'https://example.com/valid2.jpg',
      ]);
      expect(plan.legacyKeysToRemove, isEmpty);
      expect(plan.changed, isFalse);
      expect(plan.status, 'already_migrated');
    });

    test('Handles missing, null, or empty legacy image fields gracefully', () {
      final plan = planProductImageMigration({
        'companyId': 'c1',
        'name': 'Null Images Product',
        'images': null,
        'imageUrl': null,
        'imageUrls': null,
      });
      expect(plan.finalImages, isEmpty);
      // null keys present in map are marked for cleanup
      expect(plan.legacyKeysToRemove, containsAll(['imageUrl', 'imageUrls']));
      expect(plan.changed, isTrue);
    });
  });

  group('HomeTrendingItem Image and Price Persistence Tests', () {
    test('HomeTrendingItem serializes and deserializes imageUrl and price', () {
      const item = HomeTrendingItem(
        id: 'c1_p1',
        shopId: 'c1',
        itemType: 'product',
        productId: 'p1',
        productName: 'Organic Honey',
        imageUrl: 'https://example.com/honey.png',
        price: 299.0,
      );

      final map = item.toMap();
      expect(map['imageUrl'], 'https://example.com/honey.png');
      expect(map['price'], 299.0);

      final restored = HomeTrendingItem.fromMap(map, id: 'c1_p1');
      expect(restored.imageUrl, 'https://example.com/honey.png');
      expect(restored.price, 299.0);
      expect(restored.productName, 'Organic Honey');
    });

    test('HomeTrendingItem.fromMap accepts image and amount fallbacks', () {
      final restored = HomeTrendingItem.fromMap({
        'shopId': 'c1',
        'itemType': 'product',
        'productId': 'p1',
        'image': 'https://example.com/legacy_honey.png',
        'amount': 250,
      }, id: 'c1_p1');

      expect(restored.imageUrl, 'https://example.com/legacy_honey.png');
      expect(restored.price, 250.0);
    });
  });

  group('AppProductImage Widget Tests', () {
    testWidgets('Renders fallback when url is null or empty', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppProductImage(url: '', fallback: Text('Fallback Active')),
          ),
        ),
      );

      expect(find.text('Fallback Active'), findsOneWidget);
    });

    testWidgets(
      'AppProductImage.product renders product.images.first when available',
      (tester) async {
        const prod = Product(
          id: 'p1',
          companyId: 'c1',
          name: 'Apple',
          images: ['https://images.unsplash.com/apple.jpg'],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AppProductImage.product(product: prod)),
          ),
        );

        final widget = tester.widget<AppProductImage>(
          find.byType(AppProductImage),
        );
        expect(widget.url, 'https://images.unsplash.com/apple.jpg');
        expect(widget.urls, ['https://images.unsplash.com/apple.jpg']);
      },
    );

    testWidgets(
      'AppProductImage.product renders fallback when images is empty',
      (tester) async {
        const prod = Product(
          id: 'p1',
          companyId: 'c1',
          name: 'Apple',
          images: [],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppProductImage.product(
                product: prod,
                fallback: const Text('Product Placeholder'),
              ),
            ),
          ),
        );

        expect(find.text('Product Placeholder'), findsOneWidget);
      },
    );
  });

  group('ProductCard Image Integration Tests', () {
    testWidgets(
      'ProductCard displays AppProductImage with product.images.first',
      (tester) async {
        const prod = Product(
          id: 'p_test',
          companyId: 'c1',
          name: 'Fresh Tomatoes',
          amount: 45,
          images: ['https://images.unsplash.com/tomatoes.jpg'],
        );

        await tester.pumpWidget(
          const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 200,
                  height: 280,
                  child: ProductCard(product: prod),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(AppProductImage), findsOneWidget);
        final appImage = tester.widget<AppProductImage>(
          find.byType(AppProductImage),
        );
        expect(appImage.url, 'https://images.unsplash.com/tomatoes.jpg');
      },
    );

    testWidgets('ProductCard handles product without images gracefully', (
      tester,
    ) async {
      const prod = Product(
        id: 'p_no_image',
        companyId: 'c1',
        name: 'No Image Tomatoes',
        amount: 45,
        images: [],
      );

      await tester.pumpWidget(
        const MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 280,
                child: ProductCard(product: prod),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(AppProductImage), findsOneWidget);
      final appImage = tester.widget<AppProductImage>(
        find.byType(AppProductImage),
      );
      expect(appImage.url, isNull);
      expect(appImage.urls, isEmpty);
    });
  });
}
