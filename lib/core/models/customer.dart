import '../../app/l10n/l10n_service.dart';

/// Customer / shopper model (Firestore: /users, docId = Firebase Auth UID).
class Customer {
  final String id; // = Firebase Auth UID
  final String name;
  final String mobileNumber; // unique login identifier (OTP verified)
  final String email;
  final List<AddressEntry> addresses;
  final Map<String, int> cartData; // productId -> qty
  final List<String> savedVouchers;
  final List<String> fcmTokens;
  final String preferredLanguage; // en | gu | hi

  const Customer({
    required this.id,
    required this.name,
    required this.mobileNumber,
    this.email = '',
    this.addresses = const [],
    this.cartData = const {},
    this.savedVouchers = const [],
    this.fcmTokens = const [],
    this.preferredLanguage = 'en',
  });

  factory Customer.fromMap(String id, Map<String, dynamic> map) => Customer(
    id: id,
    name: map['name'] ?? '',
    mobileNumber: map['mobileNumber'] ?? '',
    email: map['email'] ?? '',
    addresses: (map['addresses'] as List? ?? const [])
        .map((e) => AddressEntry.fromMap(e))
        .toList(),
    cartData: (map['cartData'] as Map? ?? const {}).map(
      (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 1),
    ),
    savedVouchers: List<String>.from(map['savedVouchers'] ?? const []),
    fcmTokens: List<String>.from(map['fcmTokens'] ?? const []),
    preferredLanguage: map['preferredLanguage'] ?? 'en',
  );

  Map<String, dynamic> toMap() => {
    'name': name,
    'mobileNumber': mobileNumber,
    'email': email,
    'addresses': addresses.map((e) => e.toMap()).toList(),
    'cartData': cartData,
    'savedVouchers': savedVouchers,
    'fcmTokens': fcmTokens,
    'preferredLanguage': preferredLanguage,
  };
}

/// Raised when an account already holds [AddressEntry.maxAddresses] addresses
/// and another one is added.
class AddressLimitException implements Exception {
  const AddressLimitException();
  @override
  String toString() => 'AddressLimitException';
}

class AddressEntry {
  final String id;
  final String name;
  final String phone;
  final String houseNo;
  final String address;
  final String line2;
  final String landmark;
  final String city;
  final String state;
  final String pincode;
  final bool isDefault;
  final String label;
  final double lat;
  final double lng;

  const AddressEntry({
    this.id = '',
    this.name = '',
    this.phone = '',
    this.houseNo = '',
    this.address = '',
    this.line2 = '',
    this.landmark = '',
    this.city = '',
    this.state = '',
    this.pincode = '',
    this.isDefault = false,
    this.label = 'Home',
    this.lat = 0,
    this.lng = 0,
  });

  /// Maximum saved addresses per user (enforced in the app layer).
  static const int maxAddresses = 3;

  /// Backwards compatibility for line1
  String get line1 => formattedAddress;

  /// Returns full formatted string e.g. "Flat 102, Green Valley, Ahmedabad, Gujarat 380001"
  String get formattedAddress {
    final parts = [
      if (houseNo.trim().isNotEmpty) houseNo.trim(),
      if (address.trim().isNotEmpty) address.trim(),
      if (line2.trim().isNotEmpty) line2.trim(),
      if (landmark.trim().isNotEmpty) L10n.current.near(landmark.trim()),
      if (city.trim().isNotEmpty) city.trim(),
      if (state.trim().isNotEmpty) state.trim(),
      if (pincode.trim().isNotEmpty) pincode.trim(),
    ];
    return parts.isEmpty ? 'Ahmedabad, Gujarat' : parts.join(', ');
  }

