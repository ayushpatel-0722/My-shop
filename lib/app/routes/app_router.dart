import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:go_router/go_router.dart';

import '../../core/models/app_user.dart';
import '../../core/models/cart_item.dart';
import '../../core/models/category.dart';
import '../../core/models/delivery_charge.dart';
import '../../core/models/employee.dart';
import '../../core/models/product.dart';
import '../../core/services/app_mode_service.dart';
import '../../core/services/auth_session.dart';
import '../../core/utils/app_route_logger.dart';
import '../../features/account/account_screen.dart';
import '../../features/account/edit_profile_screen.dart';
import '../../features/account/liked_products_screen.dart';
import '../../features/account/vouchers_screen.dart';
import '../../features/admin/admins/admin_admins_screen.dart';
import '../../features/admin/banners/admin_ads_banners_screen.dart';
import '../../features/admin/banners/admin_banners_screen.dart';
import '../../features/admin/categories/admin_add_category_screen.dart';
import '../../features/admin/categories/admin_categories_screen.dart';
import '../../features/admin/dashboard/admin_dashboard_screen.dart';
import '../../features/admin/delivery_charges/admin_add_delivery_charge_screen.dart';
import '../../features/admin/delivery_charges/admin_delivery_charges_screen.dart';
import '../../features/admin/employees/admin_add_employee_screen.dart';
import '../../features/admin/employees/admin_employees_screen.dart';
import '../../features/admin/home_config/admin_explore_categories_screen.dart';
import '../../features/admin/home_config/admin_trending_now_screen.dart';
import '../../features/admin/orders/admin_order_details_screen.dart';
import '../../features/admin/orders/admin_orders_screen.dart';
import '../../features/admin/orders/order_pipeline_screens.dart';
import '../../features/admin/products/admin_add_product_screen.dart';
import '../../features/admin/products/admin_products_screen.dart';
import '../../features/admin/qr/admin_qr_screen.dart';
import '../../features/admin/recommendations/admin_recommendations_screen.dart';
import '../../features/admin/reports/admin_reports_screen.dart';
import '../../features/admin/reviews/admin_reviews_screen.dart';
import '../../features/admin/shop/admin_shop_settings_screen.dart';
import '../../features/admin/subscription/admin_subscription_management_screen.dart';
import '../../features/admin/subscription/admin_subscription_screen.dart';
import '../../features/admin/vouchers/admin_vouchers_screen.dart';
import '../../features/auth/admin_login/admin_login_screen.dart';
import '../../features/auth/employee_login/employee_login_screen.dart';
import '../../features/auth/signup/admin_signup_screen.dart';
import '../../features/auth/signup/user_signup_screen.dart';
import '../../features/auth/user_login/user_login_screen.dart';
import '../../features/checkout/cart/cart_screen.dart';
import '../../features/checkout/payment/checkout_screen.dart';
import '../../features/checkout/tracking/order_tracking_screen.dart';
import '../../features/checkout/tracking/orders_screen.dart';
import '../../features/company_onboarding/company_onboarding_screen.dart';
import '../../features/employee/order_queue/employee_order_queue_screen.dart';
import '../../features/employee/packing/packing_screen.dart';
import '../../features/help_support/contact_support_screen.dart';
import '../../features/help_support/help_support_screen.dart';
import '../../features/marketplace/categories/categories_screen.dart';
import '../../features/marketplace/category_view/category_view_screen.dart';
import '../../features/marketplace/company_store/company_store_screen.dart';
import '../../features/marketplace/home/home_screen.dart';
import '../../features/marketplace/widgets/marketplace_shell.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/product/details/product_details_screen.dart';
import '../../features/product/search/search_screen.dart';
import '../../features/qr/qr_scanner_screen.dart';
import '../../features/reviews/leave_review_screen.dart';
import '../../features/reviews/reviews_screen.dart';
import '../../features/splash/role_selection_screen.dart';
import '../../features/splash/splash_screen.dart';

/// Route path constants.
/// An admin page. Admin pages carry their own sidebar, so a page change must
/// not animate: the sidebar would fade in again on every click. With no
/// transition only the content area appears to change.
class AdminRoute extends GoRoute {
  AdminRoute({required super.path, required GoRouterWidgetBuilder builder})
    : super(
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: builder(context, state),
        ),
      );
}

