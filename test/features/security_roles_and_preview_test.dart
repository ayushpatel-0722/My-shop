import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/core/config/environment.dart';
import 'package:myshop/core/models/app_user.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/core/services/encryption_helper.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/product/details/product_details_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_harness.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestHarness.setupPlatformChannels();
    AuthSession.hasCompletedInitialBoot = true;
  });

  tearDown(() {
    TestHarness.signOut();
    EnvironmentConfig.init(AppEnvironment.uat);
  });

  group('Issue 8: EncryptionHelper legacy invalidation', () {
    test('decrypt returns empty string for legacy ENC: blobs', () {
      expect(EncryptionHelper.decrypt('ENC:abc123'), '');
      expect(EncryptionHelper.decrypt(''), '');
    });
  });

  group('Issue 9 & Part 4/5: Role-based GoRouter isolation', () {
    test('Employee is blocked from Shopper and Admin Management routes', () {
      const emp = AppUser(
        id: 'emp_1',
        companyId: 'comp_a',
        name: 'Packer',
        role: 'employee',
        employeeRole: 'Picker',
      );
      AuthSession.set(emp, restoring: false);

      expect(appRouteRedirect(AppRoutes.home), AppRoutes.adminOrders);
      expect(appRouteRedirect(AppRoutes.cart), AppRoutes.adminOrders);
      expect(appRouteRedirect(AppRoutes.checkout), AppRoutes.adminOrders);
      expect(appRouteRedirect(AppRoutes.admin), AppRoutes.adminOrders);
      expect(appRouteRedirect(AppRoutes.adminProducts), AppRoutes.adminOrders);
      expect(appRouteRedirect(AppRoutes.adminShopSettings), AppRoutes.adminOrders);

      // Permitted employee routes
      expect(appRouteRedirect(AppRoutes.adminOrders), isNull);
      expect(appRouteRedirect('/employee/packing/ord_1'), isNull);
    });

    test('Admin can open Shopper Preview but is blocked from Cart/Checkout/Orders', () {
      const admin = AppUser(
        id: 'adm_1',
        companyId: 'comp_a',
        name: 'Admin',
        role: 'admin',
      );
      AuthSession.set(admin, restoring: false);

      expect(appRouteRedirect(AppRoutes.home), isNull);
      expect(appRouteRedirect('/product/p1'), isNull);
      expect(appRouteRedirect(AppRoutes.admin), isNull);

      expect(appRouteRedirect(AppRoutes.cart), AppRoutes.home);
      expect(appRouteRedirect(AppRoutes.checkout), AppRoutes.home);
      expect(appRouteRedirect(AppRoutes.orders), AppRoutes.home);
    });

    test('Customer is blocked from Admin and Employee routes', () {
      AuthSession.set(TestHarness.shopper, restoring: false);

      expect(appRouteRedirect(AppRoutes.home), isNull);
      expect(appRouteRedirect(AppRoutes.admin), AppRoutes.home);
      expect(appRouteRedirect(AppRoutes.employeeHome), AppRoutes.home);
    });
  });

  group('Part 4: Admin Shopper Preview Mode blocks purchases', () {
    test('CartCubit ignores add/increment/decrement for Admin and Employee', () {
      const product = Product(
        id: 'p1',
        companyId: 'c1',
        name: 'Test Item',
        amount: 100,
        stockQty: 10,
      );

      AuthSession.set(
        const AppUser(id: 'adm_1', companyId: 'c1', name: 'Admin', role: 'admin'),
        restoring: false,
      );
      final cart = CartCubit();
      cart.add(product, qty: 2);
      expect(cart.state.items, isEmpty);

      AuthSession.set(
        const AppUser(id: 'emp_1', companyId: 'c1', name: 'Emp', role: 'employee'),
        restoring: false,
      );
      cart.add(product, qty: 2);
      expect(cart.state.items, isEmpty);
    });

    testWidgets('ProductDetailsScreen shows Read-Only Admin Preview banner', (tester) async {
      final repo = TestHarness.useMockRepository();
      await repo.saveProduct(
        const Product(
          id: 'p_prev',
          companyId: 'c_organic',
          name: 'Preview Mango',
          amount: 120,
          stockQty: 15,
        ),
      );

      const admin = AppUser(
        id: 'adm_1',
        companyId: 'c_organic',
        name: 'Admin',
        role: 'admin',
      );

      await pumpTestApp(
        tester,
        const ProductDetailsScreen(productId: 'p_prev'),
        user: admin,
        size: const Size(390, 844),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('admin-preview-readonly-banner')), findsOneWidget);
      expect(find.text('Admin Preview Mode (Read-Only)'), findsOneWidget);
      expect(find.text('Add to Cart'), findsNothing);
      expect(find.text('Buy Now'), findsNothing);
    });
  });

  group('Issue 12: Production Supabase config fail-fast', () {
    test('validateProductionConfig throws StateError when Prod Supabase env is missing', () {
      EnvironmentConfig.init(AppEnvironment.prod);
      expect(EnvironmentConfig.supabaseUrl, isEmpty);
      expect(EnvironmentConfig.supabaseAnonKey, isEmpty);
      expect(EnvironmentConfig.validateProductionConfig, throwsStateError);
    });
  });
}
