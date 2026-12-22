import 'package:cloud_firestore/cloud_firestore.dart' as firestore;

import '../domain/product_limits.dart';
import '../models/admin.dart';
import '../models/app_user.dart';
import '../models/banner.dart';
import '../models/category.dart';
import '../models/company.dart';
import '../models/delivery_charge.dart';
import '../models/employee.dart';
import '../models/favorite.dart';
import '../models/home_explore_category.dart';
import '../models/home_trending_item.dart';
import '../models/notification.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/recommendation.dart';
import '../models/review.dart';
import '../models/voucher.dart';

class OrderPageResult {
  const OrderPageResult({
    required this.orders,
    required this.hasMore,
    this.nextCursor,
  });

  final List<Order> orders;
  final bool hasMore;
  final DateTime? nextCursor;
}

/// Central repository contract. Two implementations are provided:
///  - [FirebaseAppRepository]  (real Firestore/Auth/Storage — default)
///  - MockAppRepository        (in-memory, for UI-only demos)
abstract class AppRepository {
  // ------------------------------------------------------------------ Auth --
  /// Sends a one-time password to [mobileNumber] via Firebase Phone Auth.
  Future<void> sendOtp(String mobileNumber);

  /// Verifies [otp] and signs the user in. Returns the signed-in user, or
  /// null when the code is invalid.
  Future<AppUser?> verifyOtp(String mobileNumber, String otp);

  /// True when a customer with [mobileNumber] already exists.
  Future<bool> userExists(String mobileNumber);

  /// Two-step Admin login: company credential, then personal credential.
  Future<AppUser?> adminLogin({
    required String companyName,
    required String companyPassword,
    required String email,
    required String password,
  });

  /// Single-step Employee login.
  Future<AppUser?> employeeLogin({
    required String companyName,
    required String email,
    required String password,
  });

  Future<void> createUserAccount(
    String name,
    String mobileNumber, {
    String email = '',
    String authProvider = '',
    String googleId = '',
    List<AddressEntry> addresses = const [],
  });
  Future<void> updateUserMobile(String userId, String mobileNumber);

  /// The name, mobile number and email on the user's own account document
  /// (`users/{userId}`), read from the database. Null when it cannot be read
  /// or does not exist, so callers keep what they have.
  Future<UserProfileFields?> userProfile(String userId);

  /// Saves the profile fields the user edits (name, mobile) on their
  /// account. Only the fields given are written (a null one is left as it
  /// is); the email is never written, and addresses, FCM tokens and
  /// everything else on the account are left as they are.
  Future<void> updateUserProfile(
    String userId, {
    String? name,
    String? mobileNumber,
  });

  /// The addresses saved on the user's account right now (read from the
  /// database, not from anything remembered on the device). Null when they
  /// cannot be read, so callers keep what they have instead of showing none.
  Future<List<AddressEntry>?> userAddresses(String userId);
  Future<void> saveUserAddress(String userId, AddressEntry address);
  Future<void> deleteUserAddress(String userId, String addressId);
  Future<void> setDefaultAddress(String userId, String addressId);
  Future<Company> createCompany(Company company);

  /// Saves the editable shop details (see [Company.toEditableMap]) of
  /// [company]. Name, slug, password, status and ratings are never changed.
  Future<void> updateCompanyDetails(Company company);
  Future<Admin> createAdminAccount(Admin admin, {required String password});
  Future<Employee> createEmployeeAccount(
    Employee employee, {
    required String password,
  });
  Future<void> signOut();

  /// Resolves the currently signed-in Firebase Auth user to an [AppUser] by
  /// looking up their profile in /admins, /employees, or /users.
  /// Returns null when no user is signed in.
  Future<AppUser?> resolveCurrentUser();

  // ----------------------------------------------------------------- Reads --
  /// The shops. By default only those shoppers may see: published (`status`
  /// true) and with the plan not expired (`plan_expired`). The admin side and
  /// lookups of names (cart, orders) pass [includeHidden].
  Stream<List<Company>> companies({bool includeHidden = false});
  Future<Company?> company(String id);

  /// Categories. Like [companies], by default only those of shops shoppers
  /// may see; the admin side passes [includeHidden].
  Stream<List<Category>> categories({
    String companyId = '',
    bool includeHidden = false,
  });
  Future<Category?> category(String id, {String companyId = ''});

  /// Products, by default only the published ones of a visible shop (what
  /// shoppers see). The admin screens pass [includeUnpublished] to work with
  /// the whole catalogue.
  Stream<List<Product>> products({
    String companyId = '',
    String categoryId = '',
    String search = '',
    bool includeUnpublished = false,
  });

  /// How many products the shop has, all and published (for the plan's
  /// `max_products` limits).
  Future<ProductCounts> productCounts(String companyId);

  /// Number of distinct categories owned by [companyId].
  Future<int> categoryCount(String companyId);
  Future<Product?> product(String id);

