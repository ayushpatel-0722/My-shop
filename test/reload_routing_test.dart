import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/core/models/app_user.dart';
import 'package:myshop/core/services/auth_session.dart';

void main() {
  setUp(() {
    AuthSession.currentUser = null;
    AuthSession.isRestoring = false;
    AuthSession.hasCompletedInitialBoot = false;
  });

  group('Direct Shopper Startup & Routing Rules', () {
    test('Initial boot at splash (/) is allowed to display branding and initialize', () {
      AuthSession.currentUser = null;
      AuthSession.isRestoring = false;
      AuthSession.hasCompletedInitialBoot = false;

      final redirect = appRouteRedirect(AppRoutes.splash);
      expect(redirect, isNull);
      expect(AuthSession.hasCompletedInitialBoot, isTrue);
    });

    test('Unauthenticated user reloading unpermitted route (/admin/settings) redirects to /home', () {
      AuthSession.currentUser = null;
      AuthSession.isRestoring = false;
      AuthSession.hasCompletedInitialBoot = false;

      final reloadRedirect = appRouteRedirect('/admin/settings');
      expect(reloadRedirect, equals(AppRoutes.home));
      expect(AuthSession.hasCompletedInitialBoot, isTrue);
    });

    test(
      'LoggedIn Admin reloading admin screen (/admin/products) retains access',
      () {
        const admin = AppUser(
          id: 'adm_1',
          name: 'Admin Test',
          email: 'admin@myshop.com',
          role: 'admin',
          companyId: 'comp_1',
        );
        AuthSession.set(admin, restoring: false);
        AuthSession.hasCompletedInitialBoot = false;

        final reloadRedirect = appRouteRedirect('/admin/products');
        expect(reloadRedirect, isNull);
        expect(AuthSession.hasCompletedInitialBoot, isTrue);

        final inAppRedirect = appRouteRedirect('/admin/products');
        expect(inAppRedirect, isNull);
      },
    );

    test('LoggedIn Shopper navigating or reloading /home stays on /home', () {
      const shopper = AppUser(
        id: 'user_1',
        name: 'Shopper Test',
        email: 'shopper@myshop.com',
        role: 'user',
        companyId: '',
      );
      AuthSession.set(shopper, restoring: false);
      AuthSession.hasCompletedInitialBoot = false;

      final reloadRedirect = appRouteRedirect('/home');
      expect(reloadRedirect, isNull);
      expect(AuthSession.hasCompletedInitialBoot, isTrue);

      final inAppRedirect = appRouteRedirect('/home');
      expect(inAppRedirect, isNull);
    });

    test('LoggedIn Employee reloading order screen retains access to order pipeline', () {
      const employee = AppUser(
        id: 'emp_1',
        name: 'Employee Test',
        email: 'employee@myshop.com',
        role: 'employee',
        companyId: 'comp_1',
      );
      AuthSession.set(employee, restoring: false);
      AuthSession.hasCompletedInitialBoot = false;

      final reloadRedirect = appRouteRedirect(AppRoutes.adminOrders);
      expect(reloadRedirect, isNull);
      expect(AuthSession.hasCompletedInitialBoot, isTrue);

      expect(appRouteRedirect(AppRoutes.adminOrders), isNull);
    });

    test(
      'Unauthenticated user attempting to access /admin redirects to /home',
      () {
        AuthSession.currentUser = null;
        AuthSession.isRestoring = false;
        AuthSession.hasCompletedInitialBoot = true;

        final inAppRedirect = appRouteRedirect('/admin/products');
        expect(inAppRedirect, equals(AppRoutes.home));
      },
    );

    test(
      'Non-admin shopper attempting to access /admin redirects to /home',
      () {
        const shopper = AppUser(
          id: 'user_1',
          name: 'Shopper',
          email: 'shopper@myshop.com',
          role: 'user',
          companyId: '',
        );
        AuthSession.set(shopper, restoring: false);
        AuthSession.hasCompletedInitialBoot = true;

        final inAppRedirect = appRouteRedirect('/admin/products');
        expect(inAppRedirect, equals(AppRoutes.home));
      },
    );
  });
}
