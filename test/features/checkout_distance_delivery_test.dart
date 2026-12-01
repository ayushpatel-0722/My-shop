import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/delivery_slab.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/services/delivery_quote_service.dart';
import 'package:myshop/core/services/road_distance_service.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/payment/checkout_screen.dart';

import '../helpers/test_harness.dart';

/// Checkout prices home delivery from the road distance and the shop's own
/// slabs, shows both, blocks what cannot be delivered, and saves the same
/// figures on the order.
void main() {
  late MockAppRepository repo;
  late CartCubit cart;
  late int routeCalls;
  double? routeKm;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.bootServiceLocator();
    TestHarness.signIn(TestHarness.shopperWithAddresses);
    cart = CartCubit();
    routeCalls = 0;
    routeKm = 60;
    DeliveryQuoteService.instance = DeliveryQuoteService(
      routing: RoadDistanceService(
        fetcher: (uri) async {
          if (uri.path.contains('/route/')) {
            routeCalls++;
            if (routeKm == null) return {'code': 'NoRoute', 'routes': []};
            return {
              'code': 'Ok',
              'routes': [
                {'distance': routeKm! * 1000},
              ],
            };
          }
          return [
            {'lat': '23.0', 'lon': '72.6'},
          ];
        },
      ),
    );
    final shop = (await repo.company('c_organic'))!;
    await repo.updateCompanyDetails(
      shop.copyWith(deliverySlabs: DeliverySlab.starterSet),
    );
  });

  tearDown(() {
    DeliveryQuoteService.instance = DeliveryQuoteService();
    TestHarness.signOut();
  });

  const tomatoes = Product(
    id: 'p_tomato',
    companyId: 'c_organic',
    categoryId: 'cat_veg',
    name: 'Fresh Tomatoes',
    amount: 60,
    stockQty: 120,
  );

  Future<void> openCheckout(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await pumpTestApp(
      tester,
      const CheckoutScreen(),
      user: TestHarness.shopperWithAddresses,
      cartCubit: cart,
    );
    await tester.pumpAndSettle();
  }

  void addTomatoes() => cart.add(
    tomatoes,
    companyId: 'c_organic',
    companyName: 'GreenLeaf Organics',
    qty: 2,
  );

  testWidgets('prices the delivery by road distance, with no distance rows', (
    tester,
  ) async {
    addTomatoes();
    await openCheckout(tester);

    // The two rows under Delivery Type are not shown.
    expect(find.text('Delivery Distance'), findsNothing);
    expect(find.text('Delivery Charges'), findsNothing);
    expect(
      find.byKey(const Key('checkout-delivery-distance-c_organic')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('checkout-delivery-charge-c_organic')),
      findsNothing,
    );
    // The charge is still in the bill: the 60 km example, and the total.
    expect(find.text('₹118'), findsWidgets);
    // 2 x 48 (the shop's current price) + 118
    expect(find.text('₹214'), findsWidgets);
  });

  testWidgets('an unchanged address is not looked up again', (tester) async {
    addTomatoes();
    await openCheckout(tester);
    expect(routeCalls, 1);

    final card = find.byKey(const Key('address-card-addr_home'));
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(routeCalls, 1, reason: 'same shop, same address, same slabs');
  });

  testWidgets('beyond the last slab: no delivery, and the order is blocked', (
    tester,
  ) async {
    routeKm = 250;
    addTomatoes();
    await openCheckout(tester);

    expect(
      find.byKey(const Key('checkout-delivery-issue-c_organic')),
      findsWidgets,
    );
    expect(find.textContaining('250.0 km away'), findsWidgets);

    await tester.ensureVisible(
      find.byKey(const Key('checkout-place-order-button')),
    );
    await tester.tap(find.byKey(const Key('checkout-place-order-button')));
    await tester.pumpAndSettle();
    expect(await repo.orders(userId: TestHarness.shopper.id).first, isEmpty);
  });

  testWidgets('no route: a message with a retry, nothing charged', (
    tester,
  ) async {
    routeKm = null;
    addTomatoes();
    await openCheckout(tester);
    expect(find.byKey(const Key('checkout-delivery-retry')), findsWidgets);

    routeKm = 40;
    await tester.ensureVisible(
      find.byKey(const Key('checkout-delivery-retry')).first,
    );
    await tester.tap(find.byKey(const Key('checkout-delivery-retry')).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('checkout-delivery-retry')), findsNothing);
    expect(find.text('₹118'), findsNothing, reason: '40 km is not 60 km');
  });

  testWidgets('the order keeps the charge and the distance it was priced by', (
    tester,
  ) async {
    addTomatoes();
    await openCheckout(tester);
    await tester.ensureVisible(
      find.byKey(const Key('checkout-place-order-button')),
    );
    await tester.tap(find.byKey(const Key('checkout-place-order-button')));
    await tester.pumpAndSettle();

    final orders = await repo.orders(userId: TestHarness.shopper.id).first;
    expect(orders, hasLength(1));
    expect(orders.single.deliveryCharge, 118);
    expect(orders.single.deliveryDistanceKm, 60);
    expect(orders.single.totalAmount, 214);

    // Later price changes never touch it.
    final shop = (await repo.company('c_organic'))!;
    await repo.updateCompanyDetails(
      shop.copyWith(
        deliverySlabs: const [DeliverySlab(distanceKm: 100, charge: 999)],
      ),
    );
    final again = await repo.orders(userId: TestHarness.shopper.id).first;
    expect(again.single.deliveryCharge, 118);
  });

  testWidgets('a shop without slabs keeps the pincode charge', (tester) async {
    final shop = (await repo.company('c_organic'))!;
    await repo.updateCompanyDetails(shop.copyWith(deliverySlabs: const []));
    addTomatoes();
    await openCheckout(tester);
    expect(routeCalls, 0);
    expect(find.text('Delivery Distance'), findsNothing);
  });
}
