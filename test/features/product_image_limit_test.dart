import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/widgets/product_image_manager.dart';

import '../helpers/test_harness.dart';

void main() {
  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
  });

  group('ProductImageManager 5-Image Limit & Management', () {
    testWidgets(
      'displays X/5 Images count and disables Add buttons at 5 images',
      (tester) async {
        List<ProductMediaItem> latest = [];

        await pumpTestApp(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: ProductImageManager(
                initialUrls: const [
                  'https://example.com/1.jpg',
                  'https://example.com/2.jpg',
                  'https://example.com/3.jpg',
                  'https://example.com/4.jpg',
                  'https://example.com/5.jpg',
                ],
                onMediaChanged: (items) => latest = items,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Only Gallery & Camera buttons are shown (Enter URL removed)
        expect(find.byKey(const Key('btn-pick-gallery')), findsOneWidget);
        expect(find.byKey(const Key('btn-pick-camera')), findsOneWidget);
        expect(find.byKey(const Key('btn-toggle-url')), findsNothing);
        expect(find.text('Enter URL'), findsNothing);

        expect(find.byKey(const Key('btn-replace-image-0')), findsOneWidget);
        expect(find.byKey(const Key('btn-remove-image-0')), findsOneWidget);
        expect(find.text('5/5 Images'), findsOneWidget);
        expect(
          find.byKey(const Key('product-images-limit-banner')),
          findsOneWidget,
        );
        expect(find.text('Maximum 5 images allowed.'), findsOneWidget);

        // Gallery & Camera buttons are disabled at 5 images
        final galleryBtn = tester.widget<FilledButton>(
          find.byKey(const Key('btn-pick-gallery')),
        );
        final cameraBtn = tester.widget<FilledButton>(
          find.byKey(const Key('btn-pick-camera')),
        );
        expect(galleryBtn.onPressed, isNull);
        expect(cameraBtn.onPressed, isNull);

        // Remove one image -> drops to 4/5 and re-enables buttons
        await tester.tap(find.byKey(const Key('btn-remove-image-4')));
        await tester.pumpAndSettle();

        expect(latest.length, 4);
        expect(find.text('4/5 Images'), findsOneWidget);
        expect(
          find.byKey(const Key('product-images-limit-banner')),
          findsNothing,
        );
        final galleryBtnAfter = tester.widget<FilledButton>(
          find.byKey(const Key('btn-pick-gallery')),
        );
        expect(galleryBtnAfter.onPressed, isNotNull);
      },
    );

    test('repository saveProduct rejects > 5 images', () async {
      final repo = TestHarness.useMockRepository();
      const invalidProduct = Product(
        id: 'p_over_limit',
        companyId: 'c_organic',
        name: 'Too Many Images',
        amount: 100,
        images: [
          'https://example.com/1.jpg',
          'https://example.com/2.jpg',
          'https://example.com/3.jpg',
          'https://example.com/4.jpg',
          'https://example.com/5.jpg',
          'https://example.com/6.jpg',
        ],
      );

      expect(
        () => repo.saveProduct(invalidProduct),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
