import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/features/checkout/tracking/orders_screen.dart';

import '../helpers/test_harness.dart';

/// The order card (phone and tablet layouts): the order row, the shop logo
/// centred, the shop name on its own row, and total / payment status /
/// Re-order sharing one row across the card's whole width.
void main() {
  late MockAppRepository repo;
  late Order order;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
    order = await repo.placeOrder(
      Order(
        id: '',
        userId: 'u_1',
        companyId: 'c_organic',
        companyName: 'GreenLeaf Organics',
        items: [
          const OrderItem(
            productId: 'p_tomato',
            qty: 2,
            unitPrice: 125,
            name: 'Fresh Tomatoes',
          ),
        ],
        subtotal: 250,
        deliveryCharge: 30,
        totalAmount: 280,
        address: '12 Market Street',
        pincode: '380001',
      ),
    );
  });

  Future<void> open(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await pumpTestApp(
      tester,
      const OrdersScreen(),
      user: TestHarness.shopper,
      size: Size(width, 1400),
    );
    await tester.pumpAndSettle();
  }

  Finder k(String name) => find.byKey(Key('$name-${order.id}'));

  for (final width in [360.0, 430.0, 720.0]) {
    testWidgets('card layout at ${width.toInt()} px wide', (tester) async {
      await open(tester, width);
      final card = tester.getRect(k('order-card'));

      // Top: order row, then the logo, then the shop name, in that order.
      final ref = tester.getRect(k('order-ref'));
      final logo = tester.getRect(k('order-shop-logo'));
      final name = tester.getRect(k('order-shop-name'));
      expect(ref.bottom, lessThanOrEqualTo(logo.top));
      expect(logo.bottom, lessThanOrEqualTo(name.top));

      // The logo sits in the middle of the card, with a real size.
      expect((logo.center.dx - card.center.dx).abs(), lessThan(1.5));
      expect(logo.width, greaterThanOrEqualTo(48));
      expect(logo.width, closeTo(logo.height, 0.5), reason: 'not stretched');
      // The name is centred under it.
      expect((name.center.dx - card.center.dx).abs(), lessThan(1.5));
      expect(find.text('GreenLeaf Organics'), findsWidgets);

      // Bottom: one row with total, payment status and Re-order.
      final row = tester.getRect(k('order-bottom-row'));
      final total = tester.getRect(k('order-total'));
      final reorder = tester.getRect(k('reorder'));
      final status = tester.getRect(find.text('Payment Pending').first);
      for (final r in [total, status, reorder]) {
        expect(r.center.dy, inInclusiveRange(row.top, row.bottom));
      }
      expect(total.right, lessThanOrEqualTo(status.left));
      expect(status.right, lessThanOrEqualTo(reorder.left));
      // Re-order reaches the right edge of the row: no empty gap there.
      expect(row.right - reorder.right, lessThan(1));
      expect(reorder.left - total.left, greaterThan(width / 3));

      // Nothing overlaps or is cut off.
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('long shop name and big total still fit', (tester) async {
    await repo.placeOrder(
      Order(
        id: '',
        userId: 'u_1',
        companyId: 'c_organic',
        companyName: 'GreenLeaf Organics Wholesale Traders And Distributors Private Limited',
        items: [
          const OrderItem(
            productId: 'p_tomato',
            qty: 1,
            unitPrice: 1,
            name: 'X',
          ),
        ],
        subtotal: 1245999,
        totalAmount: 1245999,
      ),
    );
    await open(tester, 360);
    expect(tester.takeException(), isNull);
  });
}
