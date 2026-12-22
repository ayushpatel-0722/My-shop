import 'package:material_ui/material_ui.dart';

import 'admin_orders_screen.dart';
import 'order_pipeline_cubit.dart';

/// Screen 1: Dedicated Pending Orders screen.
class PendingOrdersScreen extends StatelessWidget {
  const PendingOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AdminOrdersScreen(
      key: ValueKey('screen-pending-orders'),
      initialTab: OrderPipelineTab.pending,
      title: 'Pending Orders',
      singleSectionMode: true,
    );
  }
}

/// Screen 2: Dedicated Confirmed Orders screen.
class ConfirmedOrdersScreen extends StatelessWidget {
  const ConfirmedOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AdminOrdersScreen(
      key: ValueKey('screen-confirmed-orders'),
      initialTab: OrderPipelineTab.confirmed,
      title: 'Confirmed Orders',
      singleSectionMode: true,
    );
  }
}

/// Screen 3: Dedicated On Progress screen with Picking / Ready / On The Way nested tabs.
class OnProgressOrdersScreen extends StatelessWidget {
  const OnProgressOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AdminOrdersScreen(
      key: ValueKey('screen-on-progress-orders'),
      initialTab: OrderPipelineTab.onProgress,
      title: 'On Progress',
      singleSectionMode: true,
    );
  }
}

/// Screen 4: Dedicated Delivered screen with Payment Pending / Payment Done nested tabs.
class DeliveredOrdersScreen extends StatelessWidget {
  const DeliveredOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AdminOrdersScreen(
      key: ValueKey('screen-delivered-orders'),
      initialTab: OrderPipelineTab.delivered,
      title: 'Delivered',
      singleSectionMode: true,
    );
  }
}

/// Screen 5: Dedicated global Payment Pending screen.
class PaymentPendingOrdersScreen extends StatelessWidget {
  const PaymentPendingOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AdminOrdersScreen(
      key: ValueKey('screen-payment-pending-orders'),
      initialTab: OrderPipelineTab.paymentPending,
      title: 'Payment Pending',
      singleSectionMode: true,
    );
  }
}

/// Screen 6: Dedicated Completed Orders screen.
class CompletedOrdersScreen extends StatelessWidget {
  const CompletedOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AdminOrdersScreen(
      key: ValueKey('screen-completed-orders'),
      initialTab: OrderPipelineTab.completed,
      title: 'Completed Orders',
      singleSectionMode: true,
    );
  }
}

/// Screen 7: Dedicated read-only Cancelled Orders screen.
class CancelledOrdersScreen extends StatelessWidget {
  const CancelledOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AdminOrdersScreen(
      key: ValueKey('screen-cancelled-orders'),
      initialTab: OrderPipelineTab.cancelled,
      title: 'Cancelled Orders',
      singleSectionMode: true,
    );
  }
}