class AppRoutes {
  static const splash = '/';
  static const role = '/role';
  static const adminLogin = '/admin-login';
  static const employeeLogin = '/employee-login';
  static const userLogin = '/user-login';
  static const userSignup = '/user-signup';
  static const adminSignup = '/admin-signup';
  static const companyOnboarding = '/company-onboarding';
  static const home = '/home';
  static const categories = '/categories';
  static const account = '/account';
  static const editProfile = '/account/edit-profile';
  static const helpSupport = '/help-support';
  static const contactSupport = '/contact-support';
  static const companyStore = '/company/:slug';
  static const category = '/category/:id';
  static const product = '/product/:id';
  static const search = '/search';
  static const cart = '/cart';
  static const checkout = '/checkout';
  static const orders = '/orders';
  static const orderTracking = '/order/:id';
  static const reviews = '/reviews/:companyId';
  static const leaveReview = '/leave-review/:orderId';
  static const notifications = '/notifications';
  static const favorites = '/favorites';
  static const vouchers = '/vouchers';

  static const admin = '/admin';
  static const adminOrders = '/admin/orders';
  static const adminOrdersPending = '/admin/orders/pending';
  static const adminOrdersConfirmed = '/admin/orders/confirmed';
  static const adminOrdersOnProgress = '/admin/orders/on-progress';
  static const adminOrdersDelivered = '/admin/orders/delivered';
  static const adminOrdersPaymentPending = '/admin/orders/payment-pending';
  static const adminOrdersCompleted = '/admin/orders/completed';
  static const adminOrdersCancelled = '/admin/orders/cancelled';
  static const adminOrderDetails = '/admin/orders/:id';
  static const adminProducts = '/admin/products';
  static const adminAddProduct = '/admin/products/add';
  static const adminEditProduct = '/admin/products/edit/:id';
  static const adminCategories = '/admin/categories';
  static const adminAddCategory = '/admin/categories/add';
  static const adminEditCategory = '/admin/categories/edit/:id';
  static const adminVouchers = '/admin/vouchers';
  static const adminEmployees = '/admin/employees';
  static const adminAddEmployee = '/admin/employees/add';
  static const adminEditEmployee = '/admin/employees/edit/:id';
  static const adminAdmins = '/admin/admins';
  static const adminDelivery = '/admin/delivery-charges';
  static const adminAddDelivery = '/admin/delivery-charges/add';
  static const adminEditDelivery = '/admin/delivery-charges/edit/:pincode';
  static const adminBanners = '/admin/banners';
  static const adminShopSettings = '/admin/shop-settings';
  static const adminReviews = '/admin/reviews';
  static const adminRecommendations = '/admin/recommendations';
  static const adminReports = '/admin/reports';
  static const adminSubscription = '/admin/subscription';
  static const adminSubscriptionManagement = '/admin/subscription-management';
  static const adminQr = '/admin/qr';
  static const adminExploreCategories = '/admin/home-explore-categories';
  static const adminTrendingNow = '/admin/home-trending-now';
  static const adminAdsBanners = '/admin/home-ads-banners';

  static const employeeHome = '/employee';
  static const packing = '/employee/packing/:orderId';
  static const qrScanner = '/qr-scanner';

  // Deep-link helper builders (Section 15 & QR System).
  static const shop = '/shop/:shopId';
  static const shopCategory = '/shop/:shopId/category/:categoryId';
  static const shopProduct = '/shop/:shopId/product/:productId';

  static String companyPath(String slug) => '/company/$slug';
  static String productPath(String id) => '/product/$id';
  static String categoryPath(String id) => '/category/$id';
  static String adminEditProductPath(String id) => '/admin/products/edit/$id';
  static String adminEditCategoryPath(String id) =>
      '/admin/categories/edit/$id';
  static String adminEditEmployeePath(String id) => '/admin/employees/edit/$id';
  static String adminEditDeliveryPath(String pincode) =>
      '/admin/delivery-charges/edit/$pincode';
  static String orderPath(String id, {String companyId = ''}) =>
      companyId.isNotEmpty ? '/order/$id?companyId=$companyId' : '/order/$id';
  static String adminOrderDetailsPath(String id) => '/admin/orders/$id';
}

/// Handles global routing guards, role protection, and browser reload policies:
/// 1. While session is restoring on startup / reload: holds route.
/// 2. On initial app boot / browser reload:
///    - If user is NOT logged in: navigates to the main screen to choose role (/role).
///    - If user IS logged in: navigates to their respective home screen (/admin, /employee, or /home).
/// 3. In-app navigation after boot: enforces role-based access control.
/// Admin screens any employee may open: the order pipeline (its buttons
/// follow the employee's role) and a read-only employee list. Adding and
/// editing employees, and everything else in /admin, stays admin-only.
bool _isEmployeeAdminRoute(String loc) =>
    loc == AppRoutes.adminOrders ||
    loc.startsWith('${AppRoutes.adminOrders}/') ||
    loc == AppRoutes.adminEmployees;

