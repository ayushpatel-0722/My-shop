import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:http/http.dart' as http;

/// A place on the map.
class GeoPoint {
  const GeoPoint(this.lat, this.lng);
  final double lat;
  final double lng;

  bool get isValid =>
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180 &&
      !(lat == 0 && lng == 0);

  /// A key that is the same for the same spot (about a metre apart is the
  /// same spot).
  String get key => '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';

  @override
  bool operator ==(Object other) =>
      other is GeoPoint && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);
}

/// Reads a JSON answer from [uri]; null when it could not be had.
typedef JsonFetcher = Future<Object?> Function(Uri uri);

/// Distances by road, and places by address, from the free OpenStreetMap
/// services (OSRM for routes, Nominatim for addresses). They answer browsers
/// too, so this works on Android, iOS and web alike.
///
/// What was asked once is remembered, so the same route or address is never
/// requested twice; a failed request is not remembered (it is tried again
/// next time).
class RoadDistanceService {
  RoadDistanceService({JsonFetcher? fetcher}) : _fetch = fetcher ?? _httpGet;

  static RoadDistanceService instance = RoadDistanceService();

  /// Public routing server. Swap for your own for heavy traffic.
  static String routingBase = 'https://router.project-osrm.org';
  static String geocodingBase = 'https://nominatim.openstreetmap.org';

  final JsonFetcher _fetch;
  final Map<String, Future<double?>> _routes = {};
  final Map<String, Future<GeoPoint?>> _places = {};

  /// How many requests actually went out (for tests).
  @visibleForTesting
  int requests = 0;

  /// The driving distance from [from] to [to] in kilometres, or null when
  /// there is no route or the service cannot be reached.
  Future<double?> roadDistanceKm(GeoPoint from, GeoPoint to) {
    if (!from.isValid || !to.isValid) return Future.value(null);
    final key = '${from.key}>${to.key}';
    final cached = _routes[key];
    if (cached != null) return cached;
    final future = _route(from, to);
    _routes[key] = future;
    future.then((v) {
      if (v == null) _routes.remove(key);
    });
    return future;
  }

  Future<double?> _route(GeoPoint from, GeoPoint to) async {
    requests++;
    final uri = Uri.parse(
      '$routingBase/route/v1/driving/'
      '${from.lng},${from.lat};${to.lng},${to.lat}'
      '?overview=false&alternatives=false',
    );
    final json = await _safe(uri);
    if (json is! Map || json['code'] != 'Ok') return null;
    final routes = json['routes'];
    if (routes is! List || routes.isEmpty) return null;
    final meters = (routes.first as Map)['distance'];
    if (meters is! num || !meters.isFinite || meters < 0) return null;
    return meters / 1000;
  }

  /// The place [query] (an address, a pincode) points to, or null.
  Future<GeoPoint?> geocode(String query) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(null);
    final key = q.toLowerCase();
    final cached = _places[key];
    if (cached != null) return cached;
    final future = _search(q);
    _places[key] = future;
    future.then((v) {
      if (v == null) _places.remove(key);
    });
    return future;
  }

  Future<GeoPoint?> _search(String q) async {
    requests++;
    final uri = Uri.parse(
      '$geocodingBase/search?format=json&limit=1&countrycodes=in'
      '&q=${Uri.encodeQueryComponent(q)}',
    );
    final json = await _safe(uri);
    if (json is! List || json.isEmpty) return null;
    final first = json.first;
    if (first is! Map) return null;
    final lat = double.tryParse('${first['lat']}');
    final lon = double.tryParse('${first['lon']}');
    if (lat == null || lon == null) return null;
    final p = GeoPoint(lat, lon);
    return p.isValid ? p : null;
  }

  Future<Object?> _safe(Uri uri) async {
    try {
      return await _fetch(uri).timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  static Future<Object?> _httpGet(Uri uri) async {
    // Browsers set their own User-Agent (and refuse a custom one).
    final response = await http.get(
      uri,
      headers: kIsWeb ? null : const {'User-Agent': 'MegaBasketHubApp/1.0'},
    );
    if (response.statusCode != 200) return null;
    return jsonDecode(response.body);
  }
}
