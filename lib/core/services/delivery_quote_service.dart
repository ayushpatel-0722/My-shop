import '../domain/delivery_fee.dart';
import '../models/company.dart';
import '../models/customer.dart';
import 'road_distance_service.dart';

/// How a delivery quote turned out.
enum DeliveryQuoteStatus {
  /// A distance and a charge.
  ok,

  /// Further than the shop's biggest slab: not delivered.
  outOfRange,

  /// The shop's own location could not be found.
  noShopLocation,

  /// The customer's address could not be placed on the map.
  noCustomerLocation,

  /// No road route, or the routing service could not be reached.
  routeUnavailable,
}

class DeliveryQuoteResult {
  const DeliveryQuoteResult(this.status, {this.distanceKm, this.charge = 0});

  final DeliveryQuoteStatus status;

  /// Road distance, when one was found.
  final double? distanceKm;
  final double charge;

  bool get isOk => status == DeliveryQuoteStatus.ok;
}

/// Works out the delivery charge of one shop for one address: the road
/// distance between them, priced from the shop's own slabs.
///
/// Used by checkout (to show it) and nothing else computes it: the order
/// stores exactly the figure checkout showed.
class DeliveryQuoteService {
  DeliveryQuoteService({RoadDistanceService? routing})
    : _routing = routing ?? RoadDistanceService.instance;

  static DeliveryQuoteService instance = DeliveryQuoteService();

  final RoadDistanceService _routing;

  Future<DeliveryQuoteResult> quote({
    required Company company,
    required AddressEntry address,
  }) async {
    final shop = await shopPoint(company);
    if (shop == null) {
      return const DeliveryQuoteResult(DeliveryQuoteStatus.noShopLocation);
    }
    final customer = await customerPoint(address);
    if (customer == null) {
      return const DeliveryQuoteResult(DeliveryQuoteStatus.noCustomerLocation);
    }
    final km = await _routing.roadDistanceKm(shop, customer);
    if (km == null) {
      return const DeliveryQuoteResult(DeliveryQuoteStatus.routeUnavailable);
    }
    final quote = DeliveryFee.quote(company.deliverySlabs, km);
    if (!quote.available) {
      return DeliveryQuoteResult(
        DeliveryQuoteStatus.outOfRange,
        distanceKm: km,
      );
    }
    return DeliveryQuoteResult(
      DeliveryQuoteStatus.ok,
      distanceKm: km,
      charge: quote.charge,
    );
  }

  /// The shop's coordinates: saved on the shop, else read from its map link,
  /// else looked up from its address.
  Future<GeoPoint?> shopPoint(Company c) async {
    if (c.hasCoordinates) {
      final p = GeoPoint(c.latitude!, c.longitude!);
      if (p.isValid) return p;
    }
    final fromLink = MapLinks.parse(c.location);
    if (fromLink != null) return fromLink;
    return geocodeAddress(c.address);
  }

  /// The address's coordinates: saved with it (picked on the map or by GPS),
  /// else looked up from the address text, then the pincode.
  Future<GeoPoint?> customerPoint(AddressEntry a) async {
    final saved = GeoPoint(a.lat, a.lng);
    if (saved.isValid) return saved;
    String join(Iterable<String> parts) =>
        parts.map((p) => p.trim()).where((p) => p.isNotEmpty).join(', ');
    // House number and landmark are left out, they only confuse the search.
    final line = join([a.address, a.line2, a.city, a.state, a.pincode]);
    final found = await geocodeAddress(line);
    if (found != null) return found;
    final area = join([a.pincode, a.city, a.state]);
    return area.isEmpty ? null : _routing.geocode(area);
  }

  /// The place [address] points to. A detailed address (shop number, society,
  /// landmark) is often unknown to the map, so it is tried from the most
  /// exact to the coarsest (dropping the leading parts, then the area and
  /// pincode), and the first one found is used. The coarser the match, the
  /// less exact the distance, but a nearby point is far better than none.
  Future<GeoPoint?> geocodeAddress(String address) async {
    for (final q in addressSearchSteps(address)) {
      final p = await _routing.geocode(q);
      if (p != null) return p;
    }
    return null;
  }

  /// The searches to try for [address], most exact first, at most 5.
  static List<String> addressSearchSteps(String address) {
    final parts = address
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return const [];
    final steps = <String>[];
    void add(String q) {
      if (q.isNotEmpty && !steps.contains(q)) steps.add(q);
    }

    add(parts.join(', '));
    // Drop the leading (most specific) parts, keeping at least two.
    for (final drop in [2, 3, 4]) {
      if (parts.length - drop >= 2) add(parts.sublist(drop).join(', '));
    }
    // Last resort: the pincode with the city / state that follow it.
    final pin = RegExp(r'\b\d{6}\b').firstMatch(address)?.group(0);
    if (pin != null && parts.length >= 3) {
      add('$pin, ${parts.sublist(parts.length - 3).join(', ')}');
    }
    return steps.take(5).toList();
  }
}

/// Coordinates inside a Google / OpenStreetMap place link.
class MapLinks {
  const MapLinks._();

  static final List<RegExp> _patterns = [
    RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)'),
    RegExp(r'@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)'),
    RegExp(
      r'[?&](?:q|ll|query|destination)=(-?\d+(?:\.\d+)?)(?:,|%2C)(-?\d+(?:\.\d+)?)',
    ),
    RegExp(r'[?&#]mlat=(-?\d+(?:\.\d+)?)&mlon=(-?\d+(?:\.\d+)?)'),
  ];

  /// The place a link points to, or null (a shortened link has none in it).
  static GeoPoint? parse(String link) {
    final text = link.trim();
    if (text.isEmpty) return null;
    for (final p in _patterns) {
      final m = p.firstMatch(text);
      if (m != null) {
        final point = GeoPoint(
          double.parse(m.group(1)!),
          double.parse(m.group(2)!),
        );
        if (point.isValid) return point;
      }
    }
    return null;
  }
}
