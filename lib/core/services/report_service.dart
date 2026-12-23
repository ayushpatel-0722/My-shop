import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../features/admin/reports/report_calculator.dart';
import '../domain/product_pricing.dart';
import '../models/order.dart';
import '../models/product.dart';

/// Result status of a file save/export operation.
class SaveResult {
  final bool success;
  final String? path;
  final bool canceled;
  final String? error;

  const SaveResult({
    required this.success,
    this.path,
    this.canceled = false,
    this.error,
  });

  const SaveResult.success([this.path])
    : success = true,
      canceled = false,
      error = null;

  const SaveResult.canceled()
    : success = false,
      canceled = true,
      path = null,
      error = null;

  const SaveResult.failure(this.error)
    : success = false,
      canceled = false,
      path = null;

  @override
  String toString() =>
      'SaveResult(success: $success, path: $path, canceled: $canceled, error: $error)';
}

/// Generates downloadable reports (Section 17.1 / Section 2.2):
///   - Excel  (.xlsx) order reports with summary and breakdown
///   - CSV    (.csv)  portable order data export
///   - PDF    (.pdf)  invoice / aggregate orders & revenue reports
///   - Word   (.docx) catalog sheets
class ReportService {
  // --------------------------------------------------------------- Excel ---
  Uint8List buildOrderReportExcel(
    List<Order> orders,
    String title, {
    String companyName = '',
    String dateRangeLabel = '',
  }) {
    final excel = Excel.createExcel();
    final sheet = excel['Orders'];

    // Delete default Sheet1 artifact if created
    if (excel.sheets.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    final summary = ReportCalculator.compute(orders);
    final deduped = summary.orders;
    final cancelledOnly =
        deduped.isNotEmpty && deduped.every((o) => o.isCancelled);

    double totalSubtotal = 0;
    double totalDiscount = 0;
    double totalDelivery = 0;
    for (final o in deduped) {
      if (!o.isCancelled || cancelledOnly) {
        totalSubtotal += o.subtotal;
        totalDiscount += o.discountAmount;
        totalDelivery += o.deliveryCharge;
      }
    }
    final displayOrderTotal = cancelledOnly
        ? summary.cancelledOrderValue
        : summary.totalOrderValue;

    // Report Header
    sheet.appendRow([
      TextCellValue(companyName.isNotEmpty ? '$companyName - $title' : title),
    ]);
    if (dateRangeLabel.isNotEmpty) {
      sheet.appendRow([TextCellValue('Period: $dateRangeLabel')]);
    }
    sheet.appendRow([
      TextCellValue(
        'Generated: ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}',
      ),
    ]);
    sheet.appendRow([TextCellValue('')]);

    // KPI Summary Section
    sheet.appendRow([TextCellValue('--- SUMMARY METRICS ---')]);
    sheet.appendRow([
      TextCellValue('Total Orders'),
      IntCellValue(summary.totalOrders),
    ]);
    sheet.appendRow([
      TextCellValue('Total Order Value (INR)'),
      DoubleCellValue(displayOrderTotal),
    ]);
    if (!cancelledOnly) {
      sheet.appendRow([
        TextCellValue('Actual Revenue / Paid (INR)'),
        DoubleCellValue(summary.paymentsReceived),
      ]);
      sheet.appendRow([
        TextCellValue('Total Pending Payment (INR)'),
        DoubleCellValue(summary.totalPendingPayment),
      ]);
    }
    sheet.appendRow([
      TextCellValue('Pending Orders'),
      IntCellValue(summary.pending.count),
    ]);
    sheet.appendRow([
      TextCellValue('Confirmed Orders'),
      IntCellValue(summary.confirmed.count),
    ]);
    sheet.appendRow([
      TextCellValue('On Progress Orders'),
      IntCellValue(summary.onProgress.count),
    ]);
    sheet.appendRow([
      TextCellValue('Delivered Orders'),
      IntCellValue(summary.delivered.count),
    ]);
    sheet.appendRow([
      TextCellValue('Payment Pending Orders'),
      IntCellValue(summary.paymentPending.count),
    ]);
    sheet.appendRow([
      TextCellValue('Completed Orders'),
      IntCellValue(summary.completed.count),
    ]);
    sheet.appendRow([
      TextCellValue('Cancelled Orders'),
      IntCellValue(summary.cancelled.count),
    ]);
    if (summary.cancelled.count > 0) {
      sheet.appendRow([
        TextCellValue('Cancelled Order Value (INR)'),
        DoubleCellValue(summary.cancelledOrderValue),
      ]);
    }
    sheet.appendRow([TextCellValue('')]);

    // Orders Table Header
    sheet.appendRow([
      TextCellValue('Order ID'),
      TextCellValue('Date & Time'),
      TextCellValue('Customer Name'),
      TextCellValue('Customer Phone'),
      TextCellValue('Items Count'),
      TextCellValue('Items Summary'),
      TextCellValue('Subtotal (INR)'),
      TextCellValue('Discount (INR)'),
      TextCellValue('Delivery Fee (INR)'),
      TextCellValue('Total Amount (INR)'),
      if (!cancelledOnly) TextCellValue('Paid Amount (INR)'),
      if (!cancelledOnly) TextCellValue('Pending Amount (INR)'),
      TextCellValue('Order Status'),
      TextCellValue('Payment Status'),
      TextCellValue('Payment Method'),
    ]);

    // Orders Data Rows
    for (final o in deduped) {
      final b = summary.breakdowns[o.id]!;
      final itemsSummary = o.items
          .map((i) => '${i.name} (x${i.qty})')
          .join('; ');
      sheet.appendRow([
        TextCellValue(o.id),
        TextCellValue(
          o.createdAt != null
              ? DateFormat('yyyy-MM-dd HH:mm').format(o.createdAt!)
              : '',
        ),
        TextCellValue(o.customerName),
        TextCellValue(o.customerPhone),
        IntCellValue(o.items.length),
        TextCellValue(itemsSummary),
        DoubleCellValue(o.subtotal),
        DoubleCellValue(o.discountAmount),
        DoubleCellValue(o.deliveryCharge),
        DoubleCellValue(b.totalAmount),
        if (!cancelledOnly) DoubleCellValue(b.paidAmount),
        if (!cancelledOnly) DoubleCellValue(b.pendingAmount),
        TextCellValue(o.orderStatus),
        TextCellValue(o.paymentStatus),
        TextCellValue(o.paymentMethod),
      ]);
    }

    // Bottom Total Summary Row
    sheet.appendRow([
      TextCellValue(
        'TOTAL (${summary.totalOrders} ${summary.totalOrders == 1 ? 'Order' : 'Orders'})',
      ),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(
        !cancelledOnly && summary.cancelled.count > 0
            ? 'Excludes ${summary.cancelled.count} cancelled (${summary.cancelledOrderValue.toStringAsFixed(2)})'
            : '',
      ),
      DoubleCellValue(totalSubtotal),
      DoubleCellValue(totalDiscount),
      DoubleCellValue(totalDelivery),
      DoubleCellValue(displayOrderTotal),
      if (!cancelledOnly) DoubleCellValue(summary.paymentsReceived),
      if (!cancelledOnly) DoubleCellValue(summary.totalPendingPayment),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
    ]);

    final bytes = excel.encode();
    return Uint8List.fromList(bytes ?? const []);
  }

  // ----------------------------------------------------------------- CSV ---
  Uint8List buildOrderReportCsv(
    List<Order> orders, {
    String title = 'Orders Report',
    String companyName = '',
    String dateRangeLabel = '',
  }) {
    final buffer = StringBuffer();
    final summary = ReportCalculator.compute(orders);
    final deduped = summary.orders;
    final cancelledOnly =
        deduped.isNotEmpty && deduped.every((o) => o.isCancelled);

    double totalSubtotal = 0;
    double totalDiscount = 0;
    double totalDelivery = 0;
    for (final o in deduped) {
      if (!o.isCancelled || cancelledOnly) {
        totalSubtotal += o.subtotal;
        totalDiscount += o.discountAmount;
        totalDelivery += o.deliveryCharge;
      }
    }
    final displayOrderTotal = cancelledOnly
        ? summary.cancelledOrderValue
        : summary.totalOrderValue;

    // Table Header
    buffer.writeln(
      cancelledOnly
          ? 'Order ID,Date & Time,Customer Name,Customer Phone,Items Count,Items Summary,Subtotal (INR),Discount (INR),Delivery Fee (INR),Total (INR),Order Status,Payment Status,Payment Method'
          : 'Order ID,Date & Time,Customer Name,Customer Phone,Items Count,Items Summary,Subtotal (INR),Discount (INR),Delivery Fee (INR),Total (INR),Paid Amount (INR),Pending Amount (INR),Order Status,Payment Status,Payment Method',
    );

    // Rows
    for (final o in deduped) {
      final b = summary.breakdowns[o.id]!;
      final itemsSummary = o.items
          .map((i) => '${i.name} (x${i.qty})')
          .join('; ');
      final dateStr = o.createdAt != null
          ? DateFormat('yyyy-MM-dd HH:mm').format(o.createdAt!)
          : '';

      final row = [
        _escapeCsv(o.id),
        _escapeCsv(dateStr),
        _escapeCsv(o.customerName),
        _escapeCsv(o.customerPhone),
        o.items.length.toString(),
        _escapeCsv(itemsSummary),
        o.subtotal.toStringAsFixed(2),
        o.discountAmount.toStringAsFixed(2),
        o.deliveryCharge.toStringAsFixed(2),
        b.totalAmount.toStringAsFixed(2),
        if (!cancelledOnly) b.paidAmount.toStringAsFixed(2),
        if (!cancelledOnly) b.pendingAmount.toStringAsFixed(2),
        _escapeCsv(o.orderStatus),
        _escapeCsv(o.paymentStatus),
        _escapeCsv(o.paymentMethod),
      ];
      buffer.writeln(row.join(','));
    }

    // Bottom Total Row
    final totalRow = [
      _escapeCsv(
        'TOTAL (${summary.totalOrders} ${summary.totalOrders == 1 ? 'Order' : 'Orders'})',
      ),
      '',
      '',
      '',
      '',
      _escapeCsv(
        !cancelledOnly && summary.cancelled.count > 0
            ? 'Excludes ${summary.cancelled.count} cancelled (${summary.cancelledOrderValue.toStringAsFixed(2)})'
            : '',
      ),
      totalSubtotal.toStringAsFixed(2),
      totalDiscount.toStringAsFixed(2),
      totalDelivery.toStringAsFixed(2),
      displayOrderTotal.toStringAsFixed(2),
      if (!cancelledOnly) summary.paymentsReceived.toStringAsFixed(2),
      if (!cancelledOnly) summary.totalPendingPayment.toStringAsFixed(2),
      '',
      '',
      '',
    ];
    buffer.writeln(totalRow.join(','));

    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  static String _escapeCsv(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  // ----------------------------------------------------------------- Word ---
  Future<Uint8List> buildCatalogDoc(List<Product> products) async {
    final buffer = StringBuffer()
      ..writeln('Catalog Sheet')
      ..writeln(
        'Generated: ${DateTime.now().toIso8601String().split('T').first}',
      )
      ..writeln();

    for (final p in products) {
      buffer
        ..writeln(
          '${p.name}  —  ₹${p.price}  (${ProductPricing.displayUnitLabel(p)})',
        )
        ..writeln(p.details.isEmpty ? 'No description' : p.details)
        ..writeln();
    }

    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  static pw.ThemeData? _cachedPdfTheme;

  static Future<pw.ThemeData?> _loadPdfTheme() async {
    if (_cachedPdfTheme != null) return _cachedPdfTheme;
    try {
      final regData = await rootBundle.load(
        'assets/fonts/ReportFont-Regular.ttf',
      );
      final boldData = await rootBundle.load(
        'assets/fonts/ReportFont-Bold.ttf',
      );
      final base = pw.Font.ttf(regData);
      final bold = pw.Font.ttf(boldData);
      _cachedPdfTheme = pw.ThemeData.withFont(base: base, bold: bold);
      return _cachedPdfTheme;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------ PDF ---
  /// Builds a comprehensive Order Management Report in PDF format with
  /// Executive Summary, Status/Trend/Payment Charts, Category & Financial
  /// Summaries, Automatic Insights, and Multipage Detailed Order Records.
  Future<Uint8List> buildOrdersReportPdf({
    required List<Order> orders,
    required String companyName,
    required String dateRangeLabel,
    String? activeFiltersSummary,
    DateTime? rangeStart,
    DateTime? rangeEnd,
  }) async {
    final pdfTheme = await _loadPdfTheme();
    final doc = pw.Document(theme: pdfTheme);

    final summary = ReportCalculator.compute(orders);
    final deduped = summary.orders;
    final cancelledOnly =
        deduped.isNotEmpty && deduped.every((o) => o.isCancelled);
    final displayOrderTotal = cancelledOnly
        ? summary.cancelledOrderValue
        : summary.totalOrderValue;
    final activeCount = summary.totalOrders - summary.cancelled.count;
    final avgOrderValue = activeCount > 0
        ? summary.totalOrderValue / activeCount
        : 0.0;

    final trendData = ReportCalculator.computeAdaptiveTrends(
      summary,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
    );
    final insights = ReportCalculator.computeInsights(
      summary,
      trends: trendData.buckets,
    );

    final generatedStr = DateFormat('dd MMM yyyy, hh:mm a')
        .format(DateTime.now());
    final sanitizedRange = dateRangeLabel
        .replaceAll('–', '-')
        .replaceAll('—', '-');

    final inrFormatter = NumberFormat('#,##0.00', 'en_IN');
    final inrIntFormatter = NumberFormat('#,##0', 'en_IN');
    String inr(double v) => '₹${inrFormatter.format(v)}';
    String inrWhole(double v) => '₹${inrIntFormatter.format(v)}';

    final resolvedCompany = companyName.trim().isNotEmpty
        ? companyName.trim()
        : (deduped.isNotEmpty && deduped.first.companyName.trim().isNotEmpty
              ? deduped.first.companyName.trim()
              : 'Mega Basket Hub');

    pw.Widget buildHeader(pw.Context context) {
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    resolvedCompany,
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.indigo900,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Order Management Report',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey800,
                    ),
                  ),
                  if (activeFiltersSummary != null &&
                      activeFiltersSummary.isNotEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 2),
                      child: pw.Text(
                        'Filters: $activeFiltersSummary',
                        style: const pw.TextStyle(
                          fontSize: 8.5,
                          color: PdfColors.indigo700,
                        ),
                      ),
                    ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'Period: $sanitizedRange',
                    style: pw.TextStyle(
                      fontSize: 9.5,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey800,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Generated: $generatedStr',
                    style: const pw.TextStyle(
                      fontSize: 8.5,
                      color: PdfColors.grey600,
                    ),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 4),
          pw.Divider(thickness: 1, color: PdfColors.grey300),
          pw.SizedBox(height: 6),
        ],
      );
    }

    pw.Widget buildFooter(pw.Context context) {
      return pw.Column(
        children: [
          pw.Divider(thickness: 0.5, color: PdfColors.grey300),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Order Management Report - Confidential Internal Use Only',
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey500,
                ),
              ),
              pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ),
        ],
      );
    }

