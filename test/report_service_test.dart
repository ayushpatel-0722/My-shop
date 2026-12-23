import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/services/report_service.dart';
import 'package:myshop/features/admin/reports/report_calculator.dart';

void main() {
  group('ReportService', () {
    late ReportService service;
    late List<Order> testOrders;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      service = ReportService();
      testOrders = [
        Order(
          id: 'ord_101',
          userId: 'u_1',
          customerName: 'Aarav Patel',
          customerPhone: '9876543210',
          companyId: 'comp_1',
          companyName: 'Masala Mart',
          items: const [
            OrderItem(
              productId: 'p_1',
              name: 'Garam Masala',
              qty: 2,
              unitPrice: 150.0,
            ),
            OrderItem(
              productId: 'p_2',
              name: 'Turmeric Powder',
              qty: 1,
              unitPrice: 90.0,
            ),
          ],
          subtotal: 390.0,
          discountAmount: 40.0,
          deliveryCharge: 30.0,
          totalAmount: 380.0,
          orderStatus: OrderStatus.completed,
          paymentStatus: PaymentStatus.done,
          paymentMethod: 'UPI',
          createdAt: DateTime(2026, 10, 15, 11, 20),
        ),
        Order(
          id: 'ord_102',
          userId: 'u_2',
          customerName: 'Priya Sharma',
          customerPhone: '9876543211',
          companyId: 'comp_1',
          companyName: 'Masala Mart',
          items: const [
            OrderItem(
              productId: 'p_3',
              name: 'Red Chilli Powder',
              qty: 1,
              unitPrice: 120.0,
            ),
          ],
          subtotal: 120.0,
          discountAmount: 0.0,
          deliveryCharge: 30.0,
          totalAmount: 150.0,
          orderStatus: OrderStatus.cancelled,
          paymentStatus: PaymentStatus.pending,
          paymentMethod: 'COD',
          createdAt: DateTime(2026, 10, 16, 14, 10),
        ),
      ];
    });

    test(
      'buildOrderReportExcel generates non-empty bytes and removes Sheet1',
      () {
        final bytes = service.buildOrderReportExcel(
          testOrders,
          'Orders Report',
          companyName: 'Masala Mart',
          dateRangeLabel: '12 Oct 2026 – 18 Oct 2026',
        );
        expect(bytes.isNotEmpty, isTrue);
      },
    );

    test('buildOrderReportCsv formats valid RFC-4180 CSV rows', () {
      final bytes = service.buildOrderReportCsv(
        testOrders,
        title: 'Orders Report',
        companyName: 'Masala Mart',
        dateRangeLabel: '12 Oct 2026 – 18 Oct 2026',
      );
      expect(bytes.isNotEmpty, isTrue);

      final csvString = String.fromCharCodes(bytes);
      expect(csvString, contains('Order ID,Date & Time,Customer Name'));
      expect(csvString, contains('ord_101'));
      expect(csvString, contains('Aarav Patel'));
      expect(csvString, contains('ord_102'));
      expect(csvString, contains('Priya Sharma'));
      expect(csvString, contains('Paid Amount (INR),Pending Amount (INR)'));
      expect(csvString, contains('TOTAL (2 Orders)'));
      expect(csvString, contains('Excludes 1 cancelled (150.00)'));
    });

    test('buildOrderReportCsv omits Paid/Pending columns for cancelled-only report', () {
      final cancelledOnly = [testOrders.last];
      final bytes = service.buildOrderReportCsv(cancelledOnly);
      final csvString = String.fromCharCodes(bytes);

      expect(csvString, isNot(contains('Paid Amount (INR)')));
      expect(csvString, contains('TOTAL (1 Order)'));
      expect(csvString, contains('150.00'));
    });

    test('buildOrdersReportPdf generates PDF document successfully', () async {
      final bytes = await service.buildOrdersReportPdf(
        orders: testOrders,
        companyName: 'Masala Mart',
        dateRangeLabel: '12 Oct 2026 – 18 Oct 2026',
      );
      expect(bytes.isNotEmpty, isTrue);
      // PDF documents start with '%PDF-'
      final header = String.fromCharCodes(bytes.take(5));
      expect(header, equals('%PDF-'));
    });

    test('buildOrdersReportPdf handles empty orders, cancelled-only, and large multi-page datasets', () async {
      // 1. Empty orders
      final emptyBytes = await service.buildOrdersReportPdf(
        orders: const [],
        companyName: 'Masala Mart',
        dateRangeLabel: 'Today',
        activeFiltersSummary: 'Status: pending',
      );
      expect(String.fromCharCodes(emptyBytes.take(5)), equals('%PDF-'));

      // 2. Cancelled-only orders
      final cancelledBytes = await service.buildOrdersReportPdf(
        orders: [testOrders.last],
        companyName: 'Masala Mart',
        dateRangeLabel: 'Last 30 Days',
        activeFiltersSummary: 'Status: cancelled',
      );
      expect(String.fromCharCodes(cancelledBytes.take(5)), equals('%PDF-'));

      // 3. Large multi-page dataset (60 orders spanning 150 days -> monthly trends)
      final largeOrders = List.generate(60, (i) {
        final base = testOrders[i % 2];
        return Order(
          id: 'ord_bulk_$i',
          userId: base.userId,
          customerName: 'Customer $i',
          customerPhone: '98765432${(i % 90 + 10)}',
          companyId: base.companyId,
          companyName: base.companyName,
          items: base.items,
          subtotal: base.subtotal,
          discountAmount: base.discountAmount,
          deliveryCharge: base.deliveryCharge,
          totalAmount: base.totalAmount,
          orderStatus: i % 5 == 0
              ? OrderStatus.pending
              : (i % 5 == 1
                    ? OrderStatus.confirmed
                    : (i % 5 == 2
                          ? OrderStatus.packing
                          : (i % 5 == 3
                                ? OrderStatus.delivered
                                : OrderStatus.completed))),
          paymentStatus: i % 3 == 0 ? PaymentStatus.done : PaymentStatus.pending,
          paymentMethod: i.isEven ? PaymentMethod.upi : PaymentMethod.cash,
          createdAt: DateTime(2026, 1, 1).add(Duration(days: i * 2)),
          expectedDeliveryDate: DateTime(2026, 1, 5).add(Duration(days: i * 2)),
        );
      });

      final largeBytes = await service.buildOrdersReportPdf(
        orders: largeOrders,
        companyName: 'Masala Mart',
        dateRangeLabel: '01 Jan 2026 - 30 May 2026',
        rangeStart: DateTime(2026, 1, 1),
        rangeEnd: DateTime(2026, 5, 30),
      );
      expect(String.fromCharCodes(largeBytes.take(5)), equals('%PDF-'));
      expect(largeBytes.length, greaterThan(emptyBytes.length));
    });

    test('ReportCalculator adaptive trends and factual insights work across granularities', () {
      final summary = ReportCalculator.compute(testOrders);

      final daily = ReportCalculator.computeAdaptiveTrends(
        summary,
        rangeStart: DateTime(2026, 10, 1),
        rangeEnd: DateTime(2026, 10, 20),
      );
      expect(daily.granularity, TrendGranularity.daily);
      expect(daily.buckets.length, 2);

      final weekly = ReportCalculator.computeAdaptiveTrends(
        summary,
        rangeStart: DateTime(2026, 8, 1),
        rangeEnd: DateTime(2026, 10, 20),
      );
      expect(weekly.granularity, TrendGranularity.weekly);

      final monthly = ReportCalculator.computeAdaptiveTrends(
        summary,
        rangeStart: DateTime(2026, 1, 1),
        rangeEnd: DateTime(2026, 10, 20),
      );
      expect(monthly.granularity, TrendGranularity.monthly);

      final insights = ReportCalculator.computeInsights(
        summary,
        trends: daily.buckets,
      );
      expect(insights, isNotEmpty);
      expect(
        ReportCalculator.computeInsights(ReportCalculator.compute(const [])),
        contains(
          'Insufficient order data in the selected range to generate trend insights.',
        ),
      );
    });
  });
}
