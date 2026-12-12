import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/l10n/locale_cubit.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/app/theme/app_theme.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/features/auth/auth_cubit.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/cart/wishlist_cubit.dart';
import 'package:myshop/features/marketplace/categories/categories_screen.dart';
import 'package:myshop/features/marketplace/home/home_screen.dart';
import 'package:myshop/features/marketplace/widgets/location_picker_sheet.dart';
import 'package:myshop/features/marketplace/widgets/web_header.dart';
import 'package:myshop/features/product/search/search_screen.dart';

import '../helpers/test_harness.dart';

void main() {
  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.shopperWithAddresses);
  });

  tearDown(() {
    TestHarness.signOut();
  });

  Future<GoRouter> pumpRoutedApp(
    WidgetTester tester, {
    required Size size,
    String initialLocation = AppRoutes.categories,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: AppRoutes.home,
          builder: (_, state) =>
              HomeScreen(shopId: state.uri.queryParameters['shopId']),
        ),
        GoRoute(
          path: AppRoutes.categories,
          builder: (_, _) => const CategoriesScreen(),
        ),
        GoRoute(
          path: AppRoutes.search,
          builder: (_, _) => const Scaffold(body: WebHeader()),
        ),
        GoRoute(
          path: AppRoutes.companyStore,
          builder: (_, _) => const Scaffold(
            appBar: PreferredSize(
              preferredSize: Size.fromHeight(64),
              child: WebHeader(currentIndex: 0),
            ),
            body: Center(child: Text('Storefront Body')),
          ),
        ),
      ],
    );

    final auth = AuthCubit.seeded(TestHarness.shopperWithAddresses);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>.value(value: auth),
          BlocProvider(create: (_) => CartCubit()),
          BlocProvider(create: (_) => WishlistCubit()),
          BlocProvider(create: (_) => LocaleCubit()),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          theme: AppTheme.light(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  group('WebHeader independent tap actions', () {
    testWidgets(
      'tapping App Logo or App Name navigates to Home Screen cleanly',
      (tester) async {
        final router = await pumpRoutedApp(
          tester,
          size: const Size(1400, 900),
          initialLocation: AppRoutes.categories,
        );

        expect(router.state.uri.path, AppRoutes.categories);
        expect(find.byKey(const Key('web-header-app-logo')), findsOneWidget);
        expect(find.byKey(const Key('web-header-app-name')), findsOneWidget);

        // Tap App Logo -> navigates to Home
        await tester.tap(find.byKey(const Key('web-header-app-logo')));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, AppRoutes.home);

        // Navigate away to Storefront, then tap App Name -> navigates to Home
        router.go('/company/c_organic');
        await tester.pumpAndSettle();
        expect(router.state.uri.path, '/company/c_organic');

        await tester.tap(find.byKey(const Key('web-header-app-name')));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, AppRoutes.home);
      },
    );

    testWidgets(
      'tapping Delivery Address or Dropdown Icon opens Address Selection without navigating Home and updates AppBar immediately',
      (tester) async {
        final router = await pumpRoutedApp(
          tester,
          size: const Size(1400, 900),
          initialLocation: AppRoutes.categories,
        );

        expect(router.state.uri.path, AppRoutes.categories);
        expect(
          find.byKey(const Key('web-header-location-text')),
          findsOneWidget,
        );
        expect(
          find.text(TestHarness.homeAddress.shortLocation),
          findsOneWidget,
        );

        // 1. Tap the address text -> opens LocationPickerSheet, stays on Categories
        await tester.tap(find.byKey(const Key('web-header-location-text')));
        await tester.pumpAndSettle();
        expect(find.byType(LocationPickerSheet), findsOneWidget);
        expect(router.state.uri.path, AppRoutes.categories);

        // Select second saved address (Work)
        await tester.tap(find.textContaining('Trade Road'));
        await tester.pumpAndSettle();

        expect(find.byType(LocationPickerSheet), findsNothing);
        expect(router.state.uri.path, AppRoutes.categories);
        expect(AuthSession.activeAddress?.id, TestHarness.workAddress.id);
        expect(
          find.text(TestHarness.workAddress.shortLocation),
          findsOneWidget,
        );

        // 2. Tap the dropdown icon -> opens LocationPickerSheet again without navigating Home
        await tester.tap(find.byKey(const Key('web-header-location-dropdown')));
        await tester.pumpAndSettle();
        expect(find.byType(LocationPickerSheet), findsOneWidget);
        expect(router.state.uri.path, AppRoutes.categories);
      },
    );
  });

  group('Mobile HomeScreen header address tap action', () {
    testWidgets(
      'tapping address or dropdown opens LocationPickerSheet and updates header immediately',
      (tester) async {
        final router = await pumpRoutedApp(
          tester,
          size: const Size(390, 844),
          initialLocation: AppRoutes.home,
        );

        expect(find.byType(WebHeader), findsNothing);
        expect(find.byKey(const Key('home-location-button')), findsOneWidget);
        expect(
          find.text(TestHarness.homeAddress.shortLocation),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('home-location-dropdown')));
        await tester.pumpAndSettle();
        expect(find.byType(LocationPickerSheet), findsOneWidget);
        expect(router.state.uri.path, AppRoutes.home);

        await tester.tap(find.textContaining('Trade Road'));
        await tester.pumpAndSettle();

        expect(find.byType(LocationPickerSheet), findsNothing);
        expect(
          find.text(TestHarness.workAddress.shortLocation),
          findsOneWidget,
        );
      },
    );
  });

  group('AppBar Search Bar UI', () {
    testWidgets(
      'WebHeader search bar renders cleanly on wide and compact desktop and supports submit & clear',
      (tester) async {
        final router = await pumpRoutedApp(
          tester,
          size: const Size(1500, 900),
          initialLocation: AppRoutes.categories,
        );

        expect(find.byKey(const Key('web-header-search-bar')), findsOneWidget);
        expect(
          find.byKey(const Key('web-header-search-submit')),
          findsOneWidget,
        );

        await tester.enterText(find.byType(TextField), 'Mango');
        await tester.pump();
        expect(find.byTooltip('Clear'), findsOneWidget);

        await tester.tap(find.byTooltip('Clear'));
        await tester.pump();
        expect(find.byTooltip('Clear'), findsNothing);

        await tester.enterText(find.byType(TextField), 'Apple');
        await tester.tap(find.byKey(const Key('web-header-search-submit')));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, AppRoutes.search);
        expect(tester.takeException(), isNull);

        // Verify compact desktop (1024px) fits without overflow
        await pumpRoutedApp(
          tester,
          size: const Size(1024, 800),
          initialLocation: AppRoutes.categories,
        );
        expect(find.byKey(const Key('web-header-search-bar')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Mobile 320px HomeScreen search pill renders without overflow and navigates to search',
      (tester) async {
        final router = await pumpRoutedApp(
          tester,
          size: const Size(320, 640),
          initialLocation: AppRoutes.home,
        );

        expect(find.byKey(const Key('home-search-pill')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('home-search-pill')));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, AppRoutes.search);
      },
    );

    testWidgets(
      'clearing search on SearchScreen and tapping App Logo returns to Home with empty search field',
      (tester) async {
        tester.view.physicalSize = const Size(1500, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final router = GoRouter(
          initialLocation: AppRoutes.home,
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (_, _, shell) => Scaffold(body: shell),
              branches: [
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: AppRoutes.home,
                      builder: (_, state) => HomeScreen(
                        shopId: state.uri.queryParameters['shopId'],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            GoRoute(
              path: AppRoutes.search,
              builder: (_, state) => SearchScreen(
                initialQuery: state.uri.queryParameters['q'] ?? '',
                initialPopularQueries: const ['Apples', 'Milk'],
              ),
            ),
          ],
        );

        final auth = AuthCubit.seeded(TestHarness.shopperWithAddresses);
        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<AuthCubit>.value(value: auth),
              BlocProvider(create: (_) => CartCubit()),
              BlocProvider(create: (_) => WishlistCubit()),
              BlocProvider(create: (_) => LocaleCubit()),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              theme: AppTheme.light(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Search "el" from Home and submit to SearchScreen
        await tester.enterText(find.byType(TextField), 'el');
        await tester.pump();
        await tester.tap(find.byKey(const Key('web-header-search-submit')));
        await tester.pumpAndSettle();

        expect(router.state.uri.path, AppRoutes.search);
        expect(router.state.uri.queryParameters['q'], 'el');
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('search-input-field')))
              .controller
              ?.text,
          'el',
        );

        // 2. Remove the search text on SearchScreen
        await tester.tap(find.byTooltip('Clear'));
        await tester.pump();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('search-input-field')))
              .controller
              ?.text,
          isEmpty,
        );

        // 3. Tap App Logo to return to HomeScreen
        await tester.tap(find.byKey(const Key('web-header-logo-button')));
        await tester.pumpAndSettle();

        expect(router.state.uri.path, AppRoutes.home);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller?.text,
          isEmpty,
        );
        expect(find.byTooltip('Clear'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
