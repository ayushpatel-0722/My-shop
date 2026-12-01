import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/delivery_slab.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/features/admin/delivery_charges/admin_delivery_charges_screen.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
    TestHarness.signIn(TestHarness.admin); // admin of c_organic
  });

  tearDown(() => TestHarness.signOut());

  Future<void> open(WidgetTester tester) async {
    await pumpTestApp(
      tester,
      const AdminDeliveryChargesScreen(),
      user: TestHarness.admin,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delivery-slabs-tile')));
    await tester.pumpAndSettle();
  }

  Future<List<DeliverySlab>> saved() async =>
      (await repo.company('c_organic'))!.deliverySlabs;

  Future<void> fillDialog(
    WidgetTester tester, {
    required String distance,
    required String charge,
  }) async {
    await tester.enterText(
      find.byKey(const Key('slab-distance-field')),
      distance,
    );
    await tester.enterText(find.byKey(const Key('slab-charge-field')), charge);
    await tester.tap(find.byKey(const Key('slab-dialog-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('starts from the default rates, saved only on request', (
    tester,
  ) async {
    await open(tester);
    expect(find.byKey(const Key('slabs-not-saved')), findsOneWidget);
    for (final km in ['10', '50', '100', '150', '200']) {
      expect(find.byKey(Key('slab-row-$km')), findsOneWidget);
    }
    expect(await saved(), isEmpty);

    await tester.tap(find.byKey(const Key('slabs-save-starter')));
    await tester.pumpAndSettle();
    expect(await saved(), DeliverySlab.starterSet);
    expect(find.byKey(const Key('slabs-not-saved')), findsNothing);
  });

  testWidgets('add keeps ascending order and reaches the user side', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('slabs-save-starter')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('slab-add')));
    await tester.tap(find.byKey(const Key('slab-add')));
    await tester.pumpAndSettle();
    await fillDialog(tester, distance: '75', charge: '150');

    final slabs = await saved();
    expect(slabs.map((s) => s.distanceKm), [10, 50, 75, 100, 150, 200]);
    // What checkout reads next.
    final shop = (await repo.company('c_organic'))!;
    expect(
      shop.deliverySlabs.firstWhere((s) => s.distanceKm == 75).charge,
      150,
    );
  });

  testWidgets('edit changes a slab; delete removes one', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('slabs-save-starter')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('slab-edit-50')));
    await tester.tap(find.byKey(const Key('slab-edit-50')));
    await tester.pumpAndSettle();
    await fillDialog(tester, distance: '60', charge: '120');
    var slabs = await saved();
    expect(slabs.map((s) => s.distanceKm), [10, 60, 100, 150, 200]);
    expect(slabs[1].charge, 120);

    await tester.ensureVisible(find.byKey(const Key('slab-delete-200')));
    await tester.tap(find.byKey(const Key('slab-delete-200')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('slab-delete-confirm')));
    await tester.pumpAndSettle();
    slabs = await saved();
    expect(slabs.map((s) => s.distanceKm), [10, 60, 100, 150]);
  });

  testWidgets('bad distance, bad charge and a repeated distance are refused', (
    tester,
  ) async {
    await open(tester);
    await tester.ensureVisible(find.byKey(const Key('slab-add')));
    await tester.tap(find.byKey(const Key('slab-add')));
    await tester.pumpAndSettle();

    await fillDialog(tester, distance: '0', charge: '-5');
    expect(find.text('Enter a distance above 0'), findsOneWidget);
    expect(find.text('Enter a charge of 0 or more'), findsOneWidget);

    await fillDialog(tester, distance: '50', charge: '10');
    expect(find.text('This distance already has a slab'), findsOneWidget);
    expect(await saved(), isEmpty);
  });

  test('a shop\'s slabs and coordinates are read and saved', () {
    final c = Company.fromMap('c', {
      'name': 'S',
      'latitude': 23.02,
      'longitude': '72.57',
      'deliverySlabs': [
        {'distanceKm': 50, 'charge': 100},
        {'distanceKm': 10, 'charge': 30},
      ],
    });
    expect(c.deliverySlabs.map((s) => s.distanceKm), [10, 50]);
    expect(c.latitude, 23.02);
    expect(c.longitude, 72.57);
    expect(c.toEditableMap()['deliverySlabs'], isNotEmpty);
    expect(c.toEditableMap().containsKey('latitude'), isFalse);
  });

  test('an order keeps its delivery distance', () {
    final o = Order(
      id: 'o1',
      userId: 'u',
      companyId: 'c',
      deliveryCharge: 118,
      deliveryDistanceKm: 60.4,
    );
    final back = Order.fromMap('o1', o.toMap());
    expect(back.deliveryDistanceKm, 60.4);
    expect(back.deliveryCharge, 118);
    expect(
      Order.fromMap(
        'o2',
        Order(id: 'o2', userId: 'u', companyId: 'c').toMap(),
      ).deliveryDistanceKm,
      isNull,
    );
  });
}
