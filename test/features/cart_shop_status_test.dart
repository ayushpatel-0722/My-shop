import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/cart_item.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/services/cart_storage.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/cart/cart_screen.dart';
import 'package:myshop/features/checkout/payment/checkout_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_harness.dart';

/// Shop A and Shop B are both published; the user has products of both in the
/// cart. Closing a shop hides its lines (kept, not deleted); reopening brings
/// them back if the product still exists; a product that no longer exists is
/// removed for good.
void main() {
  late MockAppRepository repo;
  late CartCubit cart;

  // Shop A = c_organic, Shop B = c_techtronics (both seeded and published).
  const a1 = Product(
    id: 'p_tomato',
    companyId: 'c_organic',
    categoryId: 'cat_veg',
    name: 'Fresh Tomatoes',
    amount: 60,
    stockQty: 100,
  );
  const a2 = Product(
    id: 'p_milk',
    companyId: 'c_organic',
    categoryId: 'cat_dairy',
    name: 'Organic Cow Milk',
    amount: 68,
    stockQty: 100,
  );
  const b1 = Product(
    id: 'p_phone',
    companyId: 'c_techtronics',
    categoryId: 'cat_phone',
    name: 'Nova X5 Smartphone',
    amount: 24999,
    stockQty: 25,
  );

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> setStatus(String companyId, String status) async {
    final shop = (await repo.company(companyId))!;
    await repo.updateCompanyDetails(shop.copyWith(status: status));
    await settle();
  }

  Set<String> shown() => {for (final e in cart.state.items) e.product.id};

  Future<Set<String>> stored() async {
    final saved = await CartStorage().loadCart();
    return {for (final e in saved) e.product.id};
  }

  setUp(() async {
    TestHarness.setupPlatformChannels();
    SharedPreferences.setMockInitialValues({});
    repo = TestHarness.bootServiceLocator();
    cart = CartCubit();
    cart.add(a1, companyId: 'c_organic', companyName: 'GreenLeaf', qty: 2);
    cart.add(a2, companyId: 'c_organic', companyName: 'GreenLeaf');
    cart.add(b1, companyId: 'c_techtronics', companyName: 'TechTronics');
    await settle();
  });

  tearDown(() async {
    await cart.close();
  });

  test('both shops published: everything shows', () async {
    expect(shown(), {'p_tomato', 'p_milk', 'p_phone'});
    expect(cart.state.heldCount, 0);
  });

  test('Shop A unpublished: its lines are hidden, Shop B stays', () async {
    await setStatus('c_organic', 'inactive');
    expect(shown(), {'p_phone'});
    expect(cart.state.heldCount, 2);
    // Totals follow only what can be bought.
    expect(cart.state.totalItems, 1);
    expect(cart.state.totalAmount, 24999);
    expect(cart.state.byCompany.keys, ['c_techtronics']);
  });

  test('a closed shop\'s lines are not deleted from the saved cart', () async {
    await setStatus('c_organic', 'inactive');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await stored(), {'p_tomato', 'p_milk', 'p_phone'});
  });

  test('Shop A published again: its lines come back, once each', () async {
    await setStatus('c_organic', 'inactive');
    await setStatus('c_organic', 'active');
    await settle();
    expect(shown(), {'p_tomato', 'p_milk', 'p_phone'});
    expect(cart.state.heldCount, 0);
    expect(cart.state.items.length, 3, reason: 'no duplicates on restore');
    // Quantities and totals are the ones saved.
    final tomato = cart.state.items.firstWhere(
      (e) => e.product.id == 'p_tomato',
    );
    expect(tomato.qty, 2);
    expect(cart.state.totalItems, 4);
  });

  test(
    'closed, product deleted, reopened: removed from the cart for good',
    () async {
      await setStatus('c_organic', 'inactive');
      await repo.deleteProduct('p_milk', companyId: 'c_organic');
      await setStatus('c_organic', 'active');
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(shown(), {'p_tomato', 'p_phone'});
      expect(await stored(), {'p_tomato', 'p_phone'});
      expect(cart.state.heldCount, 0);
    },
  );

  test('a deleted product is removed even while its shop stays open', () async {
    await repo.deleteProduct('p_milk', companyId: 'c_organic');
    await cart.revalidate();
    expect(shown(), {'p_tomato', 'p_phone'});
    expect(await stored(), {'p_tomato', 'p_phone'});
  });

  test('another shop\'s valid lines are never touched', () async {
    await repo.deleteProduct('p_milk', companyId: 'c_organic');
    await setStatus('c_techtronics', 'inactive');
    await cart.revalidate();
    expect(shown(), {'p_tomato'});
    expect(await stored(), {'p_tomato', 'p_phone'});
  });

  test('an expired plan holds the lines like a closed shop', () async {
    final shop = (await repo.company('c_organic'))!;
    // plan_expired is read-only in the app: set the way the database holds it.
    repo.replaceCompanyForTest(
      shop.copyWith(planExpiresOn: DateTime.utc(2000)),
    );
    await settle();
    expect(shown(), {'p_phone'});
    expect(cart.state.heldCount, 2);
  });

  test(
    'held lines survive an order of the rest; clear() empties all',
    () async {
      await setStatus('c_organic', 'inactive');
      cart.clearAvailable(); // after an order of what was buyable
      expect(shown(), isEmpty);
      expect(await stored(), {'p_tomato', 'p_milk'}, reason: 'still waiting');

      cart.clear(); // sign-out / another account
      expect(await stored(), isEmpty);
    },
  );

  test('adding a product already held does not duplicate it', () async {
    await setStatus('c_organic', 'inactive');
    cart.add(a1, companyId: 'c_organic', companyName: 'GreenLeaf');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final saved = await CartStorage().loadCart();
    expect(saved.where((e) => e.product.id == 'p_tomato'), hasLength(1));
  });

  test('after an app restart the cart is checked again', () async {
    await setStatus('c_organic', 'inactive');
    await cart.close();
    final restarted = CartCubit();
    await settle();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect({for (final e in restarted.state.items) e.product.id}, {'p_phone'});
    expect(restarted.state.heldCount, 2);
    await restarted.close();
  });

  group('screens', () {
    Future<void> open(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      TestHarness.signIn(TestHarness.shopperWithAddresses);
      await pumpTestApp(
        tester,
        screen,
        user: TestHarness.shopperWithAddresses,
        cartCubit: cart,
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'the cart screen shows Shop B only, with no message about Shop A',
      (tester) async {
        await tester.runAsync(() => setStatus('c_organic', 'inactive'));
        await open(tester, const CartScreen());
        expect(find.text('Nova X5 Smartphone'), findsOneWidget);
        expect(find.text('Fresh Tomatoes'), findsNothing);
        // No warning, no alert: the unavailable lines are simply not there.
        expect(find.byKey(const Key('cart-held-notice')), findsNothing);
        expect(find.textContaining('on hold'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets('no valid products left: the plain empty cart, nothing else', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await setStatus('c_organic', 'inactive');
        await setStatus('c_techtronics', 'inactive');
      });
      await open(tester, const CartScreen());
      expect(find.text('Your cart is empty'), findsOneWidget);
      expect(find.byKey(const Key('cart-held-notice')), findsNothing);
      expect(find.textContaining('on hold'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a product removed from its shop leaves the cart quietly', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await repo.deleteProduct('p_milk', companyId: 'c_organic');
      });
      await open(tester, const CartScreen());
      expect(find.text('Organic Cow Milk'), findsNothing);
      expect(find.text('Fresh Tomatoes'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('closing the shop while the cart is open updates it live', (
      tester,
    ) async {
      await open(tester, const CartScreen());
      expect(find.text('Fresh Tomatoes'), findsOneWidget);

      final shop = (await repo.company('c_organic'))!;
      await tester.runAsync(() async {
        await repo.updateCompanyDetails(shop.copyWith(status: 'inactive'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.text('Fresh Tomatoes'), findsNothing);
      expect(find.text('Nova X5 Smartphone'), findsOneWidget);

      await tester.runAsync(() async {
        await repo.updateCompanyDetails(shop.copyWith(status: 'active'));
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();
      expect(find.text('Fresh Tomatoes'), findsOneWidget);
    });

    testWidgets('a direct buy from a closed shop is refused at Place Order', (
      tester,
    ) async {
      final direct = CartItem.fromSelection(
        companyId: 'c_organic',
        companyName: 'GreenLeaf',
        product: a1,
        qty: 1,
      );
      await open(tester, CheckoutScreen(directItems: [direct]));

      // The shop closes while the Place Order screen is already open.
      final shop = (await repo.company('c_organic'))!;
      await repo.updateCompanyDetails(shop.copyWith(status: 'inactive'));

      final button = find.byKey(const Key('checkout-place-order-button'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Some items can't be ordered because their shop is closed right now. "
          'Please review your cart.',
        ),
        findsOneWidget,
      );
      expect(await repo.orders(userId: TestHarness.shopper.id).first, isEmpty);
    });
  });
}
