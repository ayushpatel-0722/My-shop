import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/features/account/account_screen.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/tracking/orders_screen.dart';
import 'package:myshop/features/marketplace/categories/categories_screen.dart';
import 'package:myshop/features/marketplace/home/home_screen.dart';

import '../helpers/test_harness.dart';

/// The cart button is on the Home, Categories, Orders and Account app bars,
/// with the item count, and opens the cart.
void main() {
  late CartCubit cart;

  const tomatoes = Product(
    id: 'p_tomato',
    companyId: 'c_organic',
    categoryId: 'cat_veg',
    name: 'Fresh Tomatoes',
    amount: 60,
    stockQty: 100,
  );

  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.shopperWithAddresses);
    cart = CartCubit();
    cart.add(
      tomatoes,
      companyId: 'c_organic',
      companyName: 'GreenLeaf',
      qty: 3,
    );
  });

  tearDown(() async {
    await cart.close();
    TestHarness.signOut();
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(560, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await pumpTestApp(
      tester,
      screen,
      user: TestHarness.shopperWithAddresses,
      cartCubit: cart,
      size: const Size(560, 1200),
      extraRoutes: [
        GoRoute(
          path: AppRoutes.cart,
          builder: (_, _) => const Scaffold(body: Text('CART SCREEN')),
        ),
      ],
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  final button = find.byKey(const Key('app-bar-cart-button'));

  for (final entry in {
    'Orders': const OrdersScreen(),
    'Account': const AccountScreen(),
    'Categories': const CategoriesScreen(),
  }.entries) {
    testWidgets('${entry.key}: cart button with the count, opens the cart', (
      tester,
    ) async {
      await open(tester, entry.value);
      expect(button, findsOneWidget);
      // The item count badge (3 packs in the cart).
      expect(
        find.descendant(of: button, matching: find.text('3')),
        findsOneWidget,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('CART SCREEN'), findsOneWidget);
    });
  }

  testWidgets('Home keeps its own cart button', (tester) async {
    await open(tester, const HomeScreen());
    expect(find.byIcon(Icons.shopping_cart_outlined), findsWidgets);
  });

  testWidgets('the count follows the cart', (tester) async {
    await open(tester, const AccountScreen());
    cart.add(
      tomatoes,
      companyId: 'c_organic',
      companyName: 'GreenLeaf',
      qty: 2,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(cart.state.totalItems, 5);
    expect(
      find.descendant(of: button, matching: find.text('5')),
      findsOneWidget,
    );
  });
}
