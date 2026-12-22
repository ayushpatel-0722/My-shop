import '../../../core/models/order.dart';
import 'order_pipeline_cubit.dart';

/// Dedicated screen categories for the 7 Admin Order Management screens.
enum OrderScreenType {
  pending,
  confirmed,
  onProgress,
  delivered,
  paymentPending,
  completed,
  cancelled;

  static OrderScreenType fromTab(OrderPipelineTab tab) {
    switch (tab) {
      case OrderPipelineTab.pending:
        return OrderScreenType.pending;
      case OrderPipelineTab.confirmed:
        return OrderScreenType.confirmed;
      case OrderPipelineTab.onProgress:
        return OrderScreenType.onProgress;
      case OrderPipelineTab.delivered:
        return OrderScreenType.delivered;
      case OrderPipelineTab.paymentPending:
        return OrderScreenType.paymentPending;
      case OrderPipelineTab.completed:
        return OrderScreenType.completed;
      case OrderPipelineTab.cancelled:
        return OrderScreenType.cancelled;
    }
  }
}

/// Centralized per-screen filter & query configuration.
///
/// Ensures each of the 7 dedicated order screens displays only relevant
/// filter controls (never disabled placeholders) and requests only the
/// relevant order statuses.
class OrderScreenFilterConfig {
  const OrderScreenFilterConfig({
    required this.screenType,
    required this.showDateRange,
    required this.showSort,
    required this.showPaymentMethod,
    required this.showPaymentStatus,
    required this.searchHint,
    required this.statuses,
    this.paymentPendingOnly = false,
  });

  final OrderScreenType screenType;
  final bool showDateRange;
  final bool showSort;
  final bool showPaymentMethod;
  final bool showPaymentStatus;
  final String searchHint;

  /// Order statuses to request for this screen (`null` means all active
  /// statuses, e.g. cross-stage Payment Pending).
  final List<String>? statuses;
  final bool paymentPendingOnly;

  static OrderScreenFilterConfig forScreen(OrderScreenType type) {
    switch (type) {
      case OrderScreenType.pending:
        return const OrderScreenFilterConfig(
          screenType: OrderScreenType.pending,
          showDateRange: true,
          showSort: true,
          showPaymentMethod: false,
          showPaymentStatus: false,
          searchHint: 'Search Order ID, customer, mobile, shop, product…',
          statuses: [OrderStatus.pending],
        );
      case OrderScreenType.confirmed:
        return const OrderScreenFilterConfig(
          screenType: OrderScreenType.confirmed,
          showDateRange: true,
          showSort: true,
          showPaymentMethod: false,
          showPaymentStatus: false,
          searchHint: 'Search Order ID, customer, mobile, shop, product…',
          statuses: [OrderStatus.confirmed],
        );
      case OrderScreenType.onProgress:
        return const OrderScreenFilterConfig(
          screenType: OrderScreenType.onProgress,
          showDateRange: true,
          showSort: true,
          showPaymentMethod: false,
          showPaymentStatus: false,
          searchHint: 'Search Order ID, customer, mobile, shop, product…',
          statuses: [
            OrderStatus.packing,
            OrderStatus.ready,
            OrderStatus.onTheWay,
          ],
        );
      case OrderScreenType.delivered:
        return const OrderScreenFilterConfig(
          screenType: OrderScreenType.delivered,
          showDateRange: true,
          showSort: true,
          showPaymentMethod: true,
          showPaymentStatus: false,
          searchHint: 'Search Order ID, customer, mobile, shop, product…',
          statuses: [OrderStatus.delivered],
        );
      case OrderScreenType.paymentPending:
        return const OrderScreenFilterConfig(
          screenType: OrderScreenType.paymentPending,
          showDateRange: true,
          showSort: true,
          showPaymentMethod: true,
          showPaymentStatus: true,
          searchHint: 'Search Order ID, customer, mobile, shop…',
          statuses: null,
          paymentPendingOnly: true,
        );
      case OrderScreenType.completed:
        return const OrderScreenFilterConfig(
          screenType: OrderScreenType.completed,
          showDateRange: true,
          showSort: true,
          showPaymentMethod: false,
          showPaymentStatus: false,
          searchHint: 'Search Order ID, customer, mobile, shop, product…',
          statuses: [OrderStatus.completed, OrderStatus.delivered],
        );
      case OrderScreenType.cancelled:
        return const OrderScreenFilterConfig(
          screenType: OrderScreenType.cancelled,
          showDateRange: true,
          showSort: true,
          showPaymentMethod: false,
          showPaymentStatus: false,
          searchHint: 'Search Order ID, customer, mobile, reason, shop…',
          statuses: [OrderStatus.cancelled],
        );
    }
  }
}
