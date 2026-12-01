import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/app_user.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/features/account/account_screen.dart';
import 'package:myshop/features/account/edit_profile_screen.dart';
import 'package:myshop/features/auth/auth_cubit.dart';

import '../helpers/test_harness.dart';

/// The user's number is on their `users/{uid}` document. A session built from
/// another record (an admin / employee record) may not carry it, so it is
/// read from the user's own document.
class _AccountRepo extends MockAppRepository {
  UserProfileFields? profile;
  Map<String, String?>? saved;

  @override
  Future<UserProfileFields?> userProfile(String userId) async => profile;

  @override
  Future<void> updateUserProfile(
    String userId, {
    String? name,
    String? mobileNumber,
  }) async {
    saved = {'name': name, 'mobile': mobileNumber};
  }
}

void main() {
  late _AccountRepo repo;

  // An admin session: built from the admin record, which has no number.
  const admin = AppUser(
    id: 'R7xbdo2g',
    name: 'Electronics Admin',
    email: 'el2468@yopmail.com',
    mobileNumber: '',
    role: 'admin',
    companyId: 'c1',
  );

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = _AccountRepo();
    ServiceLocator.instance.repository = repo;
  });

  tearDown(() => TestHarness.signOut());

  AuthCubit signedIn(AppUser user) {
    TestHarness.signIn(user);
    return AuthCubit.seeded(user);
  }

  group('the session gets the number from the user document', () {
    test('a session with no number is filled in', () async {
      final cubit = signedIn(admin);
      repo.profile = const UserProfileFields(
        name: 'Electronics Admin',
        mobileNumber: '8200446981',
        email: 'el2468@yopmail.com',
      );
      await cubit.refreshProfile();
      expect(cubit.currentUser!.mobileNumber, '8200446981');
      expect(AuthSession.currentUser!.mobileNumber, '8200446981');
      // Nothing else was disturbed.
      expect(cubit.currentUser!.role, 'admin');
      expect(cubit.currentUser!.companyId, 'c1');
      expect(cubit.currentUser!.email, 'el2468@yopmail.com');
    });

    test('a number is never replaced by an empty one', () async {
      final cubit = signedIn(admin.copyWith(mobileNumber: '9000000000'));
      repo.profile = const UserProfileFields(name: 'X', mobileNumber: '');
      await cubit.refreshProfile();
      expect(cubit.currentUser!.mobileNumber, '9000000000');
    });

    test('an unreadable document changes nothing', () async {
      final cubit = signedIn(admin.copyWith(mobileNumber: '9000000000'));
      repo.profile = null;
      await cubit.refreshProfile();
      expect(cubit.currentUser!.mobileNumber, '9000000000');
    });

    test('an existing name and email are kept, only gaps are filled', () async {
      final cubit = signedIn(admin);
      repo.profile = const UserProfileFields(
        name: 'Other Name',
        mobileNumber: '8200446981',
        email: 'other@example.com',
      );
      await cubit.refreshProfile();
      expect(cubit.currentUser!.name, 'Electronics Admin');
      expect(cubit.currentUser!.email, 'el2468@yopmail.com');
    });

    test('reading does not write anything', () async {
      final cubit = signedIn(admin);
      repo.profile = const UserProfileFields(mobileNumber: '8200446981');
      await cubit.refreshProfile();
      expect(repo.saved, isNull);
    });

    test('a read that started before an edit never overwrites it', () async {
      final cubit = signedIn(admin.copyWith(mobileNumber: '9111111111'));
      repo.profile = const UserProfileFields(mobileNumber: '8200446981');
      final read = cubit.refreshProfile();
      await cubit.updateProfile(mobileNumber: '9222222222');
      await read;
      expect(cubit.currentUser!.mobileNumber, '9222222222');
    });
  });

  group('screens show it', () {
    testWidgets('Edit Profile opens with the number, even one that arrives '
        'a moment later', (tester) async {
      final cubit = signedIn(admin);
      repo.profile = const UserProfileFields(mobileNumber: '8200446981');
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await pumpTestApp(
        tester,
        const EditProfileScreen(),
        user: admin,
        authCubit: cubit,
      );
      await tester.pumpAndSettle();

      final phone = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('profile-phone-field')),
          matching: find.byType(EditableText),
        ),
      );
      expect(phone.controller.text, '8200446981');
      // The required-field message is gone, and the email stays read-only.
      expect(find.text('Please enter your mobile number.'), findsNothing);
    });

    testWidgets('Account shows the number next to the email', (tester) async {
      final cubit = signedIn(admin);
      repo.profile = const UserProfileFields(mobileNumber: '8200446981');
      await pumpTestApp(
        tester,
        const AccountScreen(),
        user: admin,
        authCubit: cubit,
        size: const Size(800, 2400),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account-mobile')), findsOneWidget);
      expect(find.text('8200446981'), findsOneWidget);
    });

    testWidgets('saving only the name keeps the number as it is', (
      tester,
    ) async {
      final cubit = signedIn(admin);
      repo.profile = const UserProfileFields(mobileNumber: '8200446981');
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await pumpTestApp(
        tester,
        const EditProfileScreen(),
        user: admin,
        authCubit: cubit,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('profile-name-field')),
        'Electronics Boss',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('profile-save-button')));
      await tester.pumpAndSettle();
      expect(repo.saved, {'name': 'Electronics Boss', 'mobile': null});
      expect(cubit.currentUser!.mobileNumber, '8200446981');
    });
  });
}
