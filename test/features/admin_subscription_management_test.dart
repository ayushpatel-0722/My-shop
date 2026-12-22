import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/models/subscription_management.dart';
import 'package:myshop/core/services/rtdb_subscription_service.dart';
import 'package:myshop/features/admin/subscription/admin_subscription_management_screen.dart';
import 'package:myshop/features/admin/subscription/subscription_management_cubit.dart';

import '../helpers/test_harness.dart';

class _FakeRtdbReader implements SubscriptionRtdbReader {
  final StreamController<OrderSubscriptionPlanConfig> orderCtrl =
      StreamController<OrderSubscriptionPlanConfig>.broadcast();
  final StreamController<ProductCategorySubscriptionConfig> prodCatCtrl =
      StreamController<ProductCategorySubscriptionConfig>.broadcast();
  final StreamController<List<PopularSearchKeyword>> popularCtrl =
      StreamController<List<PopularSearchKeyword>>.broadcast();

  @override
  Stream<OrderSubscriptionPlanConfig> watchOrderPlan() => orderCtrl.stream;

  @override
  Stream<ProductCategorySubscriptionConfig> watchProductCategoryPlan() =>
      prodCatCtrl.stream;

  @override
  Stream<List<PopularSearchKeyword>> watchPopularSearches() =>
      popularCtrl.stream;

  Future<void> dispose() async {
    await orderCtrl.close();
    await prodCatCtrl.close();
    await popularCtrl.close();
  }
}

