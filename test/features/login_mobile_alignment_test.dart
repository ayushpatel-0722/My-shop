import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/l10n/locale_cubit.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/features/auth/admin_login/admin_login_screen.dart';
import 'package:myshop/features/auth/auth_cubit.dart';
import 'package:myshop/features/auth/employee_login/employee_login_screen.dart';
import 'package:myshop/features/splash/role_selection_screen.dart';

import '../helpers/test_harness.dart';

/// On phones the Admin and Employee login screens centre their icon and title
/// and keep the form inside the screen at every common width.
void main() {
  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
    AuthSession.set(null, restoring: false);
    AuthSession.hasCompletedInitialBoot = true;
  });

  Future<void> pump(WidgetTester tester, Widget screen, double width) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>.value(value: AuthCubit()),
          BlocProvider<LocaleCubit>.value(value: LocaleCubit()),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [375.0, 390.0, 425.0, 430.0]) {
    for (final entry in {
      'admin': const AdminLoginScreen(),
      'employee': const EmployeeLoginScreen(),
      'role selection': const RoleSelectionScreen(),
    }.entries) {
      testWidgets('${entry.key} login is centred at $width', (tester) async {
        await pump(tester, entry.value, width);
        final iconBox = find.byWidgetPredicate(
          (w) => w is Container && w.constraints?.maxWidth == 56,
        );
        expect(iconBox, findsOneWidget);
        expect(tester.getCenter(iconBox).dx, closeTo(width / 2, 0.5));

        final fields = entry.key == 'role selection'
            ? find.byType(InkWell)
            : find.byType(TextField);
        expect(fields, findsWidgets);
        for (var i = 0; i < tester.widgetList(fields).length; i++) {
          final r = tester.getRect(fields.at(i));
          if (r.width < 200) continue; // language chips are not cards
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(width));
          expect(r.center.dx, closeTo(width / 2, 0.5));
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
