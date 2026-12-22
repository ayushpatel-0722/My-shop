import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/app/theme/app_theme.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/repositories/app_repository.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/core/widgets/modern_shimmer.dart';
import 'package:myshop/features/admin/admin_shell.dart';
import 'package:myshop/features/admin/dashboard/admin_dashboard_screen.dart';
import 'package:myshop/features/admin/orders/order_pipeline_cubit.dart';
import 'package:myshop/features/admin/orders/order_pipeline_screens.dart';
import 'package:myshop/features/admin/widgets/data_period_filter.dart';

import '../helpers/test_harness.dart';

class _TrackingRepo extends MockAppRepository {
  int ordersStreamCalls = 0;
  int ordersPageCalls = 0;

  @override
  Stream<List<Order>> orders({
    String userId = '',
    String companyId = '',
    DateTime? startDate,
    DateTime? endDate,
  }) {
    ordersStreamCalls++;
    return super.orders(
      userId: userId,
      companyId: companyId,
      startDate: startDate,
      endDate: endDate,
    );
  }

  @override
  Future<OrderPageResult> ordersPage({
    required String companyId,
    DateTime? startDate,
    DateTime? endDate,
    List<String>? statuses,
    bool paymentPendingOnly = false,
    int limit = 20,
    DateTime? startAfterCreatedAt,
  }) {
    ordersPageCalls++;
    return super.ordersPage(
      companyId: companyId,
      startDate: startDate,
      endDate: endDate,
      statuses: statuses,
      paymentPendingOnly: paymentPendingOnly,
      limit: limit,
      startAfterCreatedAt: startAfterCreatedAt,
    );
  }
}

