import 'dart:convert';

import '../../app/l10n/l10n_service.dart';
import '../domain/plan_expiry.dart';
import '../domain/subscription_plans.dart';
import 'delivery_slab.dart';

/// Tenant / Company model (Firestore: /companies).
class Company {
  final String id;
  final String name;
  final String slug;
  final String companyPassword; // hashed in production
  /// Published (`active`) or closed. Stored as the boolean `status` (true =
  /// Active / published); older text values (`active`, `suspended`,
  /// `inactive`) are still read.
  final String status;
  final String details;
  final String address;
  final String phone; // contact number shown on pickup cards
  final String location; // maps link
  final String logoUrl;
  final String bannerUrl;
  final String profileImageUrl;
  final String category;
  final String currency; // INR | USD
  final List<String> deliveryTypes; // self_pickup | home_delivery
  final List<WeeklyHours> weeklyHours;
  final DateTime? openingDate;

  /// Profile badge shown next to the store name (managed by the platform).
  final bool isVerified;

  /// Minutes the store needs to pick & pack an order (ETA on order cards).
  final int handlingMinutes;

  /// Minutes a parcel takes once it leaves the store (ETA on order cards).
  final int deliveryMinutes;

  /// Minimum order amount required for delivery (or 0 if no minimum).
  final double minOrderAmount;

  /// Default minimum product quantity for newly created products in this shop.
  final int defaultMinimumQuantity;

  /// How many products the shop may publish: its plan's number, else the
  /// platform-set `max_products`; never changed by the shop. Null: no limit.
  final int? maxProducts;

  /// Explicit `max_categories` set by the platform on custom shops; never
  /// changed by the shop. Null: inherit from [plan] or matching plan.
  final int? maxCategories;

  /// The subscription plan (`plan` field, set by the platform). When set, its
  /// limits override stored numbers.
  final SubscriptionPlan? plan;

  /// The day the plan runs out (`plan_expired`, a calendar date, UTC
  /// midnight). Read-only: set by hand in the database, never written by the
  /// app. Null: no expiry set.
  final DateTime? planExpiresOn;

  /// Distance-based delivery pricing set by the shop's admin (ascending by
  /// distance). Empty: the shop has not set any, so delivery follows the
  /// older per-pincode charges.
  final List<DeliverySlab> deliverySlabs;

  /// Where the shop is (`latitude` / `longitude` on the company document),
  /// when known. Null: worked out from the map link or the address.
  final double? latitude;
  final double? longitude;

  const Company({
    required this.id,
    required this.name,
    required this.slug,
    this.companyPassword = '',
    this.status = 'active',
    this.details = '',
    this.address = '',
    this.phone = '',
    this.location = '',
    this.logoUrl = '',
    this.bannerUrl = '',
    this.profileImageUrl = '',
    this.category = '',
    this.currency = 'INR',
    this.deliveryTypes = const ['self_pickup', 'home_delivery'],
    this.weeklyHours = const [],
    this.openingDate,
    this.isVerified = false,
    this.handlingMinutes = 45,
    this.deliveryMinutes = 30,
    this.minOrderAmount = 0.0,
    this.defaultMinimumQuantity = 1,
    this.maxProducts,
    this.maxCategories,
    this.plan,
    this.planExpiresOn,
    this.deliverySlabs = const [],
    this.latitude,
    this.longitude,
  });