void main() {
  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() {
    TestHarness.signOut();
  });

  group('Subscription Management Models & JSON Parsing', () {
    test('order_plan.json parses all 11 Order slabs and popularSearch', () {
      final rawJson = jsonDecode(
        File('order_plan.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final plans = rawJson['subscriptionPlans'] as Map<String, dynamic>;

      final orderConfig = OrderSubscriptionPlanConfig.fromDynamic(
        plans['orderBased'],
      );
      expect(orderConfig.isActive, isTrue);
      expect(orderConfig.plans, hasLength(11));
      expect(orderConfig.plans.first.salesLabel, '₹0 – ₹15,000');
      expect(orderConfig.plans.first.monthlyFee, 0);
      expect(orderConfig.plans[8].salesLabel, '₹50 Lakh – ₹1 Crore');
      expect(formatInr(orderConfig.plans[8].monthlyFee), '₹1,00,000');
      expect(orderConfig.plans.last.salesLabel, '₹2 Crore+');
      expect(formatInr(orderConfig.plans.last.monthlyFee), '₹1,50,000');

      final popular = PopularSearchKeyword.listFromDynamic(
        rawJson['popularSearch'],
      );
      expect(popular, hasLength(5));
      expect(popular.first.keyword, 'Whole Black Pepper');
      expect(popular.last.keyword, 'Keychron K8');

      final prodCatConfig = ProductCategorySubscriptionConfig.fromDynamic(
        plans['productCategoryBased'],
      );
      expect(prodCatConfig.productPlans, hasLength(3));
      expect(prodCatConfig.categoryPlans, hasLength(3));
      expect(
        prodCatConfig.applicableTotalFee(totalProducts: 30, totalCategories: 3),
        0,
      );
      expect(
        prodCatConfig.applicableTotalFee(totalProducts: 40, totalCategories: 4),
        10000,
      );
      expect(
        prodCatConfig.applicableTotalFee(totalProducts: 50, totalCategories: 5),
        18000,
      );
    });

    test('matches product & category slabs independently', () {
      final config = ProductCategorySubscriptionConfig.fromDynamic({
        'title': 'Product & Category Subscription Plan',
        'isActive': true,
        'productPlans': [
          {
            'id': 'p1',
            'label': 'Starter Products',
            'minProducts': 0,
            'maxProducts': 30,
            'monthlyFee': 1500,
          },
          {
            'id': 'p2',
            'label': 'Growth Products',
            'minProducts': 31,
            'maxProducts': 100,
            'monthlyFee': 3500,
          },
        ],
        'categoryPlans': [
          {
            'id': 'c1',
            'label': 'Basic Categories',
            'minCategories': 1,
            'maxCategories': 5,
            'monthlyFee': 1000,
          },
        ],
      });

      final matchedProd = config.matchProductSlab(51);
      final matchedCat = config.matchCategorySlab(4);
      expect(matchedProd?.id, 'p2');
      expect(matchedCat?.id, 'c1');
      expect(
        config.applicableTotalFee(totalProducts: 51, totalCategories: 4),
        4500,
      );
    });
  });

  group('AdminSubscriptionManagementScreen Widget Tests', () {
    testWidgets(
      'displays Order Plan, Product & Category Plan, and Read-Only Popular Searches',
      (tester) async {
        final fakeRtdb = _FakeRtdbReader();
        addTearDown(fakeRtdb.dispose);

        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          buildTestApp(
            AdminSubscriptionManagementScreen(
              rtdbReader: fakeRtdb,
              usageLoader: () async => const ShopCatalogUsage(
                totalProducts: 51,
                publishedProducts: 49,
                unpublishedProducts: 2,
                totalCategories: 4,
              ),
            ),
            user: TestHarness.admin,
            size: const Size(1280, 900),
          ),
        );
        await tester.pump();

        // Loading state first
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // Emit RTDB data
        final rawJson = jsonDecode(
          File('order_plan.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        final plans = rawJson['subscriptionPlans'] as Map<String, dynamic>;
        fakeRtdb.orderCtrl.add(
          OrderSubscriptionPlanConfig.fromDynamic(plans['orderBased']),
        );
        fakeRtdb.prodCatCtrl.add(
          ProductCategorySubscriptionConfig.fromDynamic({
            'title': 'Product & Category Subscription Plan',
            'isActive': true,
            'productPlans': [
              {
                'id': 'p1',
                'label': 'Up to 30 Products',
                'minProducts': 0,
                'maxProducts': 30,
                'monthlyFee': 1500,
              },
              {
                'id': 'p2',
                'label': '31 to 100 Products',
                'minProducts': 31,
                'maxProducts': 100,
                'monthlyFee': 3500,
              },
            ],
            'categoryPlans': [
              {
                'id': 'c1',
                'label': 'Up to 5 Categories',
                'minCategories': 1,
                'maxCategories': 5,
                'monthlyFee': 1000,
              },
            ],
          }),
        );
        fakeRtdb.popularCtrl.add(
          PopularSearchKeyword.listFromDynamic(rawJson['popularSearch']),
        );
        await tester.pumpAndSettle();

        // Tab 1: Order Plan
        expect(find.text('Order Subscription Plan'), findsOneWidget);
        expect(find.text('₹0 – ₹15,000'), findsOneWidget);
        expect(find.text('₹1,00,000'), findsOneWidget);
        expect(find.text('₹2 Crore+'), findsOneWidget);
        expect(find.text('₹1,50,000'), findsOneWidget);

        // Tab 2: Product & Category Plan
        await tester.tap(find.text('Product & Category Plan'));
        await tester.pumpAndSettle();
        expect(find.text('Current Shop Usage'), findsOneWidget);
        expect(find.text('51'), findsOneWidget);
        expect(find.text('4'), findsOneWidget);
        expect(find.text('₹4,500'), findsOneWidget);
        await tester.drag(find.byType(ListView).last, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(find.text('Current Match'), findsNWidgets(2));

        // Tab 3: Popular Searches (Strictly Read-Only)
        await tester.tap(find.text('Popular Searches'));
        await tester.pumpAndSettle();
        expect(find.text('Popular Search Management'), findsOneWidget);
        expect(find.text('Whole Black Pepper'), findsOneWidget);
        expect(find.text('Apple iPad'), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsNothing);
        expect(find.byIcon(Icons.edit_outlined), findsNothing);
        expect(find.byIcon(Icons.add), findsNothing);
      },
    );

    testWidgets('shows error state and retries cleanly on mobile layout', (
      tester,
    ) async {
      final fakeRtdb = _FakeRtdbReader();
      addTearDown(fakeRtdb.dispose);

      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        buildTestApp(
          AdminSubscriptionManagementScreen(
            rtdbReader: fakeRtdb,
            usageLoader: () async => const ShopCatalogUsage.zero(),
          ),
          user: TestHarness.admin,
          size: const Size(375, 812),
        ),
      );
      await tester.pump();

      fakeRtdb.orderCtrl.addError(Exception('Permission denied'));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();

      fakeRtdb.orderCtrl.add(
        OrderSubscriptionPlanConfig.fromDynamic({
          'title': 'Order Subscription Plan',
          'isActive': true,
          'plans': [
            {
              'id': 'order_1',
              'minSales': 0,
              'maxSales': 15000,
              'salesLabel': '₹0 – ₹15,000',
              'monthlyFee': 0,
            },
          ],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('₹0 – ₹15,000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
