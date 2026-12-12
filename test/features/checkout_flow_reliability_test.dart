import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/l10n/locale_cubit.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/app/theme/app_theme.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/models/product_addon.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/features/auth/auth_cubit.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/cart/wishlist_cubit.dart';
import 'package:myshop/features/checkout/payment/checkout_screen.dart';
import 'package:myshop/features/checkout/tracking/order_tracking_screen.dart';
import 'package:myshop/features/checkout/tracking/orders_screen.dart';

import '../helpers/test_harness.dart';

/// Clean delegation subclass of MockAppRepository so every AppRepository method
/// works identically while allowing per-test interception of [placeOrders].
class _InterceptingMockRepo extends MockAppRepository {
  Future<List<Order>> Function(List<Order> orders, int attempt)? onPlaceOrders;
  int placeOrdersCalls = 0;

  Future<List<Order>> callSuperPlaceOrders(List<Order> orders) =>
      super.placeOrders(orders);

  @override
  Future<List<Order>> placeOrders(List<Order> orders) {
    placeOrdersCalls++;
    final handler = onPlaceOrders;
    if (handler != null) {
      return handler(orders, placeOrdersCalls);
    }
    return super.placeOrders(orders);
  }
}

void main() {
  late _InterceptingMockRepo repo;
  late CartCubit cart;

  const storeA = Company(id: 'store_a', name: 'Store Alpha', slug: 'store-a');
  const storeB = Company(id: 'store_b', name: 'Store Beta', slug: 'store-b');
  const storeC = Company(id: 'store_c', name: 'Store Gamma', slug: 'store-c');

  const pA1 = Product(
    id: 'p_a1',
    companyId: 'store_a',
    categoryId: 'c1',
    name: 'Alpha Coffee',
    amount: 300,
    discountAmt: 240,
    unitType: 'pack',
    stockQty: 20,
    addOns: [ProductAddOn(id: 'ao1', title: 'Gift Box', amount: 25)],
  );
  const pA2 = Product(
    id: 'p_a2',
    companyId: 'store_a',
    categoryId: 'c1',
    name: 'Alpha Tea',
    amount: 150,
    stockQty: 20,
  );
  const pB1 = Product(
    id: 'p_b1',
    companyId: 'store_b',
    categoryId: 'c2',
    name: 'Beta Mouse',
    amount: 999,
    stockQty: 15,
  );
  const pB2 = Product(
    id: 'p_b2',
    companyId: 'store_b',
    categoryId: 'c2',
    name: 'Beta Keyboard',
    amount: 1999,
    stockQty: 15,
  );
  const pC1 = Product(
    id: 'p_c1',
    companyId: 'store_c',
    categoryId: 'c3',
    name: 'Gamma Lamp',
    amount: 800,
    stockQty: 10,
  );
  const pC2 = Product(
    id: 'p_c2',
    companyId: 'store_c',
    categoryId: 'c3',
    name: 'Gamma Desk Mat',
    amount: 450,
    stockQty: 10,
  );

  setUp(() async {
    TestHarness.setupPlatformChannels();
    TestHarness.bootServiceLocator();
    repo = _InterceptingMockRepo();
    ServiceLocator.instance.repository = repo;
    TestHarness.signIn(TestHarness.shopperWithAddresses);
    for (final c in [storeA, storeB, storeC]) {
      await repo.createCompany(c);
    }
    for (final p in [pA1, pA2, pB1, pB2, pC1, pC2]) {
      await repo.saveProduct(p);
    }
    cart = CartCubit();
  });

  tearDown(TestHarness.signOut);

  Future<GoRouter> pumpRoutedCheckout(
    WidgetTester tester, {
    Size size = const Size(1280, 1600),
    String initialLocation = AppRoutes.checkout,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: AppRoutes.home,
          builder: (_, _) => const Scaffold(body: Text('HOME SCREEN')),
        ),
        GoRoute(
          path: AppRoutes.cart,
          builder: (_, _) => const Scaffold(body: Text('CART SCREEN')),
        ),
        GoRoute(
          path: AppRoutes.checkout,
          builder: (_, _) => const CheckoutScreen(),
        ),
        GoRoute(
          path: AppRoutes.orders,
          builder: (_, _) => const OrdersScreen(),
        ),
        GoRoute(
          path: AppRoutes.orderTracking,
          builder: (_, state) => OrderTrackingScreen(
            orderId: state.pathParameters['id'] ?? '',
            companyId: state.uri.queryParameters['companyId'],
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>.value(
            value: AuthCubit.seeded(TestHarness.shopperWithAddresses),
          ),
          BlocProvider<CartCubit>.value(value: cart),
          BlocProvider<WishlistCubit>.value(value: WishlistCubit()),
          BlocProvider<LocaleCubit>(create: (_) => LocaleCubit()),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets(
    'Test 1 – Single Store: displays complete item details and navigates to OrderTrackingScreen',
    (tester) async {
      cart.add(
        pA1,
        companyId: storeA.id,
        companyName: storeA.name,
        qty: 2,
        addOns: const [
          AddOnSnapshot(addOnId: 'ao1', title: 'Gift Box', price: 25),
        ],
      );
      cart.add(pA2, companyId: storeA.id, companyName: storeA.name, qty: 1);

      final router = await pumpRoutedCheckout(tester);

      // Verify store section, unit price, savings discount, add-on, and line total
      expect(
        find.byKey(const Key('checkout-store-name-store_a')),
        findsOneWidget,
      );
      expect(find.text('Alpha Coffee'), findsOneWidget);
      expect(find.text('Alpha Tea'), findsOneWidget);
      expect(find.textContaining('₹240'), findsWidgets);
      expect(find.text('Save ₹120'), findsOneWidget); // (300 - 240) * 2
      expect(find.textContaining('Gift Box'), findsOneWidget);
      expect(find.text('₹530'), findsOneWidget); // (240 + 25) * 2
      expect(find.text('₹150'), findsWidgets);

      final btn = find.byKey(const Key('checkout-place-order-button'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      final orders = await repo.orders(userId: TestHarness.shopper.id).first;
      expect(orders.length, 1);
      expect(orders.single.items.length, 2);
      expect(cart.state.items, isEmpty);
      expect(
        router.routeInformationProvider.value.uri.path,
        '/order/${orders.single.id}',
      );
      expect(find.byType(OrderTrackingScreen), findsOneWidget);
      expect(find.text('Alpha Coffee'), findsOneWidget);
    },
  );

  testWidgets(
    'Test 2 & 6 – Multi-Store (3 stores): creates 3 separate orders, navigates to OrdersScreen, and displays all immediately',
    (tester) async {
      cart.add(pA1, companyId: storeA.id, companyName: storeA.name, qty: 1);
      cart.add(pA2, companyId: storeA.id, companyName: storeA.name, qty: 1);
      cart.add(pB1, companyId: storeB.id, companyName: storeB.name, qty: 1);
      cart.add(pB2, companyId: storeB.id, companyName: storeB.name, qty: 1);
      cart.add(pC1, companyId: storeC.id, companyName: storeC.name, qty: 1);
      cart.add(pC2, companyId: storeC.id, companyName: storeC.name, qty: 1);

      final router = await pumpRoutedCheckout(tester);

      expect(
        find.byKey(const Key('checkout-store-card-store_a')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('checkout-store-card-store_b')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('checkout-store-card-store_c')),
        findsOneWidget,
      );

      final btn = find.byKey(const Key('checkout-place-order-button'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      // 3 distinct orders created store-wise
      final orders = await repo.orders(userId: TestHarness.shopper.id).first;
      expect(orders.length, 3);
      expect(orders.map((o) => o.companyId).toSet(), {
        'store_a',
        'store_b',
        'store_c',
      });
      expect(orders.map((o) => o.id).toSet().length, 3);
      expect(cart.state.items, isEmpty);

      // Navigated directly to OrdersScreen and all 3 appear immediately!
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.orders);
      expect(find.byType(OrdersScreen), findsOneWidget);
      for (final o in orders) {
        expect(find.byKey(Key('order-card-${o.id}')), findsOneWidget);
      }
      expect(find.text('Store Alpha'), findsOneWidget);
      expect(find.text('Store Beta'), findsOneWidget);
      expect(find.text('Store Gamma'), findsOneWidget);
    },
  );

  testWidgets(
    'Test 3 & 4 – Loading protection & duplicate tap guard: loader appears immediately, blocks controls & back nav, submits once',
    (tester) async {
      final completer = Completer<List<Order>>();
      repo.onPlaceOrders = (orders, attempt) => completer.future;

      cart.add(pA1, companyId: storeA.id, companyName: storeA.name, qty: 1);
      cart.add(pB1, companyId: storeB.id, companyName: storeB.name, qty: 1);

      final router = await pumpRoutedCheckout(tester);
      await tester.ensureVisible(
        find.byKey(const Key('checkout-place-order-button')),
      );

      // Tap once -> loading must activate IMMEDIATELY (single frame pump)
      await tester.tap(find.byKey(const Key('checkout-place-order-button')));
      await tester.pump();

      expect(find.byKey(const Key('checkout-loading-overlay')), findsOneWidget);
      expect(find.text('Placing your order...'), findsWidgets);

      final placeBtn = tester.widget<FilledButton>(
        find.byKey(const Key('checkout-place-order-button')),
      );
      expect(placeBtn.onPressed, isNull, reason: 'Submit button is disabled');

      final voucherField = tester.widget<TextField>(
        find.byKey(const Key('checkout-voucher-field-store_a')),
      );
      expect(voucherField.enabled, isFalse, reason: 'Inputs disabled');

      // Back navigation is blocked while loading
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.checkout,
      );

      // Tapping place order repeatedly while loading does NOT trigger another submit
      await tester.tap(
        find.byKey(const Key('checkout-place-order-button')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Commit orders via MockAppRepository while releasing the paused submit.
      final committed = await repo.callSuperPlaceOrders([
        Order(
          id: 'manual_done_1',
          userId: TestHarness.shopper.id,
          companyId: storeA.id,
          companyName: storeA.name,
          items: const [
            OrderItem(
              productId: 'p_a1',
              qty: 1,
              unitPrice: 240,
              name: 'Alpha Coffee',
            ),
          ],
          subtotal: 240,
          totalAmount: 240,
        ),
        Order(
          id: 'manual_done_2',
          userId: TestHarness.shopper.id,
          companyId: storeB.id,
          companyName: storeB.name,
          items: const [
            OrderItem(
              productId: 'p_b1',
              qty: 1,
              unitPrice: 999,
              name: 'Beta Mouse',
            ),
          ],
          subtotal: 999,
          totalAmount: 999,
        ),
      ]);
      completer.complete(committed);
      await tester.pumpAndSettle();

      // Only 1 submission happened from CheckoutScreen!
      expect(repo.placeOrdersCalls, 1);
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.orders);
    },
  );

  testWidgets(
    'Test 5 – Network timeout / failure keeps cart intact and safe retry creates idempotent orders without duplicates',
    (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/connectivity'),
            (call) async => <String>['wifi'],
          );

      final placedIdsByAttempt = <int, List<String>>{};
      repo.onPlaceOrders = (orders, attempt) async {
        placedIdsByAttempt[attempt] = [for (final o in orders) o.id];
        if (attempt == 1) {
          throw TimeoutException('Network timeout');
        }
        return repo.callSuperPlaceOrders(orders);
      };

      cart.add(pA1, companyId: storeA.id, companyName: storeA.name, qty: 2);
      cart.add(pB1, companyId: storeB.id, companyName: storeB.name, qty: 1);

      await pumpRoutedCheckout(tester);

      final btn = find.byKey(const Key('checkout-place-order-button'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      // Failed attempt stops loading, shows error banner, leaves cart intact
      expect(find.byKey(const Key('checkout-loading-overlay')), findsNothing);
      expect(find.byKey(const Key('checkout-error-banner')), findsOneWidget);
      expect(find.textContaining('timed out'), findsWidgets);
      expect(cart.state.items.length, 2, reason: 'Cart not cleared on failure');
      expect(await repo.orders(userId: TestHarness.shopper.id).first, isEmpty);

      // Retry safely
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      // Same deterministic order IDs used on retry -> idempotent!
      expect(placedIdsByAttempt[2], equals(placedIdsByAttempt[1]));
      final orders = await repo.orders(userId: TestHarness.shopper.id).first;
      expect(orders.length, 2);
      expect(cart.state.items, isEmpty);
      // Stock decremented only once (20 - 2 = 18)
      expect((await repo.product('p_a1'))!.stockQty, 18);
    },
  );
}
