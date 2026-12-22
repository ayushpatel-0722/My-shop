import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/features/admin/orders/order_filter_config.dart';
import 'package:myshop/features/admin/orders/order_pipeline_cubit.dart';
import 'package:myshop/features/admin/orders/order_pipeline_screens.dart';
import 'package:myshop/features/admin/widgets/data_period_filter.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    AdminDataPeriodController.instance.reset();
    await AdminOrderPipelineManager.instance.reset();
    repo = TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() async {
    await AdminOrderPipelineManager.instance.reset();
    AdminDataPeriodController.instance.reset();
    TestHarness.signOut();
  });

  Order makeOrder({
    required String id,
    required DateTime createdAt,
    String status = OrderStatus.pending,
    String paymentStatus = PaymentStatus.pending,
    String? cancellationReason,
  }) {
    return Order(
      id: id,
      userId: 'u1',
      customerName: 'Buyer $id',
      companyId: TestHarness.admin.companyId,
      companyName: 'GreenLeaf Organics',
      items: const [
        OrderItem(
          productId: 'p1',
          qty: 1,
          unitPrice: 100,
          name: 'Turmeric Powder',
        ),
      ],
      subtotal: 100,
      deliveryCharge: 0,
      totalAmount: 100,
      address: '101 Main St',
      paymentMethod: PaymentMethod.cash,
      paymentStatus: paymentStatus,
      amountPaid: paymentStatus == PaymentStatus.done ? 100 : 0,
      orderStatus: status,
      cancellationReason: cancellationReason,
      createdAt: createdAt,
    );
  }

  testWidgets(
    'Smart filters: each screen renders only its relevant filter controls',
    (tester) async {
      // Completed Orders: NO payment method or payment status filters
      await pumpTestApp(
        tester,
        const CompletedOrdersScreen(),
        user: TestHarness.admin,
      );
      expect(find.byKey(const Key('order-search-field')), findsOneWidget);
      expect(find.byKey(const Key('order-sort-filter')), findsOneWidget);
      expect(
        find.byKey(const Key('order-payment-method-filter')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('order-payment-status-filter')),
        findsNothing,
      );

      // Pending Orders: NO payment method or payment status filters
      await pumpTestApp(
        tester,
        const PendingOrdersScreen(),
        user: TestHarness.admin,
      );
      expect(
        find.byKey(const Key('order-payment-method-filter')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('order-payment-status-filter')),
        findsNothing,
      );

      // Delivered Orders: Payment Method YES on Payment Pending, NO on Payment Done
      await pumpTestApp(
        tester,
        const DeliveredOrdersScreen(),
        user: TestHarness.admin,
      );
      expect(
        find.byKey(const Key('order-payment-method-filter')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('order-payment-status-filter')),
        findsNothing,
      );

      await tester.tap(find.textContaining('Payment Done'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('order-payment-method-filter')),
        findsNothing,
      );

      // Payment Pending: BOTH Payment Method and Payment Status YES
      await pumpTestApp(
        tester,
        const PaymentPendingOrdersScreen(),
        user: TestHarness.admin,
      );
      expect(
        find.byKey(const Key('order-payment-method-filter')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('order-payment-status-filter')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Cancelled Orders searches by cancellationReason and hides payment filters',
    (tester) async {
      final now = DateTime.now();
      final o1 = makeOrder(
        id: 'ord-c1',
        createdAt: now.subtract(const Duration(hours: 2)),
        status: OrderStatus.cancelled,
        cancellationReason: 'Customer changed address',
      );
      final o2 = makeOrder(
        id: 'ord-c2',
        createdAt: now.subtract(const Duration(hours: 1)),
        status: OrderStatus.cancelled,
        cancellationReason: 'Item out of stock',
      );
      repo.seedOrder(o1);
      repo.seedOrder(o2);

      await pumpTestApp(
        tester,
        const CancelledOrdersScreen(),
        user: TestHarness.admin,
      );
      expect(
        find.byKey(const Key('order-payment-method-filter')),
        findsNothing,
      );
      expect(find.byKey(Key('order-card-${o1.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${o2.id}')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('order-search-field')),
        'out of stock',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('order-card-${o1.id}')), findsNothing);
      expect(find.byKey(Key('order-card-${o2.id}')), findsOneWidget);
    },
  );

  test('Lazy loading, caching, and pagination load 20 orders per page and only requested screens', () async {
    final now = DateTime.now();
    for (var i = 0; i < 25; i++) {
      repo.seedOrder(
        makeOrder(
          id: 'ord-p-$i',
          createdAt: now.subtract(Duration(minutes: i + 1)),
          status: OrderStatus.pending,
        ),
      );
    }
    repo.seedOrder(
      makeOrder(
        id: 'ord-done-1',
        createdAt: now.subtract(const Duration(minutes: 5)),
        status: OrderStatus.completed,
        paymentStatus: PaymentStatus.done,
      ),
    );

    final cubit = OrderPipelineCubit(companyId: TestHarness.admin.companyId)
      ..initLazy();
    addTearDown(cubit.close);

    // Before any screen opens: zero fetches
    expect(cubit.fetchCountFor(OrderScreenType.pending), 0);
    expect(cubit.fetchCountFor(OrderScreenType.completed), 0);

    // Open Pending Orders -> loads first 20 only
    await cubit.ensureScreenLoaded(OrderScreenType.pending);
    expect(cubit.fetchCountFor(OrderScreenType.pending), 1);
    expect(cubit.fetchCountFor(OrderScreenType.completed), 0);
    expect(cubit.state.orders.length, 20);
    expect(cubit.state.stateFor(OrderScreenType.pending).hasMore, isTrue);

    // Calling ensureScreenLoaded again uses cache (no duplicate fetch)
    await cubit.ensureScreenLoaded(OrderScreenType.pending);
    expect(cubit.fetchCountFor(OrderScreenType.pending), 1);

    // Load next page -> loads remaining 5 without duplicates
    await cubit.loadMoreForScreen(OrderScreenType.pending);
    expect(cubit.state.orders.length, 25);
    expect(cubit.state.stateFor(OrderScreenType.pending).hasMore, isFalse);

    // Period change invalidates cache & refreshes active screen only
    AdminDataPeriodController.instance.setDays(60);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(cubit.fetchCountFor(OrderScreenType.pending), 2);
    expect(cubit.fetchCountFor(OrderScreenType.completed), 0);
  });
}
