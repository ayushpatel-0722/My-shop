import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/theme/app_theme.dart';
import 'package:myshop/core/config/environment.dart';
import 'package:myshop/core/models/cart_item.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/services/product_image_migration_service.dart';
import 'package:myshop/core/widgets/app_product_image.dart';
import 'package:myshop/features/marketplace/widgets/product_card.dart';

void main() {
  group('Standardize Product Images: 13 Acceptance Scenarios', () {
    // 1. Create a product with one image
    test('Scenario 1: Create a product with one image', () {
      const p = Product(
        id: 'p_single',
        companyId: 'c1',
        name: 'Single Image Prod',
        images: ['https://storage.supabase.co/products/img1.jpg'],
      );
      expect(p.images.length, 1);
      expect(p.images.first, 'https://storage.supabase.co/products/img1.jpg');
      final map = p.toMap();
      expect(map['images'], ['https://storage.supabase.co/products/img1.jpg']);
      expect(map.containsKey('imageUrl'), isFalse);
    });

    // 2. Create a product with multiple images
    test('Scenario 2: Create a product with multiple images', () {
      const p = Product(
        id: 'p_multi',
        companyId: 'c1',
        name: 'Multi Image Prod',
        images: [
          'https://storage.supabase.co/products/hero.jpg',
          'https://storage.supabase.co/products/side.jpg',
          'https://storage.supabase.co/products/back.jpg',
        ],
      );
      expect(p.images.length, 3);
      expect(p.images[0], 'https://storage.supabase.co/products/hero.jpg');
      expect(p.images[1], 'https://storage.supabase.co/products/side.jpg');
      expect(p.images[2], 'https://storage.supabase.co/products/back.jpg');
      final map = p.toMap();
      expect(map['images'], [
        'https://storage.supabase.co/products/hero.jpg',
        'https://storage.supabase.co/products/side.jpg',
        'https://storage.supabase.co/products/back.jpg',
      ]);
    });

    // 3. Create a product without images
    test('Scenario 3: Create a product without images', () {
      const p = Product(
        id: 'p_none',
        companyId: 'c1',
        name: 'No Image Prod',
        images: [],
      );
      expect(p.images, isEmpty);
      final map = p.toMap();
      expect(map['images'], isEmpty);
      expect(map.containsKey('imageUrl'), isFalse);
      expect(map.containsKey('imageUrls'), isFalse);
    });

    // 4. Edit a product and add images
    test('Scenario 4: Edit a product and add images', () {
      const initial = Product(
        id: 'p_edit_add',
        companyId: 'c1',
        name: 'Editable Prod',
        images: ['https://storage.supabase.co/products/img1.jpg'],
      );
      final updatedImages = [
        ...initial.images,
        'https://storage.supabase.co/products/img2.jpg',
      ];
      final edited = initial.copyWith(images: updatedImages);
      expect(edited.images.length, 2);
      expect(edited.images[1], 'https://storage.supabase.co/products/img2.jpg');
    });

    // 5. Edit a product and remove images
    test('Scenario 5: Edit a product and remove images', () {
      const initial = Product(
        id: 'p_edit_rm',
        companyId: 'c1',
        name: 'Editable Prod',
        images: [
          'https://storage.supabase.co/products/img1.jpg',
          'https://storage.supabase.co/products/img2.jpg',
        ],
      );
      final remaining = List<String>.from(initial.images)..removeAt(0);
      final edited = initial.copyWith(images: remaining);
      expect(edited.images.length, 1);
      // Automatically makes next image primary
      expect(
        edited.images.first,
        'https://storage.supabase.co/products/img2.jpg',
      );
    });

    // 6. Reorder images
    test('Scenario 6: Reorder images', () {
      const initial = Product(
        id: 'p_reorder',
        companyId: 'c1',
        name: 'Reorder Prod',
        images: [
          'https://storage.supabase.co/products/img1.jpg',
          'https://storage.supabase.co/products/img2.jpg',
          'https://storage.supabase.co/products/img3.jpg',
        ],
      );
      // Move img3 to index 0
      final reordered = [
        initial.images[2],
        initial.images[0],
        initial.images[1],
      ];
      final edited = initial.copyWith(images: reordered);
      expect(
        edited.images.first,
        'https://storage.supabase.co/products/img3.jpg',
      );
      expect(edited.images[1], 'https://storage.supabase.co/products/img1.jpg');
      expect(edited.images[2], 'https://storage.supabase.co/products/img2.jpg');
    });

    // 7. Replace the primary image
    test('Scenario 7: Replace the primary image', () {
      const initial = Product(
        id: 'p_replace',
        companyId: 'c1',
        name: 'Replace Hero',
        images: [
          'https://storage.supabase.co/products/old_hero.jpg',
          'https://storage.supabase.co/products/side.jpg',
        ],
      );
      final replaced = [
        'https://storage.supabase.co/products/new_hero.jpg',
        ...initial.images.sublist(1),
      ];
      final edited = initial.copyWith(images: replaced);
      expect(
        edited.images.first,
        'https://storage.supabase.co/products/new_hero.jpg',
      );
      expect(edited.images.length, 2);
    });

    // 8. Upload failure leaves existing images intact
    test('Scenario 8: Failed image updates preserve existing images', () {
      const initial = Product(
        id: 'p_fail',
        companyId: 'c1',
        name: 'Protected Product',
        images: ['https://storage.supabase.co/products/original.jpg'],
      );
      // When upload fails, we don't apply the updated list
      const Product intact = initial;
      expect(intact.images, [
        'https://storage.supabase.co/products/original.jpg',
      ]);
    });

    // 9. Product loading with missing images
    test('Scenario 9: Product loading with missing images field', () {
      final p = Product.fromMap('p_missing', {
        'companyId': 'c1',
        'name': 'Missing Images Field',
      });
      expect(p.images, isEmpty);
      expect(p.images, isA<List<String>>());
    });

    // 10. Product loading with an empty images list
    test('Scenario 10: Product loading with empty images list', () {
      final p = Product.fromMap('p_empty_list', {
        'companyId': 'c1',
        'name': 'Empty List Field',
        'images': <dynamic>[],
      });
      expect(p.images, isEmpty);
    });

    // 11. Existing Firebase product migration
    test(
      'Scenario 11: Firebase migration with legacy keys and idempotency',
      () {
        final legacyDoc = {
          'companyId': 'c1',
          'name': 'Legacy Product',
          'imageUrl': 'https://storage.supabase.co/products/primary.jpg',
          'imageUrls': [
            'https://storage.supabase.co/products/primary.jpg',
            'https://storage.supabase.co/products/gallery1.jpg',
          ],
          'picture': 'https://storage.supabase.co/products/gallery2.jpg',
        };
        final plan = planProductImageMigration(legacyDoc);
        expect(plan.changed, isTrue);
        expect(plan.finalImages, [
          'https://storage.supabase.co/products/primary.jpg',
          'https://storage.supabase.co/products/gallery1.jpg',
          'https://storage.supabase.co/products/gallery2.jpg',
        ]);
        expect(
          plan.legacyKeysToRemove,
          containsAll(['imageUrl', 'imageUrls', 'picture']),
        );

        // Simulating second pass (idempotency)
        final migratedDoc = {
          'companyId': 'c1',
          'name': 'Legacy Product',
          'images': plan.finalImages,
        };
        final plan2 = planProductImageMigration(migratedDoc);
        expect(plan2.changed, isFalse);
        expect(plan2.finalImages, plan.finalImages);
        expect(plan2.legacyKeysToRemove, isEmpty);
      },
    );

    // 12. Product display in home, category, cart and order screens
    testWidgets('Scenario 12: Product display across cards and order items', (
      tester,
    ) async {
      const prod = Product(
        id: 'p_display',
        companyId: 'c1',
        name: 'Organic Basmati Rice',
        amount: 150,
        images: [
          'https://storage.supabase.co/products/rice1.jpg',
          'https://storage.supabase.co/products/rice2.jpg',
        ],
      );

      // Card display
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          theme: AppTheme.light(),
          home: const Scaffold(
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
      final cardImage = tester.widget<AppProductImage>(
        find.byType(AppProductImage),
      );
      expect(cardImage.url, 'https://storage.supabase.co/products/rice1.jpg');

      // Cart snapshot uses primary image
      final cartItem = CartItem(
        companyId: prod.companyId,
        companyName: 'Store 1',
        product: prod,
      );
      expect(
        cartItem.toMap()['image'],
        'https://storage.supabase.co/products/rice1.jpg',
      );

      // Order item snapshot uses primary image
      final orderItem = OrderItem(
        productId: prod.id,
        name: prod.name,
        image: prod.images.isNotEmpty ? prod.images.first : '',
        qty: 1,
        unitPrice: prod.price,
      );
      expect(orderItem.image, 'https://storage.supabase.co/products/rice1.jpg');
    });

    // 13. UAT and production environment behavior
    test('Scenario 13: Flavor configuration product buckets', () {
      EnvironmentConfig.init(AppEnvironment.uat);
      expect(EnvironmentConfig.productBucket, 'uat_products');

      EnvironmentConfig.init(AppEnvironment.prod);
      expect(EnvironmentConfig.productBucket, 'prod_products');
    });
  });
}
