/// One step of a shop's distance-based delivery pricing: a delivery up to
/// [distanceKm] (by road) costs [charge]. Stored with the shop
/// (`deliverySlabs` on the company document), set by the shop's admin.
class DeliverySlab {
  final double distanceKm;
  final double charge;

  const DeliverySlab({required this.distanceKm, required this.charge});

  /// What the admin screen starts a shop with. The user side never uses
  /// these: it only follows what the shop has saved.
  static const List<DeliverySlab> starterSet = [
    DeliverySlab(distanceKm: 10, charge: 30),
    DeliverySlab(distanceKm: 50, charge: 100),
    DeliverySlab(distanceKm: 100, charge: 190),
    DeliverySlab(distanceKm: 150, charge: 240),
    DeliverySlab(distanceKm: 200, charge: 480),
  ];

  factory DeliverySlab.fromMap(Map<String, dynamic> map) => DeliverySlab(
    distanceKm: _num(map['distanceKm'] ?? map['distance']),
    charge: _num(map['charge'] ?? map['price']),
  );

  Map<String, dynamic> toMap() => {'distanceKm': distanceKm, 'charge': charge};

  /// The slabs stored in [raw] (a list of maps), valid ones only, in
  /// ascending distance order.
  static List<DeliverySlab> listFrom(Object? raw) {
    if (raw is! List) return const [];
    final slabs = <DeliverySlab>[];
    for (final e in raw) {
      if (e is Map) {
        final s = DeliverySlab.fromMap(Map<String, dynamic>.from(e));
        if (s.distanceKm > 0 && s.charge >= 0) slabs.add(s);
      }
    }
    return sorted(slabs);
  }

  static List<DeliverySlab> sorted(Iterable<DeliverySlab> slabs) =>
      [...slabs]..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));

  /// Why [slabs] cannot be saved, or null when they can: a distance above
  /// zero, a charge of zero or more, and no distance twice.
  static DeliverySlabProblem? problemWith(List<DeliverySlab> slabs) {
    final seen = <double>{};
    for (final s in slabs) {
      if (!s.distanceKm.isFinite || s.distanceKm <= 0) {
        return DeliverySlabProblem.badDistance;
      }
      if (!s.charge.isFinite || s.charge < 0) {
        return DeliverySlabProblem.badCharge;
      }
      if (!seen.add(s.distanceKm)) return DeliverySlabProblem.duplicate;
    }
    return null;
  }

  static double _num(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim()) ?? 0;

  @override
  bool operator ==(Object other) =>
      other is DeliverySlab &&
      other.distanceKm == distanceKm &&
      other.charge == charge;

  @override
  int get hashCode => Object.hash(distanceKm, charge);
}

enum DeliverySlabProblem { badDistance, badCharge, duplicate }
