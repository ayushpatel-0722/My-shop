import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/app_user.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/features/account/account_screen.dart';
import 'package:myshop/features/account/edit_profile_screen.dart';
import 'package:myshop/features/auth/auth_cubit.dart';

import '../helpers/test_harness.dart';

class _ProfileRepo extends MockAppRepository {
  /// What the last save wrote: only the fields it was given.
  Map<String, String?>? saved;
  bool fail = false;

  @override
  Future<void> updateUserProfile(
    String userId, {
    String? name,
    String? mobileNumber,
  }) async {
    if (fail) throw Exception('offline');
    saved = {'id': userId, 'name': name, 'mobile': mobileNumber};
  }
}

void main() {
  late _ProfileRepo repo;

  const phoneUser = AppUser(
    id: 'u_1',
    name: 'Asha Shopper',
    mobileNumber: '9876543210',
    email: 'asha@example.com',
    role: 'user',
    authProvider: 'email',
    addresses: [
      AddressEntry(id: 'a1', name: 'Asha', pincode: '380001', isDefault: true),
    ],
  );

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = _ProfileRepo();
    ServiceLocator.instance.repository = repo;
  });

  tearDown(() => TestHarness.signOut());

  Future<AuthCubit> open(
    WidgetTester tester, {
    AppUser? user = phoneUser,
  }) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    if (user != null) TestHarness.signIn(user);
    final cubit = user == null
        ? AuthCubit.unauthenticated()
        : AuthCubit.seeded(user);
    await pumpTestApp(
      tester,
      const EditProfileScreen(),
      user: user,
      authCubit: cubit,
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  Finder field(String key) => find.byKey(Key(key));

  String textOf(WidgetTester tester, String key) => tester
      .widget<EditableText>(
        find.descendant(of: field(key), matching: find.byType(EditableText)),
      )
      .controller
      .text;

  bool saveEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(field('profile-save-button')).onPressed !=
      null;

  testWidgets('shows the current profile; Save waits for a change', (
    tester,
  ) async {
    await open(tester);
    expect(textOf(tester, 'profile-name-field'), 'Asha Shopper');
    expect(textOf(tester, 'profile-phone-field'), '9876543210');
    expect(textOf(tester, 'profile-email-field'), 'asha@example.com');
    expect(saveEnabled(tester), isFalse);

    await tester.enterText(field('profile-name-field'), 'Asha K');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);
  });

  testWidgets('saves name and mobile, and the app follows at once', (
    tester,
  ) async {
    final cubit = await open(tester);
    await tester.enterText(field('profile-name-field'), '  Asha Kapoor ');
    await tester.enterText(field('profile-phone-field'), '+91 98765 11111');
    await tester.pump();

    await tester.tap(field('profile-save-button'));
    await tester.pumpAndSettle();

    // Only what changed is written; the email is not.
    expect(repo.saved, {
      'id': 'u_1',
      'name': 'Asha Kapoor',
      'mobile': '9876511111',
    });
    expect(cubit.currentUser!.name, 'Asha Kapoor');
    expect(AuthSession.currentUser!.name, 'Asha Kapoor');
    expect(AuthSession.currentUser!.mobileNumber, '9876511111');
    // Everything else on the profile is as it was.
    expect(cubit.currentUser!.email, 'asha@example.com');
    expect(cubit.currentUser!.addresses.map((a) => a.id), ['a1']);
  });

  testWidgets('changing only the name leaves the mobile alone', (tester) async {
    await open(tester);
    await tester.enterText(field('profile-name-field'), 'Asha K');
    await tester.pump();
    await tester.tap(field('profile-save-button'));
    await tester.pumpAndSettle();
    expect(repo.saved!['name'], 'Asha K');
    expect(repo.saved!['mobile'], isNull);
  });

  testWidgets('the email is shown, read-only, and never saved', (tester) async {
    final cubit = await open(tester);
    final email = tester.widget<TextField>(
      find.descendant(
        of: field('profile-email-field'),
        matching: find.byType(TextField),
      ),
    );
    expect(email.readOnly, isTrue);
    expect(textOf(tester, 'profile-email-field'), 'asha@example.com');
    expect(
      find.text("Your registered email can't be changed."),
      findsOneWidget,
    );

    // Typing into it does nothing; a save leaves it as registered.
    await tester.enterText(field('profile-email-field'), 'hacker@example.com');
    await tester.enterText(field('profile-name-field'), 'Asha K');
    await tester.pump();
    await tester.tap(field('profile-save-button'));
    await tester.pumpAndSettle();
    expect(repo.saved!.containsKey('email'), isFalse);
    expect(cubit.currentUser!.email, 'asha@example.com');
  });

  testWidgets('empty or bad required fields: messages, and Save stays off', (
    tester,
  ) async {
    await open(tester);

    await tester.enterText(field('profile-name-field'), '');
    await tester.pump();
    expect(
      find.text('Please enter your name (at least 2 characters).'),
      findsOneWidget,
    );
    expect(saveEnabled(tester), isFalse);

    await tester.enterText(field('profile-name-field'), 'Asha K');
    await tester.enterText(field('profile-phone-field'), '');
    await tester.pump();
    expect(find.text('Please enter your mobile number.'), findsOneWidget);
    expect(saveEnabled(tester), isFalse);

    await tester.enterText(field('profile-phone-field'), '12345');
    await tester.pump();
    expect(
      find.text('Please enter a valid 10-digit mobile number.'),
      findsOneWidget,
    );
    expect(saveEnabled(tester), isFalse);

    // All valid again: Save is back.
    await tester.enterText(field('profile-phone-field'), '9876500000');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);
    expect(repo.saved, isNull, reason: 'nothing was saved meanwhile');
  });

  testWidgets('a profile with no mobile yet shows the message at once', (
    tester,
  ) async {
    await open(tester, user: phoneUser.copyWith(mobileNumber: ''));
    expect(find.text('Please enter your mobile number.'), findsOneWidget);
    expect(saveEnabled(tester), isFalse);
  });

  testWidgets('a failed save says so and keeps what was typed', (tester) async {
    repo.fail = true;
    final cubit = await open(tester);
    await tester.enterText(field('profile-name-field'), 'Asha K');
    await tester.pump();
    await tester.tap(field('profile-save-button'));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not update your profile. Please try again.'),
      findsOneWidget,
    );
    expect(textOf(tester, 'profile-name-field'), 'Asha K');
    expect(cubit.currentUser!.name, 'Asha Shopper', reason: 'nothing changed');
    expect(saveEnabled(tester), isTrue, reason: 'can try again');
  });

  testWidgets('a phone-login number stays as it is', (tester) async {
    await open(tester, user: phoneUser.copyWith(authProvider: 'phone'));
    expect(
      tester.widget<TextFormField>(field('profile-phone-field')).enabled,
      isFalse,
    );
    expect(
      find.text("This is your login number, so it can't be changed here."),
      findsOneWidget,
    );
    // The name can still be changed and saved.
    await tester.enterText(field('profile-name-field'), 'Asha K');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);
  });

  testWidgets('signed out: asks to log in instead of showing a form', (
    tester,
  ) async {
    await open(tester, user: null);
    expect(field('profile-login-required'), findsOneWidget);
    expect(field('profile-save-button'), findsNothing);
  });

  testWidgets('Account → Settings has Edit Profile, which opens the screen', (
    tester,
  ) async {
    TestHarness.signIn(phoneUser);
    await pumpTestApp(
      tester,
      const AccountScreen(),
      user: phoneUser,
      size: const Size(800, 2400),
      extraRoutes: [
        GoRoute(
          path: AppRoutes.editProfile,
          builder: (_, _) => const EditProfileScreen(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    final tile = field('account-edit-profile');
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(EditProfileScreen), findsOneWidget);
    expect(textOf(tester, 'profile-name-field'), 'Asha Shopper');
  });

  testWidgets('no photo option anywhere on the profile screen', (tester) async {
    await open(tester);
    expect(field('profile-avatar'), findsNothing);
    expect(field('profile-photo-change'), findsNothing);
    expect(find.byIcon(Icons.photo_camera), findsNothing);
    expect(find.text('Profile photo'), findsNothing);
  });

  testWidgets('Settings shows the name, and follows an edit at once', (
    tester,
  ) async {
    TestHarness.signIn(phoneUser);
    final cubit = AuthCubit.seeded(phoneUser);
    await pumpTestApp(
      tester,
      const AccountScreen(),
      user: phoneUser,
      authCubit: cubit,
      size: const Size(800, 2400),
    );
    await tester.pumpAndSettle();
    final nameInSettings = find.byKey(const Key('account-settings-name'));
    await tester.scrollUntilVisible(
      nameInSettings,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<Text>(nameInSettings).data, 'Asha Shopper');

    // An edit elsewhere in the app: Settings changes without a restart.
    await cubit.updateProfile(name: 'Asha Kapoor');
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(nameInSettings).data, 'Asha Kapoor');
    expect(find.text('Asha Kapoor'), findsWidgets);
  });
}
