import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/models/order.dart';
import '../../../core/models/report_date_range.dart';
import '../../../core/services/admin_company_name.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/modern_card.dart';
import '../../../core/widgets/order_status_badge.dart';
import '../admin_shell.dart';
import '../orders/order_pipeline_cubit.dart';
import 'report_calculator.dart';

/// Reports centre — date filtering (7 presets + custom range), real-time KPI
/// calculations, and one-click downloads in Excel (.xlsx), CSV (.csv), and PDF (.pdf).
class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  ReportDateRange _dateRange = ReportDateRange.fromPreset(
    ReportDatePreset.last30Days,
  );
  bool _isExporting = false;
  String? _exportingType;

  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  String _searchQuery = '';
  String _statusFilter = 'all';
  String _paymentStatusFilter = 'all';
  String _paymentMethodFilter = 'all';
  String _shopFilter = 'all';
  OrderSortOption _sortOption = OrderSortOption.latestFirst;

  Stream<List<Order>>? _ordersStream;
  ReportDateRange? _streamRange;
  String? _streamCompanyId;

  String get _companyId => AuthSession.currentUser?.companyId ?? '';
  String get _companyName {
    final resolved = AdminCompanyName.instance.nameFor(AuthSession.currentUser);
    if (resolved.isNotEmpty) return resolved;
    return AuthSession.currentUser?.companyName ?? '';
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Stream<List<Order>> _ensureOrdersStream() {
    if (_ordersStream == null ||
        _streamCompanyId != _companyId ||
        _streamRange?.startDate != _dateRange.startDate ||
        _streamRange?.endDate != _dateRange.endDate) {
      _streamCompanyId = _companyId;
      _streamRange = _dateRange;
      _ordersStream = repo.orders(
        companyId: _companyId,
        startDate: _dateRange.startDate,
        endDate: _dateRange.endDate,
      );
    }
    return _ordersStream!;
  }

  void _onSearchChanged(String val) {
    _searchDebounce?.cancel();
    if (val.trim().isEmpty) {
      setState(() => _searchQuery = '');
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _searchQuery = val.trim().toLowerCase());
    });
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _searchCtrl.clear();
      _searchQuery = '';
      _statusFilter = 'all';
      _paymentStatusFilter = 'all';
      _paymentMethodFilter = 'all';
      _shopFilter = 'all';
      _sortOption = OrderSortOption.latestFirst;
    });
  }

  bool get _hasSecondaryFilters =>
      _searchQuery.isNotEmpty ||
      _statusFilter != 'all' ||
      _paymentStatusFilter != 'all' ||
      _paymentMethodFilter != 'all' ||
      _shopFilter != 'all' ||
      _sortOption != OrderSortOption.latestFirst;

  List<Order> _applyFilters(List<Order> source) {
    final byId = <String, Order>{};
    for (final o in source) {
      if (o.id.isNotEmpty && _dateRange.contains(o.createdAt)) {
        byId[o.id] = o;
      }
    }
    final filtered = byId.values.where((o) {
      if (_shopFilter != 'all' && o.companyId != _shopFilter) return false;
      if (_paymentMethodFilter == 'cash' && !o.isCash) return false;
      if (_paymentMethodFilter == 'upi' && !o.isUpi) return false;

      if (_statusFilter != 'all') {
        switch (_statusFilter) {
          case 'pending':
            if (!OrderPipelineClassifier.isPending(o)) return false;
          case 'confirmed':
            if (!OrderPipelineClassifier.isConfirmed(o)) return false;
          case 'onProgress':
            if (!OrderPipelineClassifier.isOnProgress(o)) return false;
          case 'delivered':
            if (!OrderPipelineClassifier.isDelivered(o) || o.isPaid) {
              return false;
            }
          case 'paymentPending':
            if (!OrderPipelineClassifier.isPaymentPending(o)) return false;
          case 'completed':
            if (!OrderPipelineClassifier.isCompleted(o)) return false;
          case 'cancelled':
            if (!OrderPipelineClassifier.isCancelled(o)) return false;
        }
      }

      if (_paymentStatusFilter != 'all') {
        final b = ReportCalculator.breakdownFor(o);
        switch (_paymentStatusFilter) {
          case 'paid':
            if (!o.isPaid || o.isCancelled) return false;
          case 'partial':
            if (!b.isPartiallyPaid || o.isCancelled) return false;
          case 'pending':
            if (o.isPaid || o.isPaymentFailed || o.isCancelled) return false;
          case 'failed':
            if (!o.isPaymentFailed || o.isCancelled) return false;
        }
      }

      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery;
        final hit =
            o.id.toLowerCase().contains(q) ||
            o.reference.toLowerCase().contains(q) ||
            o.customerName.toLowerCase().contains(q) ||
            o.customerPhone.toLowerCase().contains(q) ||
            o.companyName.toLowerCase().contains(q);
        if (!hit) return false;
      }
      return true;
    }).toList();

    return OrderPipelineClassifier.sortOrders(filtered, _sortOption);
  }

  Future<void> _handlePresetSelection(ReportDatePreset preset) async {
    if (preset == ReportDatePreset.custom) {
      final picked = await showDateRangePicker(
        context: context,
        initialDateRange: DateTimeRange(
          start: _dateRange.startDate,
          end: _dateRange.endDate,
        ),
        firstDate: DateTime(2020),
        lastDate: DateTime(2035),
        builder: (context, child) {
          return Theme(
            data: Theme.of(context).copyWith(
              colorScheme: Theme.of(context).colorScheme.copyWith(
                primary: AppColors.success,
                onPrimary: AppColors.white,
              ),
            ),
            child: child ?? const SizedBox.shrink(),
          );
        },
      );

      if (picked != null) {
        setState(() {
          _dateRange = ReportDateRange.custom(picked.start, picked.end);
        });
      }
    } else {
      setState(() {
        _dateRange = ReportDateRange.fromPreset(preset);
      });
    }
  }

  Future<void> _exportReport(String type, List<Order> orders) async {
    if (_isExporting) return;

    setState(() {
      _isExporting = true;
      _exportingType = type;
    });

    try {
      final rangeSlug = _dateRange.fileDateSlug;
      final fallbackShop =
          orders.isNotEmpty && orders.first.companyName.isNotEmpty
          ? orders.first.companyName
          : 'Mega Basket Hub';
      final companyName = _companyName.isNotEmpty ? _companyName : fallbackShop;
      final rangeLabel = _dateRange.formattedRange;

      if (type == 'excel') {
        final bytes = reports.buildOrderReportExcel(
          orders,
          'Orders Report',
          companyName: companyName,
          dateRangeLabel: rangeLabel,
        );
        final fileName = 'orders_report_$rangeSlug';
        final result = await reports.saveExcel(bytes, fileName);
        _handleExportResult(result, 'Excel report (.xlsx)');
      } else if (type == 'csv') {
        final bytes = reports.buildOrderReportCsv(
          orders,
          title: 'Orders Report',
          companyName: companyName,
          dateRangeLabel: rangeLabel,
        );
        final fileName = 'orders_report_$rangeSlug';
        final result = await reports.saveCsv(bytes, fileName);
        _handleExportResult(result, 'CSV report (.csv)');
      } else if (type == 'pdf') {
        final filterParts = <String>[
          if (_statusFilter != 'all') 'Status: $_statusFilter',
          if (_paymentStatusFilter != 'all')
            'Pay Status: $_paymentStatusFilter',
          if (_paymentMethodFilter != 'all')
            'Pay Method: $_paymentMethodFilter',
          if (_shopFilter != 'all') 'Shop: $_shopFilter',
          if (_searchQuery.isNotEmpty) 'Search: "$_searchQuery"',
        ];
        final bytes = await reports.buildOrdersReportPdf(
          orders: orders,
          companyName: companyName,
          dateRangeLabel: rangeLabel,
          activeFiltersSummary: filterParts.join(' | '),
          rangeStart: _dateRange.startDate,
          rangeEnd: _dateRange.endDate,
        );
        final fileName = 'orders_report_$rangeSlug';
        final result = await reports.savePdf(bytes, fileName);
        _handleExportResult(result, 'PDF report (.pdf)');
      } else if (type == 'word') {
        final products = await repo
            .products(companyId: _companyId, includeUnpublished: true)
            .first;
        final bytes = await reports.buildCatalogDoc(products);
        final stamp = DateTime.now().toIso8601String().split('T').first;
        final fileName = 'catalog_sheet_$stamp';
        final result = await reports.saveWord(bytes, fileName);
        _handleExportResult(result, 'Product catalog (.docx)');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text('Failed to generate report: $e'),
            backgroundColor: AppColors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
          _exportingType = null;
        });
      }
    }
  }

  void _handleExportResult(dynamic result, String label) {
    if (!mounted) return;
    if (result.canceled == true) {
      // User canceled the file picker - no error snackbar needed
      return;
    }
    if (result.success == true) {
      final savedPath = result.path != null && result.path!.isNotEmpty
          ? ' Saved to: ${result.path}'
          : '';
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: AppColors.white, size: 20),
              AppSpacing.h8,
              Expanded(child: Text('$label saved successfully!$savedPath')),
            ],
          ),
          backgroundColor: AppColors.success,
          duration: const Duration(seconds: 4),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            'Failed to save $label: ${result.error ?? "Unknown error"}',
          ),
          backgroundColor: AppColors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return AdminShell(
      showBack: true,
      backRoute: AppRoutes.admin,
      title: l10n.reports,
      child: StreamBuilder<List<Order>>(
        stream: _ensureOrdersStream(),
        builder: (context, snap) {
          final allOrders = snap.data ?? const <Order>[];
          final isInitialLoading =
              snap.connectionState == ConnectionState.waiting &&
              allOrders.isEmpty;

          if (isInitialLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final shopOptions = <String, String>{
            for (final o in allOrders)
              if (o.companyId.isNotEmpty)
                o.companyId: o.companyName.isNotEmpty
                    ? o.companyName
                    : o.companyId,
          };

          final filteredOrders = _applyFilters(allOrders);
          final summary = ReportCalculator.compute(filteredOrders);

          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            children: [
              // Header & Subtitle
              Text(
                'Business & Sales Reports',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              AppSpacing.v4,
              Text(
                'Filter orders by date, review verified revenue, and download reports.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              AppSpacing.v16,

              // Date Range Filter Chips (Presets + Custom)
              _buildPresetFilterChips(theme),
              AppSpacing.v14,

              // Active Date Range Banner
              _buildActiveRangeBanner(theme, summary.totalOrders),
              AppSpacing.v14,

              // Search & Filter Bar
              _buildFilterControls(theme, shopOptions),
              AppSpacing.v16,

              // 4 Key Metric Summary Cards
              _buildSummaryCards(
                theme: theme,
                totalOrders: summary.totalOrders,
                totalOrderValue: summary.totalOrderValue,
                paymentsReceived: summary.paymentsReceived,
                paidCount: summary.paidOrdersCount,
                completedCount: summary.completed.count,
                cancelledCount: summary.cancelled.count,
              ),
              AppSpacing.v20,

              // 7 Order Category Breakdown (Pending, Confirmed, On Progress, Delivered, Payment Pending, Completed, Cancelled)
              _buildCategoryBreakdownSection(theme, summary),
              AppSpacing.v20,

              // Revenue & Payment Breakdown
              _buildRevenuePaymentSection(theme, summary),
              AppSpacing.v20,

              // Visualizations
              _buildChartsSection(theme, summary),
              AppSpacing.v20,

              // Download & Export Section
              _buildExportOptionsSection(
                theme: theme,
                filteredOrders: summary.orders,
              ),
              AppSpacing.v24,

              // Filtered Orders Breakdown List
              _buildOrdersBreakdownHeader(theme, summary.orders.length),
              AppSpacing.v8,

              if (summary.orders.isEmpty)
                _buildEmptyOrdersState(theme)
              else ...[
                _buildOrdersReportTable(theme, summary),
                AppSpacing.v12,
                _buildBottomTotalsSummary(theme, summary),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildPresetFilterChips(ThemeData theme) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: ReportDatePreset.values.map((preset) {
          final isSelected = _dateRange.preset == preset;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(preset.label),
              selected: isSelected,
              selectedColor: AppColors.success,
              labelStyle: TextStyle(
                color: isSelected
                    ? AppColors.white
                    : theme.colorScheme.onSurface,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 13,
              ),
              avatar: preset == ReportDatePreset.custom
                  ? Icon(
                      Icons.date_range,
                      size: 16,
                      color: isSelected
                          ? AppColors.white
                          : theme.colorScheme.onSurfaceVariant,
                    )
                  : null,
              onSelected: (_) => _handlePresetSelection(preset),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildActiveRangeBanner(ThemeData theme, int orderCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.calendar_today_rounded,
              size: 18,
              color: AppColors.success,
            ),
          ),
          AppSpacing.h12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Active Filter: ${_dateRange.label}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppColors.success,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _dateRange.formattedRange,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.success,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '$orderCount ${orderCount == 1 ? "Order" : "Orders"}',
              style: const TextStyle(
                color: AppColors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCards({
    required ThemeData theme,
    required int totalOrders,
    required double totalOrderValue,
    required double paymentsReceived,
    required int paidCount,
    required int completedCount,
    required int cancelledCount,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;

        final card1 = _buildMetricCard(
          theme: theme,
          icon: Icons.receipt_long_rounded,
          iconColor: const Color(0xFF2563EB),
          bgColor: const Color(0xFF2563EB).withValues(alpha: 0.08),
          label: 'Total Orders',
          value: '$totalOrders',
          subtitle: 'Orders placed in period',
        );

        final card2 = _buildMetricCard(
          theme: theme,
          icon: Icons.shopping_bag_outlined,
          iconColor: const Color(0xFF7C3AED),
          bgColor: const Color(0xFF7C3AED).withValues(alpha: 0.08),
          label: 'Total Order Value',
          value: formatCurrency(totalOrderValue),
          subtitle: 'Gross sales value',
        );

        final card3 = _buildMetricCard(
          theme: theme,
          icon: Icons.verified_rounded,
          iconColor: AppColors.success,
          bgColor: AppColors.success.withValues(alpha: 0.08),
          label: 'Actual Revenue',
          value: formatCurrency(paymentsReceived),
          subtitle: '$paidCount paid transactions',
        );

        final card4 = _buildMetricCard(
          theme: theme,
          icon: Icons.pie_chart_outline_rounded,
          iconColor: const Color(0xFFD97706),
          bgColor: const Color(0xFFD97706).withValues(alpha: 0.08),
          label: 'Completed / Cancelled',
          value: '$completedCount / $cancelledCount',
          subtitle: '$completedCount completed, $cancelledCount cancelled',
        );

        if (isMobile) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: card1),
                  AppSpacing.h12,
                  Expanded(child: card2),
                ],
              ),
              AppSpacing.v12,
              Row(
                children: [
                  Expanded(child: card3),
                  AppSpacing.h12,
                  Expanded(child: card4),
                ],
              ),
            ],
          );
        } else {
          return Row(
            children: [
              Expanded(child: card1),
              AppSpacing.h12,
              Expanded(child: card2),
              AppSpacing.h12,
              Expanded(child: card3),
              AppSpacing.h12,
              Expanded(child: card4),
            ],
          );
        }
      },
    );
  }

  Widget _buildMetricCard({
    required ThemeData theme,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required String label,
    required String value,
    required String subtitle,
  }) {
    final isDesktop = context.isDesktop;
    return ModernCard(
      padding: EdgeInsets.all(isDesktop ? 16 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(isDesktop ? 8 : 6),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: isDesktop ? 22 : 20, color: iconColor),
              ),
              const Spacer(),
            ],
          ),
          AppSpacing.v10,
          Text(
            label,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
              fontSize: isDesktop ? 13.5 : 12,
            ),
          ),
          AppSpacing.v4,
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: isDesktop ? 22 : 17,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          AppSpacing.v2,
          Text(
            subtitle,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
              fontSize: isDesktop ? 12.5 : 11,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildExportOptionsSection({
    required ThemeData theme,
    required List<Order> filteredOrders,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Download Reports',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (_isExporting)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        AppSpacing.v4,
        Text(
          'Export filtered data for ${_dateRange.formattedRange}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        AppSpacing.v12,
        LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 600;

            final btnExcel = _buildExportCard(
              theme: theme,
              icon: Icons.table_chart_rounded,
              iconColor: AppColors.success,
              badge: '.XLSX',
              title: 'Orders Report (Excel)',
              subtitle: 'KPIs & formatted line items',
              type: 'excel',
              orders: filteredOrders,
            );

            final btnCsv = _buildExportCard(
              theme: theme,
              icon: Icons.grid_on_rounded,
              iconColor: const Color(0xFF2563EB),
              badge: '.CSV',
              title: 'Orders Report (CSV)',
              subtitle: 'Universal raw data table',
              type: 'csv',
              orders: filteredOrders,
            );

            final btnPdf = _buildExportCard(
              theme: theme,
              icon: Icons.picture_as_pdf_rounded,
              iconColor: AppColors.danger,
              badge: '.PDF',
              title: 'Summary Report (PDF)',
              subtitle: 'Branded printable report',
              type: 'pdf',
              orders: filteredOrders,
            );

            final btnWord = _buildExportCard(
              theme: theme,
              icon: Icons.article_rounded,
              iconColor: const Color(0xFF7C3AED),
              badge: '.DOCX',
              title: 'Product Catalog (Word)',
              subtitle: 'Full store catalogue sheet',
              type: 'word',
              orders: filteredOrders,
            );

            if (isMobile) {
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: btnExcel),
                      AppSpacing.h10,
                      Expanded(child: btnCsv),
                    ],
                  ),
                  AppSpacing.v10,
                  Row(
                    children: [
                      Expanded(child: btnPdf),
                      AppSpacing.h10,
                      Expanded(child: btnWord),
                    ],
                  ),
                ],
              );
            } else {
              return Row(
                children: [
                  Expanded(child: btnExcel),
                  AppSpacing.h10,
                  Expanded(child: btnCsv),
                  AppSpacing.h10,
                  Expanded(child: btnPdf),
                  AppSpacing.h10,
                  Expanded(child: btnWord),
                ],
              );
            }
          },
        ),
      ],
    );
  }

  Widget _buildExportCard({
    required ThemeData theme,
    required IconData icon,
    required Color iconColor,
    required String badge,
    required String title,
    required String subtitle,
    required String type,
    required List<Order> orders,
  }) {
    final isCurrentExporting = _isExporting && _exportingType == type;

    return ModernCard(
      padding: const EdgeInsets.all(12),
      onTap: _isExporting ? null : () => _exportReport(type, orders),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: iconColor,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.v8,
          Text(
            title,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          AppSpacing.v2,
          Text(
            subtitle,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          AppSpacing.v8,
          Align(
            alignment: Alignment.centerRight,
            child: isCurrentExporting
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    Icons.download_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersBreakdownHeader(ThemeData theme, int orderCount) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          'Orders in Period ($orderCount)',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyOrdersState(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        children: [
          Icon(
            Icons.receipt_outlined,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          AppSpacing.v12,
          Text(
            'No orders placed in this period',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSpacing.v4,
          Text(
            'Try selecting another date preset or custom range from the top filter.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterControls(
    ThemeData theme,
    Map<String, String> shopOptions,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const Key('report-search-field'),
          controller: _searchCtrl,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            hintText: 'Search Order ID, customer name, mobile, or shop…',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _searchQuery = '');
                    },
                  )
                : null,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        AppSpacing.v8,
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _dropdownChip<String>(
                key: const Key('report-status-filter'),
                value: _statusFilter,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Status: All')),
                  DropdownMenuItem(
                    value: 'pending',
                    child: Text('Status: Pending'),
                  ),
                  DropdownMenuItem(
                    value: 'confirmed',
                    child: Text('Status: Confirmed'),
                  ),
                  DropdownMenuItem(
                    value: 'onProgress',
                    child: Text('Status: On Progress'),
                  ),
                  DropdownMenuItem(
                    value: 'delivered',
                    child: Text('Status: Delivered'),
                  ),
                  DropdownMenuItem(
                    value: 'paymentPending',
                    child: Text('Status: Payment Pending'),
                  ),
                  DropdownMenuItem(
                    value: 'completed',
                    child: Text('Status: Completed'),
                  ),
                  DropdownMenuItem(
                    value: 'cancelled',
                    child: Text('Status: Cancelled'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _statusFilter = v);
                },
              ),
              AppSpacing.h8,
              _dropdownChip<String>(
                key: const Key('report-payment-status-filter'),
                value: _paymentStatusFilter,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Payment: All')),
                  DropdownMenuItem(
                    value: 'pending',
                    child: Text('Payment: Pending'),
                  ),
                  DropdownMenuItem(value: 'paid', child: Text('Payment: Paid')),
                  DropdownMenuItem(
                    value: 'partial',
                    child: Text('Payment: Partial'),
                  ),
                  DropdownMenuItem(
                    value: 'failed',
                    child: Text('Payment: Failed'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _paymentStatusFilter = v);
                },
              ),
              AppSpacing.h8,
              _dropdownChip<String>(
                key: const Key('report-payment-method-filter'),
                value: _paymentMethodFilter,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Method: All')),
                  DropdownMenuItem(value: 'cash', child: Text('Method: Cash')),
                  DropdownMenuItem(value: 'upi', child: Text('Method: UPI')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _paymentMethodFilter = v);
                },
              ),
              if (shopOptions.length > 1) ...[
                AppSpacing.h8,
                _dropdownChip<String>(
                  key: const Key('report-shop-filter'),
                  value: shopOptions.containsKey(_shopFilter)
                      ? _shopFilter
                      : 'all',
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('Shop: All'),
                    ),
                    for (final e in shopOptions.entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text('Shop: ${e.value}'),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _shopFilter = v);
                  },
                ),
              ],
              AppSpacing.h8,
              _dropdownChip<OrderSortOption>(
                key: const Key('report-sort-filter'),
                value: _sortOption,
                items: const [
                  DropdownMenuItem(
                    value: OrderSortOption.latestFirst,
                    child: Text('Sort: Latest First'),
                  ),
                  DropdownMenuItem(
                    value: OrderSortOption.oldestFirst,
                    child: Text('Sort: Oldest First'),
                  ),
                  DropdownMenuItem(
                    value: OrderSortOption.highestAmount,
                    child: Text('Sort: Highest Amount'),
                  ),
                  DropdownMenuItem(
                    value: OrderSortOption.lowestAmount,
                    child: Text('Sort: Lowest Amount'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _sortOption = v);
                },
              ),
              if (_hasSecondaryFilters) ...[
                AppSpacing.h8,
                TextButton.icon(
                  key: const Key('report-clear-filters-btn'),
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                  label: const Text('Clear'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _dropdownChip<T>({
    Key? key,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Container(
      key: key,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.slate200),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isDense: true,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _buildCategoryBreakdownSection(
    ThemeData theme,
    ReportSummary summary,
  ) {
    final entries =
        <(String filterKey, CategoryReportMetrics metrics, Color color)>[
          ('pending', summary.pending, const Color(0xFFE65100)),
          ('confirmed', summary.confirmed, const Color(0xFF1565C0)),
          ('onProgress', summary.onProgress, const Color(0xFF6A1B9A)),
          ('delivered', summary.delivered, const Color(0xFF00838F)),
          ('paymentPending', summary.paymentPending, const Color(0xFFD84315)),
          ('completed', summary.completed, AppColors.success),
          ('cancelled', summary.cancelled, AppColors.danger),
        ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Order Category Breakdown',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        AppSpacing.v4,
        Text(
          'Counts and totals for all 7 order categories (tap any card to filter list).',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        AppSpacing.v10,
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (filterKey, m, color) in entries)
              SizedBox(
                width: 220,
                child: ModernCard(
                  key: Key('report-cat-$filterKey'),
                  padding: const EdgeInsets.all(12),
                  onTap: () => setState(() {
                    _statusFilter = _statusFilter == filterKey
                        ? 'all'
                        : filterKey;
                  }),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          AppSpacing.h6,
                          Expanded(
                            child: Text(
                              m.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: _statusFilter == filterKey
                                    ? color
                                    : AppColors.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${m.count}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: color,
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.v6,
                      Text(
                        'Total: ${formatCurrency(m.totalOrderAmount)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (m.paymentApplicable)
                        Text(
                          'Paid: ${formatCurrency(m.paidAmount)} · Pending: ${formatCurrency(m.pendingAmount)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.slate500,
                          ),
                        )
                      else
                        const Text(
                          'Payment: N/A (Cancelled)',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.slate500,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildRevenuePaymentSection(ThemeData theme, ReportSummary summary) {
    return ModernCard(
      key: const Key('report-revenue-payment-section'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Revenue & Payment Summary',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSpacing.v4,
          Text(
            'Cancelled orders are excluded from revenue. Unpaid & failed amounts are not counted as received.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          AppSpacing.v12,
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _miniStat(
                'Total Paid',
                formatCurrency(summary.paymentsReceived),
                AppColors.success,
              ),
              _miniStat(
                'Pending Payment',
                formatCurrency(summary.totalPendingPayment),
                const Color(0xFFD84315),
              ),
              _miniStat(
                'Cash Received',
                '${formatCurrency(summary.cashReceived)} (${summary.cashOrdersCount})',
                AppColors.textPrimary,
              ),
              _miniStat(
                'Online / UPI',
                '${formatCurrency(summary.upiReceived)} (${summary.upiOrdersCount})',
                const Color(0xFF1565C0),
              ),
              _miniStat(
                'Paid Orders',
                '${summary.paidOrdersCount}',
                AppColors.success,
              ),
              _miniStat(
                'Partially Paid',
                '${summary.partiallyPaidOrdersCount}',
                const Color(0xFF7C3AED),
              ),
              _miniStat(
                'Payment Pending',
                '${summary.paymentPendingOrdersCount}',
                const Color(0xFFE65100),
              ),
              _miniStat(
                'Failed Payments',
                '${summary.failedPaymentOrdersCount}',
                AppColors.danger,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.slate50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.slate500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartsSection(ThemeData theme, ReportSummary summary) {
    if (summary.orders.isEmpty) {
      return const ModernCard(
        key: Key('report-charts-empty'),
        padding: EdgeInsets.all(16),
        child: Text(
          'No chart data available for the selected filters.',
          style: TextStyle(color: AppColors.slate500, fontSize: 13),
        ),
      );
    }

    final totalCount = summary.totalOrders == 0 ? 1 : summary.totalOrders;
    final statusBars = <(String, int, Color)>[
      ('Pending', summary.pending.count, const Color(0xFFE65100)),
      ('Confirmed', summary.confirmed.count, const Color(0xFF1565C0)),
      ('On Progress', summary.onProgress.count, const Color(0xFF6A1B9A)),
      ('Delivered', summary.delivered.count, const Color(0xFF00838F)),
      ('Completed', summary.completed.count, AppColors.success),
      ('Cancelled', summary.cancelled.count, AppColors.danger),
    ];

    final maxTrendRevenue = summary.dailyTrends.fold<double>(
      1.0,
      (m, t) => t.revenue > m ? t.revenue : m,
    );
    final recentTrends = summary.dailyTrends.length > 10
        ? summary.dailyTrends.sublist(summary.dailyTrends.length - 10)
        : summary.dailyTrends;

    return ModernCard(
      key: const Key('report-charts-section'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Order & Revenue Distribution',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSpacing.v12,
          for (final (label, count, color) in statusBars) ...[
            Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: count / totalCount,
                      minHeight: 8,
                      backgroundColor: AppColors.slate100,
                      color: color,
                    ),
                  ),
                ),
                AppSpacing.h8,
                SizedBox(
                  width: 32,
                  child: Text(
                    '$count',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
            AppSpacing.v6,
          ],
          if (recentTrends.isNotEmpty) ...[
            AppSpacing.v12,
            const Text(
              'Daily Revenue Trend',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            AppSpacing.v8,
            for (final t in recentTrends) ...[
              Row(
                children: [
                  SizedBox(
                    width: 68,
                    child: Text(
                      DateFormat('dd MMM').format(t.date),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.slate500,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: t.revenue / maxTrendRevenue,
                        minHeight: 7,
                        backgroundColor: AppColors.slate100,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  AppSpacing.h8,
                  Text(
                    '${t.orderCount} · ${formatCurrency(t.revenue)}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              AppSpacing.v4,
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildOrdersReportTable(ThemeData theme, ReportSummary summary) {
    final orders = summary.orders;
    final cancelledOnly =
        orders.isNotEmpty && orders.every((o) => o.isCancelled);
    final showPaymentCols = !cancelledOnly;
    final displayOrderTotal = cancelledOnly
        ? summary.cancelledOrderValue
        : summary.totalOrderValue;

    const colOrderId = 130.0;
    const colDate = 140.0;
    const colCustomer = 190.0;
    const colStatus = 120.0;
    const colPayment = 140.0;
    const colAmount = 125.0;

    final tableWidth =
        colOrderId +
        colDate +
        colCustomer +
        colStatus +
        colPayment +
        colAmount +
        (showPaymentCols ? colAmount * 2 : 0) +
        24; // horizontal padding

    Widget headerCell(
      String label,
      double width, {
      TextAlign align = TextAlign.left,
    }) {
      return SizedBox(
        width: width,
        child: Text(
          label,
          textAlign: align,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.slate700,
          ),
        ),
      );
    }

    Widget amountCell(
      String text,
      double width, {
      Color? color,
      bool bold = false,
    }) {
      return SizedBox(
        width: width,
        child: Text(
          text,
          textAlign: TextAlign.right,
          style: TextStyle(
            fontSize: bold ? 13 : 12.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: color ?? AppColors.textPrimary,
          ),
        ),
      );
    }

    return ModernCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Table Header
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  decoration: const BoxDecoration(
                    color: AppColors.slate100,
                    border: Border(
                      bottom: BorderSide(color: AppColors.slate200),
                    ),
                  ),
                  child: Row(
                    children: [
                      headerCell('Order ID', colOrderId),
                      headerCell('Date', colDate),
                      headerCell('Customer', colCustomer),
                      headerCell('Status', colStatus),
                      headerCell('Payment', colPayment),
                      headerCell(
                        cancelledOnly ? 'Cancelled Amt' : 'Order Amount',
                        colAmount,
                        align: TextAlign.right,
                      ),
                      if (showPaymentCols) ...[
                        headerCell(
                          'Paid Amount',
                          colAmount,
                          align: TextAlign.right,
                        ),
                        headerCell(
                          'Pending Amount',
                          colAmount,
                          align: TextAlign.right,
                        ),
                      ],
                    ],
                  ),
                ),

                // Order Rows
                for (var i = 0; i < orders.length; i++) ...[
                  Builder(
                    builder: (context) {
                      final order = orders[i];
                      final breakdown = summary.breakdowns[order.id]!;
                      final dateStr = order.createdAt != null
                          ? DateFormat('dd MMM yyyy, hh:mm a')
                                .format(order.createdAt!)
                          : '—';
                      final customer = order.customerName.isNotEmpty
                          ? order.customerName
                          : (order.customerPhone.isNotEmpty
                                ? order.customerPhone
                                : 'Store Customer');
                      final isPaid = order.isPaid;

                      return InkWell(
                        onTap: () => context.push(
                          AppRoutes.adminOrderDetailsPath(order.id),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: i.isOdd
                                ? AppColors.slate50.withValues(alpha: 0.6)
                                : AppColors.white,
                            border: const Border(
                              bottom: BorderSide(color: AppColors.slate100),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: colOrderId,
                                child: Text(
                                  order.reference,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              SizedBox(
                                width: colDate,
                                child: Text(
                                  dateStr,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.slate600,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: colCustomer,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      customer,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (order.customerPhone.isNotEmpty ||
                                        order.companyName.isNotEmpty)
                                      Text(
                                        [
                                          if (order.customerPhone.isNotEmpty)
                                            order.customerPhone,
                                          if (order.companyName.isNotEmpty)
                                            order.companyName,
                                        ].join(' · '),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.slate500,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: colStatus,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: OrderStatusBadge(
                                    status: order.orderStatus,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: colPayment,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      order.paymentMethod.isNotEmpty
                                          ? order.paymentMethodDisplay
                                          : '—',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      order.isCancelled
                                          ? 'N/A'
                                          : (isPaid
                                                ? 'PAID'
                                                : (breakdown.isPartiallyPaid
                                                      ? 'PARTIAL'
                                                      : order
                                                            .paymentStatusDisplay
                                                            .toUpperCase())),
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: order.isCancelled
                                            ? AppColors.slate500
                                            : (isPaid
                                                  ? AppColors.success
                                                  : AppColors.orange.shade800),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              amountCell(
                                formatCurrency(breakdown.totalAmount),
                                colAmount,
                                color: order.isCancelled
                                    ? AppColors.danger
                                    : null,
                              ),
                              if (showPaymentCols) ...[
                                amountCell(
                                  order.isCancelled
                                      ? 'N/A'
                                      : formatCurrency(breakdown.paidAmount),
                                  colAmount,
                                  color: order.isCancelled
                                      ? AppColors.slate400
                                      : AppColors.success,
                                ),
                                amountCell(
                                  order.isCancelled
                                      ? 'N/A'
                                      : formatCurrency(breakdown.pendingAmount),
                                  colAmount,
                                  color: order.isCancelled
                                      ? AppColors.slate400
                                      : (breakdown.pendingAmount > 0
                                            ? AppColors.orange.shade800
                                            : AppColors.slate500),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],

                // Bottom Total Summary Row
                Container(
                  key: const Key('report-table-total-row'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    border: const Border(
                      top: BorderSide(color: AppColors.slate300, width: 1.5),
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: colOrderId + colDate + colCustomer,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'TOTAL (${summary.totalOrders} ${summary.totalOrders == 1 ? 'Order' : 'Orders'})',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            if (!cancelledOnly && summary.cancelled.count > 0)
                              Text(
                                'Excludes ${summary.cancelled.count} cancelled (${formatCurrency(summary.cancelledOrderValue)})',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.danger,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: colStatus + colPayment),
                      amountCell(
                        formatCurrency(displayOrderTotal),
                        colAmount,
                        bold: true,
                        color: cancelledOnly
                            ? AppColors.danger
                            : AppColors.textPrimary,
                      ),
                      if (showPaymentCols) ...[
                        amountCell(
                          formatCurrency(summary.paymentsReceived),
                          colAmount,
                          bold: true,
                          color: AppColors.success,
                        ),
                        amountCell(
                          formatCurrency(summary.totalPendingPayment),
                          colAmount,
                          bold: true,
                          color: AppColors.orange.shade800,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomTotalsSummary(ThemeData theme, ReportSummary summary) {
    final cancelledOnly =
        summary.orders.isNotEmpty && summary.orders.every((o) => o.isCancelled);

    Widget statPill(String label, String value, {Color? color}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.slate200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.slate500,
              ),
            ),
            AppSpacing.v2,
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: color ?? AppColors.textPrimary,
              ),
            ),
          ],
        ),
      );
    }

    return ModernCard(
      key: const Key('report-bottom-totals-summary'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Filtered Report Totals',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSpacing.v10,
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              statPill('Filtered Orders', '${summary.totalOrders}'),
              if (!cancelledOnly) ...[
                statPill(
                  'Total Order Amount',
                  formatCurrency(summary.totalOrderValue),
                ),
                statPill(
                  'Total Paid Amount',
                  formatCurrency(summary.paymentsReceived),
                  color: AppColors.success,
                ),
                statPill(
                  'Total Pending Amount',
                  formatCurrency(summary.totalPendingPayment),
                  color: AppColors.orange.shade800,
                ),
              ],
              if (summary.cancelled.count > 0) ...[
                statPill(
                  'Cancelled Orders',
                  '${summary.cancelled.count}',
                  color: AppColors.danger,
                ),
                statPill(
                  'Cancelled Order Amount',
                  formatCurrency(summary.cancelledOrderValue),
                  color: AppColors.danger,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
