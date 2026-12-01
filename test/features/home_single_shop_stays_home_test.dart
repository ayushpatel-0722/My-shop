import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/features/marketplace/company_store/company_store_screen.dart';
import 'package:myshop/features/marketplace/home/home_screen.dart';

import '../helpers/test_harness.dart';

/// Home is always the first screen. With exactly one shop open to shoppers
/// the shop's page continues below Home's own header (one combined screen,
/// not a separate route); with several, Home is unchanged.
void main() {
  late MockAppRepository repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      buildTestApp(
        const HomeScreen(),
        user: TestHarness.shopper,
        size: const Size(430, 1200),
        extraRoutes: [
          GoRoute(
            path: '/company/:slug',
            builder: (_, _) => const Scaffold(body: Text('SHOP ROUTE')),
          ),
        ],
      ),
    );
    await settle(tester);
  }

  Future<void> closeAllButOne() async {
    final all = await repo.companies(includeHidden: true).first;
    for (final c in all.skip(1)) {
      await repo.updateCompanyDetails(c.copyWith(status: 'inactive'));
    }
    expect(await repo.companies().first, hasLength(1));
  }

  testWidgets('one eligible shop: Home header with the shop below it', (
    tester,
  ) async {
    await closeAllButOne();
    await openHome(tester);

    // Still the Home page (its search header), not a separate shop route.
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('SHOP ROUTE'), findsNothing);
    expect(
      find.text('Search products, categories, or stores...'),
      findsOneWidget,
    );
    // The shop's content is embedded, once, without a second app bar.
    expect(find.byType(CompanyStoreScreen), findsOneWidget);
    expect(find.byKey(const Key('open-closed-pill')), findsOneWidget);
    expect(find.text('Shops near you'), findsNothing);
  });

  testWidgets('several shops: the usual Home, shop list included', (
    tester,
  ) async {
    expect(await repo.companies().first, hasLength(greaterThan(1)));
    await openHome(tester);

    expect(find.byType(CompanyStoreScreen), findsNothing);
    expect(
      find.text('Search products, categories, or stores...'),
      findsOneWidget,
    );
  });
}