  /// Home screen ads banners (`home_ads_banners`). With a [shopId] only that
  /// shop's banners; without one, every shop's (the marketplace home).
  Stream<List<AdBanner>> adBanners({String shopId = ''});
  Stream<List<OfferBanner>> offerBanners(String companyId);

  /// Vouchers of a shop (all shops for ''). By default only those of shops
  /// shoppers may see; the admin side passes [includeHidden].
  Stream<List<Voucher>> vouchers(
    String companyId, {
    bool includeHidden = false,
  });

  /// Case-insensitive lookup of a live voucher code inside [companyId].
  Future<Voucher?> voucherByCode(String companyId, String code);
  Future<DeliveryCharge?> deliveryCharge(String pincode, String companyId);
  Stream<List<DeliveryCharge>> deliveryCharges({String companyId = ''});
  Stream<List<Order>> orders({
    String userId = '',
    String companyId = '',
    DateTime? startDate,
    DateTime? endDate,
  });

  /// Server-side paginated and status-filtered order query for Admin screens.
  Future<OrderPageResult> ordersPage({
    required String companyId,
    DateTime? startDate,
    DateTime? endDate,
    List<String>? statuses,
    bool paymentPendingOnly = false,
    int limit = 20,
    DateTime? startAfterCreatedAt,
  });

  /// A single order, or null when it does not exist.
  Future<Order?> order(String orderId, {String companyId = ''});

  /// Live view of one order (used by tracking / packing screens) so they never
  /// subscribe to every order of every company.
  Stream<Order?> watchOrder(String orderId, {String companyId = ''});
  Stream<List<Review>> reviews(String companyId);
  Stream<List<AppNotification>> notifications(String recipientId);
  Stream<List<Employee>> employees(String companyId);
  Future<Employee?> employee(String id, {String companyId = ''});
  Stream<List<Admin>> admins(String companyId);

  /// Resolved recommendation products (pinned product, else linked, else
  /// best-sellers) for the feed.
  Future<List<Product>> recommendations({String companyId = ''});

  /// Raw recommendation documents, for the Admin manager.
  Stream<List<Recommendation>> recommendationRecords({String companyId = ''});

  // ------------------------------------------ Home Dynamic Configurations --
  /// Admin-configured Explore Categories entries for a shop's home screen.
  Stream<List<HomeExploreCategory>> homeExploreCategories({
    String shopId = '',
    bool activeOnly = false,
  });

  /// Admin-configured Trending Now entries for a shop's home screen.
  Stream<List<HomeTrendingItem>> homeTrendingNow({
    String shopId = '',
    bool activeOnly = false,
  });

  // ---------------------------------------------------------------- Writes --
  /// Persists an order and performs the bookkeeping that belongs to it:
  /// stock decrement and voucher redemption counters.
  ///
  /// Throws [ArgumentError] when the order has no company or no items.
  Future<Order> placeOrder(Order order);

  /// Persists one order PER shop in a single batch write (a multi-shop
  /// checkout is never half-saved) and returns the created orders.
  Future<List<Order>> placeOrders(List<Order> orders);

  /// Moves an order to [status]. Throws [ArgumentError] on an illegal
  /// transition (see `OrderStatusRules`).
  Future<void> updateOrderStatus(
    String orderId,
    String status, {
    String companyId = '',
    String? cancellationReason,
    DateTime? expectedDeliveryDate,
  });

  /// Cancels an order when its current status still allows it.
  /// If [userId] is specified (customer cancellation), checks that the order
  /// belongs to [userId] and its status is pending.
  Future<void> cancelOrder(
    String orderId, {
    String companyId = '',
    String? reason,
    String? userId,
  });

  Future<void> togglePaymentStatus(
    String orderId, {
    String companyId = '',
    String? status,
    String? verifiedBy,
    String? transactionRef,
    double? amountPaid,
  });

  Future<void> verifyPayment({
    required String orderId,
    required String companyId,
    required String paymentStatus,
    String? paymentMethod,
    String? verifiedBy,
    String? transactionRef,
    double? amountPaid,
    String? note,
  });
  Future<void> setEmployeePackingDone(
    String orderId,
    bool done, {
    String companyId = '',
  });
  Future<void> assignEmployee(
    String orderId,
    String employeeId, {
    String companyId = '',
  });

  /// Saves the shopper's review of a product from a completed order.
  ///
  /// There is one review per product per order ([Review.idFor]): submitting
  /// again edits it. The order document is never written, because shoppers
  /// may only change an order to cancel it.
  Future<void> submitReview(Review review);

  /// The reviews written for [orderId] (one per reviewed product).
  Future<List<Review>> orderReviews(
    String orderId, {
    required String companyId,
  });

  /// The visible reviews of one product.
  Future<List<Review>> productReviews(
    String productId, {
    required String companyId,
  });
  Future<void> markNotificationRead(String id);

  /// Creates **or** updates a voucher (matched by id, then by code).
  Future<void> saveVoucher(Voucher voucher);

  Future<void> deleteVoucher(String voucherId, {String companyId = ''});

