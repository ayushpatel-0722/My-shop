import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/services/image_picker_service.dart';
import 'package:myshop/core/widgets/app_product_image.dart';
import 'package:myshop/core/widgets/product_image_manager.dart';

void main() {
  group('Product.fromMap image parsing', () {
    test('parses images list and falls back to legacy imageUrl / image', () {
      final p1 = Product.fromMap('p1', {
        'companyId': 'c1',
        'categoryId': 'cat1',
        'name': 'Mouse',
        'images': [' https://example.com/a.jpg ', null, '', 'null'],
      });
      expect(p1.images, ['https://example.com/a.jpg']);

      final p2 = Product.fromMap('p2', {
        'companyId': 'c1',
        'categoryId': 'cat1',
        'name': 'Camera',
        'images': const [],
        'imageUrl': 'https://example.com/cam.png',
      });
      expect(p2.images, ['https://example.com/cam.png']);
    });
  });

  group('ImagePickerService.validateImage', () {
    test('accepts extensionless filenames when valid mimeType is provided', () {
      expect(
        ImagePickerService.validateImage(
          fileName: 'blob_upload',
          sizeInBytes: 1024,
          maxSizeBytes: 3 * 1024 * 1024,
          mimeType: 'image/png',
        ),
        isNull,
      );
    });

    test('rejects empty files and oversized files with clear messages', () {
      expect(
        ImagePickerService.validateImage(
          fileName: 'empty.jpg',
          sizeInBytes: 0,
          maxSizeBytes: 3 * 1024 * 1024,
        ),
        contains('empty'),
      );
      expect(
        ImagePickerService.validateImage(
          fileName: 'big.jpg',
          sizeInBytes: 4 * 1024 * 1024,
          maxSizeBytes: 3 * 1024 * 1024,
        ),
        contains('exceeds'),
      );
    });
  });

  group('ProductImageManager & AppProductImage', () {
    testWidgets(
      'ProductImageManager syncs when initialUrls arrive asynchronously',
      (tester) async {
        var urls = const <String>[];
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => Column(
                  children: [
                    TextButton(
                      onPressed: () => setState(
                        () => urls = const ['https://example.com/1.jpg'],
                      ),
                      child: const Text('Load'),
                    ),
                    ProductImageManager(
                      initialUrls: urls,
                      onMediaChanged: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Load'));
        await tester.pump();
        expect(find.byType(AppProductImage), findsOneWidget);
      },
    );

    testWidgets(
      'AppProductImage renders placeholder when images list is empty',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AppProductImage(url: null, urls: [], width: 80, height: 80),
            ),
          ),
        );
        expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
      },
    );
  });
}
