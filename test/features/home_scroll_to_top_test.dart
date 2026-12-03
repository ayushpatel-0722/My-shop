import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/features/marketplace/home/home_screen.dart';

import '../helpers/test_harness.dart';

/// Tapping the Home tab while Home is already shown slides the page back to
/// the top; nothing is reloaded, and nothing else about navigation changes.
void main() {
  late MockAppRepository repo;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
    for (var i = 0; i < 40; i++) {
      await repo.saveProduct(
        Product(
          id: 'bulk_$i',
          companyId: 'c_organic',
          categoryId: 'cat_x',
          name: 'Bulk Item $i',
          amount: 100 + i.toDouble(),
          stockQty: 10,
        ),
      );
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(560, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      buildTestApp(
        const HomeScreen(),
        user: TestHarness.shopper,
        size: const Size(560, 1000),
      ),
    );
    await settle(tester);
  }

  ScrollController controller(WidgetTester tester) => tester
      .widget<CustomScrollView>(find.byType(CustomScrollView))
      .controller!;

  Future<void> scrollDown(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  final homeTab = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text('Home'),
  );

  testWidgets('scrolled down: tapping Home again slides back to the top', (
    tester,
  ) async {
    await openHome(tester);
    await scrollDown(tester);
    expect(controller(tester).offset, greaterThan(100));

    await tester.tap(homeTab);
    await tester.pump(); // starts the animation
    await tester.pump(const Duration(milliseconds: 150));
    final mid = controller(tester).offset;
    expect(mid, greaterThan(0), reason: 'animated, not a jump');

    await tester.pump(const Duration(seconds: 1));
    expect(controller(tester).offset, 0);
  });

  testWidgets('already at the top: tapping Home does nothing', (tester) async {
    await openHome(tester);
    expect(controller(tester).offset, 0);
    await tester.tap(homeTab);
    await tester.pump(const Duration(milliseconds: 100));
    // (The page always animates something - the carousel; the point is that
    // no scroll was started.)
    expect(controller(tester).position.isScrollingNotifier.value, isFalse);
    expect(controller(tester).offset, 0);
  });

  testWidgets('the scroll position is kept when nothing taps Home again', (
    tester,
  ) async {
    await openHome(tester);
    await scrollDown(tester);
    final before = controller(tester).offset;
    // A rebuild, or a tap on the page: the position stays.
    await tester.pump(const Duration(seconds: 1));
    expect(controller(tester).offset, before);
  });
}
