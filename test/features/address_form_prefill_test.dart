import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/models/customer.dart';
import 'package:myshop/core/services/location_service.dart';
import 'package:myshop/features/account/widgets/add_edit_address_dialog.dart';

import '../helpers/test_harness.dart';

/// The edit form of a detected place ("Current Location", a pincode) takes
/// the person's name and phone from the profile, and only the place from the
/// detected address; a saved address is shown exactly as saved.
void main() {
  setUp(() {
    TestHarness.setupPlatformChannels();
    TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.shopper); // Asha Shopper, 9876543210
  });

  tearDown(() => TestHarness.signOut());

  Future<void> open(
    WidgetTester tester,
    AddressEntry? initial, {
    Future<LocationResult> Function()? fetcher,
  }) async {
    await pumpTestApp(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: AddEditAddressSheet(
            initialAddress: initial,
            locationFetcher: fetcher,
          ),
        ),
      ),
      user: TestHarness.shopper,
    );
    await tester.pumpAndSettle();
  }

  String textOf(WidgetTester tester, String value) =>
      find.widgetWithText(TextFormField, value).evaluate().isEmpty ? '' : value;

  const currentLocation = AddressEntry(
    id: 'current_gps',
    name: 'Current Location',
    houseNo: 'Sky Tower',
    address: 'Satellite Road',
    city: 'Ahmedabad',
    state: 'Gujarat',
    pincode: '380015',
    label: 'Current Location',
    isDefault: true,
  );

  testWidgets('Current Location: name and phone come from the profile', (
    tester,
  ) async {
    await open(tester, currentLocation);

    expect(textOf(tester, 'Asha Shopper'), 'Asha Shopper');
    expect(textOf(tester, '9876543210'), '9876543210');
    // The place label is not a name.
    expect(
      find.widgetWithText(TextFormField, 'Current Location'),
      findsNothing,
    );
    // The detected place fills the address fields.
    expect(textOf(tester, 'Sky Tower'), 'Sky Tower');
    expect(textOf(tester, 'Satellite Road'), 'Satellite Road');
    expect(textOf(tester, '380015'), '380015');
  });

  testWidgets('a typed pincode place keeps the city out of the street line', (
    tester,
  ) async {
    await open(
      tester,
      const AddressEntry(
        id: 'pin_380001',
        name: 'Deliver to 380001',
        address: 'Ahmedabad',
        city: 'Ahmedabad',
        state: 'Gujarat',
        pincode: '380001',
        isDefault: true,
      ),
    );
    expect(textOf(tester, 'Asha Shopper'), 'Asha Shopper');
    expect(
      find.widgetWithText(TextFormField, 'Deliver to 380001'),
      findsNothing,
    );
    expect(textOf(tester, '380001'), '380001');
  });

  testWidgets('a saved address is shown exactly as saved', (tester) async {
    await open(
      tester,
      const AddressEntry(
        id: 'addr_1',
        name: 'John Doe',
        phone: '9000000001',
        houseNo: '101',
        address: 'MG Road',
        city: 'Surat',
        state: 'Gujarat',
        pincode: '395003',
        label: 'Work',
      ),
    );
    expect(textOf(tester, 'John Doe'), 'John Doe');
    expect(textOf(tester, '9000000001'), '9000000001');
    expect(textOf(tester, 'MG Road'), 'MG Road');
    expect(textOf(tester, 'Surat'), 'Surat');
    expect(find.widgetWithText(TextFormField, 'Asha Shopper'), findsNothing);
  });

  testWidgets('fetching the current location does not touch name or phone', (
    tester,
  ) async {
    await open(
      tester,
      null,
      fetcher: () async => const LocationResult.success(currentLocation),
    );
    await tester.tap(find.byKey(const Key('use-current-location-btn')));
    await tester.pumpAndSettle();

    expect(textOf(tester, 'Asha Shopper'), 'Asha Shopper');
    expect(textOf(tester, '9876543210'), '9876543210');
    expect(textOf(tester, 'Satellite Road'), 'Satellite Road');
    expect(
      find.widgetWithText(TextFormField, 'Current Location'),
      findsNothing,
    );
  });
}