  factory Company.fromMap(String id, Map<String, dynamic> map) => Company(
    id: id,
    name: map['name'] ?? '',
    slug: map['slug'] ?? id,
    companyPassword: map['companyPassword'] ?? '',
    status: _statusOf(map['status']),
    details: map['details'] ?? '',
    address: map['address'] ?? '',
    phone: map['phone']?.toString() ?? '',
    location: map['location'] ?? '',
    logoUrl: map['logoUrl'] ?? map['logo'] ?? '',
    bannerUrl: map['bannerUrl'] ?? map['banner'] ?? '',
    profileImageUrl:
        map['profileImageUrl'] ?? map['profileImage'] ?? map['image'] ?? '',
    category: map['category'] ?? '',
    currency: map['currency'] ?? 'INR',
    deliveryTypes: List<String>.from(map['deliveryTypes'] ?? const []),
    weeklyHours: (map['weeklyHours'] as List? ?? const [])
        .map((e) => WeeklyHours.fromMap(e))
        .toList(),
    openingDate: map['openingDate'] != null
        ? DateTime.tryParse(map['openingDate'].toString())
        : null,
    isVerified: map['isVerified'] is bool
        ? map['isVerified'] as bool
        : map['verified'] == true,
    handlingMinutes: _asIntWithDefault(map['handlingMinutes'], 45),
    deliveryMinutes: _asIntWithDefault(map['deliveryMinutes'], 30),
    minOrderAmount:
        (map['minOrderAmount'] as num?)?.toDouble() ??
        (map['minOrder'] as num?)?.toDouble() ??
        (map['minOrderAmt'] as num?)?.toDouble() ??
        0.0,
    defaultMinimumQuantity: _asIntWithDefault(map['defaultMinimumQuantity'], 1),
    maxProducts:
        SubscriptionPlan.fromId(map['plan'])?.maxProducts ??
        _planLimit(map['max_products']),
    maxCategories:
        SubscriptionPlan.fromId(map['plan'])?.maxCategories ??
        _planLimit(map['max_categories']) ??
        SubscriptionPlan.matchingMaxProducts(
          SubscriptionPlan.fromId(map['plan'])?.maxProducts ??
              _planLimit(map['max_products']),
        )?.maxCategories,
    plan: SubscriptionPlan.fromId(map['plan']),
    planExpiresOn: PlanExpiry.parse(map['plan_expired']),
    deliverySlabs: DeliverySlab.listFrom(map['deliverySlabs']),
    latitude: _coord(map['latitude'] ?? map['lat']),
    longitude: _coord(map['longitude'] ?? map['lng'] ?? map['lon']),
  );

