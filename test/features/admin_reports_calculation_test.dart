import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/report_date_range.dart';
import 'package:myshop/features/admin/reports/admin_reports_screen.dart';
import 'package:myshop/features/admin/reports/report_calculator.dart';

import '../helpers/test_harness.dart';

Order _makeOrder({
  required String id,
  required String orderStatus,
  required String paymentStatus,
  String paymentMethod = PaymentMethod.cash,
  double totalAmount = 100.0,
  double? amountPaid,
  String customerName = 'Customer',
  String customerPhone = '9000000001',
  String companyId = 'comp_1',
  String companyName = 'Shop One',
  DateTime? createdAt,
}) {
  return Order(
    id: id,
    userId: 'u_1',
    customerName: customerName,
    customerPhone: customerPhone,
    companyId: companyId,
    companyName: companyName,
    items: [
      OrderItem(
        productId: 'p_1',
        name: 'Item $id',
        qty: 1,
        unitPrice: totalAmount,
      ),
    ],
    subtotal: totalAmount,
    discountAmount: 0,
    deliveryCharge: 0,
    totalAmount: totalAmount,
    amountPaid: amountPaid,
    orderStatus: orderStatus,
    paymentStatus: paymentStatus,
    paymentMethod: paymentMethod,
    createdAt: createdAt ?? DateTime(2026, 5, 10, 10, 30),
  );
}