/// Where a signed-in employee lands: the shared orders pipeline.
String employeeHomeFor(AppUser user) => AppRoutes.adminOrders;

/// Keeps the saved app mode (see [AppModeService]) equal to the side the
/// signed-in user is actually on, whichever way they got there (role sheet,
/// login, "Shopper App", "Back to admin", a deep link...). Entering the admin
/// or employee area saves that mode; the Shopper home saves Shopper.
void _trackActiveMode(String loc) {
  final user = AuthSession.currentUser;
  if (user == null) return;
  final inStaffArea =
      loc == AppRoutes.admin ||
      loc.startsWith('${AppRoutes.admin}/') ||
      loc == AppRoutes.employeeHome ||
      loc.startsWith('${AppRoutes.employeeHome}/');
  AppMode? next;
  if (inStaffArea) {
    if (user.isAdmin) {
      next = AppMode.admin;
    } else if (user.isEmployee) {
      next = AppMode.employee;
    }
  } else if (loc == AppRoutes.home) {
    next = AppMode.shopper;
  }
  if (next == null || next == AppModeService.instance.currentMode) return;
  final mode = next;
  // Not inside the redirect itself: saving notifies listeners.
  scheduleMicrotask(() => AppModeService.instance.setMode(mode));
}

bool _isEmployeeAllowedRoute(String loc) {
  if (_isEmployeeAdminRoute(loc)) return true;
  if (loc == AppRoutes.employeeHome ||
      loc.startsWith('${AppRoutes.employeeHome}/')) {
    return true;
  }
  return loc == AppRoutes.account ||
      loc == AppRoutes.editProfile ||
      loc == AppRoutes.helpSupport ||
      loc == AppRoutes.contactSupport ||
      loc == AppRoutes.notifications ||
      loc == AppRoutes.qrScanner;
}

bool _isAdminBlockedPurchaseRoute(String loc) {
  return loc == AppRoutes.cart ||
      loc == AppRoutes.checkout ||
      loc == AppRoutes.orders ||
      loc.startsWith('/order/') ||
      loc == AppRoutes.favorites ||
      loc == AppRoutes.vouchers;
}