  /// A coordinate as stored (a number, or text from the console); null when
  /// missing, unreadable or zero (an unset field, not a place).
  static double? _coord(Object? raw) {
    final n = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}');
    return (n == null || !n.isFinite || n == 0) ? null : n;
  }

  /// True when both coordinates of the shop are known.
  bool get hasCoordinates => latitude != null && longitude != null;

  /// `status` as stored: a boolean (true = active), or older text. Missing
  /// means active, so shops saved before the switch existed stay visible.
  static String _statusOf(Object? raw) {
    if (raw is bool) return raw ? 'active' : 'inactive';
    final s = '${raw ?? ''}'.trim().toLowerCase();
    if (s.isEmpty || s == 'true') return 'active';
    if (s == 'false') return 'inactive';
    return s;
  }

  /// `max_products` as stored (a number, or text from the console); anything
  /// else, or zero / negative, means no limit is set.
  static int? _planLimit(Object? raw) {
    final n = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}'.trim());
    return n != null && n > 0 ? n : null;
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'slug': slug,
    'companyPassword': companyPassword,
    'status': isActive,
    'details': details,
    'address': address,
    'phone': phone,
    'location': location,
    'logoUrl': logoUrl,
    'bannerUrl': bannerUrl,
    'profileImageUrl': profileImageUrl,
    'category': category,
    'currency': currency,
    'deliveryTypes': deliveryTypes,
    'weeklyHours': weeklyHours.map((e) => e.toMap()).toList(),
    'openingDate': openingDate?.toIso8601String(),
    'isVerified': isVerified,
    'handlingMinutes': handlingMinutes,
    'deliveryMinutes': deliveryMinutes,
    'minOrderAmount': minOrderAmount,
    'defaultMinimumQuantity': defaultMinimumQuantity,
    'deliverySlabs': deliverySlabs.map((e) => e.toMap()).toList(),
  };

  /// The only fields a shop admin may change from "Shop settings".
  ///
  /// Identity (name, slug, password) is deliberately left out, so an edit can
  /// never overwrite it; `plan_expired` is never written by the app. (A shop has no rating or review count
  /// of its own: both are computed from the customers' product reviews.)
  Map<String, dynamic> toEditableMap() => {
    'status': isActive,
    'details': details,
    'address': address,
    'phone': phone,
    'location': location,
    'category': category,
    'logoUrl': logoUrl,
    'bannerUrl': bannerUrl,
    'profileImageUrl': profileImageUrl,
    'deliveryTypes': deliveryTypes,
    'weeklyHours': weeklyHours.map((e) => e.toMap()).toList(),
    'handlingMinutes': handlingMinutes,
    'deliveryMinutes': deliveryMinutes,
    'minOrderAmount': minOrderAmount,
    'defaultMinimumQuantity': defaultMinimumQuantity,
    'deliverySlabs': deliverySlabs.map((e) => e.toMap()).toList(),
  };

  /// This company with the editable fields (see [toEditableMap]) taken from
  /// [edited]; everything else stays as it is.
  Company withEditableFieldsFrom(Company edited) => copyWith(
    status: edited.status,
    details: edited.details,
    address: edited.address,
    phone: edited.phone,
    location: edited.location,
    category: edited.category,
    logoUrl: edited.logoUrl,
    bannerUrl: edited.bannerUrl,
    profileImageUrl: edited.profileImageUrl,
    deliveryTypes: edited.deliveryTypes,
    weeklyHours: edited.weeklyHours,
    handlingMinutes: edited.handlingMinutes,
    deliveryMinutes: edited.deliveryMinutes,
    minOrderAmount: edited.minOrderAmount,
    defaultMinimumQuantity: edited.defaultMinimumQuantity,
    deliverySlabs: edited.deliverySlabs,
  );

  Company copyWith({
    String? id,
    String? name,
    String? slug,
    String? companyPassword,
    String? status,
    String? details,
    String? address,
    String? phone,
    String? location,
    String? logoUrl,
    String? bannerUrl,
    String? profileImageUrl,
    String? category,
    String? currency,
    List<String>? deliveryTypes,
    List<WeeklyHours>? weeklyHours,
    DateTime? openingDate,
    bool? isVerified,
    int? handlingMinutes,
    int? deliveryMinutes,
    double? minOrderAmount,
    int? defaultMinimumQuantity,
    int? maxProducts,
    int? maxCategories,
    SubscriptionPlan? plan,
    DateTime? planExpiresOn,
    List<DeliverySlab>? deliverySlabs,
    double? latitude,
    double? longitude,
  }) => Company(
    id: id ?? this.id,
    name: name ?? this.name,
    slug: slug ?? this.slug,
    companyPassword: companyPassword ?? this.companyPassword,
    status: status ?? this.status,
    details: details ?? this.details,
    address: address ?? this.address,
    phone: phone ?? this.phone,
    location: location ?? this.location,
    logoUrl: logoUrl ?? this.logoUrl,
    bannerUrl: bannerUrl ?? this.bannerUrl,
    profileImageUrl: profileImageUrl ?? this.profileImageUrl,
    category: category ?? this.category,
    currency: currency ?? this.currency,
    deliveryTypes: deliveryTypes ?? this.deliveryTypes,
    weeklyHours: weeklyHours ?? this.weeklyHours,
    openingDate: openingDate ?? this.openingDate,
    isVerified: isVerified ?? this.isVerified,
    handlingMinutes: handlingMinutes ?? this.handlingMinutes,
    deliveryMinutes: deliveryMinutes ?? this.deliveryMinutes,
    minOrderAmount: minOrderAmount ?? this.minOrderAmount,
    defaultMinimumQuantity:
        defaultMinimumQuantity ?? this.defaultMinimumQuantity,
    maxProducts: maxProducts ?? this.maxProducts,
    maxCategories: maxCategories ?? this.maxCategories,
    plan: plan ?? this.plan,
    planExpiresOn: planExpiresOn ?? this.planExpiresOn,
    deliverySlabs: deliverySlabs ?? this.deliverySlabs,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
  );

  /// Priority image for company card and storefront displays.
  String get displayImage => profileImageUrl.isNotEmpty
      ? profileImageUrl
      : (bannerUrl.isNotEmpty ? bannerUrl : logoUrl);

  /// Priority banner for storefront header.
  String get bannerImage => bannerUrl.isNotEmpty
      ? bannerUrl
      : (profileImageUrl.isNotEmpty ? profileImageUrl : logoUrl);

  /// Effective subscription plan resolved from [plan] or matching [maxProducts].
  SubscriptionPlan? get effectivePlan =>
      plan ?? SubscriptionPlan.matchingMaxProducts(maxProducts);

  /// Effective published product limit: plan's limit takes precedence.
  int? get effectiveMaxProducts => plan?.maxProducts ?? maxProducts;

  /// Effective category limit: plan's limit, then explicit override, then matching plan.
  int? get effectiveMaxCategories =>
      plan?.maxCategories ??
      maxCategories ??
      SubscriptionPlan.matchingMaxProducts(effectiveMaxProducts)?.maxCategories;

  bool get allowsHomeDelivery => deliveryTypes.contains('home_delivery');
  bool get allowsSelfPickup => deliveryTypes.contains('self_pickup');
  bool get isSelfPickupOnly => allowsSelfPickup && !allowsHomeDelivery;

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static int _asIntWithDefault(Object? value, int fallback) {
    final parsed = _asInt(value);
    return parsed <= 0 ? fallback : parsed;
  }

  /// The shop's Active / Close switch (`status`): true = published.
  bool get isActive => status == 'active';

  /// True when the plan's `plan_expired` date is before today (India time).
  bool isPlanExpired([DateTime? now]) =>
      PlanExpiry.isExpired(planExpiresOn, now);

  /// Whether shoppers may see this shop and its products: published and the
  /// plan not expired. The admin side is not affected by this.
  bool isVisibleToShoppers([DateTime? now]) => isActive && !isPlanExpired(now);

  String get currencySymbol => currency == 'USD' ? '\$' : '₹';

  /// Returns true when currently within weekly opening hours.
  bool isOpenNow([DateTime? now]) {
    final t = now ?? DateTime.now();
    final weekday = t.weekday; // 1 = Mon .. 7 = Sun
    if (weeklyHours.isEmpty) return true;
    if (weekday > weeklyHours.length) return true;
    final today = weeklyHours[weekday - 1];
    if (today.isClosed) return false;
    final minutes = t.hour * 60 + t.minute;
    final open = _toMinutes(today.openTime);
    final close = _toMinutes(today.closeTime);
    if (close == 0) return true; // open all day
    return minutes >= open && minutes < close;
  }

  static int _toMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  static List<WeeklyHours> defaultWeek() => WeeklyHours.defaultWeek();
}

