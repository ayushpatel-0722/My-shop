import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/product_addon.dart';
import 'package:myshop/features/checkout/tracking/orders_screen.dart';

import '../helpers/test_harness.dart';

/// The order card (mobile, tablet, and desktop/web layouts): top-left rounded
/// store logo in the first row alongside Order ID & Store Name + status badge
/// on the right, order metadata & items in the middle, and Total Amount /
/// Payment Status / Re-order in one horizontal bottom row.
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
        paymentMethod: PaymentMethod.upi,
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

  for (final width in [375.0, 425.0, 720.0, 1280.0]) {
    testWidgets('card layout at ${width.toInt()} px wide', (tester) async {
      await open(tester, width);
      final card = tester.getRect(k('order-card'));

      // Top-left first row: logo on the left, Order ID & Store Name beside it,
      // and Order Status badge on the right.
      final logo = tester.getRect(k('order-shop-logo'));
      final ref = tester.getRect(k('order-ref'));
      final name = tester.getRect(k('order-shop-name'));
      final orderStatusBadge = tester.getRect(find.text('Pending').first);

      // Logo is in the top-left of the card with a 1:1 square aspect ratio.
      expect(logo.top - card.top, lessThanOrEqualTo(24));
      expect(logo.left - card.left, lessThanOrEqualTo(24));
      expect(logo.width, greaterThanOrEqualTo(40));
      expect(logo.width, closeTo(logo.height, 0.5), reason: '1:1 aspect ratio');

      // Order ID and Store Name sit right of the logo and left of status badge.
      expect(logo.right, lessThanOrEqualTo(ref.left));
      expect(logo.right, lessThanOrEqualTo(name.left));
      expect(ref.bottom, lessThanOrEqualTo(name.top));
      expect(ref.right, lessThanOrEqualTo(orderStatusBadge.left));
      expect(name.right, lessThanOrEqualTo(orderStatusBadge.left));
      expect(orderStatusBadge.right, lessThanOrEqualTo(card.right));

      // Vertically aligned within the same header row band.
      expect(
        (logo.center.dy - ((ref.top + name.bottom) / 2)).abs(),
        lessThanOrEqualTo(4),
      );
      expect(find.text('GreenLeaf Organics'), findsWidgets);

      // Order metadata strip shows delivery info in collapsed summary;
      // detailed products and payment method are hidden until expanded.
      expect(find.textContaining('Delivery'), findsOneWidget);
      expect(k('order-expanded-content'), findsNothing);
      expect(find.text('Fresh Tomatoes'), findsNothing);
      expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);

      // Expand card: divider, detailed items, payment method, and Track Order appear.
      await tester.tap(k('order-expand-toggle'));
      await tester.pumpAndSettle();
      expect(k('order-expanded-content'), findsOneWidget);
      expect(find.text('Fresh Tomatoes'), findsOneWidget);
      expect(find.text('Qty: 2'), findsOneWidget);
      expect(find.text('UPI'), findsOneWidget);
      expect(k('track-order'), findsOneWidget);
      expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsOneWidget);

      // Collapse card again: returns cleanly to summary state.
      await tester.tap(k('order-expand-toggle'));
      await tester.pumpAndSettle();
      expect(k('order-expanded-content'), findsNothing);
      expect(find.text('Fresh Tomatoes'), findsNothing);

      // Bottom: one horizontal row with Total Amount, Payment Status and Re-order.
      final row = tester.getRect(k('order-bottom-row'));
      final total = tester.getRect(k('order-total'));
      final reorder = tester.getRect(k('reorder'));
      final payStatus = tester.getRect(find.text('Payment Pending').first);
      for (final r in [total, payStatus, reorder]) {
        expect(r.center.dy, inInclusiveRange(row.top, row.bottom));
      }
      expect(total.right, lessThanOrEqualTo(payStatus.left));
      expect(payStatus.right, lessThanOrEqualTo(reorder.left));
      expect(row.right - reorder.right, lessThan(1));

      // Nothing overlaps or overflows.
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('missing or empty logo falls back to store initial cleanly', (
    tester,
  ) async {
    await repo.placeOrder(
      Order(
        id: 'ord_no_logo',
        userId: 'u_1',
        companyId: 'c_unknown_store',
        companyName: 'Sunrise Mart',
        items: const [
          OrderItem(productId: 'p_tomato', qty: 1, unitPrice: 50, name: 'Item'),
        ],
        subtotal: 50,
        totalAmount: 50,
      ),
    );
    await open(tester, 375);

    expect(
      find.byKey(const Key('order-shop-logo-ord_no_logo')),
      findsOneWidget,
    );
    expect(find.text('S'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long shop name and big total still fit on 360px mobile', (
    tester,
  ) async {
    await repo.placeOrder(
      Order(
        id: '',
        userId: 'u_1',
        companyId: 'c_organic',
        companyName: 'GreenLeaf Organics Wholesale Traders And Distributors Private Limited',
        items: const [
          OrderItem(productId: 'p_tomato', qty: 1, unitPrice: 1, name: 'X'),
        ],
        subtotal: 1245999,
        totalAmount: 1245999,
        address: '904 Very Long Industrial Complex Road, Suite 402, Ahmedabad, Gujarat',
        paymentMethod: PaymentMethod.upi,
      ),
    );
    await open(tester, 360);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'multiple order cards expand independently while preserving selected status filter and hiding In Progress',
    (tester) async {
      final second = await repo.placeOrder(
        Order(
          id: 'ord_second_indep',
          userId: 'u_1',
          companyId: 'c_organic',
          companyName: 'Second Store',
          items: const [
            OrderItem(
              productId: 'p_phone',
              qty: 1,
              unitPrice: 500,
              name: 'Independent Gadget',
              addOns: [
                AddOnSnapshot(
                  addOnId: 'ao_wrap',
                  title: 'Gift Wrap',
                  price: 20,
                ),
              ],
            ),
          ],
          subtotal: 520,
          totalAmount: 520,
        ),
      );
      await repo.updateOrderStatus(second.id, OrderStatus.confirmed);

      await open(tester, 390);

      // Both cards start collapsed and neither displays "In Progress".
      expect(find.text('In Progress'), findsNothing);
      expect(k('order-expanded-content'), findsNothing);
      expect(
        find.byKey(Key('order-expanded-content-${second.id}')),
        findsNothing,
      );

      // Filter by Confirmed tab: expands only the confirmed card while keeping the tab active.
      final confirmedChip = find.text('Confirmed (1)');
      await tester.ensureVisible(confirmedChip);
      await tester.pumpAndSettle();
      await tester.tap(confirmedChip);
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${second.id}')), findsOneWidget);
      expect(k('order-card'), findsNothing);

      await tester.tap(find.byKey(Key('order-expand-toggle-${second.id}')));
      await tester.pumpAndSettle();

      // Confirmed card expanded shows add-ons and Track order, NO In Progress pill.
      expect(
        find.byKey(Key('order-expanded-content-${second.id}')),
        findsOneWidget,
      );
      expect(find.text('Independent Gadget'), findsOneWidget);
      expect(find.textContaining('Gift Wrap'), findsOneWidget);
      expect(find.byKey(Key('track-order-${second.id}')), findsOneWidget);
      expect(find.text('In Progress'), findsNothing);

      // Switch back to All: first order remains collapsed independently.
      final allChip = find.text('All (2)');
      await tester.ensureVisible(allChip);
      await tester.pumpAndSettle();
      await tester.tap(allChip);
      await tester.pumpAndSettle();
      expect(
        find.byKey(Key('order-expanded-content-${second.id}')),
        findsOneWidget,
      );
      expect(k('order-expanded-content'), findsNothing);
    },
  );
}
