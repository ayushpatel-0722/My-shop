import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/widgets/shops_coming_soon_view.dart';
import 'package:myshop/features/marketplace/categories/categories_screen.dart';
import 'package:myshop/features/marketplace/home/home_screen.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
  });

  tearDown(() {
    TestHarness.signOut();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> closeAllShops() async {
    final all = await repo.companies(includeHidden: true).first;
    for (final c in all) {
      await repo.updateCompanyDetails(c.copyWith(status: 'inactive'));
    }
    expect(await repo.companies().first, isEmpty);
  }

  Future<void> pumpHome(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      buildTestApp(const HomeScreen(), user: TestHarness.shopper, size: size),
    );
    await settle(tester);
  }

  testWidgets(
    'shows attractive Coming Soon page on mobile when no shops are open',
    (tester) async {
      await closeAllShops();
      await pumpHome(tester, const Size(375, 812));

      expect(find.byKey(const Key('home-no-shops')), findsOneWidget);
      expect(find.byType(ShopsComingSoonView), findsOneWidget);
      expect(find.text('COMING SOON'), findsOneWidget);
      expect(find.text('Fresh Stores Launching Soon!'), findsOneWidget);
      expect(
        find.text('No shops are available right now. Please check back soon.'),
        findsOneWidget,
      );
      expect(find.text('Verified Local Stores'), findsOneWidget);
      expect(find.text('Exclusive Store Deals'), findsOneWidget);
      expect(find.text('Fast Local Delivery'), findsOneWidget);
      expect(find.byKey(const Key('coming-soon-refresh-btn')), findsOneWidget);
      expect(find.byKey(const Key('coming-soon-open-shop-btn')), findsNothing);
      expect(find.text('Open Your Shop'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shows responsive Coming Soon page on desktop web with Check Again action',
    (tester) async {
      await closeAllShops();
      await pumpHome(tester, const Size(1280, 800));

      expect(find.byKey(const Key('home-no-shops')), findsOneWidget);
      expect(find.byType(ShopsComingSoonView), findsOneWidget);
      expect(find.text('Fresh Stores Launching Soon!'), findsOneWidget);
      expect(find.byKey(const Key('coming-soon-open-shop-btn')), findsNothing);

      final refreshBtn = find.byKey(const Key('coming-soon-refresh-btn'));
      await tester.ensureVisible(refreshBtn);
      await tester.tap(refreshBtn);
      await settle(tester);
      expect(find.text('Refreshing available stores...'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'does not show no-shops Coming Soon when multiple open shops exist without vouchers',
    (tester) async {
      final vouchers = await repo.vouchers('').first;
      for (final v in vouchers) {
        await repo.deleteVoucher(v.id);
      }
      await pumpHome(tester, const Size(1280, 800));

      expect(find.byType(ShopsComingSoonView), findsNothing);
      expect(find.byKey(const Key('home-no-shops')), findsNothing);
      expect(find.text('Shops near you'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CategoriesScreen renders compact Coming Soon view when no shops are open',
    (tester) async {
      await closeAllShops();
      tester.view.physicalSize = const Size(768, 1024);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        buildTestApp(
          const CategoriesScreen(),
          user: TestHarness.shopper,
          size: const Size(768, 1024),
        ),
      );
      await settle(tester);

      expect(find.byType(ShopsComingSoonView), findsOneWidget);
      expect(find.text('Fresh Stores Launching Soon!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