class WeeklyHours {
  final String day; // Mon .. Sun
  final String openTime; // "09:00"
  final String closeTime; // "21:00"
  final bool isClosed;

  const WeeklyHours({
    required this.day,
    required this.openTime,
    required this.closeTime,
    this.isClosed = false,
  });

  factory WeeklyHours.fromMap(Map<String, dynamic> map) => WeeklyHours(
    day: map['day'] ?? '',
    openTime: map['openTime'] ?? '09:00',
    closeTime: map['closeTime'] ?? '21:00',
    isClosed: map['isClosed'] ?? false,
  );

  Map<String, dynamic> toMap() => {
    'day': day,
    'openTime': openTime,
    'closeTime': closeTime,
    'isClosed': isClosed,
  };

  static List<WeeklyHours> defaultWeek() => [
    WeeklyHours(day: L10n.current.mon, openTime: '09:00', closeTime: '21:00'),
    WeeklyHours(day: L10n.current.tue, openTime: '09:00', closeTime: '21:00'),
    WeeklyHours(day: L10n.current.wed, openTime: '09:00', closeTime: '21:00'),
    WeeklyHours(day: L10n.current.thu, openTime: '09:00', closeTime: '21:00'),
    WeeklyHours(day: L10n.current.fri, openTime: '09:00', closeTime: '22:00'),
    WeeklyHours(day: L10n.current.sat, openTime: '10:00', closeTime: '22:00'),
    WeeklyHours(
      day: L10n.current.sun,
      openTime: '00:00',
      closeTime: '00:00',
      isClosed: true,
    ),
  ];
}

/// JSON helper used by the mock repository.
T jsonDecodeMap<T>(String json) => jsonDecode(json) as T;