String? appRouteRedirect(String loc) {
  // While session is restoring on startup / browser reload, hold route
  if (AuthSession.isRestoring) {
    return null;
  }
  _trackActiveMode(loc);

  // Company creation is strictly restricted to Debug builds.
  if (loc == AppRoutes.companyOnboarding && !kDebugMode) {
    return AppRoutes.home;
  }

  // On app startup or browser reload:
  if (!AuthSession.hasCompletedInitialBoot) {
    AuthSession.markBootCompleted();

    // Splash screen is always allowed on initial boot
    if (loc == AppRoutes.splash) {
      return null;
    }

    if (AuthSession.currentUser == null) {
      final allowedExact = {
        AppRoutes.splash,
        AppRoutes.home,
        AppRoutes.role,
        AppRoutes.adminLogin,
        AppRoutes.employeeLogin,
        AppRoutes.userLogin,
        AppRoutes.userSignup,
        AppRoutes.adminSignup,
        if (kDebugMode) AppRoutes.companyOnboarding,
        AppRoutes.search,
        AppRoutes.cart,
      };

      final allowedPrefixes = [
        '/company/', // company store
        '/shop/', // shop deep links
        '/product/',
        '/category/',
        '/reviews/',
      ];

      var allowed = allowedExact.contains(loc);
      if (!allowed) {
        for (final p in allowedPrefixes) {
          if (loc.startsWith(p)) {
            allowed = true;
            break;
          }
        }
      }

      if (!allowed) return AppRoutes.home;
    } else if (AuthSession.isEmployee) {
      // Employee must never enter Shopper side or restricted Admin pages.
      if (!_isEmployeeAllowedRoute(loc)) {
        return employeeHomeFor(AuthSession.currentUser!);
      }
      return null;
    } else if (AuthSession.isAdmin) {
      if (_isAdminBlockedPurchaseRoute(loc)) {
        return AppRoutes.home;
      }
      if (loc == AppRoutes.employeeHome ||
          loc.startsWith('${AppRoutes.employeeHome}/')) {
        return AppRoutes.admin;
      }
      return null;
    } else {
      // Authenticated customer: block admin/employee routes.
      if (loc == AppRoutes.admin ||
          loc.startsWith('${AppRoutes.admin}/') ||
          loc == AppRoutes.employeeHome ||
          loc.startsWith('${AppRoutes.employeeHome}/')) {
        return AppRoutes.home;
      }
    }
    return null;
  }

  // Post-boot navigation guards:
  if (AuthSession.currentUser != null) {
    if (loc == AppRoutes.userLogin || loc == AppRoutes.userSignup) {
      return AuthSession.isEmployee
          ? employeeHomeFor(AuthSession.currentUser!)
          : AppRoutes.home;
    }
    if (loc == AppRoutes.adminLogin && AuthSession.isAdmin) {
      return AppRoutes.admin;
    }
    if (loc == AppRoutes.employeeLogin && AuthSession.isEmployee) {
      return employeeHomeFor(AuthSession.currentUser!);
    }

    // Employee-only isolation: block Shopper side and restricted Admin pages.
    if (AuthSession.isEmployee && !_isEmployeeAllowedRoute(loc)) {
      return employeeHomeFor(AuthSession.currentUser!);
    }

    // Admin Shopper Preview Mode: allow read-only browsing, block purchase routes.
    if (AuthSession.isAdmin && _isAdminBlockedPurchaseRoute(loc)) {
      return AppRoutes.home;
    }
  }

  // Shopper-only routes require a logged-in user.
  if (AuthSession.currentUser == null &&
      (loc == AppRoutes.cart ||
          loc == AppRoutes.checkout ||
          loc == AppRoutes.orders ||
          loc == AppRoutes.favorites ||
          loc.startsWith('/order/'))) {
    return AppRoutes.userLogin;
  }

  // Protect only the admin area ("/admin" and its subpaths), not the
  // admin-login route. Similarly protect only the employee area.
  if ((loc == AppRoutes.admin || loc.startsWith('${AppRoutes.admin}/')) &&
      !AuthSession.isAdmin) {
    if (AuthSession.isEmployee) {
      return _isEmployeeAdminRoute(loc) ? null : AppRoutes.adminOrders;
    }
    return AppRoutes.home;
  }
  if ((loc == AppRoutes.employeeHome ||
          loc.startsWith('${AppRoutes.employeeHome}/')) &&
      !AuthSession.isEmployee) {
    return AppRoutes.home;
  }
  return null;
}

