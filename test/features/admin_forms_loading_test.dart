import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/admin.dart';
import 'package:myshop/core/models/category.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/delivery_charge.dart';
import 'package:myshop/core/models/employee.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/models/recommendation.dart';
import 'package:myshop/core/models/voucher.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/features/admin/categories/admin_add_category_screen.dart';
import 'package:myshop/features/admin/delivery_charges/admin_add_delivery_charge_screen.dart';
import 'package:myshop/features/admin/employees/admin_add_employee_screen.dart';
import 'package:myshop/features/admin/products/admin_add_product_screen.dart';
import 'package:myshop/features/admin/recommendations/admin_recommendations_screen.dart';
import 'package:myshop/features/admin/shop/admin_shop_settings_screen.dart';
import 'package:myshop/features/admin/vouchers/admin_vouchers_screen.dart';
import 'package:myshop/features/auth/signup/admin_signup_screen.dart';

import '../helpers/test_harness.dart';

class _ControlledAdminRepo extends MockAppRepository {
  Completer<void>? saveProductGate;
  Object? saveProductError;
  int saveProductCalls = 0;

  Completer<void>? saveCategoryGate;
  Object? saveCategoryError;
  int saveCategoryCalls = 0;

  Completer<void>? updateCompanyGate;
  Object? updateCompanyError;
  int updateCompanyCalls = 0;

  Completer<void>? createEmployeeGate;
  Object? createEmployeeError;
  int createEmployeeCalls = 0;

  Completer<void>? saveDeliveryChargeGate;
  Object? saveDeliveryChargeError;
  int saveDeliveryChargeCalls = 0;

  Completer<void>? saveVoucherGate;
  Object? saveVoucherError;
  int saveVoucherCalls = 0;

  Completer<void>? saveRecommendationGate;
  Object? saveRecommendationError;
  int saveRecommendationCalls = 0;

  Completer<void>? createAdminGate;
  Object? createAdminError;
  int createAdminCalls = 0;

  @override
  Future<void> saveProduct(Product product) async {
    saveProductCalls++;
    final gate = saveProductGate;
    if (gate != null) await gate.future;
    if (saveProductError != null) throw saveProductError!;
    return super.saveProduct(product);
  }

  @override
  Future<void> saveCategory(Category category) async {
    saveCategoryCalls++;
    final gate = saveCategoryGate;
    if (gate != null) await gate.future;
    if (saveCategoryError != null) throw saveCategoryError!;
    return super.saveCategory(category);
  }

  @override
  Future<void> updateCompanyDetails(Company company) async {
    updateCompanyCalls++;
    final gate = updateCompanyGate;
    if (gate != null) await gate.future;
    if (updateCompanyError != null) throw updateCompanyError!;
    return super.updateCompanyDetails(company);
  }

  @override
  Future<Employee> createEmployeeAccount(
    Employee employee, {
    required String password,
  }) async {
    createEmployeeCalls++;
    final gate = createEmployeeGate;
    if (gate != null) await gate.future;
    if (createEmployeeError != null) throw createEmployeeError!;
    return super.createEmployeeAccount(employee, password: password);
  }

  @override
  Future<void> saveDeliveryCharge(DeliveryCharge charge) async {
    saveDeliveryChargeCalls++;
    final gate = saveDeliveryChargeGate;
    if (gate != null) await gate.future;
    if (saveDeliveryChargeError != null) throw saveDeliveryChargeError!;
    return super.saveDeliveryCharge(charge);
  }

  @override
  Future<void> saveVoucher(Voucher voucher) async {
    saveVoucherCalls++;
    final gate = saveVoucherGate;
    if (gate != null) await gate.future;
    if (saveVoucherError != null) throw saveVoucherError!;
    return super.saveVoucher(voucher);
  }

  @override
  Future<void> saveRecommendation(Recommendation rec) async {
    saveRecommendationCalls++;
    final gate = saveRecommendationGate;
    if (gate != null) await gate.future;
    if (saveRecommendationError != null) throw saveRecommendationError!;
    return super.saveRecommendation(rec);
  }

  @override
  Future<Admin> createAdminAccount(
    Admin admin, {
    required String password,
  }) async {
    createAdminCalls++;
    final gate = createAdminGate;
    if (gate != null) await gate.future;
    if (createAdminError != null) throw createAdminError!;
    return super.createAdminAccount(admin, password: password);
  }
}

