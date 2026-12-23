import 'package:intl/intl.dart';

import '../../../core/models/order.dart';
import '../orders/order_pipeline_cubit.dart';

/// Decimal-safe monetary breakdown for a single [Order].
class OrderFinancialBreakdown {
  const OrderFinancialBreakdown({
    required this.order,
    required this.totalAmount,
    required this.paidAmount,
    required this.pendingAmount,
    required this.isPartiallyPaid,
  });

  final Order order;
  final double totalAmount;
  final double paidAmount;
  final double pendingAmount;
  final bool isPartiallyPaid;
}

/// Summary metrics for a single order category (e.g. Pending, Confirmed, etc.).
class CategoryReportMetrics {
  const CategoryReportMetrics({
    required this.label,
    required this.count,
    required this.totalOrderAmount,
    required this.paidAmount,
    required this.pendingAmount,
    this.paymentApplicable = true,
  });

  final String label;
  final int count;
  final double totalOrderAmount;
  final double paidAmount;
  final double pendingAmount;
  final bool paymentApplicable;
}

/// Daily bucket for trend charts.
class DailyReportTrend {
  const DailyReportTrend({
    required this.date,
    required this.orderCount,
    required this.revenue,
  });

  final DateTime date;
  final int orderCount;
  final double revenue;
}

/// Complete, centralized report summary computed from a deduplicated list of orders.
class ReportSummary {
  const ReportSummary({
    required this.orders,
    required this.breakdowns,
    required this.totalOrders,
    required this.totalOrderValue,
    required this.cancelledOrderValue,
    required this.paymentsReceived,
    required this.totalPendingPayment,
    required this.cashReceived,
    required this.upiReceived,
    required this.otherMethodReceived,
    required this.cashOrdersCount,
    required this.upiOrdersCount,
    required this.paidOrdersCount,
    required this.partiallyPaidOrdersCount,
    required this.paymentPendingOrdersCount,
    required this.failedPaymentOrdersCount,
    required this.pending,
    required this.confirmed,
    required this.onProgress,
    required this.delivered,
    required this.paymentPending,
    required this.completed,
    required this.cancelled,
    required this.dailyTrends,
  });

  final List<Order> orders;
  final Map<String, OrderFinancialBreakdown> breakdowns;

  final int totalOrders;
  final double totalOrderValue;
  final double cancelledOrderValue;
  final double paymentsReceived;
  final double totalPendingPayment;

  final double cashReceived;
  final double upiReceived;
  final double otherMethodReceived;
  final int cashOrdersCount;
  final int upiOrdersCount;

  final int paidOrdersCount;
  final int partiallyPaidOrdersCount;
  final int paymentPendingOrdersCount;
  final int failedPaymentOrdersCount;

  final CategoryReportMetrics pending;
  final CategoryReportMetrics confirmed;
  final CategoryReportMetrics onProgress;
  final CategoryReportMetrics delivered;
  final CategoryReportMetrics paymentPending;
  final CategoryReportMetrics completed;
  final CategoryReportMetrics cancelled;

  final List<DailyReportTrend> dailyTrends;

  List<CategoryReportMetrics> get lifecycleCategories => [
    pending,
    confirmed,
    onProgress,
    delivered,
    completed,
    cancelled,
  ];
}

/// Centralized, decimal-safe report calculation engine.
///
/// Rules:
/// - Deduplicates orders by `order.id`.
/// - Uses integer paise (`round(amount * 100)`) to avoid floating-point drift.
/// - Excludes cancelled orders from revenue (`paymentsReceived`) and pending
///   payments (`totalPendingPayment`).
/// - Classifies every order into exactly one lifecycle category (`pending`,
///   `confirmed`, `onProgress`, `delivered`, `completed`, `cancelled`).
/// - Tracks `paymentPending` independently of lifecycle status.
class ReportCalculator {
  const ReportCalculator._();

