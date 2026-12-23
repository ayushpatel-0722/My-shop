import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/core/utils/formatters.dart';
import 'package:myshop/features/admin/dashboard/admin_dashboard_screen.dart';
import 'package:myshop/features/admin/orders/order_pipeline_cubit.dart';
import 'package:myshop/features/admin/orders/order_pipeline_screens.dart';
import 'package:myshop/features/admin/shop/admin_shop_settings_screen.dart';
import 'package:myshop/features/admin/widgets/data_period_filter.dart';
import 'package:myshop/features/checkout/tracking/order_tracking_screen.dart';
import 'package:myshop/features/checkout/tracking/orders_screen.dart';

import '../helpers/test_harness.dart';

class _FailingConfirmRepo extends MockAppRepository {
  bool failNextConfirm = false;

  @override
  Future<void> updateOrderStatus(
    String orderId,
    String status, {
    String companyId = '',
    String? cancellationReason,
    DateTime? expectedDeliveryDate,
  }) async {
    if (failNextConfirm) {
      failNextConfirm = false;
      throw StateError('Server error');
    }
    return super.updateOrderStatus(
      orderId,
      status,
      companyId: companyId,
      cancellationReason: cancellationReason,
      expectedDeliveryDate: expectedDeliveryDate,
    );
  }
}