    pw.Widget sectionTitle(String title) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Text(
          title,
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.indigo900,
          ),
        ),
      );
    }

    pw.Widget kpiTile(
      String label,
      String value, {
      PdfColor valueColor = PdfColors.grey900,
      PdfColor bgColor = PdfColors.grey100,
    }) {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: pw.BoxDecoration(
          color: bgColor,
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
          border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 10.5,
                fontWeight: pw.FontWeight.bold,
                color: valueColor,
              ),
            ),
          ],
        ),
      );
    }

    // --------------------------------------------------------- Page 1: Exec Summary
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        header: buildHeader,
        footer: buildFooter,
        build: (context) => [
          sectionTitle('Executive Summary'),
          pw.Table(
            columnWidths: const {
              0: pw.FlexColumnWidth(1),
              1: pw.FlexColumnWidth(1),
              2: pw.FlexColumnWidth(1),
              3: pw.FlexColumnWidth(1),
            },
            children: [
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile('Total Orders', '${summary.totalOrders}'),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      cancelledOnly
                          ? 'Cancelled Order Value'
                          : 'Total Order Value',
                      inr(displayOrderTotal),
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Total Paid Amount',
                      cancelledOnly ? 'N/A' : inr(summary.paymentsReceived),
                      valueColor: PdfColors.green800,
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Total Pending Payment',
                      cancelledOnly ? 'N/A' : inr(summary.totalPendingPayment),
                      valueColor: PdfColors.orange800,
                    ),
                  ),
                ],
              ),
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Pending Orders',
                      '${summary.pending.count}',
                      valueColor: PdfColors.orange800,
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Confirmed Orders',
                      '${summary.confirmed.count}',
                      valueColor: PdfColors.blue800,
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'On Progress Orders',
                      '${summary.onProgress.count}',
                      valueColor: PdfColors.purple800,
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Delivered Orders',
                      '${summary.delivered.count}',
                      valueColor: PdfColors.teal800,
                    ),
                  ),
                ],
              ),
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Payment Pending Orders',
                      '${summary.paymentPending.count}',
                      valueColor: PdfColors.deepOrange800,
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Completed Orders',
                      '${summary.completed.count}',
                      valueColor: PdfColors.green800,
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Cancelled Orders',
                      '${summary.cancelled.count}',
                      valueColor: PdfColors.red800,
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: kpiTile(
                      'Average Order Value',
                      activeCount > 0 ? inr(avgOrderValue) : 'N/A',
                    ),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 16),

          sectionTitle('Automatic Report Insights'),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: PdfColors.indigo50,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              border: pw.Border.all(color: PdfColors.indigo200),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                for (final line in insights)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 4),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          '- ',
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.indigo800,
                          ),
                        ),
                        pw.Expanded(
                          child: pw.Text(
                            line,
                            style: const pw.TextStyle(
                              fontSize: 9.5,
                              color: PdfColors.grey900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          if (deduped.isEmpty) ...[
            pw.SizedBox(height: 20),
            pw.Container(
              padding: const pw.EdgeInsets.all(20),
              alignment: pw.Alignment.center,
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: pw.Text(
                'No orders found for the selected date range and filters.',
                style: const pw.TextStyle(
                  fontSize: 10.5,
                  color: PdfColors.grey700,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (deduped.isEmpty) {
      return doc.save();
    }

    // ------------------------------------------------- Page 2: Status & Trends
    final statusSlices = <(String label, int count, PdfColor color)>[
      ('Pending', summary.pending.count, PdfColors.orange700),
      ('Confirmed', summary.confirmed.count, PdfColors.blue700),
      ('On Progress', summary.onProgress.count, PdfColors.purple700),
      ('Delivered', summary.delivered.count, PdfColors.teal700),
      ('Completed', summary.completed.count, PdfColors.green700),
      ('Cancelled', summary.cancelled.count, PdfColors.red700),
    ];
    final nonZeroSlices = statusSlices.where((s) => s.$2 > 0).toList();
    final buckets = trendData.buckets;
    final visibleBuckets = buckets.length > 12
        ? buckets.sublist(buckets.length - 12)
        : buckets;
    final granularityLabel = switch (trendData.granularity) {
      TrendGranularity.daily => 'Daily',
      TrendGranularity.weekly => 'Weekly',
      TrendGranularity.monthly => 'Monthly',
    };

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        header: buildHeader,
        footer: buildFooter,
        build: (context) => [
          sectionTitle('Order Status Distribution (Lifecycle Categories)'),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (nonZeroSlices.isNotEmpty)
                  pw.Container(
                    width: 156,
                    height: 156,
                    alignment: pw.Alignment.center,
                    child: pw.Chart(
                      grid: pw.PieGrid(),
                      datasets: [
                        for (final s in nonZeroSlices)
                          () {
                            final pct = summary.totalOrders > 0
                                ? (s.$2 / summary.totalOrders * 100)
                                : 0.0;
                            return pw.PieDataSet(
                              legend: pct >= 12
                                  ? '${pct.toStringAsFixed(0)}%'
                                  : null,
                              legendPosition: pw.PieLegendPosition.inside,
                              legendStyle: pw.TextStyle(
                                fontSize: 7.5,
                                fontWeight: pw.FontWeight.bold,
                                color: PdfColors.white,
                              ),
                              value: s.$2.toDouble(),
                              color: s.$3,
                              innerRadius: 36,
                              borderColor: PdfColors.white,
                              borderWidth: 1.5,
                              drawSurface: true,
                            );
                          }(),
                      ],
                    ),
                  )
                else
                  pw.Container(
                    width: 156,
                    height: 156,
                    alignment: pw.Alignment.center,
                    decoration: pw.BoxDecoration(
                      color: PdfColors.grey100,
                      shape: pw.BoxShape.circle,
                      border: pw.Border.all(color: PdfColors.grey300),
                    ),
                    child: pw.Text(
                      'No Orders',
                      style: const pw.TextStyle(
                        fontSize: 9,
                        color: PdfColors.grey600,
                      ),
                    ),
                  ),
                pw.SizedBox(width: 20),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      for (final s in statusSlices) ...[
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(bottom: 5),
                          child: pw.Row(
                            children: [
                              pw.Container(width: 10, height: 10, color: s.$3),
                              pw.SizedBox(width: 6),
                              pw.Expanded(
                                child: pw.Text(
                                  s.$1,
                                  style: const pw.TextStyle(fontSize: 9.5),
                                ),
                              ),
                              pw.Text(
                                '${s.$2} (${summary.totalOrders > 0 ? (s.$2 / summary.totalOrders * 100).toStringAsFixed(1) : '0.0'}%)',
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Note: Payment Pending (${summary.paymentPending.count}) is tracked separately as a payment status and not duplicated above.',
                        style: const pw.TextStyle(
                          fontSize: 8,
                          color: PdfColors.grey600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          sectionTitle('$granularityLabel Revenue Trend (Paid Amount)'),
          if (visibleBuckets.isEmpty)
            pw.Text(
              'No dated order records available for trend chart.',
              style: const pw.TextStyle(
                fontSize: 9.5,
                color: PdfColors.grey600,
              ),
            )
          else ...[
            _buildPdfBarChart(
              buckets: visibleBuckets,
              valueSelector: (b) => b.revenue,
              barColor: PdfColors.green700,
              valueFormatter: inrWhole,
            ),
            pw.SizedBox(height: 14),
            sectionTitle('$granularityLabel Order Count Trend'),
            _buildPdfBarChart(
              buckets: visibleBuckets,
              valueSelector: (b) => b.orderCount.toDouble(),
              barColor: PdfColors.indigo700,
              valueFormatter: (v) => v.toInt().toString(),
            ),
          ],
        ],
      ),
    );

    // ----------------------------------------- Page 3: Payment & Category Summary
    final totalMethodsOrders = summary.totalOrders == 0
        ? 1
        : summary.totalOrders;
    final totalReceivedDenom = summary.paymentsReceived <= 0
        ? 1.0
        : summary.paymentsReceived;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        header: buildHeader,
        footer: buildFooter,
        build: (context) => [
          sectionTitle('Payment Method & Status Distribution'),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300),
                    borderRadius: const pw.BorderRadius.all(
                      pw.Radius.circular(6),
                    ),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Payment Method Distribution (Collected)',
                        style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 8),
                      _buildPdfProgressRow(
                        'Cash (${summary.cashOrdersCount} orders)',
                        inr(summary.cashReceived),
                        summary.cashReceived / totalReceivedDenom,
                        PdfColors.teal700,
                      ),
                      _buildPdfProgressRow(
                        'UPI / Online (${summary.upiOrdersCount} orders)',
                        inr(summary.upiReceived),
                        summary.upiReceived / totalReceivedDenom,
                        PdfColors.indigo700,
                      ),
                      _buildPdfProgressRow(
                        'Other Methods',
                        inr(summary.otherMethodReceived),
                        summary.otherMethodReceived / totalReceivedDenom,
                        PdfColors.grey700,
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300),
                    borderRadius: const pw.BorderRadius.all(
                      pw.Radius.circular(6),
                    ),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Payment Status Distribution',
                        style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 8),
                      _buildPdfProgressRow(
                        'Paid',
                        '${summary.paidOrdersCount} orders',
                        summary.paidOrdersCount / totalMethodsOrders,
                        PdfColors.green700,
                      ),
                      _buildPdfProgressRow(
                        'Partially Paid',
                        '${summary.partiallyPaidOrdersCount} orders',
                        summary.partiallyPaidOrdersCount / totalMethodsOrders,
                        PdfColors.amber700,
                      ),
                      _buildPdfProgressRow(
                        'Payment Pending',
                        '${summary.paymentPendingOrdersCount} orders',
                        summary.paymentPendingOrdersCount / totalMethodsOrders,
                        PdfColors.orange700,
                      ),
                      if (summary.failedPaymentOrdersCount > 0)
                        _buildPdfProgressRow(
                          'Payment Failed',
                          '${summary.failedPaymentOrdersCount} orders',
                          summary.failedPaymentOrdersCount / totalMethodsOrders,
                          PdfColors.red700,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 16),

          sectionTitle('Order Category Summary'),
          pw.TableHelper.fromTextArray(
            headers: [
              'Order Category',
              'Order Count',
              'Total Order Amount',
              'Paid Amount',
              'Pending Amount',
            ],
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.indigo700,
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignments: const {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
            },
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 5,
            ),
            data: [
              for (final c in summary.lifecycleCategories)
                [
                  c.label,
                  '${c.count}',
                  inr(c.totalOrderAmount),
                  c.paymentApplicable ? inr(c.paidAmount) : 'N/A',
                  c.paymentApplicable ? inr(c.pendingAmount) : 'N/A',
                ],
              [
                'Grand Total (Active + Cancelled)',
                '${summary.totalOrders}',
                inr(summary.totalOrderValue + summary.cancelledOrderValue),
                inr(summary.paymentsReceived),
                inr(summary.totalPendingPayment),
              ],
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Cross-lifecycle Payment Pending: ${summary.paymentPending.count} orders | Order Amt: ${inr(summary.paymentPending.totalOrderAmount)} | Paid: ${inr(summary.paymentPending.paidAmount)} | Pending: ${inr(summary.paymentPending.pendingAmount)}',
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 16),

          sectionTitle('Financial Summary'),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              border: pw.Border.all(color: PdfColors.grey300),
            ),
            child: pw.Column(
              children: [
                _buildFinancialRow(
                  'Total Gross Order Value (Active / Non-Cancelled)',
                  inr(summary.totalOrderValue),
                ),
                _buildFinancialRow(
                  'Total Paid Amount (Recognized Collected Payments)',
                  inr(summary.paymentsReceived),
                  color: PdfColors.green800,
                ),
                _buildFinancialRow(
                  'Total Outstanding / Pending Payment',
                  inr(summary.totalPendingPayment),
                  color: PdfColors.orange800,
                ),
                _buildFinancialRow(
                  'Total Cancelled Order Value (${summary.cancelled.count} orders, excluded from revenue)',
                  inr(summary.cancelledOrderValue),
                  color: PdfColors.red800,
                ),
                pw.Divider(color: PdfColors.grey300),
                _buildFinancialRow(
                  'Cash Collected / UPI Collected / Other',
                  '${inr(summary.cashReceived)}  |  ${inr(summary.upiReceived)}  |  ${inr(summary.otherMethodReceived)}',
                ),
              ],
            ),
          ),
        ],
      ),
    );

    // ----------------------------------------- Page 4+: Detailed Order Records
    pw.Widget cellText(
      String text, {
      pw.TextAlign align = pw.TextAlign.left,
      bool bold = false,
      PdfColor color = PdfColors.grey900,
      int maxLines = 2,
    }) {
      return pw.Text(
        text,
        textAlign: align,
        maxLines: maxLines,
        style: pw.TextStyle(
          fontSize: 6.8,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color,
        ),
      );
    }

    pw.Widget headerCell(
      String text, {
      pw.TextAlign align = pw.TextAlign.left,
    }) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(
            fontSize: 7,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.white,
          ),
        ),
      );
    }

    final detailedColWidths = <int, pw.TableColumnWidth>{
      0: const pw.FixedColumnWidth(58), // Order ID
      1: const pw.FixedColumnWidth(54), // Order Date
      2: const pw.FlexColumnWidth(1.5), // Customer
      3: const pw.FixedColumnWidth(58), // Mobile
      4: const pw.FixedColumnWidth(58), // Status
      5: const pw.FixedColumnWidth(62), // Payment Method
      6: const pw.FixedColumnWidth(42), // Payment Status (Icon)
      7: const pw.FixedColumnWidth(64), // Order Amt
      if (!cancelledOnly) 8: const pw.FixedColumnWidth(64), // Paid Amt
      if (!cancelledOnly) 9: const pw.FixedColumnWidth(64), // Pending Amt
      (cancelledOnly ? 8 : 10): const pw.FixedColumnWidth(
        58,
      ), // Expected Delivery
    };

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(22),
        header: buildHeader,
        footer: buildFooter,
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              sectionTitle(
                'Detailed Order Records (${summary.totalOrders} ${summary.totalOrders == 1 ? 'order' : 'orders'})',
              ),
              pw.Row(
                children: [
                  _buildPdfPaymentStatusIcon(isPaid: true),
                  pw.SizedBox(width: 3),
                  pw.Text('Paid   ', style: const pw.TextStyle(fontSize: 7.5)),
                  _buildPdfPaymentStatusIcon(isPartial: true),
                  pw.SizedBox(width: 3),
                  pw.Text(
                    'Partial   ',
                    style: const pw.TextStyle(fontSize: 7.5),
                  ),
                  _buildPdfPaymentStatusIcon(isPendingOrFailed: true),
                  pw.SizedBox(width: 3),
                  pw.Text(
                    'Pending / Failed   ',
                    style: const pw.TextStyle(fontSize: 7.5),
                  ),
                  pw.Text(
                    '- Cancelled (N/A)',
                    style: const pw.TextStyle(
                      fontSize: 7.5,
                      color: PdfColors.grey600,
                    ),
                  ),
                ],
              ),
            ],
          ),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            columnWidths: detailedColWidths,
            defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: [
              // Repeated Table Header
              pw.TableRow(
                repeat: true,
                decoration: const pw.BoxDecoration(color: PdfColors.indigo700),
                children: [
                  headerCell('Order ID'),
                  headerCell('Order Date'),
                  headerCell('Customer'),
                  headerCell('Mobile'),
                  headerCell('Status'),
                  headerCell('Payment Method'),
                  headerCell('Pay Status', align: pw.TextAlign.center),
                  headerCell('Order Amt (₹)', align: pw.TextAlign.right),
                  if (!cancelledOnly)
                    headerCell('Paid Amt (₹)', align: pw.TextAlign.right),
                  if (!cancelledOnly)
                    headerCell('Pending Amt (₹)', align: pw.TextAlign.right),
                  headerCell('Expected Delivery'),
                ],
              ),

              // Compact Order Rows
              for (var i = 0; i < deduped.length; i++)
                () {
                  final o = deduped[i];
                  final b = summary.breakdowns[o.id]!;
                  final dateStr = o.createdAt != null
                      ? DateFormat('dd MMM yyyy').format(o.createdAt!)
                      : '—';
                  final expStr =
                      o.expectedDeliveryDate != null && !o.isCancelled
                      ? DateFormat('dd MMM yyyy')
                            .format(o.expectedDeliveryDate!)
                      : '—';
                  final methodStr = o.paymentMethod.trim().isNotEmpty
                      ? o.paymentMethodDisplay
                      : '—';
                  final rowBg = i.isOdd ? PdfColors.grey50 : PdfColors.white;

                  pw.Widget pad(pw.Widget child) => pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 3,
                    ),
                    child: child,
                  );

                  return pw.TableRow(
                    decoration: pw.BoxDecoration(color: rowBg),
                    children: [
                      pad(cellText(o.reference, bold: true, maxLines: 1)),
                      pad(cellText(dateStr, maxLines: 1)),
                      pad(
                        cellText(
                          o.customerName.isNotEmpty ? o.customerName : '—',
                        ),
                      ),
                      pad(
                        cellText(
                          o.customerPhone.isNotEmpty ? o.customerPhone : '—',
                          maxLines: 1,
                        ),
                      ),
                      pad(cellText(o.orderStatus.toUpperCase())),
                      pad(cellText(methodStr, align: pw.TextAlign.center)),
                      pad(
                        pw.Center(
                          child: o.isCancelled
                              ? cellText(
                                  '—',
                                  align: pw.TextAlign.center,
                                  color: PdfColors.grey600,
                                )
                              : _buildPdfPaymentStatusIcon(
                                  isPaid: o.isPaid,
                                  isPartial: b.isPartiallyPaid,
                                  isPendingOrFailed:
                                      !o.isPaid && !b.isPartiallyPaid,
                                ),
                        ),
                      ),
                      pad(
                        cellText(
                          inr(b.totalAmount),
                          align: pw.TextAlign.right,
                          bold: true,
                          color: o.isCancelled
                              ? PdfColors.red700
                              : PdfColors.grey900,
                          maxLines: 1,
                        ),
                      ),
                      if (!cancelledOnly)
                        pad(
                          cellText(
                            o.isCancelled ? 'N/A' : inr(b.paidAmount),
                            align: pw.TextAlign.right,
                            color: o.isCancelled
                                ? PdfColors.grey500
                                : PdfColors.green800,
                            maxLines: 1,
                          ),
                        ),
                      if (!cancelledOnly)
                        pad(
                          cellText(
                            o.isCancelled ? 'N/A' : inr(b.pendingAmount),
                            align: pw.TextAlign.right,
                            color: o.isCancelled
                                ? PdfColors.grey500
                                : (b.pendingAmount > 0
                                      ? PdfColors.orange800
                                      : PdfColors.grey700),
                            maxLines: 1,
                          ),
                        ),
                      pad(cellText(expStr, maxLines: 1)),
                    ],
                  );
                }(),

              // Bold Total Row
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.indigo50),
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4.5,
                    ),
                    child: cellText(
                      'TOTAL (${summary.totalOrders})',
                      bold: true,
                      color: PdfColors.indigo900,
                      maxLines: 1,
                    ),
                  ),
                  pw.SizedBox(),
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4.5,
                    ),
                    child: cellText(
                      !cancelledOnly && summary.cancelled.count > 0
                          ? 'Excl. ${summary.cancelled.count} cancelled (${inr(summary.cancelledOrderValue)})'
                          : '',
                      bold: true,
                      color: PdfColors.red700,
                      maxLines: 2,
                    ),
                  ),
                  pw.SizedBox(),
                  pw.SizedBox(),
                  pw.SizedBox(),
                  pw.SizedBox(),
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4.5,
                    ),
                    child: cellText(
                      inr(displayOrderTotal),
                      align: pw.TextAlign.right,
                      bold: true,
                      color: PdfColors.indigo900,
                      maxLines: 1,
                    ),
                  ),
                  if (!cancelledOnly)
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4.5,
                      ),
                      child: cellText(
                        inr(summary.paymentsReceived),
                        align: pw.TextAlign.right,
                        bold: true,
                        color: PdfColors.green800,
                        maxLines: 1,
                      ),
                    ),
                  if (!cancelledOnly)
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4.5,
                      ),
                      child: cellText(
                        inr(summary.totalPendingPayment),
                        align: pw.TextAlign.right,
                        bold: true,
                        color: PdfColors.orange800,
                        maxLines: 1,
                      ),
                    ),
                  pw.SizedBox(),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _buildPdfPaymentStatusIcon({
    bool isPaid = false,
    bool isPartial = false,
    bool isPendingOrFailed = false,
  }) {
    if (isPaid) {
      return pw.Container(
        width: 11,
        height: 11,
        decoration: const pw.BoxDecoration(
          color: PdfColors.green700,
          shape: pw.BoxShape.circle,
        ),
        child: pw.CustomPaint(
          size: const PdfPoint(11, 11),
          painter: (canvas, size) {
            canvas
              ..setStrokeColor(PdfColors.white)
              ..setLineWidth(1.4)
              ..moveTo(2.6, 5.5)
              ..lineTo(4.7, 3.4)
              ..lineTo(8.4, 7.6)
              ..strokePath();
          },
        ),
      );
    }
    if (isPartial) {
      return pw.Container(
        width: 11,
        height: 11,
        alignment: pw.Alignment.center,
        decoration: const pw.BoxDecoration(
          color: PdfColors.orange700,
          shape: pw.BoxShape.circle,
        ),
        child: pw.Text(
          '!',
          style: pw.TextStyle(
            fontSize: 7.5,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.white,
          ),
        ),
      );
    }
    if (isPendingOrFailed) {
      return pw.Container(
        width: 11,
        height: 11,
        decoration: const pw.BoxDecoration(
          color: PdfColors.red700,
          shape: pw.BoxShape.circle,
        ),
        child: pw.CustomPaint(
          size: const PdfPoint(11, 11),
          painter: (canvas, size) {
            canvas
              ..setStrokeColor(PdfColors.white)
              ..setLineWidth(1.3)
              ..moveTo(3.2, 3.2)
              ..lineTo(7.8, 7.8)
              ..moveTo(7.8, 3.2)
              ..lineTo(3.2, 7.8)
              ..strokePath();
          },
        ),
      );
    }
    return pw.SizedBox(width: 11, height: 11);
  }

  static pw.Widget _buildPdfBarChart({
    required List<AdaptiveTrendBucket> buckets,
    required double Function(AdaptiveTrendBucket) valueSelector,
    required PdfColor barColor,
    required String Function(double) valueFormatter,
  }) {
    final maxVal = buckets.fold<double>(
      0,
      (m, b) => valueSelector(b) > m ? valueSelector(b) : m,
    );
    final safeMax = maxVal <= 0 ? 1.0 : maxVal;

    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Column(
        children: [
          for (final b in buckets)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Row(
                children: [
                  pw.SizedBox(
                    width: 65,
                    child: pw.Text(
                      b.label,
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Stack(
                      children: [
                        pw.Container(
                          height: 10,
                          decoration: const pw.BoxDecoration(
                            color: PdfColors.grey200,
                            borderRadius: pw.BorderRadius.all(
                              pw.Radius.circular(2),
                            ),
                          ),
                        ),
                        pw.LayoutBuilder(
                          builder: (ctx, constraints) {
                            final maxW = constraints?.maxWidth ?? 200.0;
                            final ratio = (valueSelector(b) / safeMax).clamp(
                              0.0,
                              1.0,
                            );
                            return pw.Container(
                              width: maxW * ratio,
                              height: 10,
                              decoration: pw.BoxDecoration(
                                color: barColor,
                                borderRadius: const pw.BorderRadius.all(
                                  pw.Radius.circular(2),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.SizedBox(
                    width: 72,
                    child: pw.Text(
                      valueFormatter(valueSelector(b)),
                      textAlign: pw.TextAlign.right,
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static pw.Widget _buildPdfProgressRow(
    String label,
    String value,
    double ratio,
    PdfColor color,
  ) {
    final safeRatio = ratio.isNaN || ratio.isInfinite
        ? 0.0
        : ratio.clamp(0.0, 1.0);
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(label, style: const pw.TextStyle(fontSize: 8.5)),
              pw.Text(
                value,
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 2),
          pw.LayoutBuilder(
            builder: (ctx, constraints) {
              final maxW = constraints?.maxWidth ?? 180.0;
              return pw.Stack(
                children: [
                  pw.Container(
                    height: 6,
                    width: maxW,
                    color: PdfColors.grey200,
                  ),
                  pw.Container(
                    height: 6,
                    width: maxW * safeRatio,
                    color: color,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildFinancialRow(
    String label,
    String value, {
    PdfColor color = PdfColors.grey900,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
          ),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- Save ---
  /// Universal cross-platform file saving.
  /// Uses [FileSaver.instance.saveFile] on Web, and [FileSaver.instance.saveAs]
  /// on Mobile/Desktop (with graceful fallback to [saveFile]).
  Future<SaveResult> saveFileCrossPlatform({
    required Uint8List bytes,
    required String fileName,
    required String fileExtension,
    required MimeType mimeType,
  }) async {
    try {
      if (kIsWeb) {
        final path = await FileSaver.instance.saveFile(
          name: fileName,
          bytes: bytes,
          fileExtension: fileExtension,
          mimeType: mimeType,
        );
        return SaveResult.success(path.isNotEmpty ? path : fileName);
      } else {
        try {
          final path = await FileSaver.instance.saveAs(
            name: fileName,
            bytes: bytes,
            fileExtension: fileExtension,
            mimeType: mimeType,
          );
          if (path == null || path.isEmpty) {
            return const SaveResult.canceled();
          }
          return SaveResult.success(path);
        } catch (_) {
          final path = await FileSaver.instance.saveFile(
            name: fileName,
            bytes: bytes,
            fileExtension: fileExtension,
            mimeType: mimeType,
          );
          return SaveResult.success(path.isNotEmpty ? path : fileName);
        }
      }
    } catch (e) {
      return SaveResult.failure(e.toString());
    }
  }

  Future<SaveResult> saveExcel(Uint8List bytes, String fileName) =>
      saveFileCrossPlatform(
        bytes: bytes,
        fileName: fileName,
        fileExtension: 'xlsx',
        mimeType: MimeType.microsoftExcel,
      );

  Future<SaveResult> saveCsv(Uint8List bytes, String fileName) =>
      saveFileCrossPlatform(
        bytes: bytes,
        fileName: fileName,
        fileExtension: 'csv',
        mimeType: MimeType.csv,
      );

  Future<SaveResult> savePdf(Uint8List bytes, String fileName) =>
      saveFileCrossPlatform(
        bytes: bytes,
        fileName: fileName,
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );

  Future<SaveResult> saveWord(Uint8List bytes, String fileName) =>
      saveFileCrossPlatform(
        bytes: bytes,
        fileName: fileName,
        fileExtension: 'docx',
        mimeType: MimeType.microsoftWord,
      );
}
