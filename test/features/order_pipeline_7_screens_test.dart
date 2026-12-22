import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/app/theme/app_theme.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/features/admin/admin_shell.dart';
import 'package:myshop/features/admin/dashboard/admin_dashboard_screen.dart';
import 'package:myshop/features/admin/orders/order_pipeline_cubit.dart';
import 'package:myshop/features/admin/orders/order_pipeline_screens.dart';
import 'package:myshop/features/admin/widgets/data_period_filter.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    AdminDataPeriodController.instance.reset();
    await AdminOrderPipelineManager.instance.reset();
    resetAdminSidebarScroll();
    repo = TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() async {
    await AdminOrderPipelineManager.instance.reset();
    AdminDataPeriodController.instance.reset();
    resetAdminSidebarScroll();
    TestHarness.signOut();
  });

  GoRouter buildOrderRouter({String initialLocation = AppRoutes.admin}) =>
      GoRouter(
        initialLocation: initialLocation,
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

  Widget buildRouterApp(GoRouter router) => MaterialApp.router(
    theme: AppTheme.light(),
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: appLocalizationsDelegates,
    routerConfig: router,
  );

  Future<Order> placeOrder({
    required String status,
    String paymentStatus = PaymentStatus.pending,
    String customerName = 'Customer',
  }) async {
    if (paymentStatus == PaymentStatus.done || status != OrderStatus.pending) {
      final seeded = Order(
        id: 'ord-${DateTime.now().microsecondsSinceEpoch}-$customerName',
        userId: 'u1',
        customerName: customerName,
        companyId: TestHarness.admin.companyId,
        companyName: 'GreenLeaf Organics',
        items: const [
          OrderItem(
            productId: 'p1',
            qty: 1,
            unitPrice: 250,
            name: 'Organic Honey',
          ),
        ],
        subtotal: 250,
        deliveryCharge: 0,
        totalAmount: 250,
        address: '101 Main St',
        paymentMethod: PaymentMethod.cash,
        paymentStatus: paymentStatus,
        amountPaid: paymentStatus == PaymentStatus.done ? 250 : 0,
        orderStatus: status,
        createdAt: DateTime.now(),
      );
      repo.seedOrder(seeded);
      return seeded;
    }
    return repo.placeOrder(
      Order(
        id: '',
        userId: 'u1',
        customerName: customerName,
        companyId: TestHarness.admin.companyId,
        companyName: 'GreenLeaf Organics',
        items: const [
          OrderItem(
            productId: 'p1',
            qty: 1,
            unitPrice: 250,
            name: 'Organic Honey',
          ),
        ],
        subtotal: 250,
        deliveryCharge: 0,
        totalAmount: 250,
        address: '101 Main St',
        paymentMethod: PaymentMethod.cash,
        paymentStatus: PaymentStatus.pending,
        orderStatus: OrderStatus.pending,
      ),
    );
  }

  testWidgets(
    'Desktop sidebar: Order Pipeline expands/collapses 7 children and navigates to dedicated screens',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final router = buildOrderRouter(initialLocation: AppRoutes.admin);
      await tester.pumpWidget(buildRouterApp(router));
      await tester.pumpAndSettle();

      // Initially collapsed on Dashboard.
      expect(
        find.byKey(const Key('nav-order-pipeline-parent')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('nav-order-child-pending')), findsNothing);

      // Tap Order Pipeline -> expands all 7 children.
      await tester.tap(find.byKey(const Key('nav-order-pipeline-parent')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('nav-order-child-pending')), findsOneWidget);
      expect(
        find.byKey(const Key('nav-order-child-confirmed')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('nav-order-child-on-progress')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('nav-order-child-delivered')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('nav-order-child-payment-pending')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('nav-order-child-completed')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('nav-order-child-cancelled')),
        findsOneWidget,
      );

      // Navigate to On Progress -> shows nested tabs only, not all 7 main tabs.
      await tester.tap(find.byKey(const Key('nav-order-child-on-progress')));
      await tester.pumpAndSettle();

      expect(find.byType(OnProgressOrdersScreen), findsOneWidget);
      expect(find.byKey(const Key('on-progress-sub-picking')), findsOneWidget);
      expect(find.byKey(const Key('on-progress-sub-ready')), findsOneWidget);
      expect(find.byKey(const Key('on-progress-sub-onTheWay')), findsOneWidget);
      expect(find.text('Last 30 Days'), findsOneWidget);

      // Navigate to Delivered -> shows Payment Pending and Payment Done nested tabs.
      await tester.tap(find.byKey(const Key('nav-order-child-delivered')));
      await tester.pumpAndSettle();
      expect(find.byType(DeliveredOrdersScreen), findsOneWidget);
      expect(find.textContaining('Payment Pending'), findsWidgets);
      expect(find.textContaining('Payment Done'), findsOneWidget);

      // Tap Order Pipeline again -> collapses children.
      await tester.tap(find.byKey(const Key('nav-order-pipeline-parent')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-order-child-pending')), findsNothing);
    },
  );

  testWidgets(
    'Mobile drawer: Order Pipeline expands 7 children and opens Cancelled Orders',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final cancelled = await placeOrder(
        status: OrderStatus.pending,
        customerName: 'Cancelled Buyer',
      );
      await repo.cancelOrder(
        cancelled.id,
        companyId: TestHarness.admin.companyId,
        reason: 'Out of stock',
      );

      final router = buildOrderRouter(
        initialLocation: AppRoutes.adminOrdersPending,
      );
      await tester.pumpWidget(buildRouterApp(router));
      await tester.pumpAndSettle();

      // Open drawer
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('nav-order-pipeline-parent')),
        findsOneWidget,
      );
      // Auto-expanded when on an order child route; tapping collapses then expands.
      expect(find.byKey(const Key('nav-order-child-cancelled')), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-order-pipeline-parent')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-order-child-cancelled')), findsNothing);

      await tester.tap(find.byKey(const Key('nav-order-pipeline-parent')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-order-child-cancelled')), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-order-child-cancelled')));
      await tester.pumpAndSettle();

      expect(find.byType(CancelledOrdersScreen), findsOneWidget);
      expect(find.byKey(Key('order-card-${cancelled.id}')), findsOneWidget);
      expect(find.textContaining('Out of stock'), findsOneWidget);
    },
  );

  testWidgets(
    'Live status update: confirming on PendingOrdersScreen immediately updates ConfirmedOrdersScreen via shared cubit',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final pending = await placeOrder(
        status: OrderStatus.pending,
        customerName: 'Aarav Patel',
      );

      final router = buildOrderRouter(
        initialLocation: AppRoutes.adminOrdersPending,
      );
      await tester.pumpWidget(buildRouterApp(router));
      await tester.pumpAndSettle();

      expect(find.byType(PendingOrdersScreen), findsOneWidget);
      expect(find.byKey(Key('order-card-${pending.id}')), findsOneWidget);

      // Confirm the order on PendingOrdersScreen.
      await tester.tap(find.byKey(Key('order-advance-${pending.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm').last);
      await tester.pumpAndSettle();

      // Immediately disappears from PendingOrdersScreen.
      expect(find.byKey(Key('order-card-${pending.id}')), findsNothing);

      // Navigate to ConfirmedOrdersScreen -> immediately visible there.
      await tester.tap(find.byKey(const Key('nav-order-child-confirmed')));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmedOrdersScreen), findsOneWidget);
      expect(find.byKey(Key('order-card-${pending.id}')), findsOneWidget);
    },
  );

  testWidgets(
    'CompletedOrdersScreen and PaymentPendingOrdersScreen classify orders accurately',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final unpaidConfirmed = await placeOrder(
        status: OrderStatus.confirmed,
        paymentStatus: PaymentStatus.pending,
        customerName: 'Unpaid Buyer',
      );
      final completed = await placeOrder(
        status: OrderStatus.completed,
        paymentStatus: PaymentStatus.done,
        customerName: 'Completed Buyer',
      );

      final router = buildOrderRouter(
        initialLocation: AppRoutes.adminOrdersPaymentPending,
      );
      await tester.pumpWidget(buildRouterApp(router));
      await tester.pumpAndSettle();

      expect(find.byType(PaymentPendingOrdersScreen), findsOneWidget);
      expect(
        find.byKey(Key('order-card-${unpaidConfirmed.id}')),
        findsOneWidget,
      );
      expect(find.byKey(Key('order-card-${completed.id}')), findsNothing);

      await tester.tap(find.byKey(const Key('nav-order-child-completed')));
      await tester.pumpAndSettle();

      expect(find.byType(CompletedOrdersScreen), findsOneWidget);
      expect(find.byKey(Key('order-card-${completed.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${unpaidConfirmed.id}')), findsNothing);
    },
  );
}