  static int _toPaise(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v <= 0) return 0;
    return (v * 100).round();
  }

  static double _fromPaise(int p) => p / 100.0;

  static OrderFinancialBreakdown breakdownFor(Order order) {
    final totalPaise = _toPaise(order.totalAmount);
    if (order.isCancelled) {
      return OrderFinancialBreakdown(
        order: order,
        totalAmount: _fromPaise(totalPaise),
        paidAmount: 0,
        pendingAmount: 0,
        isPartiallyPaid: false,
      );
    }

    int paidPaise;
    if (order.isPaid) {
      final rawPaid = _toPaise(order.amountPaid);
      paidPaise = rawPaid > 0 ? rawPaid.clamp(0, totalPaise) : totalPaise;
    } else if (order.isPaymentFailed) {
      paidPaise = 0;
    } else {
      final rawPaid = _toPaise(order.amountPaid);
      paidPaise = rawPaid.clamp(0, totalPaise);
    }
    final pendingPaise = (totalPaise - paidPaise).clamp(0, totalPaise);
    final partial = !order.isPaid && paidPaise > 0 && pendingPaise > 0;

    return OrderFinancialBreakdown(
      order: order,
      totalAmount: _fromPaise(totalPaise),
      paidAmount: _fromPaise(paidPaise),
      pendingAmount: _fromPaise(pendingPaise),
      isPartiallyPaid: partial,
    );
  }

  static ReportSummary compute(Iterable<Order> rawOrders) {
    final byId = <String, Order>{};
    for (final o in rawOrders) {
      if (o.id.isEmpty) continue;
      byId[o.id] = o;
    }
    final orders = byId.values.toList(growable: false);

    final breakdowns = <String, OrderFinancialBreakdown>{};
    int totalOrderValuePaise = 0;
    int cancelledValuePaise = 0;
    int paymentsReceivedPaise = 0;
    int pendingPaymentPaise = 0;

    int cashReceivedPaise = 0;
    int upiReceivedPaise = 0;
    int otherReceivedPaise = 0;
    int cashOrdersCount = 0;
    int upiOrdersCount = 0;

    int paidOrdersCount = 0;
    int partiallyPaidCount = 0;
    int paymentPendingCount = 0;
    int failedPaymentCount = 0;

    final pendingList = <Order>[];
    final confirmedList = <Order>[];
    final onProgressList = <Order>[];
    final deliveredList = <Order>[];
    final paymentPendingList = <Order>[];
    final completedList = <Order>[];
    final cancelledList = <Order>[];

    final dailyBuckets = <DateTime, ({int count, int revenuePaise})>{};

    for (final o in orders) {
      final b = breakdownFor(o);
      breakdowns[o.id] = b;

      final totalP = _toPaise(b.totalAmount);
      final paidP = _toPaise(b.paidAmount);
      final pendP = _toPaise(b.pendingAmount);

      if (o.isCancelled) {
        cancelledValuePaise += totalP;
      } else {
        totalOrderValuePaise += totalP;
        paymentsReceivedPaise += paidP;
        pendingPaymentPaise += pendP;

        if (o.isCash) {
          cashOrdersCount++;
          cashReceivedPaise += paidP;
        } else if (o.isUpi) {
          upiOrdersCount++;
          upiReceivedPaise += paidP;
        } else {
          otherReceivedPaise += paidP;
        }

        if (o.isPaid) {
          paidOrdersCount++;
        } else if (o.isPaymentFailed) {
          failedPaymentCount++;
        } else {
          paymentPendingCount++;
          if (b.isPartiallyPaid) partiallyPaidCount++;
        }
      }

      // Mutually exclusive lifecycle classification
      if (OrderPipelineClassifier.isPending(o)) {
        pendingList.add(o);
      } else if (OrderPipelineClassifier.isConfirmed(o)) {
        confirmedList.add(o);
      } else if (OrderPipelineClassifier.isOnProgress(o)) {
        onProgressList.add(o);
      } else if (OrderPipelineClassifier.isDelivered(o) && !o.isPaid) {
        deliveredList.add(o);
      } else if (OrderPipelineClassifier.isCompleted(o)) {
        completedList.add(o);
      } else if (OrderPipelineClassifier.isCancelled(o)) {
        cancelledList.add(o);
      } else {
        // Fallback so no order is ever dropped
        onProgressList.add(o);
      }

      // Independent payment pending classification
      if (OrderPipelineClassifier.isPaymentPending(o)) {
        paymentPendingList.add(o);
      }

      if (o.createdAt != null) {
        final d = DateTime(
          o.createdAt!.year,
          o.createdAt!.month,
          o.createdAt!.day,
        );
        final prev = dailyBuckets[d] ?? (count: 0, revenuePaise: 0);
        dailyBuckets[d] = (
          count: prev.count + 1,
          revenuePaise: prev.revenuePaise + paidP,
        );
      }
    }

    CategoryReportMetrics summarize(
      String label,
      List<Order> list, {
      bool paymentApplicable = true,
    }) {
      int totalP = 0;
      int paidP = 0;
      int pendP = 0;
      for (final o in list) {
        final b = breakdowns[o.id]!;
        totalP += _toPaise(b.totalAmount);
        if (paymentApplicable) {
          paidP += _toPaise(b.paidAmount);
          pendP += _toPaise(b.pendingAmount);
        }
      }
      return CategoryReportMetrics(
        label: label,
        count: list.length,
        totalOrderAmount: _fromPaise(totalP),
        paidAmount: _fromPaise(paidP),
        pendingAmount: _fromPaise(pendP),
        paymentApplicable: paymentApplicable,
      );
    }

    final sortedDays = dailyBuckets.keys.toList()..sort();
    final dailyTrends = [
      for (final d in sortedDays)
        DailyReportTrend(
          date: d,
          orderCount: dailyBuckets[d]!.count,
          revenue: _fromPaise(dailyBuckets[d]!.revenuePaise),
        ),
    ];

    return ReportSummary(
      orders: List.unmodifiable(orders),
      breakdowns: Map.unmodifiable(breakdowns),
      totalOrders: orders.length,
      totalOrderValue: _fromPaise(totalOrderValuePaise),
      cancelledOrderValue: _fromPaise(cancelledValuePaise),
      paymentsReceived: _fromPaise(paymentsReceivedPaise),
      totalPendingPayment: _fromPaise(pendingPaymentPaise),
      cashReceived: _fromPaise(cashReceivedPaise),
      upiReceived: _fromPaise(upiReceivedPaise),
      otherMethodReceived: _fromPaise(otherReceivedPaise),
      cashOrdersCount: cashOrdersCount,
      upiOrdersCount: upiOrdersCount,
      paidOrdersCount: paidOrdersCount,
      partiallyPaidOrdersCount: partiallyPaidCount,
      paymentPendingOrdersCount: paymentPendingCount,
      failedPaymentOrdersCount: failedPaymentCount,
      pending: summarize('Pending Orders', pendingList),
      confirmed: summarize('Confirmed Orders', confirmedList),
      onProgress: summarize('On Progress Orders', onProgressList),
      delivered: summarize('Delivered Orders', deliveredList),
      paymentPending: summarize('Payment Pending Orders', paymentPendingList),
      completed: summarize('Completed Orders', completedList),
      cancelled: summarize(
        'Cancelled Orders',
        cancelledList,
        paymentApplicable: false,
      ),
      dailyTrends: List.unmodifiable(dailyTrends),
    );
  }

  /// Computes adaptive daily, weekly, or monthly trend buckets from [summary].
  static ({TrendGranularity granularity, List<AdaptiveTrendBucket> buckets})
  computeAdaptiveTrends(
    ReportSummary summary, {
    DateTime? rangeStart,
    DateTime? rangeEnd,
  }) {
    final trends = summary.dailyTrends;
    if (trends.isEmpty) {
      return (granularity: TrendGranularity.daily, buckets: const []);
    }

    final start = rangeStart ?? trends.first.date;
    final end = rangeEnd ?? trends.last.date;
    final spanDays = end.difference(start).inDays.abs() + 1;

    final granularity = spanDays <= 31
        ? TrendGranularity.daily
        : (spanDays <= 120
              ? TrendGranularity.weekly
              : TrendGranularity.monthly);

    final grouped = <DateTime, ({int count, int revPaise})>{};
    for (final t in trends) {
      final DateTime key;
      switch (granularity) {
        case TrendGranularity.daily:
          key = DateTime(t.date.year, t.date.month, t.date.day);
        case TrendGranularity.weekly:
          final monday = t.date.subtract(Duration(days: t.date.weekday - 1));
          key = DateTime(monday.year, monday.month, monday.day);
        case TrendGranularity.monthly:
          key = DateTime(t.date.year, t.date.month, 1);
      }
      final prev = grouped[key] ?? (count: 0, revPaise: 0);
      grouped[key] = (
        count: prev.count + t.orderCount,
        revPaise: prev.revPaise + _toPaise(t.revenue),
      );
    }

    final sortedKeys = grouped.keys.toList()..sort();
    final buckets = <AdaptiveTrendBucket>[
      for (final k in sortedKeys)
        AdaptiveTrendBucket(
          periodStart: k,
          label: switch (granularity) {
            TrendGranularity.daily => DateFormat('dd MMM').format(k),
            TrendGranularity.weekly => 'Wk ${DateFormat('dd MMM').format(k)}',
            TrendGranularity.monthly => DateFormat('MMM yyyy').format(k),
          },
          orderCount: grouped[k]!.count,
          revenue: _fromPaise(grouped[k]!.revPaise),
        ),
    ];

    return (granularity: granularity, buckets: buckets);
  }

  /// Generates strictly factual bullet insights from [summary] and [trends].
  static List<String> computeInsights(
    ReportSummary summary, {
    List<AdaptiveTrendBucket> trends = const [],
  }) {
    if (summary.totalOrders == 0) {
      return const [
        'Insufficient order data in the selected range to generate trend insights.',
      ];
    }

    final insights = <String>[];

    // 1. Highest-count lifecycle category
    final nonEmptyCats = summary.lifecycleCategories
        .where((c) => c.count > 0)
        .toList();
    if (nonEmptyCats.isNotEmpty) {
      nonEmptyCats.sort((a, b) => b.count.compareTo(a.count));
      final top = nonEmptyCats.first;
      final pct = (top.count / summary.totalOrders * 100).toStringAsFixed(1);
      insights.add(
        'Highest order category: ${top.label} with ${top.count} ${top.count == 1 ? 'order' : 'orders'} ($pct% of total).',
      );
    }

    String formatInr(double v) =>
        '₹${NumberFormat('#,##0.00', 'en_IN').format(v)}';

    // 2. Average order value (non-cancelled)
    final activeCount = summary.totalOrders - summary.cancelled.count;
    if (activeCount > 0) {
      final aov = summary.totalOrderValue / activeCount;
      insights.add(
        'Average Order Value (excluding cancelled): ${formatInr(aov)} across $activeCount active ${activeCount == 1 ? 'order' : 'orders'}.',
      );
    }

    // 3. Highest-collecting payment method
    final methodEntries = <(String, double)>[
      ('Cash', summary.cashReceived),
      ('UPI', summary.upiReceived),
      ('Other', summary.otherMethodReceived),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    if (summary.paymentsReceived > 0 && methodEntries.first.$2 > 0) {
      final topMethod = methodEntries.first;
      final pct = (topMethod.$2 / summary.paymentsReceived * 100)
          .toStringAsFixed(1);
      insights.add(
        'Top payment method by collected amount: ${topMethod.$1} with ${formatInr(topMethod.$2)} ($pct% of received payments).',
      );
    }

    // 4. Peak order volume period
    if (trends.isNotEmpty) {
      final sortedByCount = [...trends]
        ..sort((a, b) => b.orderCount.compareTo(a.orderCount));
      final peak = sortedByCount.first;
      insights.add(
        'Peak order volume period: ${peak.label} with ${peak.orderCount} ${peak.orderCount == 1 ? 'order' : 'orders'}.',
      );
    }

    // 5. Outstanding payments
    if (summary.paymentPending.count > 0) {
      insights.add(
        'Outstanding payments: ${summary.paymentPending.count} non-cancelled ${summary.paymentPending.count == 1 ? 'order has' : 'orders have'} ${formatInr(summary.totalPendingPayment)} pending.',
      );
    } else if (activeCount > 0) {
      insights.add(
        'All $activeCount active ${activeCount == 1 ? 'order is' : 'orders are'} fully paid.',
      );
    }

    return insights;
  }
}

enum TrendGranularity { daily, weekly, monthly }

class AdaptiveTrendBucket {
  const AdaptiveTrendBucket({
    required this.periodStart,
    required this.label,
    required this.orderCount,
    required this.revenue,
  });

  final DateTime periodStart;
  final String label;
  final int orderCount;
  final double revenue;
}