final GoRouter appRouter = GoRouter(
  initialLocation: AppRoutes.splash,
  refreshListenable: AuthSession.instance,
  observers: [AppRouteLogger()],
  redirect: (context, state) => appRouteRedirect(state.matchedLocation),
  routes: [
    GoRoute(path: AppRoutes.splash, builder: (_, s) => const SplashScreen()),
    GoRoute(
      path: AppRoutes.role,
      builder: (_, s) => const RoleSelectionScreen(),
    ),
    GoRoute(
      path: AppRoutes.adminLogin,
      builder: (_, s) => const AdminLoginScreen(),
    ),
    GoRoute(
      path: AppRoutes.employeeLogin,
      builder: (_, s) => const EmployeeLoginScreen(),
    ),
    GoRoute(
      path: AppRoutes.userLogin,
      builder: (_, s) => const UserLoginScreen(),
    ),
    GoRoute(
      path: AppRoutes.userSignup,
      builder: (_, s) => const UserSignupScreen(),
    ),
    GoRoute(
      path: AppRoutes.adminSignup,
      builder: (_, state) => AdminSignupScreen(
        companyId: state.uri.queryParameters['companyId'] ?? '',
        companyName: state.uri.queryParameters['companyName'] ?? '',
      ),
    ),
    GoRoute(
      path: AppRoutes.companyOnboarding,
      builder: (_, s) => const CompanyOnboardingScreen(),
    ),
    // The four shopper tabs live in one stateful shell: each keeps its screens,
    // data, scroll position and filters while another tab is shown.
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => MarketplaceShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (_, s) =>
                  HomeScreen(shopId: s.uri.queryParameters['shopId']),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.categories,
              builder: (_, s) => const CategoriesScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.orders,
              builder: (_, s) => const OrdersScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.account,
              builder: (_, s) => const AccountScreen(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: AppRoutes.companyStore,
      builder: (_, state) =>
          CompanyStoreScreen(slug: state.pathParameters['slug'] ?? ''),
    ),
    GoRoute(
      path: AppRoutes.shop,
      builder: (_, state) =>
          CompanyStoreScreen(slug: state.pathParameters['shopId'] ?? ''),
    ),
    GoRoute(
      path: AppRoutes.shopCategory,
      builder: (_, state) => CategoryViewScreen(
        categoryId: state.pathParameters['categoryId'] ?? '',
        categoryName: state.uri.queryParameters['name'] ?? '',
        companyId: state.pathParameters['shopId'] ?? '',
      ),
    ),
    GoRoute(
      path: AppRoutes.shopProduct,
      builder: (_, state) => ProductDetailsScreen(
        productId: state.pathParameters['productId'] ?? '',
        shopId: state.pathParameters['shopId'],
      ),
    ),
    GoRoute(
      path: AppRoutes.category,
      builder: (_, state) => CategoryViewScreen(
        categoryId: state.pathParameters['id'] ?? '',
        categoryName: state.uri.queryParameters['name'] ?? '',
        companyId: state.uri.queryParameters['companyId'] ?? '',
      ),
    ),
    GoRoute(
      path: AppRoutes.product,
      builder: (_, state) =>
          ProductDetailsScreen(productId: state.pathParameters['id'] ?? ''),
    ),
    GoRoute(
      path: AppRoutes.search,
      builder: (_, state) => SearchScreen(
        companyId: state.uri.queryParameters['companyId'] ?? '',
        companyName: state.uri.queryParameters['name'] ?? '',
        initialQuery:
            state.uri.queryParameters['q'] ??
            state.uri.queryParameters['query'] ??
            '',
      ),
    ),
    GoRoute(path: AppRoutes.cart, builder: (_, s) => const CartScreen()),
    GoRoute(
      path: AppRoutes.checkout,
      builder: (_, state) {
        final extra = state.extra;
        List<CartItem>? directItems;
        if (extra is List<CartItem>) {
          directItems = extra;
        } else if (extra is CartItem) {
          directItems = [extra];
        }
        return CheckoutScreen(directItems: directItems);
      },
    ),
    GoRoute(
      path: AppRoutes.helpSupport,
      builder: (_, s) => const HelpSupportScreen(),
    ),
    GoRoute(
      path: AppRoutes.contactSupport,
      builder: (_, state) {
        return ContactSupportScreen(
          initialCategory: state.uri.queryParameters['category'],
          initialOrderId: state.uri.queryParameters['orderId'],
        );
      },
    ),
    GoRoute(
      path: AppRoutes.orderTracking,
      builder: (_, state) => OrderTrackingScreen(
        orderId: state.pathParameters['id'] ?? '',
        companyId: state.uri.queryParameters['companyId'],
      ),
    ),
    GoRoute(
      path: AppRoutes.reviews,
      builder: (_, state) =>
          ReviewsScreen(companyId: state.pathParameters['companyId'] ?? ''),
    ),
    GoRoute(
      path: AppRoutes.leaveReview,
      builder: (_, state) => LeaveReviewScreen(
        orderId: state.pathParameters['orderId'] ?? '',
        orderCompanyId: state.uri.queryParameters['companyId'] ?? '',
        productId: state.uri.queryParameters['productId'] ?? '',
        initialRating:
            int.tryParse(state.uri.queryParameters['rating'] ?? '') ?? 5,
      ),
    ),
    GoRoute(
      path: AppRoutes.notifications,
      builder: (_, s) => const NotificationsScreen(),
    ),
    GoRoute(
      path: AppRoutes.favorites,
      builder: (_, s) => const LikedProductsScreen(),
    ),
    GoRoute(
      path: AppRoutes.vouchers,
      builder: (_, s) => const VouchersScreen(),
    ),
    GoRoute(
      path: AppRoutes.editProfile,
      builder: (_, s) => const EditProfileScreen(),
    ),

    // Admin
    AdminRoute(
      path: AppRoutes.admin,
      builder: (_, s) => const AdminDashboardScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrders,
      builder: (_, s) => const AdminOrdersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrdersPending,
      builder: (_, s) => const PendingOrdersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrdersConfirmed,
      builder: (_, s) => const ConfirmedOrdersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrdersOnProgress,
      builder: (_, s) => const OnProgressOrdersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrdersDelivered,
      builder: (_, s) => const DeliveredOrdersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrdersPaymentPending,
      builder: (_, s) => const PaymentPendingOrdersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrdersCompleted,
      builder: (_, s) => const CompletedOrdersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrdersCancelled,
      builder: (_, s) => const CancelledOrdersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminOrderDetails,
      builder: (_, state) =>
          AdminOrderDetailsScreen(orderId: state.pathParameters['id'] ?? ''),
    ),
    AdminRoute(
      path: AppRoutes.adminProducts,
      builder: (_, s) => const AdminProductsScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminAddProduct,
      builder: (_, state) => AdminAddProductScreen(
        product: state.extra is Product ? state.extra as Product : null,
      ),
    ),
    AdminRoute(
      path: AppRoutes.adminEditProduct,
      builder: (_, state) {
        final id = state.pathParameters['id'];
        final product = state.extra is Product ? state.extra as Product : null;
        return AdminAddProductScreen(product: product, productId: id);
      },
    ),
    AdminRoute(
      path: AppRoutes.adminCategories,
      builder: (_, s) => const AdminCategoriesScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminAddCategory,
      builder: (_, state) => AdminAddCategoryScreen(
        category: state.extra is Category ? state.extra as Category : null,
      ),
    ),
    AdminRoute(
      path: AppRoutes.adminEditCategory,
      builder: (_, state) {
        final id = state.pathParameters['id'];
        final category = state.extra is Category
            ? state.extra as Category
            : null;
        return AdminAddCategoryScreen(category: category, categoryId: id);
      },
    ),
    AdminRoute(
      path: AppRoutes.adminVouchers,
      builder: (_, s) => const AdminVouchersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminEmployees,
      builder: (_, s) => const AdminEmployeesScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminAddEmployee,
      builder: (_, state) => AdminAddEmployeeScreen(
        employee: state.extra is Employee ? state.extra as Employee : null,
      ),
    ),
    AdminRoute(
      path: AppRoutes.adminEditEmployee,
      builder: (_, state) {
        final id = state.pathParameters['id'];
        final employee = state.extra is Employee
            ? state.extra as Employee
            : null;
        return AdminAddEmployeeScreen(employee: employee, employeeId: id);
      },
    ),
    AdminRoute(
      path: AppRoutes.adminAdmins,
      builder: (_, s) => const AdminAdminsScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminShopSettings,
      builder: (_, s) => const AdminShopSettingsScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminDelivery,
      builder: (_, s) => const AdminDeliveryChargesScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminAddDelivery,
      builder: (_, state) => AdminAddDeliveryChargeScreen(
        deliveryCharge: state.extra is DeliveryCharge
            ? state.extra as DeliveryCharge
            : null,
      ),
    ),
    AdminRoute(
      path: AppRoutes.adminEditDelivery,
      builder: (_, state) {
        final pincode = state.pathParameters['pincode'];
        final charge = state.extra is DeliveryCharge
            ? state.extra as DeliveryCharge
            : null;
        return AdminAddDeliveryChargeScreen(
          deliveryCharge: charge,
          pincode: pincode,
        );
      },
    ),
    AdminRoute(
      path: AppRoutes.adminBanners,
      builder: (_, s) => const AdminBannersScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminReviews,
      builder: (_, s) => const AdminReviewsScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminRecommendations,
      builder: (_, s) => const AdminRecommendationsScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminSubscription,
      builder: (_, _) => const AdminSubscriptionScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminSubscriptionManagement,
      builder: (_, _) => const AdminSubscriptionManagementScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminReports,
      builder: (_, s) => const AdminReportsScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminQr,
      builder: (_, s) => const AdminQrScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminExploreCategories,
      builder: (_, s) => const AdminExploreCategoriesScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminTrendingNow,
      builder: (_, s) => const AdminTrendingNowScreen(),
    ),
    AdminRoute(
      path: AppRoutes.adminAdsBanners,
      builder: (_, s) => const AdminAdsBannersScreen(),
    ),

    // Employee
    GoRoute(
      path: AppRoutes.employeeHome,
      builder: (_, s) => const EmployeeOrderQueueScreen(),
    ),
    GoRoute(
      path: AppRoutes.packing,
      builder: (_, state) =>
          PackingScreen(orderId: state.pathParameters['orderId'] ?? ''),
    ),

    // QR scanner (shared by Employee packing + Shopper scan)
    GoRoute(
      path: AppRoutes.qrScanner,
      builder: (_, s) => const QrScannerScreen(),
    ),
  ],
);
