import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/core/models/app_user.dart';
import 'package:myshop/core/services/app_mode_service.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/features/account/account_screen.dart';
import 'package:myshop/features/account/widgets/account_app_mode_card.dart';
import 'package:myshop/features/account/widgets/role_selection_sheet.dart';
import 'package:myshop/features/splash/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_harness.dart';

void main() {
  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
    SharedPreferences.setMockInitialValues({});
    AuthSession.currentUser = null;
    AuthSession.isRestoring = false;
    AuthSession.hasCompletedInitialBoot = true;
  });

  tearDown(() {
    TestHarness.signOut();
  });

  group('Direct Shopper Startup & Splash Screen Tests', () {
    testWidgets('SplashScreen renders branding, logo, and title', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildTestApp(const SplashScreen(), user: null));

      // Verify branded texts and elements
      expect(find.text('Mega Basket Hub'), findsOneWidget);
      expect(find.text('Smart Shopping, Delivered Fresh'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SplashScreen), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('SplashScreen automatically transitions to Shopper Home', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildTestApp(
          const SplashScreen(),
          user: null,
          extraRoutes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (context, state) =>
                  const Scaffold(body: Text('Shopper Home Screen')),
            ),
          ],
        ),
      );

      expect(find.text('Mega Basket Hub'), findsOneWidget);

      // Advance past consistent 5-second branding duration (5000ms)
      await tester.pump(const Duration(milliseconds: 5100));
      await tester.pumpAndSettle();

      // Verified: Automatically routed to Shopper Home screen
      expect(find.text('Shopper Home Screen'), findsOneWidget);
    });

    testWidgets(
      'App launch initial route is splash and never routes to /role',
      (tester) async {
        AuthSession.hasCompletedInitialBoot = false;
        AuthSession.currentUser = null;

        // When app launches at initialLocation '/'
        final redirect = appRouteRedirect(AppRoutes.splash);
        expect(redirect, isNull); // Allowed to render SplashScreen

        // When splash navigates to /home
        final homeRedirect = appRouteRedirect(AppRoutes.home);
        expect(homeRedirect, isNull); // Allowed to land on Shopper Home
      },
    );
  });

  group('Reopening the app restores the last active side', () {
    /// A cold start: the saved mode is loaded from storage by the splash, the
    /// session is whatever was restored.
    Future<void> coldStart(
      WidgetTester tester, {
      required String? savedMode,
      required AppUser? user,
    }) async {
      SharedPreferences.setMockInitialValues({'active_app_mode': ?savedMode});
      // The singleton lives for the whole process: a new process starts at
      // the default, then the splash loads what was saved.
      await AppModeService.instance.setMode(AppMode.shopper);
      SharedPreferences.setMockInitialValues({'active_app_mode': ?savedMode});
      if (user != null) TestHarness.signIn(user);
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildTestApp(
          const SplashScreen(),
          user: user,
          extraRoutes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (_, _) => const Scaffold(body: Text('SHOPPER SIDE')),
            ),
            GoRoute(
              path: AppRoutes.admin,
              builder: (_, _) => const Scaffold(body: Text('ADMIN SIDE')),
            ),
            GoRoute(
              path: AppRoutes.employeeHome,
              builder: (_, _) => const Scaffold(body: Text('EMPLOYEE SIDE')),
            ),
            GoRoute(
              path: AppRoutes.adminOrders,
              builder: (_, _) => const Scaffold(body: Text('EMPLOYEE SIDE')),
            ),
          ],
        ),
      );
      await tester.pump(const Duration(milliseconds: 5100));
      await tester.pumpAndSettle();
    }

    testWidgets('a signed-in admin who left on the Admin side reopens it', (
      tester,
    ) async {
      await coldStart(tester, savedMode: 'admin', user: TestHarness.admin);
      expect(find.text('ADMIN SIDE'), findsOneWidget);
    });

    testWidgets('a signed-in admin who left on the Shopper side reopens it', (
      tester,
    ) async {
      await coldStart(tester, savedMode: 'shopper', user: TestHarness.admin);
      expect(find.text('SHOPPER SIDE'), findsOneWidget);
    });

    testWidgets('a fresh install (nothing saved) opens the Shopper side', (
      tester,
    ) async {
      await coldStart(tester, savedMode: null, user: null);
      expect(find.text('SHOPPER SIDE'), findsOneWidget);
    });

    testWidgets('Admin saved but the session is gone: Shopper, and forgotten', (
      tester,
    ) async {
      await coldStart(tester, savedMode: 'admin', user: null);
      expect(find.text('SHOPPER SIDE'), findsOneWidget);
      expect(AppModeService.instance.currentMode, AppMode.shopper);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('active_app_mode'), 'shopper');
    });

    testWidgets('Admin saved but the account is not an admin: Shopper', (
      tester,
    ) async {
      await coldStart(tester, savedMode: 'admin', user: TestHarness.shopper);
      expect(find.text('SHOPPER SIDE'), findsOneWidget);
      expect(AppModeService.instance.currentMode, AppMode.shopper);
    });

    testWidgets('an unknown saved value is treated as Shopper', (tester) async {
      await coldStart(tester, savedMode: 'superuser', user: TestHarness.admin);
      expect(find.text('SHOPPER SIDE'), findsOneWidget);
    });

    testWidgets('an employee who left on the Employee side reopens it', (
      tester,
    ) async {
      await coldStart(
        tester,
        savedMode: 'employee',
        user: TestHarness.employee,
      );
      expect(find.text('EMPLOYEE SIDE'), findsOneWidget);
    });

    test('moving between the sides saves the mode straight away', () async {
      SharedPreferences.setMockInitialValues({});
      AuthSession.currentUser = TestHarness.admin;
      AuthSession.hasCompletedInitialBoot = true;
      await AppModeService.instance.setMode(AppMode.shopper);

      appRouteRedirect(AppRoutes.admin);
      await Future<void>.delayed(Duration.zero);
      expect(AppModeService.instance.currentMode, AppMode.admin);
      expect(
        (await SharedPreferences.getInstance()).getString('active_app_mode'),
        'admin',
      );

      appRouteRedirect(AppRoutes.home);
      await Future<void>.delayed(Duration.zero);
      expect(AppModeService.instance.currentMode, AppMode.shopper);
    });
  });

  group('Account & App Mode Settings Tests', () {
    testWidgets('AccountScreen has Account & App Mode section removed', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildTestApp(const AccountScreen(), user: TestHarness.shopper),
      );
      await tester.pumpAndSettle();

      expect(find.text('Account & App Mode'), findsNothing);
      expect(find.byType(AccountAppModeCard), findsNothing);
    });

    testWidgets('Tapping Change Mode opens RoleSelectionSheet with 3 options', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildTestApp(
          const Scaffold(body: AccountAppModeCard()),
          user: TestHarness.shopper,
        ),
      );
      await tester.pumpAndSettle();

      final changeBtn = find.byKey(const Key('change-mode-button'));
      await tester.ensureVisible(changeBtn);
      await tester.tap(changeBtn);
      await tester.pumpAndSettle();

      expect(find.byType(RoleSelectionSheet), findsOneWidget);
      expect(find.text('Select App Mode'), findsOneWidget);
      expect(find.byKey(const Key('mode-tile-shopper')), findsOneWidget);
      expect(find.byKey(const Key('mode-tile-admin')), findsOneWidget);
      expect(find.byKey(const Key('mode-tile-employee')), findsOneWidget);
      expect(
        find.byKey(const Key('open-full-role-screen-button')),
        findsOneWidget,
      );
    });

    testWidgets('Guest selecting Admin mode shows Admin Sign In prompt', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      AuthSession.currentUser = null;

      await tester.pumpWidget(
        buildTestApp(const Scaffold(body: AccountAppModeCard()), user: null),
      );
      await tester.pumpAndSettle();

      final changeBtn = find.byKey(const Key('change-mode-button'));
      await tester.ensureVisible(changeBtn);
      await tester.tap(changeBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('mode-tile-admin')));
      await tester.pumpAndSettle();

      expect(find.text('Admin Sign In Required'), findsOneWidget);
      expect(find.text('Sign In as Admin'), findsOneWidget);
    });

    testWidgets('Non-admin shopper selecting Admin mode shows Access Denied', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      TestHarness.signIn(TestHarness.shopper);

      // Verify AccountScreen no longer includes change-mode-button per requirements
      await tester.pumpWidget(
        buildTestApp(const AccountScreen(), user: TestHarness.shopper),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('change-mode-button')), findsNothing);

      // Verify AccountAppModeCard functionality directly
      await tester.pumpWidget(
        buildTestApp(
          const Scaffold(body: AccountAppModeCard()),
          user: TestHarness.shopper,
        ),
      );
      await tester.pumpAndSettle();

      final changeBtn = find.byKey(const Key('change-mode-button'));
      await tester.ensureVisible(changeBtn);
      await tester.tap(changeBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('mode-tile-admin')));
      await tester.pumpAndSettle();

      expect(find.text('Access Denied'), findsOneWidget);
      expect(
        find.textContaining('does not have Administrator privileges'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Authenticated Admin selecting Admin mode switches successfully',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 3000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const adminUser = AppUser(
          id: 'admin_test_1',
          name: 'Shop Owner',
          email: 'owner@myshop.com',
          role: 'admin',
          companyId: 'comp_1',
        );
        TestHarness.signIn(adminUser);

        await tester.pumpWidget(
          buildTestApp(
            const Scaffold(body: AccountAppModeCard()),
            user: adminUser,
            extraRoutes: [
              GoRoute(
                path: AppRoutes.admin,
                builder: (context, state) =>
                    const Scaffold(body: Text('Admin Dashboard Screen')),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final changeBtn = find.byKey(const Key('change-mode-button'));
        await tester.ensureVisible(changeBtn);
        await tester.tap(changeBtn);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('mode-tile-admin')));
        await tester.pumpAndSettle();

        expect(find.text('Admin Dashboard Screen'), findsOneWidget);
        expect(AppModeService.instance.isAdmin, isTrue);
      },
    );

    test('AppModeService persists preference in SharedPreferences', () async {
      final service = AppModeService.instance;
      await service.setMode(AppMode.admin);
      expect(service.currentMode, equals(AppMode.admin));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('active_app_mode'), equals('admin'));

      await service.setMode(AppMode.shopper);
      expect(service.currentMode, equals(AppMode.shopper));
      expect(prefs.getString('active_app_mode'), equals('shopper'));
    });
  });
}
