import '../models/delivery_slab.dart';
import 'order_pricing.dart' show roundMoney;

/// The delivery fee for one road distance, worked out from a shop's slabs.
class DeliveryQuote {
  const DeliveryQuote.available({
    required this.distanceKm,
    required this.charge,
  }) : available = true;

  const DeliveryQuote.unavailable({required this.distanceKm})
    : available = false,
      charge = 0;

  final bool available;
  final double distanceKm;
  final double charge;
}

/// Prices a delivery from the distance, by straight-line interpolation
/// between the two nearest slabs:
///
///   charge = C1 + (C2 - C1) / (D2 - D1) * (X - D1)
///
/// * up to the first slab's distance: that slab's (minimum) charge;
/// * beyond the last slab's distance: not available, until the shop adds a
///   bigger slab;
/// * no slabs at all: not available (the caller decides what to do).
class DeliveryFee {
  const DeliveryFee._();

  static DeliveryQuote quote(List<DeliverySlab> slabs, double distanceKm) {
    final sorted = DeliverySlab.sorted(slabs);
    if (sorted.isEmpty || !distanceKm.isFinite || distanceKm < 0) {
      return DeliveryQuote.unavailable(distanceKm: distanceKm);
    }
    final first = sorted.first;
    final last = sorted.last;
    if (distanceKm <= first.distanceKm) {
      return DeliveryQuote.available(
        distanceKm: distanceKm,
        charge: roundMoney(first.charge),
      );
    }
    if (distanceKm > last.distanceKm) {
      return DeliveryQuote.unavailable(distanceKm: distanceKm);
    }
    for (var i = 1; i < sorted.length; i++) {
      final lo = sorted[i - 1];
      final hi = sorted[i];
      if (distanceKm <= hi.distanceKm) {
        final charge =
            lo.charge +
            ((hi.charge - lo.charge) / (hi.distanceKm - lo.distanceKm)) *
                (distanceKm - lo.distanceKm);
        return DeliveryQuote.available(
          distanceKm: distanceKm,
          charge: roundMoney(charge),
        );
      }
    }
    return DeliveryQuote.unavailable(distanceKm: distanceKm);
  }
}
