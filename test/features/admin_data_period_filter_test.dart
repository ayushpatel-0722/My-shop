import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/features/admin/dashboard/admin_dashboard_screen.dart';
import 'package:myshop/features/admin/orders/admin_orders_screen.dart';
import 'package:myshop/features/admin/orders/order_pipeline_cubit.dart';
import 'package:myshop/features/admin/widgets/data_period_filter.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    AdminDataPeriodController.instance.reset();
    repo = TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() {
    AdminDataPeriodController.instance.reset();
    TestHarness.signOut();
  });

  Order makeOrder({
    required String id,
    required DateTime createdAt,
    String status = OrderStatus.pending,
    double totalAmount = 500,
    String customerName = 'Test Customer',
  }) {
    return Order(
      id: id,
      userId: 'u_test',
      customerName: customerName,
      companyId: TestHarness.admin.companyId,
      companyName: 'GreenLeaf Organics',
      items: const [
        OrderItem(
          productId: 'p1',
          qty: 1,
          unitPrice: 500,
          name: 'Organic Item',
        ),
      ],
      subtotal: totalAmount,
      deliveryCharge: 0,
      totalAmount: totalAmount,
      address: '12 Market Street',
      paymentMethod: PaymentMethod.cash,
      paymentStatus: PaymentStatus.pending,
      orderStatus: status,
      createdAt: createdAt,
    );
  }

  testWidgets(
    'Order Pipeline defaults to Last 30 Days and filters older orders until period is increased',
    (tester) async {
      final now = DateTime.now();
      final recent = makeOrder(
        id: 'ord-recent-10d',
        createdAt: now.subtract(const Duration(days: 10)),
        customerName: 'Recent Buyer',
      );
      final older45 = makeOrder(
        id: 'ord-older-45d',
        createdAt: now.subtract(const Duration(days: 45)),
        customerName: 'Older 45d Buyer',
      );
      final older75 = makeOrder(
        id: 'ord-older-75d',
        createdAt: now.subtract(const Duration(days: 75)),
        customerName: 'Older 75d Buyer',
      );
      repo.seedOrder(recent);
      repo.seedOrder(older45);
      repo.seedOrder(older75);

      await pumpTestApp(
        tester,
        const AdminOrdersScreen(),
        user: TestHarness.admin,
      );

      expect(find.byKey(const Key('data-period-filter-btn')), findsOneWidget);
      expect(find.text('Last 30 Days'), findsOneWidget);
      expect(find.byKey(Key('order-card-${recent.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${older45.id}')), findsNothing);
      expect(find.byKey(Key('order-card-${older75.id}')), findsNothing);

      // Open Select Data Period dialog and validate invalid inputs.
      await tester.tap(find.byKey(const Key('data-period-filter-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Select Data Period'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('data-period-input')), '0');
      await tester.tap(find.byKey(const Key('data-period-apply-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Number of days must be at least 1.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('data-period-input')), '-5');
      await tester.tap(find.byKey(const Key('data-period-apply-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Number of days must be at least 1.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('data-period-input')),
        '5000',
      );
      await tester.tap(find.byKey(const Key('data-period-apply-btn')));
      await tester.pumpAndSettle();
      expect(
        find.text('Maximum supported period is 3650 days.'),
        findsOneWidget,
      );

      // Apply 60 days: 45d order appears, 75d order stays excluded.
      await tester.enterText(find.byKey(const Key('data-period-input')), '60');
      await tester.tap(find.byKey(const Key('data-period-apply-btn')));
      await tester.pumpAndSettle();

      expect(find.text('Last 60 Days'), findsOneWidget);
      expect(find.byKey(Key('order-card-${recent.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${older45.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${older75.id}')), findsNothing);
    },
  );

  testWidgets(
    'AdminDashboardScreen defaults to Last 30 Days, shows empty state when empty, and updates on period change',
    (tester) async {
      final now = DateTime.now();
      final oldOrder = makeOrder(
        id: 'ord-dash-50d',
        createdAt: now.subtract(const Duration(days: 50)),
        totalAmount: 1200,
      );
      repo.seedOrder(oldOrder);

      await pumpTestApp(
        tester,
        const AdminDashboardScreen(),
        user: TestHarness.admin,
      );

      expect(find.byKey(const Key('data-period-filter-btn')), findsOneWidget);
      expect(find.text('Last 30 Days'), findsOneWidget);
      expect(
        find.text('No data available for the selected period.'),
        findsOneWidget,
      );

      // Change period to 90 days via dialog.
      await tester.tap(find.byKey(const Key('data-period-filter-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('data-period-input')), '90');
      await tester.tap(find.byKey(const Key('data-period-apply-btn')));
      await tester.pumpAndSettle();

      expect(find.text('Last 90 Days'), findsOneWidget);
      expect(find.text('Selected Period · Last 90 Days'), findsOneWidget);
      expect(
        find.text('No data available for the selected period.'),
        findsNothing,
      );
    },
  );

  test(
    'OrderPipelineCubit ignores stale changes and shares period controller',
    () async {
      final now = DateTime.now();
      repo.seedOrder(
        makeOrder(
          id: 'ord-10d',
          createdAt: now.subtract(const Duration(days: 10)),
        ),
      );
      repo.seedOrder(
        makeOrder(
          id: 'ord-60d',
          createdAt: now.subtract(const Duration(days: 60)),
        ),
      );

      final cubit = OrderPipelineCubit(companyId: TestHarness.admin.companyId)
        ..start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cubit.state.period.days, 30);
      expect(cubit.state.orders.map((o) => o.id), ['ord-10d']);

      // Rapid period changes: 60 -> 90 -> 30; final state must match 30 days.
      AdminDataPeriodController.instance.setDays(60);
      AdminDataPeriodController.instance.setDays(90);
      AdminDataPeriodController.instance.setDays(30);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(cubit.state.period.days, 30);
      expect(cubit.state.orders.map((o) => o.id), ['ord-10d']);

      AdminDataPeriodController.instance.setDays(90);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(cubit.state.period.days, 90);
      expect(
        cubit.state.orders.map((o) => o.id),
        containsAll(['ord-10d', 'ord-60d']),
      );

      await cubit.close();
    },
  );
}