void main() {
  late _ControlledAdminRepo repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = _ControlledAdminRepo();
    ServiceLocator.instance.repository = repo;
    TestHarness.signIn(TestHarness.admin);
  });

  tearDown(() {
    TestHarness.signOut();
  });

  testWidgets(
    'AdminAddProductScreen shows Place Order style overlay immediately, blocks duplicate taps & back nav, preserves data on error',
    (tester) async {
      final gate = Completer<void>();
      repo.saveProductGate = gate;
      repo.saveProductError = StateError('Network timeout');

      await pumpTestApp(
        tester,
        const AdminAddProductScreen(),
        user: TestHarness.admin,
        size: const Size(1200, 1400),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Product Title *'),
        'Weighted Banana',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'MRP / Original Price (₹) *'),
        '120',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Selling / Discounted Price (₹)'),
        '100',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Base SKU / Product Code *'),
        'SKU-WB-01',
      );

      final saveBtn = find.byKey(const Key('product-save-button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Immediate loader overlay + button loading state, back nav disabled.
      expect(find.byKey(const Key('product-saving-overlay')), findsOneWidget);
      expect(find.text('Creating product...'), findsWidgets);
      final popScope = tester.widget<PopScope<dynamic>>(
        find.ancestor(
          of: find.byKey(const Key('product-saving-overlay')),
          matching: find.byWidgetPredicate((w) => w is PopScope),
        ),
      );
      expect(popScope.canPop, isFalse);

      // Tapping AppBar back button during save does not leave the screen.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pump();
      expect(find.byKey(const Key('product-saving-overlay')), findsOneWidget);

      // Rapid duplicate tap is blocked.
      await tester.tap(saveBtn, warnIfMissed: false);
      await tester.pump();
      expect(repo.saveProductCalls, 1);

      // Fail first attempt and verify inputs stay intact for retry.
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-saving-overlay')), findsNothing);
      expect(find.textContaining('Network timeout'), findsOneWidget);
      expect(find.text('Weighted Banana'), findsOneWidget);
      expect(find.text('SKU-WB-01'), findsOneWidget);

      // Wait for error toast to clear, then retry succeeds.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      repo.saveProductGate = null;
      repo.saveProductError = null;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(repo.saveProductCalls, 2);
      expect(find.byKey(const Key('product-saving-overlay')), findsNothing);
    },
  );

  testWidgets(
    'AdminAddCategoryScreen shows overlay immediately, blocks duplicate taps & back nav, preserves data on error',
    (tester) async {
      final gate = Completer<void>();
      repo.saveCategoryGate = gate;
      repo.saveCategoryError = StateError('Server error');

      await pumpTestApp(
        tester,
        const AdminAddCategoryScreen(
          category: Category(
            id: 'cat_tomato_test',
            companyId: 'c_organic',
            name: 'Fresh Veg',
            details: 'Daily produce',
            type: 'Grocery',
            productList: ['p_tomato'],
          ),
        ),
        user: TestHarness.admin,
        size: const Size(1200, 1400),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Category Name *'),
        'Updated Fresh Veg',
      );

      final saveBtn = find.byKey(const Key('category-save-button'));
      await tester.scrollUntilVisible(
        saveBtn,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('category-saving-overlay')), findsOneWidget);
      expect(find.text('Updating category...'), findsWidgets);

      // Back button is blocked during save.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pump();
      expect(find.byKey(const Key('category-saving-overlay')), findsOneWidget);

      // Rapid duplicate tap ignored.
      await tester.tap(saveBtn, warnIfMissed: false);
      await tester.pump();
      expect(repo.saveCategoryCalls, 1);

      // Complete with error -> form retains modified name & stops loader.
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('category-saving-overlay')), findsNothing);
      expect(find.textContaining('Server error'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Updated Fresh Veg'),
        -400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Updated Fresh Veg'), findsOneWidget);
    },
  );

  testWidgets(
    'AdminShopSettingsScreen shows overlay during save, blocks duplicate taps, preserves data on failure',
    (tester) async {
      final gate = Completer<void>();
      repo.updateCompanyGate = gate;
      repo.updateCompanyError = StateError('Shop save error');

      await pumpTestApp(
        tester,
        const AdminShopSettingsScreen(),
        user: TestHarness.admin,
        size: const Size(1200, 1000),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('shop-phone-field')),
        '+91 9876543210',
      );
      await tester.pump();

      final saveBtn = find.byKey(const Key('shop-save-button'));
      await tester.tap(saveBtn);
      await tester.pump();

      expect(find.byKey(const Key('shop-saving-overlay')), findsOneWidget);
      expect(find.text('Saving shop settings...'), findsOneWidget);
      expect(find.text('Saving...'), findsOneWidget);

      await tester.tap(saveBtn, warnIfMissed: false);
      await tester.pump();
      expect(repo.updateCompanyCalls, 1);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('shop-saving-overlay')), findsNothing);
      expect(find.textContaining('Shop save error'), findsOneWidget);
      expect(find.text('+91 9876543210'), findsOneWidget);
    },
  );

  testWidgets(
    'AdminAddEmployeeScreen shows overlay during creation, blocks duplicate taps, preserves form on error',
    (tester) async {
      final gate = Completer<void>();
      repo.createEmployeeGate = gate;
      repo.createEmployeeError = StateError('Employee API failed');

      await pumpTestApp(
        tester,
        const AdminAddEmployeeScreen(),
        user: TestHarness.admin,
        size: const Size(1200, 1400),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Rohan Mehta');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'rohan@greenleaf.in',
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'Secret123!');

      final saveBtn = find.byKey(const Key('employee-save-button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pump();

      expect(find.byKey(const Key('employee-saving-overlay')), findsOneWidget);
      expect(find.text('Creating employee account...'), findsOneWidget);

      await tester.tap(saveBtn, warnIfMissed: false);
      await tester.pump();
      expect(repo.createEmployeeCalls, 1);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('employee-saving-overlay')), findsNothing);
      expect(find.textContaining('Employee API failed'), findsOneWidget);
      expect(find.text('Rohan Mehta'), findsOneWidget);
    },
  );

  testWidgets(
    'AdminAddDeliveryChargeScreen shows overlay during save, blocks duplicate taps, preserves data on error',
    (tester) async {
      final gate = Completer<void>();
      repo.saveDeliveryChargeGate = gate;
      repo.saveDeliveryChargeError = StateError('Delivery API down');

      await pumpTestApp(
        tester,
        const AdminAddDeliveryChargeScreen(),
        user: TestHarness.admin,
        size: const Size(1200, 1200),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), '560001');
      await tester.enterText(find.byType(TextFormField).at(1), '40');

      final saveBtn = find.byKey(const Key('delivery-charge-save-button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pump();

      expect(
        find.byKey(const Key('delivery-charge-saving-overlay')),
        findsOneWidget,
      );
      expect(find.text('Saving delivery charge...'), findsOneWidget);

      await tester.tap(saveBtn, warnIfMissed: false);
      await tester.pump();
      expect(repo.saveDeliveryChargeCalls, 1);

      gate.complete();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('delivery-charge-saving-overlay')),
        findsNothing,
      );
      expect(find.textContaining('Delivery API down'), findsOneWidget);
      expect(find.text('560001'), findsOneWidget);
    },
  );

  testWidgets(
    'AdminVouchersScreen editor sheet shows overlay, blocks duplicate taps, and retains inputs on failure',
    (tester) async {
      final gate = Completer<void>();
      repo.saveVoucherGate = gate;
      repo.saveVoucherError = StateError('Voucher network error');

      await pumpTestApp(
        tester,
        const AdminVouchersScreen(),
        user: TestHarness.admin,
        size: const Size(1200, 1000),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('voucher-create-button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('voucher-code-field')),
        'SAVE25NOW',
      );
      await tester.enterText(
        find.byKey(const Key('voucher-value-field')),
        '25',
      );
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const Key('voucher-save-button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pump();

      expect(find.byKey(const Key('voucher-saving-overlay')), findsOneWidget);
      expect(find.text('Creating voucher...'), findsWidgets);

      await tester.tap(saveBtn, warnIfMissed: false);
      await tester.pump();
      expect(repo.saveVoucherCalls, 1);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('voucher-saving-overlay')), findsNothing);
      expect(find.text('SAVE25NOW'), findsOneWidget);
    },
  );

  testWidgets(
    'AdminRecommendationsScreen waits for async save with overlay before closing pin sheet',
    (tester) async {
      final gate = Completer<void>();
      repo.saveRecommendationGate = gate;

      await pumpTestApp(
        tester,
        const AdminRecommendationsScreen(),
        user: TestHarness.admin,
        size: const Size(1200, 1000),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.push_pin));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('recommendation-product-id-field')),
        'p_tomato',
      );
      await tester.tap(find.byKey(const Key('recommendation-save-button')));
      await tester.pump();

      expect(
        find.byKey(const Key('recommendation-saving-overlay')),
        findsOneWidget,
      );
      expect(find.text('Saving recommendation...'), findsOneWidget);
      expect(repo.saveRecommendationCalls, 1);

      gate.complete();
      await tester.pumpAndSettle();

      // Sheet closes only after the awaited save finishes.
      expect(
        find.byKey(const Key('recommendation-saving-overlay')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AdminSignupScreen shows overlay, blocks duplicate taps, and resets on error',
    (tester) async {
      final gate = Completer<void>();
      repo.createAdminGate = gate;
      repo.createAdminError = StateError('Admin signup failed');

      await pumpTestApp(
        tester,
        const AdminSignupScreen(
          companyId: 'c_organic',
          companyName: 'GreenLeaf Organics',
        ),
        user: TestHarness.admin,
        size: const Size(1200, 1000),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'New Admin');
      await tester.enterText(
        find.byType(TextField).at(1),
        'newadmin@greenleaf.in',
      );
      await tester.enterText(find.byType(TextField).at(4), 'StrongPass1!');

      final saveBtn = find.byKey(const Key('admin-signup-save-button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pump();

      expect(
        find.byKey(const Key('admin-signup-saving-overlay')),
        findsOneWidget,
      );
      expect(find.text('Creating admin account...'), findsOneWidget);

      await tester.tap(saveBtn, warnIfMissed: false);
      await tester.pump();
      expect(repo.createAdminCalls, 1);

      gate.complete();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('admin-signup-saving-overlay')),
        findsNothing,
      );
      expect(find.textContaining('Admin signup failed'), findsOneWidget);
      expect(find.text('New Admin'), findsOneWidget);
    },
  );
}
