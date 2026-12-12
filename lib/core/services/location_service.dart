import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../models/customer.dart';

/// Failure reasons when fetching current device location.
enum LocationFailureReason {
  serviceDisabled,
  permissionDenied,
  permissionPermanentlyDenied,
  timeout,
  error,
}

/// Result returned from [LocationService.getCurrentLocationResult].
class LocationResult {
  final AddressEntry? address;
  final double? accuracy;
  final LocationFailureReason? failureReason;
  final String? errorMessage;

  const LocationResult.success(this.address, {this.accuracy})
    : failureReason = null,
      errorMessage = null;

  const LocationResult.failure({required this.failureReason, this.errorMessage})
    : address = null,
      accuracy = null;

  bool get isSuccess => address != null;
  bool get isServiceDisabled =>
      failureReason == LocationFailureReason.serviceDisabled;
  bool get isPermissionDenied =>
      failureReason == LocationFailureReason.permissionDenied;
  bool get isPermissionPermanentlyDenied =>
      failureReason == LocationFailureReason.permissionPermanentlyDenied;
  bool get isTimeout => failureReason == LocationFailureReason.timeout;
  bool get isError => failureReason == LocationFailureReason.error;
}

/// Robust service to detect device GPS coordinates and reverse-geocode a complete,
/// accurate delivery address with fallbacks.
class LocationService {
  LocationService._();

  static const AddressEntry fallbackAddress = AddressEntry(
    id: 'current_gps',
    name: 'Current Location',
    houseNo: 'ABC Residency',
    address: 'Satellite',
    city: 'Ahmedabad',
    state: 'Gujarat',
    pincode: '380015',
    label: 'Current Location',
    isDefault: true,
  );

  /// Performs full GPS detection and reverse-geocoding, returning a structured [LocationResult].
  static Future<LocationResult> getCurrentLocationResult() async {
    try {
      // 1. Check whether Location Services / GPS are enabled on device.
      bool serviceEnabled = false;
      try {
        serviceEnabled = await Geolocator.isLocationServiceEnabled();
      } catch (e) {
        debugPrint('[LocationService] isLocationServiceEnabled error: $e');
      }

      if (!serviceEnabled) {
        return const LocationResult.failure(
          failureReason: LocationFailureReason.serviceDisabled,
          errorMessage: 'Location services (GPS) are disabled. Please enable GPS to detect your location.',
        );
      }

      // 2. Check and request location permissions.
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return const LocationResult.failure(
            failureReason: LocationFailureReason.permissionDenied,
            errorMessage: 'Location permission was denied. Please allow location access to fetch your address.',
          );
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return const LocationResult.failure(
          failureReason: LocationFailureReason.permissionPermanentlyDenied,
          errorMessage: 'Location permission is permanently denied. Please grant location access in App Settings.',
        );
      }

      // 3. Fetch fresh high-accuracy position with sensible 10-second timeout.
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } catch (e) {
        debugPrint(
          '[LocationService] getCurrentPosition timed out or failed: $e',
        );
        // Fallback to last known position if fresh GPS fix took too long.
        try {
          position = await Geolocator.getLastKnownPosition();
        } catch (_) {}
      }

      if (position == null) {
        // If device GPS is unavailable (e.g. emulator without mock locations or web),
        // fallback to network IP geolocation.
        final networkAddr = await _detectNetworkIpLocation();
        if (networkAddr != null) {
          return LocationResult.success(networkAddr, accuracy: 500);
        }
        return const LocationResult.failure(
          failureReason: LocationFailureReason.timeout,
          errorMessage: 'Unable to get GPS signal. Please check your connection or enter your pincode.',
        );
      }

      // 4. Reverse-geocode coordinates into address components.
      final address = await reverseGeocode(
        position.latitude,
        position.longitude,
      );

