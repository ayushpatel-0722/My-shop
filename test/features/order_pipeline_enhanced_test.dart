import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/features/admin/orders/admin_orders_screen.dart';
import 'package:myshop/features/admin/orders/order_pipeline_cubit.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
  });

  tearDown(TestHarness.signOut);

  Future<Order> createOrder({
    String status = OrderStatus.pending,
    String paymentStatus = PaymentStatus.pending,
    String paymentMethod = PaymentMethod.cash,
    String customerName = 'Rohan Buyer',
    double total = 500,
  }) async {
    final o = await repo.placeOrder(
      Order(
        id: '',
        userId: 'u_1',
        companyId: 'c_organic',
        companyName: 'GreenLeaf Organics',
        customerName: customerName,
        customerPhone: '9898012345',
        items: const [
          OrderItem(
            productId: 'p1',
            qty: 2,
            unitPrice: 250,
            name: 'Organic Spices',
          ),
        ],
        subtotal: total,
        totalAmount: total,
        address: '12 Market Street',
        pincode: '380001',
        orderStatus: status,
        paymentMethod: paymentMethod,
        paymentStatus: paymentStatus,
      ),
    );
    return o;
  }

  testWidgets(
    'Pending -> Confirmed immediately moves order and updates tab counts without reload',
    (tester) async {
      final o1 = await createOrder(customerName: 'Buyer One');
      final o2 = await createOrder(customerName: 'Buyer Two');

      await pumpTestApp(
        tester,
        const AdminOrdersScreen(),
        user: TestHarness.admin,
      );

      expect(find.text('Pending Orders (2)'), findsOneWidget);
      expect(find.text('Confirmed Orders (0)'), findsOneWidget);
      expect(find.byKey(Key('order-card-${o1.id}')), findsOneWidget);

      await tester.tap(find.byKey(Key('order-advance-${o1.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm').last);
      await tester.pumpAndSettle();

      // Immediately removed from Pending and counts updated without leaving screen
      expect(find.text('Pending Orders (1)'), findsOneWidget);
      expect(find.text('Confirmed Orders (1)'), findsOneWidget);
      expect(find.byKey(Key('order-card-${o1.id}')), findsNothing);
      expect(find.byKey(Key('order-card-${o2.id}')), findsOneWidget);

      // Switch to Confirmed Orders tab -> o1 is there
      await tester.tap(find.byKey(const Key('pipeline-tab-confirmed')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${o1.id}')), findsOneWidget);
    },
  );

  testWidgets(
    'On Progress nested sub-tabs (Picking -> Ready -> On The Way -> Delivered) update immediately',
    (tester) async {
      final o = await createOrder(status: OrderStatus.confirmed);

      await pumpTestApp(
        tester,
        const AdminOrdersScreen(initialTab: OrderPipelineTab.confirmed),
        user: TestHarness.admin,
      );

      expect(find.text('Confirmed Orders (1)'), findsOneWidget);
      expect(find.text('On Progress (0)'), findsOneWidget);

      // Move Confirmed -> Picking
      await tester.tap(find.byKey(Key('order-advance-${o.id}')));
      await tester.pumpAndSettle();

      expect(find.text('Confirmed Orders (0)'), findsOneWidget);
      expect(find.text('On Progress (1)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pipeline-tab-onProgress')));
      await tester.pumpAndSettle();
      expect(find.text('Picking (1)'), findsOneWidget);
      expect(find.byKey(Key('order-card-${o.id}')), findsOneWidget);

      // Move Picking -> Ready
      await tester.tap(find.byKey(Key('order-advance-${o.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Picking (0)'), findsOneWidget);
      expect(find.text('Ready (1)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('on-progress-sub-ready')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${o.id}')), findsOneWidget);

      // Move Ready -> On The Way
      await tester.tap(find.byKey(Key('order-advance-${o.id}')));
      await tester.pumpAndSettle();
      expect(find.text('On The Way (1)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('on-progress-sub-onTheWay')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${o.id}')), findsOneWidget);

      // Move On The Way -> Delivered (Payment Pending)
      await tester.tap(find.byKey(Key('order-advance-${o.id}')));
      await tester.pumpAndSettle();
      expect(find.text('On Progress (0)'), findsOneWidget);
      expect(find.text('Delivered (1)'), findsOneWidget);
    },
  );

  testWidgets(
    'Delivered payment pending vs Completed vs cross-order Payment Pending tabs classify accurately',
    (tester) async {
      final unpaidPending = await createOrder(
        status: OrderStatus.pending,
        paymentStatus: PaymentStatus.pending,
        customerName: 'Unpaid Pending',
      );
      final unpaidDelivered = await createOrder(
        status: OrderStatus.delivered,
        paymentStatus: PaymentStatus.pending,
        customerName: 'Unpaid Delivered',
      );
      final paidDelivered = await createOrder(
        status: OrderStatus.delivered,
        paymentStatus: PaymentStatus.done,
        customerName: 'Paid Delivered',
      );

      await pumpTestApp(
        tester,
        const AdminOrdersScreen(initialTab: OrderPipelineTab.delivered),
        user: TestHarness.admin,
      );

      // Delivered > Payment Pending shows only unpaidDelivered
      expect(find.text('Delivered (2)'), findsOneWidget);
      expect(find.text('Payment Pending (1)'), findsWidgets);
      expect(
        find.byKey(Key('order-card-${unpaidDelivered.id}')),
        findsOneWidget,
      );
      expect(find.byKey(Key('order-card-${paidDelivered.id}')), findsNothing);

      // Delivered > Delivered & Payment Done shows paidDelivered
      await tester.tap(find.byKey(const Key('delivered-sub-paymentDone')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${paidDelivered.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${unpaidDelivered.id}')), findsNothing);

      // Main Payment Pending tab shows BOTH unpaidPending & unpaidDelivered (2 orders)
      await tester.tap(find.byKey(const Key('pipeline-tab-paymentPending')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${unpaidPending.id}')), findsOneWidget);
      expect(
        find.byKey(Key('order-card-${unpaidDelivered.id}')),
        findsOneWidget,
      );
      expect(find.byKey(Key('order-card-${paidDelivered.id}')), findsNothing);

      // Completed tab shows paidDelivered (Delivered + Payment Done)
      await tester.tap(find.byKey(const Key('pipeline-tab-completed')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${paidDelivered.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${unpaidDelivered.id}')), findsNothing);
    },
  );

  testWidgets('renders cleanly on 375px mobile viewport without overflow', (
    tester,
  ) async {
    await createOrder(customerName: 'Mobile Buyer');
    await pumpTestApp(
      tester,
      const AdminOrdersScreen(),
      user: TestHarness.admin,
      size: const Size(375, 812),
    );
    expect(tester.takeException(), isNull);
  });
}
