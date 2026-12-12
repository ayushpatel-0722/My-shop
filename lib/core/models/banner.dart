/// Banner models: platform-wide ads vs company offers.
enum BannerActionType { product, category, companyPage, externalUrl }

int? _parseBannerOrder(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw.toString().trim());
}

/// Orders banners by explicit admin-configured [displayOrder] ascending first,
/// falling back to legacy descending [priority] only when [displayOrder] is
/// absent.
int compareBannersByOrder({
  required int? aOrder,
  required int aPriority,
  required String aId,
  required int? bOrder,
  required int bPriority,
  required String bId,
}) {
  if (aOrder != null && bOrder != null) {
    final byOrder = aOrder.compareTo(bOrder);
    if (byOrder != 0) return byOrder;
  } else if (aOrder != null) {
    return -1;
  } else if (bOrder != null) {
    return 1;
  }
  final byPriority = bPriority.compareTo(aPriority);
  if (byPriority != 0) return byPriority;
  return aId.compareTo(bId);
}

/// Computes the next sequential [displayOrder] for appending a newly created
/// banner to the end of an existing list.
int nextBannerDisplayOrder(List<int?> existingOrders) {
  if (existingOrders.isEmpty) return 0;
  var maxOrder = existingOrders.length - 1;
  for (final order in existingOrders) {
    if (order != null && order > maxOrder) {
      maxOrder = order;
    }
  }
  return maxOrder + 1;
}

class AdBanner {
  final String id;
  final String image;
  final BannerActionType actionType;
  final String actionTarget;
  final DateTime? startDate;
  final DateTime? endDate;
  final int? displayOrder;
  final int priority;

  /// The shop that owns this banner. Empty: a platform-wide banner shown in
  /// every shop.
  final String shopId;

  /// The value stored in Firebase for [actionType] (what [AdBanner.fromMap]
  /// reads back).
  String get actionTypeWire => switch (actionType) {
    BannerActionType.category => 'category',
    BannerActionType.companyPage => 'company_page',
    BannerActionType.externalUrl => 'external_url',
    BannerActionType.product => 'product',
  };

  const AdBanner({
    required this.id,
    required this.image,
    this.actionType = BannerActionType.product,
    this.actionTarget = '',
    this.startDate,
    this.endDate,
    this.displayOrder,
    this.priority = 0,
    this.shopId = '',
  });

  AdBanner copyWith({
    String? id,
    String? image,
    BannerActionType? actionType,
    String? actionTarget,
    DateTime? startDate,
    DateTime? endDate,
    int? displayOrder,
    int? priority,
    String? shopId,
  }) => AdBanner(
    id: id ?? this.id,
    image: image ?? this.image,
    actionType: actionType ?? this.actionType,
    actionTarget: actionTarget ?? this.actionTarget,
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    displayOrder: displayOrder ?? this.displayOrder,
    priority: priority ?? this.priority,
    shopId: shopId ?? this.shopId,
  );

  static List<AdBanner> sortList(Iterable<AdBanner> items) => [...items]
    ..sort(
      (a, b) => compareBannersByOrder(
        aOrder: a.displayOrder,
        aPriority: a.priority,
        aId: a.id,
        bOrder: b.displayOrder,
        bPriority: b.priority,
        bId: b.id,
      ),
    );

  factory AdBanner.fromMap(String id, Map<String, dynamic> map) => AdBanner(
    id: id,
    image: map['image']?.toString() ?? '',
    actionType: _actionFrom(map['actionType']?.toString() ?? ''),
    actionTarget: map['actionTarget']?.toString() ?? '',
    startDate: map['startDate'] != null
        ? DateTime.tryParse(map['startDate'].toString())
        : null,
    endDate: map['endDate'] != null
        ? DateTime.tryParse(map['endDate'].toString())
        : null,
    displayOrder: _parseBannerOrder(map['displayOrder']),
    priority: (map['priority'] as num?)?.toInt() ?? 0,
    shopId: (map['shopId'] ?? '').toString(),
  );

  static BannerActionType _actionFrom(String s) => switch (s) {
    'category' => BannerActionType.category,
    'company_page' || 'companyPage' => BannerActionType.companyPage,
    'external_url' || 'externalUrl' => BannerActionType.externalUrl,
    _ => BannerActionType.product,
  };
}

class OfferBanner {
  final String id;
  final String companyId;
  final String image;
  final String? targetCatId;
  final String? targetProdId;
  final BannerActionType actionType;
  final DateTime? startDate;
  final DateTime? endDate;
  final int? displayOrder;
  final int priority;

  const OfferBanner({
    required this.id,
    required this.companyId,
    required this.image,
    this.targetCatId,
    this.targetProdId,
    this.actionType = BannerActionType.product,
    this.startDate,
    this.endDate,
    this.displayOrder,
    this.priority = 0,
  });

  OfferBanner copyWith({
    String? id,
    String? companyId,
    String? image,
    String? targetCatId,
    String? targetProdId,
    BannerActionType? actionType,
    DateTime? startDate,
    DateTime? endDate,
    int? displayOrder,
    int? priority,
  }) => OfferBanner(
    id: id ?? this.id,
    companyId: companyId ?? this.companyId,
    image: image ?? this.image,
    targetCatId: targetCatId ?? this.targetCatId,
    targetProdId: targetProdId ?? this.targetProdId,
    actionType: actionType ?? this.actionType,
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    displayOrder: displayOrder ?? this.displayOrder,
    priority: priority ?? this.priority,
  );

  static List<OfferBanner> sortList(Iterable<OfferBanner> items) =>
      [...items]..sort(
        (a, b) => compareBannersByOrder(
          aOrder: a.displayOrder,
          aPriority: a.priority,
          aId: a.id,
          bOrder: b.displayOrder,
          bPriority: b.priority,
          bId: b.id,
        ),
      );

  factory OfferBanner.fromMap(String id, Map<String, dynamic> map) =>
      OfferBanner(
        id: id,
        companyId: map['companyId']?.toString() ?? '',
        image: map['image']?.toString() ?? '',
        targetCatId: map['targetCatId']?.toString(),
        targetProdId: map['targetProdId']?.toString(),
        actionType: map['actionType'] == 'category'
            ? BannerActionType.category
            : map['actionType'] == 'external_url'
            ? BannerActionType.externalUrl
            : BannerActionType.product,
        startDate: map['startDate'] != null
            ? DateTime.tryParse(map['startDate'].toString())
            : null,
        endDate: map['endDate'] != null
            ? DateTime.tryParse(map['endDate'].toString())
            : null,
        displayOrder: _parseBannerOrder(map['displayOrder']),
        priority: (map['priority'] as num?)?.toInt() ?? 0,
      );
}
