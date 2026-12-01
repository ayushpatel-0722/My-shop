import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/customer.dart';
import 'package:myshop/core/models/delivery_slab.dart';
import 'package:myshop/core/services/delivery_quote_service.dart';
import 'package:myshop/core/services/road_distance_service.dart';

void main() {
  const shop = Company(
    id: 'c1',
    name: 'Shop',
    slug: 'shop',
    address: 'Naroda, Ahmedabad',
    latitude: 23.0,
    longitude: 72.6,
    deliverySlabs: DeliverySlab.starterSet,
  );
  const home = AddressEntry(
    id: 'a1',
    address: 'MG Road',
    city: 'Surat',
    state: 'Gujarat',
    pincode: '395003',
    lat: 21.17,
    lng: 72.83,
  );

  /// A fake OSRM + Nominatim.
  ({RoadDistanceService svc, List<Uri> calls}) fake({
    double? routeKm = 60,
    bool placeFound = true,
  }) {
    final calls = <Uri>[];
    final svc = RoadDistanceService(
      fetcher: (uri) async {
        calls.add(uri);
        if (uri.path.contains('/route/')) {
          if (routeKm == null) return {'code': 'NoRoute', 'routes': []};
          return {
            'code': 'Ok',
            'routes': [
              {'distance': routeKm * 1000},
            ],
          };
        }
        return placeFound
            ? [
                {'lat': '21.2', 'lon': '72.8'},
              ]
            : [];
      },
    );
    return (svc: svc, calls: calls);
  }

  test('road distance, priced from the shop\'s slabs', () async {
    final f = fake(routeKm: 60);
    final r = await DeliveryQuoteService(routing: f.svc)
        .quote(company: shop, address: home);
    expect(r.status, DeliveryQuoteStatus.ok);
    expect(r.distanceKm, 60);
    expect(r.charge, 118);
    // The route, by road (OSRM), from the shop to the address.
    expect(
      f.calls.single.path,
      contains('/route/v1/driving/72.6,23.0;72.83,21.17'),
    );
  });

  test('the shop\'s own slabs decide, not any fixed rate', () async {
    final f = fake(routeKm: 60);
    final r = await DeliveryQuoteService(routing: f.svc).quote(
      company: shop.copyWith(
        deliverySlabs: const [DeliverySlab(distanceKm: 100, charge: 500)],
      ),
      address: home,
    );
    expect(r.charge, 500);
  });

  test('up to the first slab: the minimum', () async {
    final r = await DeliveryQuoteService(routing: fake(routeKm: 4).svc)
        .quote(company: shop, address: home);
    expect(r.charge, 30);
  });

  test('beyond the last slab: out of range, with the distance', () async {
    final r = await DeliveryQuoteService(routing: fake(routeKm: 250).svc)
        .quote(company: shop, address: home);
    expect(r.status, DeliveryQuoteStatus.outOfRange);
    expect(r.distanceKm, 250);
  });

  test('no route / unreachable service: routeUnavailable', () async {
    final r = await DeliveryQuoteService(routing: fake(routeKm: null).svc)
        .quote(company: shop, address: home);
    expect(r.status, DeliveryQuoteStatus.routeUnavailable);

    final down = RoadDistanceService(
      fetcher: (_) async => throw Exception('x'),
    );
    final r2 = await DeliveryQuoteService(routing: down)
        .quote(company: shop, address: home);
    expect(r2.status, DeliveryQuoteStatus.routeUnavailable);
  });

  test('an address with no coordinates is looked up', () async {
    final f = fake(routeKm: 40, placeFound: true);
    final r = await DeliveryQuoteService(routing: f.svc).quote(
      company: shop,
      address: const AddressEntry(
        id: 'a2',
        address: 'Ring Road',
        city: 'Surat',
        state: 'Gujarat',
        pincode: '395003',
      ),
    );
    expect(r.status, DeliveryQuoteStatus.ok);
    expect(f.calls.first.path, contains('/search'));
  });

  test('an address that cannot be placed: noCustomerLocation', () async {
    final r = await DeliveryQuoteService(routing: fake(placeFound: false).svc)
        .quote(
          company: shop,
          address: const AddressEntry(
            id: 'a3',
            address: 'Nowhere',
            pincode: '1',
          ),
        );
    expect(r.status, DeliveryQuoteStatus.noCustomerLocation);
  });

  test('a shop with no location at all: noShopLocation', () async {
    final r = await DeliveryQuoteService(routing: fake(placeFound: false).svc)
        .quote(
          company: shop.copyWith(address: 'unknown'),
          address: home,
        )
        .then((v) => v);
    // The shop has coordinates in this fixture, so build one without.
    const bare = Company(id: 'c2', name: 'Bare', slug: 'bare');
    final r2 = await DeliveryQuoteService(routing: fake(placeFound: false).svc)
        .quote(company: bare, address: home);
    expect(r.status, isNot(DeliveryQuoteStatus.noShopLocation));
    expect(r2.status, DeliveryQuoteStatus.noShopLocation);
  });

  test('the shop\'s map link gives its place without a lookup', () async {
    final f = fake(routeKm: 20);
    const linked = Company(
      id: 'c3',
      name: 'Linked',
      slug: 'linked',
      location:
          'https://www.google.com/maps/place/Shop/@23.05,72.55,17z/data=x',
      deliverySlabs: DeliverySlab.starterSet,
    );
    final r = await DeliveryQuoteService(routing: f.svc)
        .quote(company: linked, address: home);
    expect(r.status, DeliveryQuoteStatus.ok);
    expect(f.calls, hasLength(1), reason: 'only the route, no geocoding');
    expect(f.calls.single.path, contains('72.55,23.05;'));
  });

  test('the same route is asked once; a failure is asked again', () async {
    final f = fake(routeKm: 60);
    final svc = DeliveryQuoteService(routing: f.svc);
    await svc.quote(company: shop, address: home);
    await svc.quote(company: shop, address: home);
    expect(f.calls, hasLength(1));

    var fail = true;
    var n = 0;
    final flaky = RoadDistanceService(
      fetcher: (uri) async {
        n++;
        if (fail) return null;
        return {
          'code': 'Ok',
          'routes': [
            {'distance': 10000},
          ],
        };
      },
    );
    final s2 = DeliveryQuoteService(routing: flaky);
    expect(
      (await s2.quote(company: shop, address: home)).status,
      DeliveryQuoteStatus.routeUnavailable,
    );
    fail = false;
    expect((await s2.quote(company: shop, address: home)).isOk, isTrue);
    expect(n, 2);
  });

  group('detailed addresses fall back to coarser searches', () {
    const detailed =
        'Shop no.17&18, Sant ashish shopping center, Surdhara Society, '
        'Naroda, Ahmedabad, Gujarat 382330';

    test('the steps run from exact to coarse, at most five', () {
      final steps = DeliveryQuoteService.addressSearchSteps(detailed);
      expect(steps.first, detailed);
      expect(
        steps,
        contains('Surdhara Society, Naroda, Ahmedabad, Gujarat 382330'),
      );
      expect(steps, contains('Naroda, Ahmedabad, Gujarat 382330'));
      expect(steps.last, '382330, Naroda, Ahmedabad, Gujarat 382330');
      expect(steps.length, lessThanOrEqualTo(5));
      expect(DeliveryQuoteService.addressSearchSteps(''), isEmpty);
      expect(DeliveryQuoteService.addressSearchSteps('Naroda'), ['Naroda']);
    });

    test(
      'the shop is placed from the first coarser search that finds it',
      () async {
        final asked = <String>[];
        final svc = RoadDistanceService(
          fetcher: (uri) async {
            if (uri.path.contains('/route/')) {
              return {
                'code': 'Ok',
                'routes': [
                  {'distance': 12000},
                ],
              };
            }
            final q = uri.queryParameters['q']!;
            asked.add(q);
            // The map knows the area, not the society or the shop number.
            return q == 'Naroda, Ahmedabad, Gujarat 382330'
                ? [
                    {'lat': '23.085', 'lon': '72.658'},
                  ]
                : [];
          },
        );
        const bare = Company(
          id: 'c9',
          name: 'Shop',
          slug: 'shop',
          address: detailed,
          deliverySlabs: DeliverySlab.starterSet,
        );
        final r = await DeliveryQuoteService(routing: svc)
            .quote(company: bare, address: home);
        expect(r.status, DeliveryQuoteStatus.ok);
        expect(
          asked.first,
          detailed,
          reason: 'the exact address is tried first',
        );
        expect(asked, contains('Naroda, Ahmedabad, Gujarat 382330'));
      },
    );
  });

  group('map links', () {
    test('the usual shapes', () {
      GeoPoint? p(String s) => MapLinks.parse(s);
      expect(
        p('https://www.google.com/maps/@23.0225,72.5714,15z'),
        const GeoPoint(23.0225, 72.5714),
      );
      expect(
        p('https://maps.google.com/?q=23.0225,72.5714'),
        const GeoPoint(23.0225, 72.5714),
      );
      expect(
        p('https://www.google.com/maps/place/X/data=!3d23.5!4d72.5'),
        const GeoPoint(23.5, 72.5),
      );
      expect(
        p('https://www.openstreetmap.org/?mlat=23.1&mlon=72.2'),
        const GeoPoint(23.1, 72.2),
      );
      expect(p('https://maps.app.goo.gl/abc123'), isNull);
      expect(p(''), isNull);
    });
  });
}
