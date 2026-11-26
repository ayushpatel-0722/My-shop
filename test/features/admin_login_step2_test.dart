import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/features/auth/admin_login/admin_login_screen.dart';
import 'package:myshop/features/auth/auth_cubit.dart';

import '../helpers/test_harness.dart';

void main() {
  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
    AuthSession.set(null, restoring: false);
    AuthSession.hasCompletedInitialBoot = true;
  });

  testWidgets('admin login has unique keys for Step 1 and Step 2 fields', (
    tester,
  ) async {
    final cubit = AuthCubit();

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: cubit,
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AdminLoginScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify on step 1 with explicit keys
    expect(
      find.byKey(const ValueKey('admin_step1_autofill_group')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('company_name_field')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('company_password_field')),
      findsOneWidget,
    );

    // Verify typing into company fields
    await tester.enterText(
      find.byKey(const ValueKey('company_name_field')),
      'Ayush Patel',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company_password_field')),
      'CompanySecret123',
    );
    await tester.pumpAndSettle();

    expect(find.text('Ayush Patel'), findsOneWidget);
  });
}
