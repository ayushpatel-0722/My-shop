import 'dart:async';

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
import 'package:myshop/features/admin/orders/order_filter_config.dart';
import 'package:myshop/features/admin/orders/order_pipeline_cubit.dart';
import 'package:myshop/features/admin/orders/order_pipeline_screens.dart';
import 'package:myshop/features/admin/widgets/data_period_filter.dart';

import '../helpers/test_harness.dart';

class _ControlledOrderRepo extends MockAppRepository {
  Completer<OrderPageResult>? nextPageCompleter;
  StreamController<List<Order>>? controlledOrdersStream;
  bool failNext = false;
  int ordersPageCalls = 0;

  @override
  Stream<List<Order>> orders({
    String userId = '',
    String companyId = '',
    DateTime? startDate,
    DateTime? endDate,
  }) {
    if (controlledOrdersStream != null) {
      return controlledOrdersStream!.stream;
    }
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
  }) async {
    ordersPageCalls++;
    if (nextPageCompleter != null) {
      final c = nextPageCompleter!;
      nextPageCompleter = null;
      return c.future;
    }
    if (failNext) {
      failNext = false;
      throw StateError('Network timeout');
    }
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
  late _ControlledOrderRepo repo;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    AdminDataPeriodController.instance.reset();
    await AdminOrderPipelineManager.instance.reset();
    repo = _ControlledOrderRepo();
    ServiceLocator.instance.repository = repo;
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() async {
    await AdminOrderPipelineManager.instance.reset();
    AdminDataPeriodController.instance.reset();
    TestHarness.signOut();
  });

  Order makeOrder({
    required String id,
    required DateTime createdAt,
    String status = OrderStatus.pending,
    String paymentMethod = PaymentMethod.cash,
    String customerName = 'Customer',
  }) {
    return Order(
      id: id,
      userId: 'u1',
      customerName: customerName,
      companyId: TestHarness.admin.companyId,
      companyName: 'GreenLeaf Organics',
      items: const [
        OrderItem(productId: 'p1', qty: 1, unitPrice: 120, name: 'Organic Tea'),
      ],
      subtotal: 120,
      deliveryCharge: 0,
      totalAmount: 120,
      address: '101 Main St',
      paymentMethod: paymentMethod,
      paymentStatus: PaymentStatus.pending,
      orderStatus: status,
      createdAt: createdAt,
    );
  }

  testWidgets(
    'Stream-first UI: initial load shows skeleton, live update displays new order, and stream error preserves cached data',
    (tester) async {
      final now = DateTime.now();
      final o1 = makeOrder(
        id: 'ord-cache-1',
        createdAt: now.subtract(const Duration(minutes: 10)),
        customerName: 'Initial Buyer',
      );
      final streamCtrl = StreamController<List<Order>>.broadcast();
      addTearDown(streamCtrl.close);
      repo.controlledOrdersStream = streamCtrl;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: const PendingOrdersScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(M3OrderCardSkeleton), findsWidgets);
      expect(find.byKey(Key('order-card-${o1.id}')), findsNothing);

      // Emit initial snapshot
      streamCtrl.add([o1]);
      await tester.pumpAndSettle();

      expect(find.byType(M3OrderCardSkeleton), findsNothing);
      expect(find.byKey(Key('order-card-${o1.id}')), findsOneWidget);

      // Emit live stream update -> new order appears automatically without loader
      final o2 = makeOrder(
        id: 'ord-cache-2',
        createdAt: now.subtract(const Duration(minutes: 2)),
        customerName: 'Fresh Buyer',
      );
      streamCtrl.add([o2, o1]);
      await tester.pumpAndSettle();

      expect(find.byType(M3OrderCardSkeleton), findsNothing);
      expect(find.byKey(Key('order-card-${o1.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${o2.id}')), findsOneWidget);

      // Stream error keeps cached data & shows non-blocking Retry banner
      streamCtrl.addError(StateError('Network timeout'));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('order-card-${o1.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${o2.id}')), findsOneWidget);
      expect(find.textContaining('Could not refresh orders'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    },
  );

  test('In-flight request deduplication prevents duplicate API calls for same screen', () async {
    final now = DateTime.now();
    final o1 = makeOrder(
      id: 'ord-dedup-1',
      createdAt: now.subtract(const Duration(minutes: 5)),
    );
    final completer = Completer<OrderPageResult>();
    repo.nextPageCompleter = completer;

    final cubit = AdminOrderPipelineManager.instance.cubitFor(
      TestHarness.admin.companyId,
    );

    final f1 = cubit.ensureScreenLoaded(OrderScreenType.pending);
    final f2 = cubit.ensureScreenLoaded(OrderScreenType.pending);
    expect(repo.ordersPageCalls, 1);

    completer.complete(
      OrderPageResult(orders: [o1], hasMore: false, nextCursor: o1.createdAt),
    );
    await Future.wait([f1, f2]);
    expect(repo.ordersPageCalls, 1);
    expect(cubit.state.ordersForCategory(OrderScreenType.pending).length, 1);
  });

  testWidgets(
    'Per-screen filters are preserved when navigating between dedicated order screens',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final deliveredCash = makeOrder(
        id: 'ord-del-cash',
        createdAt: now.subtract(const Duration(minutes: 10)),
        status: OrderStatus.delivered,
        paymentMethod: PaymentMethod.cash,
      );
      final deliveredUpi = makeOrder(
        id: 'ord-del-upi',
        createdAt: now.subtract(const Duration(minutes: 5)),
        status: OrderStatus.delivered,
        paymentMethod: PaymentMethod.upi,
      );
      repo.seedOrder(deliveredCash);
      repo.seedOrder(deliveredUpi);

      final router = GoRouter(
        initialLocation: AppRoutes.adminOrdersDelivered,
        routes: [
          AdminRoute(
            path: AppRoutes.adminOrdersPending,
            builder: (_, _) => const PendingOrdersScreen(),
          ),
          AdminRoute(
            path: AppRoutes.adminOrdersDelivered,
            builder: (_, _) => const DeliveredOrdersScreen(),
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

      // Select Method: UPI on DeliveredOrdersScreen
      await tester.tap(find.byKey(const Key('order-payment-method-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Method: UPI').last);
      await tester.pumpAndSettle();

      expect(find.byKey(Key('order-card-${deliveredUpi.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${deliveredCash.id}')), findsNothing);

      // Navigate to PendingOrdersScreen and back to DeliveredOrdersScreen
      await tester.tap(find.byKey(const Key('nav-order-child-pending')));
      await tester.pumpAndSettle();
      expect(find.byType(PendingOrdersScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-order-child-delivered')));
      await tester.pumpAndSettle();
      expect(find.byType(DeliveredOrdersScreen), findsOneWidget);

      // Method: UPI filter is still preserved!
      expect(find.byKey(Key('order-card-${deliveredUpi.id}')), findsOneWidget);
      expect(find.byKey(Key('order-card-${deliveredCash.id}')), findsNothing);
    },
  );
}
