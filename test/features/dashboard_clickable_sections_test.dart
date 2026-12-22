import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/app/theme/app_theme.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/features/admin/admin_shell.dart';
import 'package:myshop/features/admin/dashboard/admin_dashboard_screen.dart';
import 'package:myshop/features/admin/orders/order_pipeline_cubit.dart';
import 'package:myshop/features/admin/orders/order_pipeline_screens.dart';
import 'package:myshop/features/admin/widgets/data_period_filter.dart';

import '../helpers/test_harness.dart';

class _CountRepo extends MockAppRepository {
  int ordersStreamCalls = 0;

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
}

void main() {
  late _CountRepo repo;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    AdminDataPeriodController.instance.reset();
    await AdminOrderPipelineManager.instance.reset();
    resetAdminSidebarScroll();
    repo = _CountRepo();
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
    required String status,
    String paymentStatus = PaymentStatus.pending,
  }) {
    return Order(
      id: id,
      userId: 'u1',
      customerName: 'Buyer $id',
      companyId: TestHarness.admin.companyId,
      companyName: 'GreenLeaf Organics',
      items: const [
        OrderItem(productId: 'p1', qty: 1, unitPrice: 200, name: 'Saffron'),
      ],
      subtotal: 200,
      deliveryCharge: 0,
      totalAmount: 200,
      address: '101 Main St',
      paymentMethod: PaymentMethod.cash,
      paymentStatus: paymentStatus,
      amountPaid: paymentStatus == PaymentStatus.done ? 200 : 0,
      orderStatus: status,
      createdAt: createdAt,
    );
  }

  testWidgets(
    'Dashboard removes View All / Pipeline Board buttons and navigates via clickable section titles with shared data & period',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final pending = makeOrder(
        id: 'ord-dash-p',
        createdAt: now.subtract(const Duration(days: 1)),
        status: OrderStatus.pending,
      );
      final confirmed = makeOrder(
        id: 'ord-dash-c',
        createdAt: now.subtract(const Duration(days: 2)),
        status: OrderStatus.confirmed,
      );
      repo.seedOrder(pending);
      repo.seedOrder(confirmed);

      AdminDataPeriodController.instance.setDays(60);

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

      // View All and Pipeline Board buttons are removed
      expect(find.text('View All'), findsNothing);
      expect(find.text('Pipeline Board'), findsNothing);
      expect(repo.ordersStreamCalls, 1);

      // Tap Payments Awaiting Confirmation title -> opens PaymentPendingOrdersScreen
      await tester.ensureVisible(
        find.byKey(const Key('dashboard-section-payments-awaiting')),
      );
      await tester.tap(
        find.byKey(const Key('dashboard-section-payments-awaiting')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PaymentPendingOrdersScreen), findsOneWidget);
      expect(find.text('Last 60 Days'), findsOneWidget);
      expect(find.byKey(Key('order-card-${pending.id}')), findsOneWidget);
      expect(repo.ordersStreamCalls, 1);

      // Back to Dashboard
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(AdminDashboardScreen), findsOneWidget);

      // Tap CONFIRMED (1) column title -> opens ConfirmedOrdersScreen
      await tester.ensureVisible(
        find.byKey(const Key('dashboard-section-confirmed')),
      );
      await tester.tap(find.byKey(const Key('dashboard-section-confirmed')));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmedOrdersScreen), findsOneWidget);
      expect(find.byKey(Key('order-card-${confirmed.id}')), findsOneWidget);
      expect(repo.ordersStreamCalls, 1);

      // Back to Dashboard and tap PENDING (1) -> opens PendingOrdersScreen
      router.pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('dashboard-section-pending')),
      );
      await tester.tap(find.byKey(const Key('dashboard-section-pending')));
      await tester.pumpAndSettle();

      expect(find.byType(PendingOrdersScreen), findsOneWidget);
      expect(find.byKey(Key('order-card-${pending.id}')), findsOneWidget);
      expect(repo.ordersStreamCalls, 1);
    },
  );
}
