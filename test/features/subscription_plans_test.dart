import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/domain/category_limits.dart';
import 'package:myshop/core/domain/subscription_plans.dart';
import 'package:myshop/core/models/app_user.dart';
import 'package:myshop/core/models/category.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/features/admin/categories/admin_add_category_screen.dart';
import 'package:myshop/features/admin/categories/admin_categories_screen.dart';
import 'package:myshop/features/admin/subscription/admin_subscription_screen.dart';

import '../helpers/test_harness.dart';

const _admin = AppUser(
  id: 'a_plan',
  companyId: 'c_sub',
  companyName: 'Sub Shop',
  name: 'Sub Admin',
  email: 'sub@shop.in',
  role: 'admin',
);

void main() {
  group('SubscriptionPlan', () {
    test('the three plans and their limits', () {
      expect(SubscriptionPlan.basic.maxProducts, 30);
      expect(SubscriptionPlan.golden.maxProducts, 40);
      expect(SubscriptionPlan.diamond.maxProducts, 60);
      expect(SubscriptionPlan.basic.extraUnpublishedProducts, 5);
      expect(SubscriptionPlan.golden.extraUnpublishedProducts, 5);
      expect(SubscriptionPlan.diamond.extraUnpublishedProducts, 5);
      expect(SubscriptionPlan.basic.totalProducts, 35);
      expect(SubscriptionPlan.golden.totalProducts, 45);
      expect(SubscriptionPlan.diamond.totalProducts, 65);
      expect(SubscriptionPlan.basic.maxCategories, 3);
      expect(SubscriptionPlan.golden.maxCategories, 4);
      expect(SubscriptionPlan.diamond.maxCategories, 5);
    });

    test('read from the stored value, any case; unknown is null', () {
      expect(SubscriptionPlan.fromId('Golden'), SubscriptionPlan.golden);
      expect(SubscriptionPlan.fromId(' diamond '), SubscriptionPlan.diamond);
      expect(SubscriptionPlan.fromId('platinum'), isNull);
      expect(SubscriptionPlan.fromId(null), isNull);
    });

    test('a plain max_products number maps to the matching plan', () {
      expect(SubscriptionPlan.matchingMaxProducts(30), SubscriptionPlan.basic);
      expect(SubscriptionPlan.matchingMaxProducts(40), SubscriptionPlan.golden);
      expect(
        SubscriptionPlan.matchingMaxProducts(60),
        SubscriptionPlan.diamond,
      );
      expect(SubscriptionPlan.matchingMaxProducts(50), isNull);
    });

    test('upgrades are the bigger plans only', () {
      expect(SubscriptionPlan.basic.upgrades, [
        SubscriptionPlan.golden,
        SubscriptionPlan.diamond,
      ]);
      expect(SubscriptionPlan.diamond.upgrades, isEmpty);
    });

    test('contact is Ayush Patel', () {
      expect(PlanContact.name, 'Ayush Patel');
      expect(PlanContact.email, 'work.ayushkumar112428@gmail.com');
    });
  });

  group('Company limit follows its plan', () {
    test(
      'plan decides max_products and max_categories, whatever overrides say',
      () {
        final c = Company.fromMap('c', {
          'name': 'x',
          'plan': 'golden',
          'max_products': 5,
          'max_categories': 9,
        });
        expect(c.plan, SubscriptionPlan.golden);
        expect(c.maxProducts, 40);
        expect(c.maxCategories, 4);
        expect(c.effectiveMaxCategories, 4);
      },
    );
    test('no plan: max_products is used; neither: no limit', () {
      expect(
        Company.fromMap('c', {'name': 'x', 'max_products': 30}).maxProducts,
        30,
      );
      expect(
        Company.fromMap('c', {'name': 'x', 'max_products': 30}).maxCategories,
        3,
      );
      expect(Company.fromMap('c', {'name': 'x'}).maxProducts, isNull);
      expect(Company.fromMap('c', {'name': 'x'}).maxCategories, isNull);
    });
    test('the app never writes plan back', () {
      const c = Company(
        id: 'c',
        name: 'x',
        slug: 'x',
        plan: SubscriptionPlan.basic,
      );
      expect(c.toMap().containsKey('plan'), isFalse);
      expect(c.toEditableMap().containsKey('plan'), isFalse);
    });
  });

  group('Subscription Plan page', () {
    late MockAppRepository repo;

    setUp(() {
      TestHarness.setupPlatformChannels();
      repo = TestHarness.useMockRepository();
      TestHarness.signIn(_admin);
      AdminSubscriptionScreen.launcher = (_) async => true;
    });
    tearDown(TestHarness.signOut);

    Future<void> open(
      WidgetTester tester,
      Company company, {
      Size size = const Size(1300, 1200),
    }) async {
      await repo.createCompany(company);
      await pumpTestApp(
        tester,
        const AdminSubscriptionScreen(),
        user: _admin,
        size: size,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }

    const golden = Company(
      id: 'c_sub',
      name: 'Sub Shop',
      slug: 'sub',
      plan: SubscriptionPlan.golden,
      maxProducts: 40,
    );

    testWidgets('shows all three plans with their limits', (tester) async {
      await open(tester, golden);
      for (final id in ['basic', 'golden', 'diamond']) {
        expect(find.byKey(Key('plan-card-$id')), findsOneWidget);
      }
      expect(find.text('Basic'), findsWidgets);
      expect(find.text('Golden'), findsWidgets);
      expect(find.text('Diamond'), findsWidgets);
      expect(find.text('Publish up to 30 products'), findsOneWidget);
      expect(find.text('Publish up to 40 products'), findsOneWidget);
      expect(find.text('Publish up to 60 products'), findsOneWidget);
      expect(find.text('Up to 3 categories'), findsOneWidget);
      expect(find.text('Up to 4 categories'), findsOneWidget);
      expect(find.text('Up to 5 categories'), findsOneWidget);
      // Fixed +5 extra unpublished allowance on every plan: 35 / 45 / 65.
      expect(
        find.text(
          'Keep up to 35 products in total (5 extra products can remain unpublished)',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Keep up to 45 products in total (5 extra products can remain unpublished)',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Keep up to 65 products in total (5 extra products can remain unpublished)',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('plan-popular')), findsOneWidget);
    });

    testWidgets('marks the current plan and offers only bigger ones', (
      tester,
    ) async {
      await open(tester, golden);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('subscription-current-name')))
            .data,
        'Golden',
      );
      expect(find.byKey(const Key('plan-current-golden')), findsOneWidget);
      expect(find.byKey(const Key('plan-upgrade-diamond')), findsOneWidget);
      expect(find.byKey(const Key('plan-upgrade-basic')), findsNothing);
      expect(find.byKey(const Key('plan-upgrade-golden')), findsNothing);
    });

    testWidgets('a max_products-only shop shows as the matching plan', (
      tester,
    ) async {
      await open(
        tester,
        const Company(
          id: 'c_sub',
          name: 'Sub Shop',
          slug: 's',
          maxProducts: 30,
        ),
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('subscription-current-name')))
            .data,
        'Basic',
      );
      expect(find.byKey(const Key('plan-upgrade-golden')), findsOneWidget);
      expect(find.byKey(const Key('plan-upgrade-diamond')), findsOneWidget);
    });

    testWidgets('an unusual limit shows as a custom plan', (tester) async {
      await open(
        tester,
        const Company(
          id: 'c_sub',
          name: 'Sub Shop',
          slug: 's',
          maxProducts: 70,
        ),
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('subscription-current-name')))
            .data,
        'Custom plan',
      );
    });

    testWidgets('usage: published, total and categories against the plan', (
      tester,
    ) async {
      await repo.saveProduct(
        const Product(id: 'p1', companyId: 'c_sub', name: 'A', amount: 1),
      );
      await repo.saveProduct(
        const Product(
          id: 'p2',
          companyId: 'c_sub',
          name: 'B',
          amount: 1,
          isPublished: false,
        ),
      );
      await repo.saveCategory(
        const Category(id: 'k1', companyId: 'c_sub', name: 'K'),
      );
      await open(tester, golden);
      Finder meter(String key, String text) =>
          find.descendant(of: find.byKey(Key(key)), matching: find.text(text));
      expect(meter('subscription-published', '1 / 40'), findsOneWidget);
      expect(meter('subscription-total', '2 / 45'), findsOneWidget);
      expect(meter('subscription-categories', '1 / 4'), findsOneWidget);
    });

    testWidgets(
      'upgrading Basic to Golden preserves unpublished products and categories',
      (tester) async {
        const basic = Company(
          id: 'c_sub',
          name: 'Sub Shop',
          slug: 'sub',
          plan: SubscriptionPlan.basic,
          maxProducts: 30,
        );
        await repo.createCompany(basic);
        for (var i = 0; i < 30; i++) {
          await repo.saveProduct(
            Product(id: 'bp$i', companyId: 'c_sub', name: 'Pub $i', amount: 10),
          );
        }
        for (var i = 0; i < 3; i++) {
          await repo.saveProduct(
            Product(
              id: 'bu$i',
              companyId: 'c_sub',
              name: 'Unpub $i',
              amount: 10,
              isPublished: false,
            ),
          );
          await repo.saveCategory(
            Category(id: 'bc$i', companyId: 'c_sub', name: 'Cat $i'),
          );
        }

        await open(tester, basic);
        Finder meter(String key, String text) => find.descendant(
          of: find.byKey(Key(key)),
          matching: find.text(text),
        );
        expect(meter('subscription-published', '30 / 30'), findsOneWidget);
        expect(meter('subscription-total', '33 / 35'), findsOneWidget);
        expect(meter('subscription-categories', '3 / 3'), findsOneWidget);

        // Simulate platform upgrading the company to Golden.
        await repo.createCompany(
          basic.copyWith(plan: SubscriptionPlan.golden, maxProducts: 40),
        );
        await open(
          tester,
          basic.copyWith(plan: SubscriptionPlan.golden, maxProducts: 40),
        );
        expect(meter('subscription-published', '30 / 40'), findsOneWidget);
        expect(meter('subscription-total', '33 / 45'), findsOneWidget);
        expect(meter('subscription-categories', '3 / 4'), findsOneWidget);

        // Unpublished products remain unpublished after plan upgrade.
        for (var i = 0; i < 3; i++) {
          expect((await repo.product('bu$i'))!.isPublished, isFalse);
        }
      },
    );

    testWidgets('contact card names Ayush Patel and his email', (tester) async {
      await open(tester, golden);
      expect(
        find.textContaining('Ayush Patel · work.ayushkumar112428@gmail.com'),
        findsOneWidget,
      );
    });

    testWidgets('Upgrade emails Ayush with the plan and shop filled in', (
      tester,
    ) async {
      Uri? launched;
      AdminSubscriptionScreen.launcher = (u) async {
        launched = u;
        return true;
      };
      await open(tester, golden);
      final btn = find.byKey(const Key('plan-upgrade-diamond'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pump();
      expect(launched, isNotNull);
      expect(launched!.scheme, 'mailto');
      expect(launched!.path, 'work.ayushkumar112428@gmail.com');
      expect(
        launched!.queryParameters['subject'],
        'Plan upgrade request: Diamond (Sub Shop)',
      );
      expect(launched!.queryParameters['body'], contains('"Sub Shop"'));
      expect(launched!.queryParameters['body'], contains('Diamond plan'));
      expect(launched!.queryParameters['body'], contains('Hello Ayush Patel'));
    });

    testWidgets('no email app: says so, with the address', (tester) async {
      AdminSubscriptionScreen.launcher = (_) async => false;
      await open(tester, golden);
      final btn = find.byKey(const Key('plan-upgrade-diamond'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pump();
      expect(
        find.textContaining('work.ayushkumar112428@gmail.com'),
        findsWidgets,
      );
      expect(
        find.textContaining('Could not open your email app'),
        findsOneWidget,
      );
    });

    testWidgets('Copy email puts the address on the clipboard', (tester) async {
      String? clip;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clip = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      await open(tester, golden);
      final btn = find.byKey(const Key('plan-contact-copy'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pump();
      expect(clip, 'work.ayushkumar112428@gmail.com');
      expect(find.text('Email address copied'), findsOneWidget);
    });

    testWidgets('fits a phone: plans stack, nothing overflows', (tester) async {
      await open(tester, golden, size: const Size(390, 900));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('plan-card-basic')), findsOneWidget);
    });

    testWidgets('fits a wide screen: no overflow', (tester) async {
      await open(tester, golden);
      expect(tester.takeException(), isNull);
    });
  });

  group('Category Limits (Basic 3, Golden 4, Diamond 5)', () {
    late MockAppRepository repo;

    setUp(() async {
      TestHarness.setupPlatformChannels();
      repo = TestHarness.useMockRepository();
    });

    tearDown(TestHarness.signOut);

    test('CategoryLimits pure rules allow edits and enforce caps', () {
      const limit = CategoryLimits(3);
      expect(limit.canSave(isNew: true, otherTotal: 2), isTrue);
      expect(limit.canSave(isNew: true, otherTotal: 3), isFalse);
      expect(limit.canSave(isNew: false, otherTotal: 3), isTrue);
      expect(
        const CategoryLimits(null).canSave(isNew: true, otherTotal: 99),
        isTrue,
      );
    });

    for (final entry in {
      SubscriptionPlan.basic: 3,
      SubscriptionPlan.golden: 4,
      SubscriptionPlan.diamond: 5,
    }.entries) {
      test('${entry.key.id} enforces max ${entry.value} categories', () async {
        await repo.createCompany(
          Company(
            id: 'c_cat_${entry.key.id}',
            name: 'Shop',
            slug: 'shop',
            plan: entry.key,
          ),
        );
        for (var i = 0; i < entry.value; i++) {
          await repo.saveCategory(
            Category(
              id: 'cat_$i',
              companyId: 'c_cat_${entry.key.id}',
              name: 'Cat $i',
            ),
          );
        }
        expect(await repo.categoryCount('c_cat_${entry.key.id}'), entry.value);

        // Editing an existing category does not consume a new slot.
        await repo.saveCategory(
          Category(
            id: 'cat_0',
            companyId: 'c_cat_${entry.key.id}',
            name: 'Renamed Cat 0',
          ),
        );
        expect(await repo.categoryCount('c_cat_${entry.key.id}'), entry.value);

        // Creating one beyond the limit is blocked.
        await expectLater(
          repo.saveCategory(
            Category(
              id: '',
              companyId: 'c_cat_${entry.key.id}',
              name: 'Extra Cat',
            ),
          ),
          throwsA(
            isA<CategoryLimitException>().having(
              (e) => e.cap,
              'cap',
              entry.value,
            ),
          ),
        );

        // Deleting one frees a slot so creating a new category succeeds.
        await repo.deleteCategory('cat_0', companyId: 'c_cat_${entry.key.id}');
        expect(
          await repo.categoryCount('c_cat_${entry.key.id}'),
          entry.value - 1,
        );
        await repo.saveCategory(
          Category(
            id: '',
            companyId: 'c_cat_${entry.key.id}',
            name: 'Replacement Cat',
          ),
        );
        expect(await repo.categoryCount('c_cat_${entry.key.id}'), entry.value);
      });
    }

    testWidgets(
      'AdminCategoriesScreen and AdminAddCategoryScreen block over-limit creation with Upgrade dialog',
      (tester) async {
        TestHarness.signIn(_admin);
        await repo.createCompany(
          const Company(
            id: 'c_sub',
            name: 'Sub Shop',
            slug: 'sub',
            plan: SubscriptionPlan.basic,
          ),
        );
        for (var i = 0; i < 3; i++) {
          await repo.saveCategory(
            Category(id: 'bc$i', companyId: 'c_sub', name: 'Basic Cat $i'),
          );
        }

        // 1. Tapping + on AdminCategoriesScreen shows the limit dialog.
        await pumpTestApp(
          tester,
          const AdminCategoriesScreen(),
          user: _admin,
          size: const Size(1000, 900),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('category-add-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('category-create-limit-dialog')),
          findsOneWidget,
        );
        expect(find.text('3 of 3 used'), findsOneWidget);
        expect(
          find.byKey(const Key('category-create-limit-upgrade')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('category-create-limit-close')));
        await tester.pumpAndSettle();

        // 2. Direct save on AdminAddCategoryScreen also blocks and preserves DB count.
        await pumpTestApp(
          tester,
          const AdminAddCategoryScreen(),
          user: _admin,
          size: const Size(1200, 1800),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Category Name *'),
          '4th Category',
        );
        final createBtn = find.text('Create Category');
        await tester.ensureVisible(createBtn);
        await tester.tap(createBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('category-create-limit-dialog')),
          findsOneWidget,
        );
        expect(await repo.categoryCount('c_sub'), 3);
      },
    );
  });
}