  /// Creates or updates a product and keeps its category assignment in sync.
  /// Saves a product, enforcing the shop's plan limits: throws
  /// [ProductLimitException] when a new product would go over the total
  /// limit, and stores the product unpublished when publishing it would go
  /// over the published limit.
  Future<void> saveProduct(Product product);

  /// Deletes a product and removes it from every category that listed it.
  Future<void> deleteProduct(String productId, {String companyId = ''});

  /// Creates or updates a category, enforcing the shop's plan category limit
  /// on creation (throwing [CategoryLimitException]) and refusing to build a
  /// hierarchy cycle.
  Future<void> saveCategory(Category category);

  /// Persists the manual ordering of a sibling list in one batch write.
  ///
  /// [orderedSiblings] is the list in its new visual order; `sortOrder` is
  /// recomputed as 0, 1, 2, … and only documents whose value changed are
  /// written.
  Future<void> reorderCategories(List<Category> orderedSiblings);

  /// One-time backfill: gives every category without a meaningful
  /// `sortOrder` a stable value (per parent, by createdAt then name).
  Future<void> backfillCategorySortOrder({String companyId = ''});

  /// Deletes a category, re-parenting its children and its products.
  Future<void> deleteCategory(String categoryId, {String companyId = ''});
  Future<void> saveEmployee(Employee employee);
  Future<void> deleteEmployee(String companyId, String employeeId);
  Future<void> saveDeliveryCharge(DeliveryCharge charge);
  Future<void> deleteDeliveryCharge(String pincode, {String companyId = ''});
  Future<void> importDeliveryCharges(List<DeliveryCharge> charges);
  Future<void> setReviewVisibility(
    String reviewId,
    bool visible, {
    String companyId = '',
  });
  Future<void> saveRecommendation(Recommendation rec);
  Future<void> saveBanner(OfferBanner banner);
  Future<void> saveAdBanner(AdBanner banner);
  Future<void> reorderOfferBanners(
    String companyId,
    List<OfferBanner> orderedBanners,
  );
  Future<void> reorderAdBanners(List<AdBanner> orderedBanners);

  /// Legacy method retained for test-mock compatibility; production uses
  /// [verifyStorefrontPassword].
  Future<String?> storefrontLockHash();

  /// Verifies the storefront section unlock password server-side via the
  /// `verifyStorefrontPassword` Cloud Function without exposing password hashes.
  Future<({bool configured, bool valid})> verifyStorefrontPassword(
    String password,
  );
  Future<void> deleteBanner(String id, {String companyId = ''});

  // Home Screen Sections Management
  Future<void> saveHomeExploreCategory(HomeExploreCategory entry);
  Future<void> deleteHomeExploreCategory(String id);
  Future<void> reorderHomeExploreCategories(
    List<HomeExploreCategory> orderedEntries,
  );

  Future<void> saveHomeTrendingItem(HomeTrendingItem entry);
  Future<void> deleteHomeTrendingItem(String id);
  Future<void> reorderHomeTrendingItems(List<HomeTrendingItem> orderedEntries);

  /// Removes all `home_trending_now` entries for [productId] in [shopId].
  ///
  /// Only matches entries where `shopId == shopId`, `itemType == 'product'`,
  /// and `productId == productId`. Returns the count of deleted entries.
  Future<int> removeProductFromTrendingNow({
    required String shopId,
    required String productId,
  });

  /// Checks whether [productId] is present in `home_trending_now` for [shopId].
  Future<bool> isProductInTrendingNow({
    required String shopId,
    required String productId,
  });

  /// Registers an FCM push token against a customer.
  Future<void> registerFcmToken(String userId, String token);

  // ---- Favourites (liked products) ---------------------------------------

  /// Live favourites of [userId], oldest first.
  Stream<List<FavoriteEntry>> favorites(String userId);

  /// Likes [entry] for [userId] and returns the resulting list.
  ///
  /// Idempotent: an already-liked product leaves the list unchanged. When the
  /// list holds [maxFavoriteProducts] entries the oldest one is dropped if
  /// [replaceOldest] is true, otherwise [FavoriteLimitReached] is thrown.
  Future<List<FavoriteEntry>> addFavorite(
    String userId,
    FavoriteEntry entry, {
    bool replaceOldest = false,
  });

  /// Removes [productId] from [userId]'s favourites and returns the list.
  Future<List<FavoriteEntry>> removeFavorite(String userId, String productId);
}

/// Helper used when storing external media URLs instead of uploaded files.
class MediaUrlPayload {
  final String id;
  final String imageUrl;
  final String videoUrl;
  final String updatedAt;

  const MediaUrlPayload({
    required this.id,
    required this.imageUrl,
    required this.videoUrl,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'imageUrl': imageUrl,
    'videoUrl': videoUrl,
    'updatedAt': updatedAt,
  };
}

Future<void> saveMediaToFirestore(MediaUrlPayload media) async {
  await firestore.FirebaseFirestore.instance
      .collection('media_links')
      .doc(media.id)
      .set(media.toMap(), firestore.SetOptions(merge: true));
}