void main() {
  late _TrackingRepo repo;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    AdminDataPeriodController.instance.reset();
    await AdminOrderPipelineManager.instance.reset();
    resetAdminSidebarScroll();
    repo = _TrackingRepo();
    ServiceLocator.instance.repository = repo;
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() async {
    await AdminOrderPipelineManager.instance.reset();
    AdminDataPeriodController.instance.reset();
    resetAdminSidebarScroll();
    TestHarness.signOut();
  });

  Order makeOrder({
    required String id,
    required DateTime createdAt,
    String status = OrderStatus.pending,
    String paymentStatus = PaymentStatus.pending,
    String customerName = 'Customer',
  }) {
    return Order(
      id: id,
      userId: 'u1',
      customerName: customerName,
      companyId: TestHarness.admin.companyId,
      companyName: 'GreenLeaf Organics',
      items: const [
        OrderItem(productId: 'p1', qty: 1, unitPrice: 150, name: 'Cardamom'),
      ],
      subtotal: 150,
      deliveryCharge: 0,
      totalAmount: 150,
      address: '101 Main St',
      paymentMethod: PaymentMethod.cash,
      paymentStatus: paymentStatus,
      amountPaid: paymentStatus == PaymentStatus.done ? 150 : 0,
      orderStatus: status,
      createdAt: createdAt,
    );
  }

  testWidgets(
    'Dashboard fetches once and all 7 Order Screens display shared live data with zero extra fetches or loaders',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final pending = makeOrder(
        id: 'ord-single-pending',
        createdAt: now.subtract(const Duration(days: 2)),
        status: OrderStatus.pending,
        customerName: 'Pending Buyer',
      );
      final confirmed = makeOrder(
        id: 'ord-single-confirmed',
        createdAt: now.subtract(const Duration(days: 3)),
        status: OrderStatus.confirmed,
        customerName: 'Confirmed Buyer',
      );
      final completed = makeOrder(
        id: 'ord-single-completed',
        createdAt: now.subtract(const Duration(days: 4)),
        status: OrderStatus.completed,
        paymentStatus: PaymentStatus.done,
        customerName: 'Completed Buyer',
      );
      final cancelled = makeOrder(
        id: 'ord-single-cancelled',
        createdAt: now.subtract(const Duration(days: 5)),
        status: OrderStatus.cancelled,
        customerName: 'Cancelled Buyer',
      );
      final old45d = makeOrder(
        id: 'ord-old-45d',
        createdAt: now.subtract(const Duration(days: 45)),
        status: OrderStatus.pending,
        customerName: 'Old 45d Buyer',
      );

      repo.seedOrder(pending);
      repo.seedOrder(confirmed);
      repo.seedOrder(completed);
      repo.seedOrder(cancelled);
      repo.seedOrder(old45d);

      final router = GoRouter(
        initialLocation: AppRoutes.admin,
        routes: [
          AdminRoute(
            path: AppRoutes.admin,
            builder: (_, _) => const AdminDashboardScreen(),
          ),
          AdminRoute(
            path: AppRoutes.adminOrdersPending,
            builder: (_, _) => const PendingOrdersScreen(),
          ),
          AdminRoute(
            path: AppRoutes.adminOrdersConfirmed,
            builder: (_, _) => const ConfirmedOrdersScreen(),
          ),
          AdminRoute(
            path: AppRoutes.adminOrdersOnProgress,
            builder: (_, _) => const OnProgressOrdersScreen(),
          ),
          AdminRoute(
            path: AppRoutes.adminOrdersDelivered,
            builder: (_, _) => const DeliveredOrdersScreen(),
          ),
          AdminRoute(
            path: AppRoutes.adminOrdersPaymentPending,
            builder: (_, _) => const PaymentPendingOrdersScreen(),
          ),
          AdminRoute(
            path: AppRoutes.adminOrdersCompleted,
            builder: (_, _) => const CompletedOrdersScreen(),
          ),
          AdminRoute(
            path: AppRoutes.adminOrdersCancelled,
            builder: (_, _) => const CancelledOrdersScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.light(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();

      // Dashboard opened -> exactly 1 shared stream subscription, 0 ordersPage calls.
      expect(repo.ordersStreamCalls, 1);
      expect(repo.ordersPageCalls, 0);

      // Expand Order Pipeline menu and visit all 7 screens.
      await tester.tap(find.byKey(const Key('nav-order-pipeline-parent')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nav-order-child-pending')));
      await tester.pumpAndSettle();
      expect(find.byType(M3OrderCardSkeleton), findsNothing);
      expect(find.byKey(Key('order-card-${pending.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${old45d.id}')), findsNothing);

      await tester.tap(find.byKey(const Key('nav-order-child-confirmed')));
      await tester.pumpAndSettle();
      expect(find.byType(M3OrderCardSkeleton), findsNothing);
      expect(find.byKey(Key('order-card-${confirmed.id}')), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-order-child-on-progress')));
      await tester.pumpAndSettle();
      expect(find.byType(M3OrderCardSkeleton), findsNothing);

      await tester.tap(find.byKey(const Key('nav-order-child-delivered')));
      await tester.pumpAndSettle();
      expect(find.byType(M3OrderCardSkeleton), findsNothing);

      await tester.tap(
        find.byKey(const Key('nav-order-child-payment-pending')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(M3OrderCardSkeleton), findsNothing);

      await tester.tap(find.byKey(const Key('nav-order-child-completed')));
      await tester.pumpAndSettle();
      expect(find.byType(M3OrderCardSkeleton), findsNothing);
      expect(find.byKey(Key('order-card-${completed.id}')), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-order-child-cancelled')));
      await tester.pumpAndSettle();
      expect(find.byType(M3OrderCardSkeleton), findsNothing);
      expect(find.byKey(Key('order-card-${cancelled.id}')), findsOneWidget);

      // Still ONLY 1 stream subscription and ZERO ordersPage calls across all 7 screens!
      expect(repo.ordersStreamCalls, 1);
      expect(repo.ordersPageCalls, 0);

      // Live stream update: seeding a new cancelled order updates CancelledOrdersScreen immediately.
      final liveCancelled = makeOrder(
        id: 'ord-live-cancelled',
        createdAt: now,
        status: OrderStatus.cancelled,
        customerName: 'Live Cancelled',
      );
      repo.seedOrder(liveCancelled);
      await tester.pumpAndSettle();
      expect(find.byKey(Key('order-card-${liveCancelled.id}')), findsOneWidget);
      expect(repo.ordersStreamCalls, 1);

      // Changing date range to 60 days replaces the single shared subscription.
      await tester.tap(find.byKey(const Key('nav-order-child-pending')));
      await tester.pumpAndSettle();
      AdminDataPeriodController.instance.setDays(60);
      await tester.pumpAndSettle();

      expect(repo.ordersStreamCalls, 2);
      expect(find.byKey(Key('order-card-${old45d.id}')), findsOneWidget);
    },
  );
}