void main() {
  group('ReportCalculator.compute', () {
    test('calculates all 7 order categories accurately and excludes cancelled from revenue', () {
      final orders = [
        _makeOrder(
          id: 'o_pending',
          orderStatus: OrderStatus.pending,
          paymentStatus: PaymentStatus.pending,
          paymentMethod: PaymentMethod.cash,
          totalAmount: 150.25,
        ),
        _makeOrder(
          id: 'o_confirmed',
          orderStatus: OrderStatus.confirmed,
          paymentStatus: PaymentStatus.pending,
          paymentMethod: PaymentMethod.upi,
          totalAmount: 200.50,
        ),
        _makeOrder(
          id: 'o_packing',
          orderStatus: OrderStatus.packing,
          paymentStatus: PaymentStatus.done,
          paymentMethod: PaymentMethod.upi,
          totalAmount: 300.00,
        ),
        _makeOrder(
          id: 'o_ready',
          orderStatus: OrderStatus.ready,
          paymentStatus: PaymentStatus.pending,
          paymentMethod: PaymentMethod.cash,
          totalAmount: 100.00,
        ),
        _makeOrder(
          id: 'o_on_the_way',
          orderStatus: OrderStatus.onTheWay,
          paymentStatus: PaymentStatus.pending,
          paymentMethod: PaymentMethod.cash,
          totalAmount: 50.00,
        ),
        _makeOrder(
          id: 'o_delivered_unpaid',
          orderStatus: OrderStatus.delivered,
          paymentStatus: PaymentStatus.pending,
          paymentMethod: PaymentMethod.cash,
          totalAmount: 400.00,
        ),
        _makeOrder(
          id: 'o_completed',
          orderStatus: OrderStatus.completed,
          paymentStatus: PaymentStatus.done,
          paymentMethod: PaymentMethod.cash,
          totalAmount: 500.75,
        ),
        _makeOrder(
          id: 'o_cancelled',
          orderStatus: OrderStatus.cancelled,
          paymentStatus: PaymentStatus.failed,
          paymentMethod: PaymentMethod.upi,
          totalAmount: 999.00,
          amountPaid: 999.00,
        ),
      ];

      final summary = ReportCalculator.compute(orders);

      expect(summary.totalOrders, 8);
      // Total Order Value excludes cancelled (150.25 + 200.50 + 300 + 100 + 50 + 400 + 500.75 = 1701.50)
      expect(summary.totalOrderValue, 1701.50);
      expect(summary.cancelledOrderValue, 999.00);

      // Payments Received = 300 (o_packing) + 500.75 (o_completed) = 800.75
      expect(summary.paymentsReceived, 800.75);
      // Pending Payment = 1701.50 - 800.75 = 900.75
      expect(summary.totalPendingPayment, 900.75);
      expect(summary.upiReceived, 300.00);
      expect(summary.cashReceived, 500.75);

      expect(summary.pending.count, 1);
      expect(summary.pending.totalOrderAmount, 150.25);
      expect(summary.pending.pendingAmount, 150.25);

      expect(summary.confirmed.count, 1);
      expect(summary.confirmed.totalOrderAmount, 200.50);

      expect(summary.onProgress.count, 3);
      expect(summary.onProgress.totalOrderAmount, 450.00);
      expect(summary.onProgress.paidAmount, 300.00);
      expect(summary.onProgress.pendingAmount, 150.00);

      expect(summary.delivered.count, 1);
      expect(summary.delivered.totalOrderAmount, 400.00);
      expect(summary.delivered.pendingAmount, 400.00);

      // Payment Pending across non-cancelled lifecycle orders:
      // o_pending, o_confirmed, o_ready, o_on_the_way, o_delivered_unpaid
      expect(summary.paymentPending.count, 5);
      expect(summary.paymentPending.pendingAmount, 900.75);

      expect(summary.completed.count, 1);
      expect(summary.completed.totalOrderAmount, 500.75);

      expect(summary.cancelled.count, 1);
      expect(summary.cancelled.paymentApplicable, isFalse);
      expect(summary.cancelled.paidAmount, 0);
      expect(summary.cancelled.pendingAmount, 0);
    });

    test(
      'deduplicates orders by id and handles partial payments accurately',
      () {
        final partialOrder = _makeOrder(
          id: 'o_partial',
          orderStatus: OrderStatus.delivered,
          paymentStatus: PaymentStatus.pending,
          paymentMethod: PaymentMethod.upi,
          totalAmount: 1000.00,
          amountPaid: 350.25,
        );
        final duplicatePartial = _makeOrder(
          id: 'o_partial',
          orderStatus: OrderStatus.delivered,
          paymentStatus: PaymentStatus.pending,
          paymentMethod: PaymentMethod.upi,
          totalAmount: 1000.00,
          amountPaid: 350.25,
        );
        final failedOrder = _makeOrder(
          id: 'o_failed',
          orderStatus: OrderStatus.pending,
          paymentStatus: PaymentStatus.failed,
          paymentMethod: PaymentMethod.upi,
          totalAmount: 250.00,
          amountPaid: 250.00,
        );

        final summary = ReportCalculator.compute([
          partialOrder,
          duplicatePartial,
          failedOrder,
        ]);

        expect(summary.totalOrders, 2);
        expect(summary.totalOrderValue, 1250.00);
        expect(summary.paymentsReceived, 350.25);
        expect(summary.totalPendingPayment, 899.75);
        expect(summary.partiallyPaidOrdersCount, 1);
        expect(summary.failedPaymentOrdersCount, 1);
        expect(summary.paymentPendingOrdersCount, 1);
      },
    );

    test('ReportDateRange.fromPreset computes today, yesterday, and thisMonth bounds', () {
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);

      final today = ReportDateRange.fromPreset(ReportDatePreset.today);
      expect(today.label, 'Today');
      expect(today.startDate, todayStart);
      expect(today.endDate.day, now.day);

      final yesterday = ReportDateRange.fromPreset(ReportDatePreset.yesterday);
      final expectedYesterday = todayStart.subtract(const Duration(days: 1));
      expect(yesterday.label, 'Yesterday');
      expect(yesterday.startDate, expectedYesterday);
      expect(yesterday.endDate.day, expectedYesterday.day);

      final thisMonth = ReportDateRange.fromPreset(ReportDatePreset.thisMonth);
      expect(thisMonth.label, 'This Month');
      expect(thisMonth.startDate, DateTime(now.year, now.month, 1));
    });
  });

  group('AdminReportsScreen widget tests', () {
    late MockAppRepository repo;

    setUp(() {
      TestHarness.setupPlatformChannels();
      repo = TestHarness.bootServiceLocator();
      TestHarness.signIn(TestHarness.admin);
    });

    tearDown(() => TestHarness.signOut());

    testWidgets(
      'displays Pending Orders card and filters list on tap, search, and payment filters',
      (tester) async {
        final now = DateTime.now();
        await repo.placeOrder(
          _makeOrder(
            id: 'ord_pend_1',
            orderStatus: OrderStatus.pending,
            paymentStatus: PaymentStatus.pending,
            paymentMethod: PaymentMethod.cash,
            totalAmount: 1200.0,
            customerName: 'Aarav Pending',
            companyId: TestHarness.admin.companyId,
            companyName: 'Electronics',
            createdAt: now,
          ),
        );
        await repo.placeOrder(
          _makeOrder(
            id: 'ord_comp_1',
            orderStatus: OrderStatus.completed,
            paymentStatus: PaymentStatus.done,
            paymentMethod: PaymentMethod.upi,
            totalAmount: 2500.0,
            customerName: 'Diya Completed',
            companyId: TestHarness.admin.companyId,
            companyName: 'Electronics',
            createdAt: now,
          ),
        );

        await pumpTestApp(tester, const AdminReportsScreen());
        await tester.pumpAndSettle();

        final pendingCard = find.byKey(const Key('report-cat-pending'));
        expect(pendingCard, findsOneWidget);
        expect(
          find.descendant(of: pendingCard, matching: find.text('1')),
          findsOneWidget,
        );

        // Tap Pending Orders card to filter the order list
        await tester.ensureVisible(pendingCard);
        await tester.tap(pendingCard);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Aarav Pending'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Aarav Pending'), findsOneWidget);
        expect(find.text('Diya Completed'), findsNothing);

        // Clear filters and search for Diya
        await tester.scrollUntilVisible(
          find.byKey(const Key('report-clear-filters-btn')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('report-clear-filters-btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('report-search-field')),
          'Diya',
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Diya Completed'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Diya Completed'), findsOneWidget);
        expect(find.text('Aarav Pending'), findsNothing);
      },
    );

    testWidgets(
      'displays bottom Total row and recalculates totals dynamically across filters including Cancelled',
      (tester) async {
        final now = DateTime.now();
        await repo.placeOrder(
          _makeOrder(
            id: 'ord_tot_1',
            orderStatus: OrderStatus.pending,
            paymentStatus: PaymentStatus.pending,
            paymentMethod: PaymentMethod.cash,
            totalAmount: 2000.0,
            customerName: 'Customer A',
            companyId: TestHarness.admin.companyId,
            companyName: 'Electronics',
            createdAt: now,
          ),
        );
        await repo.placeOrder(
          _makeOrder(
            id: 'ord_tot_2',
            orderStatus: OrderStatus.confirmed,
            paymentStatus: PaymentStatus.pending,
            paymentMethod: PaymentMethod.upi,
            totalAmount: 3000.0,
            amountPaid: 1000.0,
            customerName: 'Customer B',
            companyId: TestHarness.admin.companyId,
            companyName: 'Electronics',
            createdAt: now,
          ),
        );
        await repo.placeOrder(
          _makeOrder(
            id: 'ord_tot_3',
            orderStatus: OrderStatus.cancelled,
            paymentStatus: PaymentStatus.failed,
            paymentMethod: PaymentMethod.upi,
            totalAmount: 900.0,
            customerName: 'Customer C',
            companyId: TestHarness.admin.companyId,
            companyName: 'Electronics',
            createdAt: now,
          ),
        );

        await pumpTestApp(tester, const AdminReportsScreen());
        await tester.pumpAndSettle();

        final totalRow = find.byKey(const Key('report-table-total-row'));
        await tester.scrollUntilVisible(
          totalRow,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(totalRow, findsOneWidget);
        expect(
          find.descendant(
            of: totalRow,
            matching: find.text('TOTAL (3 Orders)'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('report-bottom-totals-summary')),
          findsOneWidget,
        );

        // Filter to Cancelled Orders and verify payment columns are omitted
        await tester.scrollUntilVisible(
          find.byKey(const Key('report-cat-cancelled')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('report-cat-cancelled')));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          totalRow,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.descendant(of: totalRow, matching: find.text('TOTAL (1 Order)')),
          findsOneWidget,
        );
        expect(find.text('Paid Amount'), findsNothing);
        expect(find.text('Pending Amount'), findsNothing);
      },
    );

    testWidgets('shows empty state when no orders exist in selected period', (
      tester,
    ) async {
      await pumpTestApp(tester, const AdminReportsScreen());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('report-charts-empty')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('No orders placed in this period'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('No orders placed in this period'), findsOneWidget);
    });
  });
}
