import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/cache/app_images.dart';
import 'package:myshop/core/widgets/modern_shimmer.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('shimmer of the same size while loading, then the failure box', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const AppNetworkImage(
          'https://images.example.invalid/banner.jpg',
          width: 300,
          height: 120,
          fit: BoxFit.cover,
          showLoading: true,
        ),
      ),
    );

    // Loading: a shimmer fills the same 300 x 120 box.
    expect(find.byType(ModernShimmer), findsOneWidget);
    expect(tester.getSize(find.byType(AppNetworkImage)), const Size(300, 120));

    // The image cannot be loaded: a "no image" box, same size, no shimmer.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ModernShimmer), findsNothing);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    expect(tester.getSize(find.byType(AppNetworkImage)), const Size(300, 120));
  });

  testWidgets('a custom errorBuilder wins over the default failure box', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        AppNetworkImage(
          'https://images.example.invalid/banner.jpg',
          width: 100,
          height: 50,
          showLoading: true,
          errorBuilder: (_, _, _) => const Text('FALLBACK'),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('FALLBACK'), findsOneWidget);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsNothing);
  });
}
