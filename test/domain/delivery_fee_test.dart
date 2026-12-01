import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/domain/delivery_fee.dart';
import 'package:myshop/core/models/delivery_slab.dart';

void main() {
  const slabs = DeliverySlab.starterSet; // 10:30 50:100 100:190 150:240 200:480

  double charge(double km, [List<DeliverySlab> s = slabs]) {
    final q = DeliveryFee.quote(s, km);
    expect(q.available, isTrue, reason: '$km km');
    return q.charge;
  }

  group('interpolation between the two nearest slabs', () {
    test('the examples from the brief', () {
      expect(charge(60), 118); // 100 + 90/50 * 10
      expect(charge(180), 384); // 240 + 240/50 * 30
    });

    test('exactly on a slab is that slab\'s charge', () {
      expect(charge(50), 100);
      expect(charge(100), 190);
      expect(charge(150), 240);
      expect(charge(200), 480);
    });

    test('other points on the line', () {
      expect(charge(30), 65); // 30 + 70/40 * 20
      expect(charge(125), 215); // 190 + 50/50 * 25
      expect(charge(12.5), closeTo(30 + 70 / 40 * 2.5, 0.01));
    });

    test('works from the shop\'s own slabs, whatever the order given', () {
      final mine = [
        const DeliverySlab(distanceKm: 20, charge: 200),
        const DeliverySlab(distanceKm: 5, charge: 50),
      ];
      expect(charge(12.5, mine), 125);
    });
  });

  group('boundaries', () {
    test('up to the first slab: the minimum charge', () {
      expect(charge(0), 30);
      expect(charge(3.2), 30);
      expect(charge(10), 30);
    });

    test('beyond the last slab: not available', () {
      final q = DeliveryFee.quote(slabs, 200.01);
      expect(q.available, isFalse);
      expect(q.distanceKm, 200.01);
      expect(DeliveryFee.quote(slabs, 450).available, isFalse);
    });

    test('a bigger slab from the admin extends the range', () {
      final more = [...slabs, const DeliverySlab(distanceKm: 300, charge: 780)];
      expect(charge(250, more), 630); // 480 + 300/100 * 50
    });

    test('a single slab: its charge up to it, nothing beyond', () {
      const one = [DeliverySlab(distanceKm: 25, charge: 80)];
      expect(charge(10, one), 80);
      expect(DeliveryFee.quote(one, 26).available, isFalse);
    });

    test('no slabs, or an unusable distance: not available', () {
      expect(DeliveryFee.quote(const [], 5).available, isFalse);
      expect(DeliveryFee.quote(slabs, double.nan).available, isFalse);
      expect(DeliveryFee.quote(slabs, -1).available, isFalse);
    });

    test('money is rounded to paise', () {
      const s = [
        DeliverySlab(distanceKm: 1, charge: 10),
        DeliverySlab(distanceKm: 4, charge: 11),
      ];
      expect(charge(2, s), 10.33);
    });
  });

  group('slabs as stored', () {
    test('read in ascending order, bad rows dropped', () {
      final read = DeliverySlab.listFrom([
        {'distanceKm': 50, 'charge': 100},
        {'distanceKm': 10, 'charge': 30},
        {'distanceKm': 0, 'charge': 5},
        {'distanceKm': 20, 'charge': -1},
        'junk',
      ]);
      expect(read.map((s) => s.distanceKm), [10, 50]);
      expect(DeliverySlab.listFrom(null), isEmpty);
    });

    test('what cannot be saved', () {
      DeliverySlabProblem? p(List<DeliverySlab> s) =>
          DeliverySlab.problemWith(s);
      expect(p(slabs), isNull);
      expect(
        p([const DeliverySlab(distanceKm: 0, charge: 5)]),
        DeliverySlabProblem.badDistance,
      );
      expect(
        p([const DeliverySlab(distanceKm: 5, charge: -5)]),
        DeliverySlabProblem.badCharge,
      );
      expect(
        p([
          const DeliverySlab(distanceKm: 5, charge: 5),
          const DeliverySlab(distanceKm: 5, charge: 9),
        ]),
        DeliverySlabProblem.duplicate,
      );
    });
  });
}
