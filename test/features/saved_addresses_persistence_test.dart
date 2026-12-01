import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/customer.dart';
import 'package:myshop/core/services/auth_session.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/features/auth/auth_cubit.dart';
import 'package:myshop/features/marketplace/widgets/location_picker_sheet.dart';

import '../helpers/test_harness.dart';

/// The account's own `addresses` list is the truth. The device's remembered
/// copy (session cache) can be older, so it is read again from the account.
class _AccountRepo extends MockAppRepository {
  /// What the account holds; null = cannot be read.
  List<AddressEntry>? account;
  Completer<void>? hold;

  @override
  Future<List<AddressEntry>?> userAddresses(String userId) async {
    if (hold != null) await hold!.future;
    return account;
  }
}

AddressEntry addr(String id, {bool isDefault = false, String name = 'Asha'}) =>
    AddressEntry(
      id: id,
      name: name,
      phone: '9876543210',
      address: 'Street $id',
      city: 'Ahmedabad',
      state: 'Gujarat',
      pincode: '380001',
      lat: 23.03,
      lng: 72.58,
      isDefault: isDefault,
      label: 'Home',
    );

void main() {
  late _AccountRepo repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = _AccountRepo();
    ServiceLocator.instance.repository = repo;
  });

  tearDown(() => TestHarness.signOut());

  AuthCubit signedInWith(List<AddressEntry> cached) {
    final user = TestHarness.shopper.copyWith(addresses: cached);
    TestHarness.signIn(user);
    return AuthCubit.seeded(user);
  }

  group('addresses are read from the account, not only the device', () {
    test('an address saved earlier (missing from the cache) appears', () async {
      final cubit = signedInWith([addr('a1', isDefault: true)]);
      repo.account = [addr('a1', isDefault: true), addr('a2'), addr('a3')];

      await cubit.refreshAddresses();

      expect(cubit.currentUser!.addresses.map((a) => a.id), ['a1', 'a2', 'a3']);
      expect(AuthSession.currentUser!.addresses.map((a) => a.id), [
        'a1',
        'a2',
        'a3',
      ], reason: 'the session follows');
      // Every field survives, coordinates included.
      final a2 = cubit.currentUser!.addresses[1];
      expect(a2.lat, 23.03);
      expect(a2.lng, 72.58);
      expect(a2.phone, '9876543210');
      expect(a2.pincode, '380001');
    });

    test('an address deleted elsewhere disappears', () async {
      final cubit = signedInWith([addr('a1', isDefault: true), addr('a2')]);
      repo.account = [addr('a1', isDefault: true)];
      await cubit.refreshAddresses();
      expect(cubit.currentUser!.addresses.map((a) => a.id), ['a1']);
    });

    test('profile details are left alone', () async {
      final cubit = signedInWith([addr('a1')]);
      repo.account = [addr('a1'), addr('a2')];
      await cubit.refreshAddresses();
      expect(cubit.currentUser!.name, TestHarness.shopper.name);
      expect(cubit.currentUser!.mobileNumber, TestHarness.shopper.mobileNumber);
    });

    test('when the account cannot be read, what is shown stays', () async {
      final cubit = signedInWith([addr('a1', isDefault: true)]);
      repo.account = null;
      await cubit.refreshAddresses();
      expect(cubit.currentUser!.addresses.map((a) => a.id), ['a1']);
    });

    test('a refresh that started before a save never overwrites it', () async {
      final cubit = signedInWith([addr('a1', isDefault: true)]);
      repo.account = [addr('a1', isDefault: true)]; // older than the save
      repo.hold = Completer<void>();

      final refresh = cubit.refreshAddresses();
      await cubit.saveUserAddress(addr('a2')); // saved while it is reading
      repo.hold!.complete();
      await refresh;

      expect(
        cubit.currentUser!.addresses.map((a) => a.id),
        containsAll(['a1', 'a2']),
        reason: 'the newer local save wins over the older read',
      );
    });

    test('adding keeps the earlier addresses', () async {
      final cubit = signedInWith([addr('a1', isDefault: true), addr('a2')]);
      repo.account = [addr('a1', isDefault: true), addr('a2')];
      await cubit.saveUserAddress(addr('a3'));
      expect(cubit.currentUser!.addresses.map((a) => a.id), ['a1', 'a2', 'a3']);
    });

    test('editing changes only that address; deleting only that one', () async {
      final cubit = signedInWith([
        addr('a1', isDefault: true),
        addr('a2'),
        addr('a3'),
      ]);
      await cubit.saveUserAddress(addr('a2', name: 'Renamed'));
      var list = cubit.currentUser!.addresses;
      expect(list.map((a) => a.name), ['Asha', 'Renamed', 'Asha']);
      expect(list.firstWhere((a) => a.isDefault).id, 'a1');

      await cubit.deleteUserAddress('a3');
      list = cubit.currentUser!.addresses;
      expect(list.map((a) => a.id), ['a1', 'a2']);
      expect(list.firstWhere((a) => a.isDefault).id, 'a1');
    });

    test('a selected address that no longer exists is let go', () async {
      final cubit = signedInWith([addr('a1', isDefault: true), addr('a2')]);
      AuthSession.setActiveAddress(addr('a2'));
      repo.account = [addr('a1', isDefault: true)];
      await cubit.refreshAddresses();
      expect(AuthSession.activeAddress?.id, 'a1');
    });
  });

  group('at most 3 saved addresses', () {
    test('a fourth is refused, with the limit flagged', () async {
      final cubit = signedInWith([
        addr('a1', isDefault: true),
        addr('a2'),
        addr('a3'),
      ]);
      expect(await cubit.saveUserAddress(addr('a4')), isFalse);
      expect(cubit.lastSaveHitLimit, isTrue);
      expect(cubit.currentUser!.addresses, hasLength(3));
    });

    test('editing one of three is still fine', () async {
      final cubit = signedInWith([
        addr('a1', isDefault: true),
        addr('a2'),
        addr('a3'),
      ]);
      expect(await cubit.saveUserAddress(addr('a2', name: 'New')), isTrue);
      expect(cubit.lastSaveHitLimit, isFalse);
      expect(cubit.currentUser!.addresses, hasLength(3));
    });

    test('after a delete, another can be added', () async {
      final cubit = signedInWith([
        addr('a1', isDefault: true),
        addr('a2'),
        addr('a3'),
      ]);
      await cubit.deleteUserAddress('a2');
      expect(await cubit.saveUserAddress(addr('a4')), isTrue);
      expect(cubit.currentUser!.addresses.map((a) => a.id), ['a1', 'a3', 'a4']);
    });
  });

  group('Select Delivery Location sheet', () {
    Future<void> open(WidgetTester tester, AuthCubit cubit) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await pumpTestApp(
        tester,
        const Scaffold(body: LocationPickerSheet()),
        user: cubit.currentUser,
        authCubit: cubit,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('no current-location option; add + saved only', (tester) async {
      final cubit = signedInWith([addr('a1', isDefault: true)]);
      repo.account = [addr('a1', isDefault: true)];
      await open(tester, cubit);

      expect(find.text('Use Current Location'), findsNothing);
      expect(find.byIcon(Icons.my_location), findsNothing);
      expect(find.text('Add Location'), findsOneWidget);
      expect(find.text('SAVED ADDRESSES'), findsOneWidget);
    });

    testWidgets('lists all saved addresses, loaded from the account', (
      tester,
    ) async {
      final cubit = signedInWith([addr('a1', isDefault: true)]);
      repo.account = [addr('a1', isDefault: true), addr('a2'), addr('a3')];
      await open(tester, cubit);

      for (final id in ['a1', 'a2', 'a3']) {
        expect(find.textContaining('Street $id'), findsWidgets);
      }
    });

    testWidgets('three saved: Add Location says the limit, nothing opens', (
      tester,
    ) async {
      final cubit = signedInWith([
        addr('a1', isDefault: true),
        addr('a2'),
        addr('a3'),
      ]);
      repo.account = [addr('a1', isDefault: true), addr('a2'), addr('a3')];
      await open(tester, cubit);

      await tester.tap(find.byKey(const Key('location-picker-add-address')));
      await tester.pumpAndSettle();
      expect(
        find.text('You can save a maximum of 3 addresses.'),
        findsOneWidget,
      );
    });

    testWidgets('says so when nothing is saved yet', (tester) async {
      final cubit = signedInWith(const []);
      repo.account = const [];
      await open(tester, cubit);
      expect(find.byKey(const Key('location-picker-no-saved')), findsOneWidget);
      expect(find.text('SAVED ADDRESSES'), findsOneWidget);
    });
  });
}