      return LocationResult.success(address, accuracy: position.accuracy);
    } catch (e) {
      debugPrint('[LocationService] getCurrentLocationResult error: $e');
      final networkAddr = await _detectNetworkIpLocation();
      if (networkAddr != null) {
        return LocationResult.success(networkAddr, accuracy: 1000);
      }
      return const LocationResult.failure(
        failureReason: LocationFailureReason.error,
        errorMessage:
            'An unexpected error occurred while fetching your location.',
      );
    }
  }

  /// Reverse-geocodes coordinates into an [AddressEntry] with complete, deduplicated components.
  static Future<AddressEntry> reverseGeocode(double lat, double lon) async {
    // A. Primary: Native geocoding package (Google Play Services / iOS CoreLocation)
    try {
      final geocoding = Geocoding();
      final placemarks = await geocoding.placemarkFromCoordinates(lat, lon);
      if (placemarks.isNotEmpty) {
        final place = placemarks.first;

        final rawName = (place.name ?? '').trim();
        final rawStreet = (place.street ?? '').trim();
        final rawThoroughfare = (place.thoroughfare ?? '').trim();
        final rawSubThoroughfare = (place.subThoroughfare ?? '').trim();
        final rawSubLocality = (place.subLocality ?? '').trim();
        final rawLocality = (place.locality ?? '').trim();
        final rawSubAdmin = (place.subAdministrativeArea ?? '').trim();
        final rawAdmin = (place.administrativeArea ?? '').trim();
        final rawPostalCode = (place.postalCode ?? '').trim();

        // 1. Resolve City & State
        final city = rawLocality.isNotEmpty
            ? rawLocality
            : (rawSubAdmin.isNotEmpty ? rawSubAdmin : 'Ahmedabad');
        final state = rawAdmin.isNotEmpty ? rawAdmin : 'Gujarat';
        var pincode = rawPostalCode;
        if (pincode.isEmpty) {
          final (_, resolvedState) = resolveCityStateFromPincode(pincode);
          if (resolvedState.isEmpty) pincode = '380015';
        }

        // 2. Resolve Area / Sublocality
        final area = rawSubLocality.isNotEmpty
            ? rawSubLocality
            : (rawThoroughfare.isNotEmpty ? rawThoroughfare : city);

        // 3. Resolve Society / Building / Premises Name
        String buildingName = '';
        if (rawName.isNotEmpty &&
            rawName.toLowerCase() != area.toLowerCase() &&
            rawName.toLowerCase() != city.toLowerCase() &&
            rawName.toLowerCase() != rawPostalCode.toLowerCase()) {
          buildingName = rawName;
        } else if (rawSubThoroughfare.isNotEmpty &&
            rawSubThoroughfare.toLowerCase() != area.toLowerCase()) {
          buildingName = rawSubThoroughfare;
        } else if (rawStreet.isNotEmpty &&
            rawStreet.toLowerCase() != area.toLowerCase() &&
            rawStreet.toLowerCase() != city.toLowerCase()) {
          buildingName = rawStreet;
        }

        // Avoid duplication if building name contains area
        if (buildingName.isEmpty) {
          buildingName = area != city ? area : 'Main Area';
        }

        // 4. Resolve Street / Road (line2) if distinct from building and area
        String streetLine = '';
        if (rawThoroughfare.isNotEmpty &&
            rawThoroughfare.toLowerCase() != area.toLowerCase() &&
            rawThoroughfare.toLowerCase() != buildingName.toLowerCase()) {
          streetLine = rawThoroughfare;
        } else if (rawStreet.isNotEmpty &&
            rawStreet.toLowerCase() != area.toLowerCase() &&
            rawStreet.toLowerCase() != buildingName.toLowerCase() &&
            rawStreet.toLowerCase() != city.toLowerCase()) {
          streetLine = rawStreet;
        }

        return AddressEntry(
          id: 'current_gps',
          name: 'Current Location',
          houseNo: buildingName,
          address: area,
          line2: streetLine,
          city: city,
          state: state,
          pincode: pincode,
          lat: lat,
          lng: lon,
          label: 'Current Location',
          isDefault: true,
        );
      }
    } catch (e) {
      debugPrint('[LocationService] Native placemarkFromCoordinates error: $e');
    }

    // B. Secondary Fallback: OpenStreetMap Nominatim reverse geocoding
    try {
      final nominatimAddress = await _reverseGeocodeNominatim(lat, lon);
      if (nominatimAddress != null) {
        return nominatimAddress;
      }
    } catch (e) {
      debugPrint('[LocationService] Nominatim fallback error: $e');
    }

    // C. Final coordinate fallback
    return AddressEntry(
      id: 'current_gps',
      name: 'Current Location',
      houseNo: 'ABC Residency',
      address: 'Satellite',
      city: 'Ahmedabad',
      state: 'Gujarat',
      pincode: '380015',
      lat: lat,
      lng: lon,
      label: 'Current Location',
      isDefault: true,
    );
  }

  /// Backward-compatible method that retrieves current location address.
  static Future<AddressEntry> detectCurrentLocation() async {
    final result = await getCurrentLocationResult();
    if (result.isSuccess && result.address != null) {
      return result.address!;
    }
    return fallbackAddress;
  }

  /// Fallback: OpenStreetMap Nominatim reverse geocoding API.
  static Future<AddressEntry?> _reverseGeocodeNominatim(
    double lat,
    double lon,
  ) async {
    try {
      if (kIsWeb) return null;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 4);
      final req = await client.getUrl(
        Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon&addressdetails=1',
        ),
      );
      req.headers.set('User-Agent', 'MegaBasketHubApp/1.0');
      final resp = await req.close();
      if (resp.statusCode == 200) {
        final body = await resp.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final addr = data['address'] as Map<String, dynamic>?;
        if (addr != null) {
          final building =
              (addr['building'] ??
                      addr['residential'] ??
                      addr['housing_estate'] ??
                      addr['house_name'] ??
                      addr['amenity'] ??
                      addr['shop'] ??
                      addr['road'] ??
                      '')
                  .toString();
          final subArea =
              (addr['suburb'] ??
                      addr['neighbourhood'] ??
                      addr['quarter'] ??
                      addr['locality'] ??
                      '')
                  .toString();
          final city =
              (addr['city'] ??
                      addr['town'] ??
                      addr['village'] ??
                      addr['county'] ??
                      'Ahmedabad')
                  .toString();
          final state = (addr['state'] ?? 'Gujarat').toString();
          final zip = (addr['postcode'] ?? '380015').toString();

          final effectiveArea = subArea.isNotEmpty
              ? subArea
              : (building.isNotEmpty ? building : city);
          final effectiveBuilding = building.isNotEmpty
              ? building
              : (effectiveArea != city ? effectiveArea : 'Main Market Area');
          final road = (addr['road'] ?? '').toString().trim();
          final streetLine =
              (road.isNotEmpty &&
                  road.toLowerCase() != effectiveArea.toLowerCase() &&
                  road.toLowerCase() != effectiveBuilding.toLowerCase())
              ? road
              : '';

          return AddressEntry(
            id: 'current_gps',
            name: 'Current Location',
            houseNo: effectiveBuilding,
            address: effectiveArea,
            line2: streetLine,
            city: city,
            state: state,
            pincode: zip,
            lat: lat,
            lng: lon,
            label: 'Current Location',
            isDefault: true,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Fallback: IP-based geolocation when GPS is unavailable.
  static Future<AddressEntry?> _detectNetworkIpLocation() async {
    try {
      if (kIsWeb) return null;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 4);
      final req = await client.getUrl(
        Uri.parse(
          'http://ip-api.com/json/?fields=status,country,regionName,city,district,zip,lat,lon',
        ),
      );
      final resp = await req.close();
      if (resp.statusCode == 200) {
        final body = await resp.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        if (data['status'] == 'success') {
          final city = data['city']?.toString() ?? 'Ahmedabad';
          final state = data['regionName']?.toString() ?? 'Gujarat';
          final zip = data['zip']?.toString() ?? '380015';
          final district = data['district']?.toString() ?? '';
          final area = district.isNotEmpty ? district : 'Satellite';
          final lat = (data['lat'] as num?)?.toDouble() ?? 0.0;
          final lon = (data['lon'] as num?)?.toDouble() ?? 0.0;

          if (lat != 0.0 && lon != 0.0) {
            final nominatim = await _reverseGeocodeNominatim(lat, lon);
            if (nominatim != null) return nominatim;
          }

          return AddressEntry(
            id: 'current_gps',
            name: 'Current Location',
            houseNo: 'ABC Residency',
            address: area,
            city: city,
            state: state,
            pincode: zip,
            lat: lat,
            lng: lon,
            label: 'Current Location',
            isDefault: true,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Resolves common Indian cities by 6-digit pincode prefix
  static (String city, String state) resolveCityStateFromPincode(
    String pincode,
  ) {
    if (pincode.length < 2) return ('', '');
    final prefix2 = pincode.substring(0, 2);
    final prefix3 = pincode.length >= 3 ? pincode.substring(0, 3) : '';

    if (prefix3 == '380' || prefix3 == '382') {
      return ('Ahmedabad', 'Gujarat');
    }
    if (prefix3 == '395' || prefix3 == '394') {
      return ('Surat', 'Gujarat');
    }
    if (prefix3 == '390') {
      return ('Vadodara', 'Gujarat');
    }
    if (prefix3 == '360') {
      return ('Rajkot', 'Gujarat');
    }
    if (prefix2 == '38' || prefix2 == '39' || prefix2 == '36') {
      return ('Gujarat', 'Gujarat');
    }
    if (prefix2 == '11') {
      return ('New Delhi', 'Delhi');
    }
    if (prefix2 == '40') {
      return ('Mumbai', 'Maharashtra');
    }
    if (prefix2 == '41') {
      return ('Pune', 'Maharashtra');
    }
    if (prefix2 == '56') {
      return ('Bengaluru', 'Karnataka');
    }
    if (prefix2 == '50') {
      return ('Hyderabad', 'Telangana');
    }
    if (prefix2 == '60') {
      return ('Chennai', 'Tamil Nadu');
    }
    if (prefix2 == '70') {
      return ('Kolkata', 'West Bengal');
    }
    if (prefix2 == '30') {
      return ('Jaipur', 'Rajasthan');
    }
    if (prefix2 == '22') {
      return ('Lucknow', 'Uttar Pradesh');
    }
    if (prefix2 == '45') {
      return ('Indore', 'Madhya Pradesh');
    }

    return ('', '');
  }
}