  /// Returns short summary e.g. "ABC Residency, Satellite" or "Satellite, Ahmedabad"
  String get shortLocation {
    final h = houseNo.trim();
    final area = address.trim();
    final c = city.trim();
    final pin = pincode.trim();

    if (h.isNotEmpty &&
        area.isNotEmpty &&
        !h.toLowerCase().contains(area.toLowerCase())) {
      return '$h, $area';
    }
    if (area.isNotEmpty &&
        c.isNotEmpty &&
        !area.toLowerCase().contains(c.toLowerCase())) {
      return '$area, $c';
    }
    if (h.isNotEmpty && c.isNotEmpty) return '$h, $c';
    if (area.isNotEmpty) return area;
    if (c.isNotEmpty && pin.isNotEmpty) return '$c - $pin';
    if (c.isNotEmpty) return c;
    return formattedAddress;
  }

  /// Returns standard 3-tier delivery address formatting:
  /// Line 1: Society / Building Name, House / Street
  /// Line 2: Area / Sublocality, City
  /// Line 3: State - Pincode
  ///
  /// Example:
  /// ABC Residency,
  /// Satellite, Ahmedabad,
  /// Gujarat - 380015
  String get completeDeliveryAddress {
    final h = houseNo.trim();
    final addr = address.trim();
    final l2 = line2.trim();
    final c = city.trim();
    final st = state.trim();
    final pin = pincode.trim();

    final line1Components = <String>[];
    if (h.isNotEmpty) line1Components.add(h);
    if (l2.isNotEmpty && !line1Components.contains(l2)) line1Components.add(l2);

    final line2Components = <String>[];
    if (addr.isNotEmpty && !line1Components.contains(addr)) {
      line2Components.add(addr);
    }
    if (c.isNotEmpty &&
        !line2Components.contains(c) &&
        !line1Components.contains(c)) {
      line2Components.add(c);
    }

    String line3 = '';
    if (st.isNotEmpty && pin.isNotEmpty) {
      line3 = '$st - $pin';
    } else if (st.isNotEmpty) {
      line3 = st;
    } else if (pin.isNotEmpty) {
      line3 = pin;
    }

    final lines = <String>[
      if (line1Components.isNotEmpty)
        line2Components.isNotEmpty || line3.isNotEmpty
            ? '${line1Components.join(', ')},'
            : line1Components.join(', '),
      if (line2Components.isNotEmpty)
        line3.isNotEmpty
            ? '${line2Components.join(', ')},'
            : line2Components.join(', '),
      if (line3.isNotEmpty) line3,
    ];

    if (lines.isEmpty) return formattedAddress;
    return lines.join('\n');
  }

  AddressEntry copyWith({
    String? id,
    String? name,
    String? phone,
    String? houseNo,
    String? address,
    String? line2,
    String? landmark,
    String? city,
    String? state,
    String? pincode,
    bool? isDefault,
    String? label,
    double? lat,
    double? lng,
  }) => AddressEntry(
    id: id ?? this.id,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    houseNo: houseNo ?? this.houseNo,
    address: address ?? this.address,
    line2: line2 ?? this.line2,
    landmark: landmark ?? this.landmark,
    city: city ?? this.city,
    state: state ?? this.state,
    pincode: pincode ?? this.pincode,
    isDefault: isDefault ?? this.isDefault,
    label: label ?? this.label,
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
  );

  factory AddressEntry.fromMap(Map<String, dynamic> map) {
    final legacyLine1 = map['line1'] as String? ?? '';
    final rawAddress = map['address'] as String? ?? legacyLine1;
    return AddressEntry(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      houseNo: map['houseNo']?.toString() ?? map['line1']?.toString() ?? '',
      address: rawAddress,
      line2: map['line2']?.toString() ?? '',
      landmark: map['landmark']?.toString() ?? '',
      city: map['city']?.toString() ?? '',
      state: map['state']?.toString() ?? '',
      pincode: map['pincode']?.toString() ?? '',
      isDefault: map['isDefault'] == true,
      label: map['label']?.toString() ?? L10n.current.home,
      lat: (map['lat'] ?? 0).toDouble(),
      lng: (map['lng'] ?? 0).toDouble(),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'phone': phone,
    'houseNo': houseNo,
    'address': address,
    'city': city,
    'state': state,
    'line1': formattedAddress,
    'pincode': pincode,
    'isDefault': isDefault,
    'label': label,
    'lat': lat,
    'lng': lng,
  };
}