void main() {
  late _FailingConfirmRepo repo;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    AdminDataPeriodController.instance.reset();
    await AdminOrderPipelineManager.instance.reset();
    repo = _FailingConfirmRepo();
    ServiceLocator.instance.repository = repo;
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() async {
    await AdminOrderPipelineManager.instance.reset();
    AdminDataPeriodController.instance.reset();
    TestHarness.signOut();
  });

  testWidgets(
    'Shop Edit removes Packing Time, converts stored minutes to days, and saves days as minutes',
    (tester) async {
      final existing = await repo.company(TestHarness.admin.companyId);
      await repo.updateCompanyDetails(
        existing!.copyWith(deliveryMinutes: 7200),
      );

      await pumpTestApp(
        tester,
        const AdminShopSettingsScreen(),
        user: TestHarness.admin,
      );

      expect(find.byKey(const Key('shop-handling-field')), findsNothing);
      expect(find.byKey(const Key('shop-delivery-days-field')), findsOneWidget);
      expect(find.text('Delivery Time (Days)'), findsOneWidget);
      final field = tester.widget<TextFormField>(
        find.byKey(const Key('shop-delivery-days-field')),
      );
      expect(field.controller!.text, '5');

      await tester.ensureVisible(
        find.byKey(const Key('shop-delivery-days-field')),
      );
      await tester.enterText(
        find.byKey(const Key('shop-delivery-days-field')),
        '3',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('shop-save-button')));
      await tester.tap(find.byKey(const Key('shop-save-button')));
      await tester.pumpAndSettle();

      final updated = await repo.company(TestHarness.admin.companyId);
      expect(updated!.deliveryMinutes, 4320);
      expect(updated.handlingMinutes, existing.handlingMinutes);
    },
  );

  testWidgets(
    'Admin Pending confirmation dialog picks Expected Delivery Date, handles Cancel & API failure, and saves on Confirm',
    (tester) async {
      final existing = await repo.company(TestHarness.admin.companyId);
      await repo.updateCompanyDetails(
        existing!.copyWith(deliveryMinutes: 2880),
      );

      final placed = await repo.placeOrder(
        Order(
          id: '',
          userId: 'u_cust',
          customerName: 'Riya Shah',
          companyId: TestHarness.admin.companyId,
          companyName: 'GreenLeaf Organics',
          items: const [
            OrderItem(
              productId: 'p1',
              qty: 1,
              unitPrice: 180,
              name: 'Organic Ghee',
            ),
          ],
          subtotal: 180,
          deliveryCharge: 0,
          totalAmount: 180,
          address: '42 Ring Road',
          paymentMethod: PaymentMethod.cash,
          paymentStatus: PaymentStatus.pending,
          orderStatus: OrderStatus.pending,
        ),
      );

      await pumpTestApp(
        tester,
        const PendingOrdersScreen(),
        user: TestHarness.admin,
      );

      // Tap Confirm -> opens dialog with Expected Delivery Date (default = today + 2 days)
      await tester.tap(find.byKey(Key('order-advance-${placed.id}')));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      final defaultDate = DateTime(
        now.year,
        now.month,
        now.day,
      ).add(const Duration(days: 2));
      expect(
        find.byKey(const Key('confirm-expected-delivery-date-field')),
        findsOneWidget,
      );
      expect(
        find.text(formatExpectedDeliveryDate(defaultDate)),
        findsOneWidget,
      );

      // Cancel does not confirm
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${placed.id}')), findsOneWidget);

      // Re-open, simulate API failure -> dialog stays open with error
      await tester.tap(find.byKey(Key('order-advance-${placed.id}')));
      await tester.pumpAndSettle();
      repo.failNextConfirm = true;

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm').last);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('confirm-expected-delivery-date-field')),
        findsOneWidget,
      );
      expect(find.textContaining('Server error'), findsOneWidget);

      // Retry Confirm -> succeeds and saves expectedDeliveryDate
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm').last);
      await tester.pumpAndSettle();

      expect(find.byKey(Key('order-card-${placed.id}')), findsNothing);
      final savedOrder = await repo.order(
        placed.id,
        companyId: TestHarness.admin.companyId,
      );
      expect(savedOrder!.orderStatus, OrderStatus.confirmed);
      expect(savedOrder.expectedDeliveryDate, defaultDate);
    },
  );

  testWidgets(
    'User OrderTrackingScreen and OrdersScreen display Expected Delivery Date when present',
    (tester) async {
      final expected = DateTime(2027, 1, 15);
      final confirmed = Order(
        id: 'ord-user-exp-1',
        userId: TestHarness.shopper.id,
        customerName: TestHarness.shopper.name,
        companyId: TestHarness.admin.companyId,
        companyName: 'GreenLeaf Organics',
        items: const [
          OrderItem(
            productId: 'p1',
            qty: 1,
            unitPrice: 180,
            name: 'Organic Ghee',
          ),
        ],
        subtotal: 180,
        deliveryCharge: 0,
        totalAmount: 180,
        address: '42 Ring Road',
        paymentMethod: PaymentMethod.cash,
        paymentStatus: PaymentStatus.pending,
        orderStatus: OrderStatus.confirmed,
        expectedDeliveryDate: expected,
        createdAt: DateTime.now(),
      );
      repo.seedOrder(confirmed);

      await pumpTestApp(
        tester,
        OrderTrackingScreen(
          orderId: confirmed.id,
          companyId: confirmed.companyId,
        ),
        user: TestHarness.shopper,
      );

      expect(
        find.byKey(const Key('tracking-expected-delivery-date')),
        findsOneWidget,
      );
      expect(find.text('Expected Delivery Date'), findsOneWidget);
      expect(find.text(formatExpectedDeliveryDate(expected)), findsOneWidget);

      await pumpTestApp(
        tester,
        const OrdersScreen(),
        user: TestHarness.shopper,
      );

      expect(
        find.textContaining(
          'Expected Delivery Date: ${formatExpectedDeliveryDate(expected)}',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'AdminDashboardScreen Pending order Confirm opens Expected Delivery Date dialog and saves date',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final existing = await repo.company(TestHarness.admin.companyId);
      await repo.updateCompanyDetails(
        existing!.copyWith(deliveryMinutes: 4320),
      );

      final placed = await repo.placeOrder(
        Order(
          id: '',
          userId: 'u_cust',
          customerName: 'Dashboard Buyer',
          companyId: TestHarness.admin.companyId,
          companyName: 'GreenLeaf Organics',
          items: const [
            OrderItem(
              productId: 'p1',
              qty: 1,
              unitPrice: 180,
              name: 'Organic Ghee',
            ),
          ],
          subtotal: 180,
          deliveryCharge: 0,
          totalAmount: 180,
          address: '42 Ring Road',
          paymentMethod: PaymentMethod.cash,
          paymentStatus: PaymentStatus.pending,
          orderStatus: OrderStatus.pending,
        ),
      );

      await pumpTestApp(
        tester,
        const AdminDashboardScreen(),
        user: TestHarness.admin,
      );

      await tester.ensureVisible(
        find.byKey(Key('dashboard-confirm-${placed.id}')),
      );
      await tester.tap(find.byKey(Key('dashboard-confirm-${placed.id}')));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      final defaultDate = DateTime(
        now.year,
        now.month,
        now.day,
      ).add(const Duration(days: 3));
      expect(
        find.byKey(const Key('confirm-expected-delivery-date-field')),
        findsOneWidget,
      );
      expect(
        find.text(formatExpectedDeliveryDate(defaultDate)),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm').last);
      await tester.pumpAndSettle();

      final savedOrder = await repo.order(
        placed.id,
        companyId: TestHarness.admin.companyId,
      );
      expect(savedOrder!.orderStatus, OrderStatus.confirmed);
      expect(savedOrder.expectedDeliveryDate, defaultDate);
    },
  );
}
