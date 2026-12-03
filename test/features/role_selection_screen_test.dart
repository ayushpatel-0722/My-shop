import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/l10n/locale_cubit.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/app/widgets/language_selector.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/features/splash/role_selection_screen.dart';

import '../helpers/test_harness.dart';

void main() {
  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
    AuthSession.set(null, restoring: false);
    AuthSession.hasCompletedInitialBoot = true;
  });

  Widget buildRoleSelectionApp({required List<String> navigatedRoutes}) {
    final router = GoRouter(
      initialLocation: AppRoutes.role,
      routes: [
        GoRoute(
          path: AppRoutes.role,
          builder: (context, state) => const RoleSelectionScreen(),
        ),
        GoRoute(
          path: AppRoutes.adminLogin,
          builder: (context, state) {
            navigatedRoutes.add(AppRoutes.adminLogin);
            return const Scaffold(body: Text('Admin Login Screen'));
          },
        ),
        GoRoute(
          path: AppRoutes.employeeLogin,
          builder: (context, state) {
            navigatedRoutes.add(AppRoutes.employeeLogin);
            return const Scaffold(body: Text('Employee Login Screen'));
          },
        ),
        GoRoute(
          path: AppRoutes.home,
          builder: (context, state) {
            navigatedRoutes.add(AppRoutes.home);
            return const Scaffold(body: Text('Home Screen'));
          },
        ),
        GoRoute(
          path: AppRoutes.companyOnboarding,
          builder: (context, state) {
            navigatedRoutes.add(AppRoutes.companyOnboarding);
            return const Scaffold(body: Text('Company Onboarding Screen'));
          },
        ),
      ],
    );

    return BlocProvider<LocaleCubit>(
      create: (_) => LocaleCubit(),
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
      ),
    );
  }

  group('RoleSelectionScreen Tests', () {
    testWidgets('renders all role options, headers, and language selector', (
      tester,
    ) async {
      final navigatedRoutes = <String>[];
      await tester.pumpWidget(
        buildRoleSelectionApp(navigatedRoutes: navigatedRoutes),
      );
      await tester.pumpAndSettle();

      // Header & Icon
      expect(find.byIcon(Icons.storefront), findsOneWidget);
      expect(find.text('Continue as...'), findsOneWidget);
      expect(find.text('Choose how you want to continue'), findsOneWidget);

      // Role Cards
      expect(find.text("I'm an Admin"), findsOneWidget);
      expect(find.byIcon(Icons.admin_panel_settings), findsOneWidget);

      expect(find.text("I'm an Employee"), findsOneWidget);
      expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);

      expect(find.text("I'm a Shopper"), findsOneWidget);
      expect(find.byIcon(Icons.shopping_bag_outlined), findsOneWidget);

      // Company onboarding action
      expect(find.text('Create a New Company'), findsOneWidget);
      expect(find.byIcon(Icons.add_business), findsOneWidget);

      // Language selector
      expect(find.byType(LanguageSelector), findsOneWidget);
      for (final name in ['English', 'Gujarati', 'Hindi']) {
        expect(find.text(name), findsOneWidget);
      }
    });

    testWidgets('tapping "I\'m an Admin" navigates to Admin Login', (
      tester,
    ) async {
      final navigatedRoutes = <String>[];
      await tester.pumpWidget(
        buildRoleSelectionApp(navigatedRoutes: navigatedRoutes),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text("I'm an Admin"));
      await tester.pumpAndSettle();

      expect(navigatedRoutes, contains(AppRoutes.adminLogin));
      expect(find.text('Admin Login Screen'), findsOneWidget);
    });

    testWidgets('tapping "I\'m an Employee" navigates to Employee Login', (
      tester,
    ) async {
      final navigatedRoutes = <String>[];
      await tester.pumpWidget(
        buildRoleSelectionApp(navigatedRoutes: navigatedRoutes),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text("I'm an Employee"));
      await tester.pumpAndSettle();

      expect(navigatedRoutes, contains(AppRoutes.employeeLogin));
      expect(find.text('Employee Login Screen'), findsOneWidget);
    });

    testWidgets('tapping "I\'m a Shopper" navigates to Home', (tester) async {
      final navigatedRoutes = <String>[];
      await tester.pumpWidget(
        buildRoleSelectionApp(navigatedRoutes: navigatedRoutes),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text("I'm a Shopper"));
      await tester.pumpAndSettle();

      expect(navigatedRoutes, contains(AppRoutes.home));
      expect(find.text('Home Screen'), findsOneWidget);
    });

    testWidgets(
      'tapping "Create a New Company" navigates to Company Onboarding',
      (tester) async {
        final navigatedRoutes = <String>[];
        await tester.pumpWidget(
          buildRoleSelectionApp(navigatedRoutes: navigatedRoutes),
        );
        await tester.pumpAndSettle();

        final button = find.text('Create a New Company');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(navigatedRoutes, contains(AppRoutes.companyOnboarding));
        expect(find.text('Company Onboarding Screen'), findsOneWidget);
      },
    );

    testWidgets('"Create a New Company" is hidden when not a debug build', (
      tester,
    ) async {
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [BlocProvider<LocaleCubit>.value(value: LocaleCubit())],
          child: const MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RoleSelectionScreen(showCreateCompany: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create a New Company'), findsNothing);
      expect(find.byIcon(Icons.add_business), findsNothing);
      expect(find.text("I'm an Admin"), findsOneWidget);
      expect(find.text("I'm an Employee"), findsOneWidget);
      expect(find.text("I'm a Shopper"), findsOneWidget);
    });
  });
}
