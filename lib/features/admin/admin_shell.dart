import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/theme/app_theme.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/models/app_user.dart';

import '../../app/routes/app_router.dart';
import '../../core/config/app_config.dart';
import '../../core/domain/employee_roles.dart';
import '../../core/services/admin_company_name.dart';
import '../../core/services/auth_session.dart';
import '../auth/auth_cubit.dart';
import 'employees/employee_role_labels.dart';
import 'storefront_lock/storefront_access.dart';
import 'storefront_lock/storefront_unlock_dialog.dart';

/// Breakpoint at which the admin layout transitions from mobile/tablet drawer to
/// a dedicated desktop sidebar layout (matches AppBreakpoints.tabletMax).
const double kAdminDesktopBreakpoint = 1024.0;

/// Shared scaffold for admin modules with a responsive layout:
/// - On Desktop / Web (width >= 900): Dedicated persistent left sidebar, clean top
///   bar with store/account status, and framed content area with max width constraint.
/// - On Mobile / Tablet portrait (width < 900): Preserves classic mobile AppBar
///   and slide-out navigation drawer with identical behavior.
class AdminShell extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget>? actions;

  /// When true, shows a back arrow in the AppBar (in addition to the drawer/sidebar).
  /// Use this for detail/form screens that are navigated to from a list screen.
  final bool showBack;

  /// Route to navigate to when the back button is tapped.
  /// Defaults to [AppRoutes.admin] (dashboard).
  final String backRoute;
  final Widget? floatingActionButton;

  const AdminShell({
    super.key,
    required this.title,
    required this.child,
    this.actions,
    this.showBack = false,
    this.backRoute = AppRoutes.admin,
    this.floatingActionButton,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        AuthSession.instance,
        AdminCompanyName.instance,
      ]),
      builder: (context, _) {
        final user = AuthSession.currentUser;
        final companyName = AdminCompanyName.instance.nameFor(user);
        // Only block while we genuinely have nobody to show. Widget tests and
        // deep links set the session without a restoring phase, and they must
        // not be stuck on a spinner.
        final blocking = AuthSession.isRestoring && user == null;

        bool canPop() {
          try {
            return context.canPop();
          } catch (_) {
            return Navigator.of(context).canPop();
          }
        }

        void handleBack() {
          try {
            if (context.canPop()) {
              context.pop();
              return;
            }
          } catch (_) {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
              return;
            }
          }
          try {
            context.go(backRoute);
          } catch (_) {}
        }

        String currentPath = '';
        try {
          currentPath = GoRouterState.of(context).matchedLocation;
        } catch (_) {}

        final blockingWidget = Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              AppSpacing.v16,
              Text(
                AppLocalizations.of(context).restoringSession,
                style: const TextStyle(fontSize: 14, color: AppColors.grey),
              ),
            ],
          ),
        );

        final scaffold = LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth > kAdminDesktopBreakpoint;

            if (!isDesktop) {
              // ---------------------------------------------------------------
              // Mobile / Tablet Portrait Layout (Preserve existing drawer & AppBar)
              // ---------------------------------------------------------------
              return Scaffold(
                appBar: AppBar(
                  title: Text(title),
                  actions: actions,
                  leading: showBack ? BackButton(onPressed: handleBack) : null,
                ),
                drawer: Drawer(
                  child: SafeArea(
                    child: _AdminMobileDrawerContent(
                      companyName: companyName,
                      user: user,
                      currentPath: currentPath,
                    ),
                  ),
                ),
                floatingActionButton: floatingActionButton,
                body: blocking ? blockingWidget : child,
              );
            }

            // -----------------------------------------------------------------
            // Dedicated Desktop / Web Layout (Persistent Sidebar + Framed Content)
            // -----------------------------------------------------------------
            return Scaffold(
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Persistent Navigation Sidebar
                  SizedBox(
                    width: 260,
                    child: _AdminDesktopSidebar(
                      companyName: companyName,
                      user: user,
                      currentPath: currentPath,
                    ),
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: AppTheme.adminSidebarBorder(context),
                  ),
                  // Main Content Area
                  Expanded(
                    child: Scaffold(
                      backgroundColor: Theme.of(context)
                          .scaffoldBackgroundColor,
                      appBar: _AdminDesktopAppBar(
                        title: title,
                        actions: actions,
                        showBack: showBack,
                        onBack: handleBack,
                        companyName: companyName,
                        user: user,
                      ),
                      floatingActionButton: floatingActionButton,
                      body: blocking
                          ? blockingWidget
                          : _AdminDesktopContentFrame(child: child),
                    ),
                  ),
                ],
              ),
            );
          },
        );

        if (showBack) {
          return PopScope(
            canPop: canPop(),
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) {
                handleBack();
              }
            },
            child: scaffold,
          );
        }
        return scaffold;
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Navigation Item Data & Structure
// -----------------------------------------------------------------------------
class _AdminNavItemData {
  final IconData icon;
  final String label;
  final String route;
  final String? section;

  /// Starts the password-protected group; its header carries the lock.
  final bool protectedGroup;

  /// A screen inside the protected group.
  final bool isProtected;

  /// Expandable parent menu for the 7 Order Pipeline child screens.
  final bool isOrderPipelineParent;

  const _AdminNavItemData({
    required this.icon,
    required this.label,
    required this.route,
    this.section,
    this.protectedGroup = false,
    this.isProtected = false,
    this.isOrderPipelineParent = false,
  });
}

const List<_AdminNavItemData> _orderPipelineChildItems = [
  _AdminNavItemData(
    icon: Icons.hourglass_top_rounded,
    label: 'Pending Orders',
    route: AppRoutes.adminOrdersPending,
  ),
  _AdminNavItemData(
    icon: Icons.verified_outlined,
    label: 'Confirmed Orders',
    route: AppRoutes.adminOrdersConfirmed,
  ),
  _AdminNavItemData(
    icon: Icons.local_shipping_outlined,
    label: 'On Progress',
    route: AppRoutes.adminOrdersOnProgress,
  ),
  _AdminNavItemData(
    icon: Icons.inventory_2_outlined,
    label: 'Delivered',
    route: AppRoutes.adminOrdersDelivered,
  ),
  _AdminNavItemData(
    icon: Icons.payments_outlined,
    label: 'Payment Pending',
    route: AppRoutes.adminOrdersPaymentPending,
  ),
  _AdminNavItemData(
    icon: Icons.check_circle_outline,
    label: 'Completed',
    route: AppRoutes.adminOrdersCompleted,
  ),
  _AdminNavItemData(
    icon: Icons.cancel_outlined,
    label: 'Cancelled Orders',
    route: AppRoutes.adminOrdersCancelled,
  ),
];

bool _isOrderPipelineRoute(String currentPath) {
  if (currentPath.isEmpty) return false;
  return currentPath == AppRoutes.adminOrders ||
      currentPath.startsWith('${AppRoutes.adminOrders}/');
}

/// An employee only sees the screens they may open (see the router).
List<_AdminNavItemData> _getAdminNavItems(BuildContext context) {
  final items = _allAdminNavItems(context);
  if (AuthSession.isAdmin || !AuthSession.isEmployee) return items;
  return [
    for (final i in items)
      if (i.route == AppRoutes.adminOrders ||
          i.route == AppRoutes.adminEmployees)
        i,
  ];
}

List<_AdminNavItemData> _allAdminNavItems(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  return [
    // MAIN
    _AdminNavItemData(
      icon: Icons.dashboard,
      label: l10n.dashboard,
      route: AppRoutes.admin,
      section: 'MAIN',
    ),
    _AdminNavItemData(
      icon: Icons.view_kanban,
      label: l10n.ordersPipeline,
      route: AppRoutes.adminOrders,
      isOrderPipelineParent: true,
    ),

    // CATALOG & SALES
    _AdminNavItemData(
      icon: Icons.inventory_2,
      label: l10n.products,
      route: AppRoutes.adminProducts,
      section: 'CATALOG & SALES',
    ),
    _AdminNavItemData(
      icon: Icons.category,
      label: l10n.categories,
      route: AppRoutes.adminCategories,
    ),
    _AdminNavItemData(
      icon: Icons.local_offer,
      label: l10n.vouchers,
      route: AppRoutes.adminVouchers,
    ),
    _AdminNavItemData(
      icon: Icons.local_shipping,
      label: l10n.deliveryCharges,
      route: AppRoutes.adminDelivery,
    ),

    // STOREFRONT
    _AdminNavItemData(
      icon: Icons.storefront,
      label: l10n.shopSettings,
      route: AppRoutes.adminShopSettings,
      section: 'STOREFRONT CONFIG',
    ),
    _AdminNavItemData(
      icon: Icons.image,
      label: l10n.banners,
      route: AppRoutes.adminBanners,
    ),
    _AdminNavItemData(
      icon: Icons.qr_code_2,
      label: l10n.qrCodes,
      route: AppRoutes.adminQr,
    ),

    // HOME SCREEN CONFIG (password protected)
    _AdminNavItemData(
      icon: Icons.grid_view_rounded,
      label: l10n.homeExploreCategoriesNav,
      route: AppRoutes.adminExploreCategories,
      section: l10n.homeConfigGroupTitle,
      protectedGroup: true,
      isProtected: true,
    ),
    _AdminNavItemData(
      icon: Icons.local_fire_department,
      label: l10n.homeTrendingNowNav,
      route: AppRoutes.adminTrendingNow,
      isProtected: true,
    ),
    _AdminNavItemData(
      icon: Icons.campaign_outlined,
      label: l10n.adsBannerTitle,
      route: AppRoutes.adminAdsBanners,
      isProtected: true,
    ),

    // OPERATIONS & DATA
    _AdminNavItemData(
      icon: Icons.bar_chart,
      label: l10n.reports,
      route: AppRoutes.adminReports,
      section: 'OPERATIONS & DATA',
    ),
    const _AdminNavItemData(
      icon: Icons.subscriptions_outlined,
      label: 'Subscription Management',
      route: AppRoutes.adminSubscriptionManagement,
    ),
    _AdminNavItemData(
      icon: Icons.star,
      label: l10n.reviews,
      route: AppRoutes.adminReviews,
    ),
    _AdminNavItemData(
      icon: Icons.recommend,
      label: l10n.recommendations,
      route: AppRoutes.adminRecommendations,
    ),
    _AdminNavItemData(
      icon: Icons.badge,
      label: l10n.employees,
      route: AppRoutes.adminEmployees,
    ),
    _AdminNavItemData(
      icon: Icons.admin_panel_settings,
      label: l10n.admins,
      route: AppRoutes.adminAdmins,
    ),
    _AdminNavItemData(
      icon: Icons.workspace_premium_outlined,
      label: l10n.subscriptionPlanTitle,
      route: AppRoutes.adminSubscription,
    ),
  ];
}

bool _isRouteActive(String currentPath, String itemRoute) {
  if (currentPath.isEmpty) return false;
  if (itemRoute == AppRoutes.admin) {
    return currentPath == AppRoutes.admin ||
        currentPath == '${AppRoutes.admin}/';
  }
  return currentPath == itemRoute || currentPath.startsWith('$itemRoute/');
}

// -----------------------------------------------------------------------------
// Desktop Persistent Sidebar
// -----------------------------------------------------------------------------
/// Forgets the remembered menu scroll position (a fresh session, or a test).
@visibleForTesting
void resetAdminSidebarScroll() {
  _AdminDesktopSidebar.savedOffset = 0;
  _AdminDesktopSidebarState.orderPipelineExpanded = false;
}

class _AdminDesktopSidebar extends StatefulWidget {
  final String companyName;
  final AppUser? user;
  final String currentPath;

  const _AdminDesktopSidebar({
    required this.companyName,
    required this.user,
    required this.currentPath,
  });

  /// Where the menu was scrolled to. Every admin page builds its own sidebar,
  /// so without this each click would start the menu again from the top.
  @visibleForTesting
  static double savedOffset = 0;

  @override
  State<_AdminDesktopSidebar> createState() => _AdminDesktopSidebarState();
}

class _AdminDesktopSidebarState extends State<_AdminDesktopSidebar> {
  static bool orderPipelineExpanded = false;
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: _AdminDesktopSidebar.savedOffset,
  )..addListener(_remember);
  final GlobalKey _activeKey = GlobalKey();

  String get companyName => widget.companyName;
  AppUser? get user => widget.user;
  String get currentPath => widget.currentPath;

  void _remember() {
    if (_scroll.hasClients) {
      _AdminDesktopSidebar.savedOffset = _scroll.offset;
    }
  }

  @override
  void initState() {
    super.initState();
    if (_isOrderPipelineRoute(widget.currentPath)) {
      orderPipelineExpanded = true;
    }
    // Only if the selected item is out of sight (a page opened directly, or
    // reached from inside another page) bring it into view; otherwise leave
    // the menu exactly where it is.
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(retry: true));
  }

  @override
  void didUpdateWidget(covariant _AdminDesktopSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPath != widget.currentPath &&
        _isOrderPipelineRoute(widget.currentPath)) {
      orderPipelineExpanded = true;
    }
  }

  void _reveal({bool retry = false}) {
    final ctx = _activeKey.currentContext;
    if (!mounted || !_scroll.hasClients) return;
    if (ctx == null) {
      // The list builds lazily, so a far-down item may not exist yet: jump
      // near it first, then place it exactly on the next frame.
      if (!retry) return;
      final items = _getAdminNavItems(context);
      final i = items.indexWhere((it) => _isRouteActive(currentPath, it.route));
      if (i <= 0 || items.length < 2) return;
      final max = _scroll.position.maxScrollExtent;
      _scroll.jumpTo((max * i / (items.length - 1)).clamp(0, max).toDouble());
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
      return;
    }
    final box = ctx.findRenderObject() as RenderBox?;
    final viewport = _scroll.position.viewportDimension;
    if (box == null || !box.attached) return;
    final scrollBox =
        _scroll.position.context.storageContext.findRenderObject()
            as RenderBox?;
    if (scrollBox == null) return;
    final top = box.localToGlobal(Offset.zero, ancestor: scrollBox).dy;
    if (top < 0 || top + box.size.height > viewport) {
      Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Duration.zero);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _getAdminNavItems(context);

    return Container(
      color: AppTheme.adminSidebarBackground(context),
      child: SafeArea(
        child: Column(
          children: [
            // Header / Brand Branding
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 14),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.store_rounded,
                      color: theme.colorScheme.primary,
                      size: 22,
                    ),
                  ),
                  AppSpacing.h12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _consoleTitle(AppLocalizations.of(context)),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -0.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (companyName.isNotEmpty) ...[
                          AppSpacing.v2,
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF10B981),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              AppSpacing.h5,
                              Expanded(
                                child: Text(
                                  companyName,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: AppTheme.adminSidebarBorder(context),
            ),

            // Navigation Items List
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                children: [
                  for (var index = 0; index < items.length; index++)
                    Builder(
                      builder: (context) {
                        final item = items[index];
                        if (item.isOrderPipelineParent) {
                          final parentActive = _isOrderPipelineRoute(
                            currentPath,
                          );
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SidebarNavItem(
                                key: const Key('nav-order-pipeline-parent'),
                                icon: item.icon,
                                label: item.label,
                                route: item.route,
                                isActive: parentActive,
                                trailing: Icon(
                                  orderPipelineExpanded
                                      ? Icons.expand_more_rounded
                                      : Icons.chevron_right_rounded,
                                  size: 18,
                                  color: parentActive
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                                onTap: () => setState(() {
                                  orderPipelineExpanded =
                                      !orderPipelineExpanded;
                                }),
                              ),
                              if (orderPipelineExpanded)
                                for (final child in _orderPipelineChildItems)
                                  Builder(
                                    builder: (context) {
                                      final childActive = _isRouteActive(
                                        currentPath,
                                        child.route,
                                      );
                                      return _SidebarNavItem(
                                        key: Key(
                                          'nav-order-child-${child.route.split('/').last}',
                                        ),
                                        icon: child.icon,
                                        label: child.label,
                                        route: child.route,
                                        isActive: childActive,
                                        indent: 18,
                                        onTap: () =>
                                            _openNavItem(context, child),
                                      );
                                    },
                                  ),
                            ],
                          );
                        }

                        final isActive = _isRouteActive(
                          currentPath,
                          item.route,
                        );

                        return Column(
                          key: isActive ? _activeKey : null,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (item.section != null) ...[
                              if (item.protectedGroup)
                                _ProtectedGroupHeader(
                                  title: item.section!,
                                  padding: const EdgeInsets.fromLTRB(
                                    10,
                                    10,
                                    0,
                                    2,
                                  ),
                                )
                              else
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    10,
                                    index == 0 ? 4 : 14,
                                    10,
                                    6,
                                  ),
                                  child: Text(
                                    item.section!,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                      color: theme.colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.8),
                                    ),
                                  ),
                                ),
                            ],
                            _SidebarNavItem(
                              icon: item.icon,
                              label: item.label,
                              route: item.route,
                              isActive: isActive,
                              onTap: () => _openNavItem(context, item),
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),

            // Footer / Shopper App & User Account
            Divider(
              height: 1,
              thickness: 1,
              color: AppTheme.adminSidebarBorder(context),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                children: [
                  _SidebarNavItem(
                    icon: Icons.storefront_rounded,
                    label: AppLocalizations.of(context).shopperApp,
                    route: AppRoutes.home,
                    isActive: false,
                    isStorefrontLink: true,
                  ),
                  AppSpacing.v4,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Text(
                            user?.name.isNotEmpty == true
                                ? user!.name[0].toUpperCase()
                                : 'A',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                        AppSpacing.h8,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user?.name.isNotEmpty == true
                                    ? user!.name
                                    : 'Administrator',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                _roleCaption(context, user),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: theme.colorScheme.onSurfaceVariant,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.logout_rounded, size: 18),
                          tooltip: AppLocalizations.of(context).logout,
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          onPressed: () async {
                            try {
                              await context.read<AuthCubit>().signOut();
                            } catch (_) {
                              AuthSession.currentUser = null;
                            }
                            if (context.mounted) {
                              try {
                                context.go(AppRoutes.role);
                              } catch (_) {}
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  final IconData icon;
  final String label;
  final String route;
  final bool isActive;
  final bool isStorefrontLink;
  final double indent;
  final Widget? trailing;

  /// Replaces the default "go to [route]" (used for the protected screens).
  final VoidCallback? onTap;

  const _SidebarNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.route,
    required this.isActive,
    this.isStorefrontLink = false,
    this.indent = 0,
    this.trailing,
    this.onTap,
  });

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    Color bg;
    Color fg;
    FontWeight weight;

    if (widget.isActive) {
      bg = AppTheme.adminActiveNavBackground(context);
      fg = theme.colorScheme.primary;
      weight = FontWeight.bold;
    } else if (_isHovered) {
      bg = AppTheme.adminHoverNavBackground(context);
      fg = theme.colorScheme.onSurface;
      weight = FontWeight.w600;
    } else {
      bg = AppColors.transparent;
      fg = theme.colorScheme.onSurfaceVariant;
      weight = FontWeight.w500;
    }

    final primary = theme.colorScheme.primary;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.isActive
                  ? primary.withValues(alpha: 0.22)
                  : AppColors.transparent,
            ),
          ),
          child: InkWell(
            onTap:
                widget.onTap ??
                () {
                  try {
                    context.go(widget.route);
                  } catch (_) {}
                },
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: EdgeInsets.fromLTRB(8 + widget.indent, 7, 8, 7),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: widget.isActive
                          ? primary
                          : fg.withValues(alpha: _isHovered ? 0.14 : 0.08),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      widget.icon,
                      size: 18,
                      color: widget.isActive ? theme.colorScheme.onPrimary : fg,
                    ),
                  ),
                  AppSpacing.h12,
                  Expanded(
                    child: Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 14,
                        color: fg,
                        fontWeight: weight,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.trailing != null)
                    widget.trailing!
                  else if (widget.isStorefrontLink)
                    Icon(
                      Icons.arrow_outward_rounded,
                      size: 15,
                      color: fg.withValues(alpha: 0.6),
                    )
                  else if (widget.isActive)
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Desktop AppBar (Right Pane Header)
// -----------------------------------------------------------------------------
class _AdminDesktopAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  final String title;
  final List<Widget>? actions;
  final bool showBack;
  final VoidCallback onBack;
  final String companyName;
  final AppUser? user;

  const _AdminDesktopAppBar({
    required this.title,
    required this.actions,
    required this.showBack,
    required this.onBack,
    required this.companyName,
    required this.user,
  });

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AppBar(
      backgroundColor: theme.colorScheme.surface,
      surfaceTintColor: AppColors.transparent,
      elevation: 0,
      // The persistent sidebar already lists every section, so the desktop
      // header never needs a back arrow (the mobile app bar keeps its own).
      automaticallyImplyLeading: false,
      leading: null,
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          letterSpacing: -0.3,
        ),
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        ...?actions,
        AppSpacing.h8,
        // Live Store Badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.45,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.adminSidebarBorder(context)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7.5,
                height: 7.5,
                decoration: const BoxDecoration(
                  color: Color(0xFF10B981),
                  shape: BoxShape.circle,
                ),
              ),
              AppSpacing.h7,
              Text(
                companyName.isNotEmpty ? companyName : AppConfig.appName,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              AppSpacing.h7,
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'LIVE',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF047857),
                  ),
                ),
              ),
            ],
          ),
        ),
        AppSpacing.h6,
        // Quick Storefront Button
        IconButton(
          tooltip: AppLocalizations.of(context).shopperApp,
          icon: const Icon(Icons.storefront_outlined, size: 20),
          onPressed: () {
            try {
              context.go(AppRoutes.home);
            } catch (_) {}
          },
        ),
        AppSpacing.h12,
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(
          height: 1,
          thickness: 1,
          color: AppTheme.adminSidebarBorder(context),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Desktop Content Frame (Constrains Width on Ultra-Wide Displays)
// -----------------------------------------------------------------------------
class _AdminDesktopContentFrame extends StatelessWidget {
  final Widget child;

  const _AdminDesktopContentFrame({required this.child});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1440),
        child: child,
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Mobile Drawer Content (Preserved Identical Mobile Architecture)
// -----------------------------------------------------------------------------
class _AdminMobileDrawerContent extends StatefulWidget {
  final String companyName;
  final AppUser? user;
  final String currentPath;

  const _AdminMobileDrawerContent({
    required this.companyName,
    required this.user,
    required this.currentPath,
  });

  @override
  State<_AdminMobileDrawerContent> createState() =>
      _AdminMobileDrawerContentState();
}

class _AdminMobileDrawerContentState extends State<_AdminMobileDrawerContent> {
  late bool _orderPipelineExpanded;

  @override
  void initState() {
    super.initState();
    _orderPipelineExpanded = _isOrderPipelineRoute(widget.currentPath);
  }

  @override
  void didUpdateWidget(covariant _AdminMobileDrawerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPath != widget.currentPath &&
        _isOrderPipelineRoute(widget.currentPath)) {
      _orderPipelineExpanded = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _getAdminNavItems(context);
    final companyName = widget.companyName;
    final currentPath = widget.currentPath;

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _consoleTitle(AppLocalizations.of(context)),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (companyName.isNotEmpty) ...[
                AppSpacing.v4,
                Text(
                  companyName,
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        for (final item in items) ...[
          if (item.protectedGroup)
            _ProtectedGroupHeader(
              title: item.section!,
              padding: const EdgeInsets.fromLTRB(16, 12, 4, 0),
            ),
          if (item.isOrderPipelineParent) ...[
            ListTile(
              key: const Key('nav-order-pipeline-parent'),
              leading: Icon(
                item.icon,
                color: _isOrderPipelineRoute(currentPath)
                    ? theme.colorScheme.primary
                    : null,
              ),
              title: Text(
                item.label,
                style: TextStyle(
                  fontWeight: _isOrderPipelineRoute(currentPath)
                      ? FontWeight.bold
                      : FontWeight.normal,
                  color: _isOrderPipelineRoute(currentPath)
                      ? theme.colorScheme.primary
                      : null,
                ),
              ),
              trailing: Icon(
                _orderPipelineExpanded
                    ? Icons.expand_more_rounded
                    : Icons.chevron_right_rounded,
              ),
              selected: _isOrderPipelineRoute(currentPath),
              onTap: () => setState(() {
                _orderPipelineExpanded = !_orderPipelineExpanded;
              }),
            ),
            if (_orderPipelineExpanded)
              for (final child in _orderPipelineChildItems)
                ListTile(
                  key: Key('nav-order-child-${child.route.split('/').last}'),
                  contentPadding: const EdgeInsets.only(left: 36, right: 16),
                  leading: Icon(
                    child.icon,
                    size: 20,
                    color: _isRouteActive(currentPath, child.route)
                        ? theme.colorScheme.primary
                        : null,
                  ),
                  title: Text(
                    child.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: _isRouteActive(currentPath, child.route)
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: _isRouteActive(currentPath, child.route)
                          ? theme.colorScheme.primary
                          : null,
                    ),
                  ),
                  selected: _isRouteActive(currentPath, child.route),
                  onTap: () => _openNavItem(context, child, closeDrawer: true),
                ),
          ] else
            ListTile(
              leading: Icon(
                item.icon,
                color: _isRouteActive(currentPath, item.route)
                    ? theme.colorScheme.primary
                    : null,
              ),
              title: Text(
                item.label,
                style: TextStyle(
                  fontWeight: _isRouteActive(currentPath, item.route)
                      ? FontWeight.bold
                      : FontWeight.normal,
                  color: _isRouteActive(currentPath, item.route)
                      ? theme.colorScheme.primary
                      : null,
                ),
              ),
              selected: _isRouteActive(currentPath, item.route),
              onTap: () => _openNavItem(context, item, closeDrawer: true),
            ),
        ],
        const Divider(),
        ListTile(
          leading: const Icon(Icons.storefront),
          title: Text(AppLocalizations.of(context).shopperApp),
          onTap: () {
            Navigator.of(context).pop();
            try {
              context.go(AppRoutes.home);
            } catch (_) {}
          },
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: Text(AppLocalizations.of(context).logout),
          onTap: () async {
            try {
              await context.read<AuthCubit>().signOut();
            } catch (_) {
              AuthSession.currentUser = null;
            }
            if (context.mounted) {
              try {
                context.go(AppRoutes.role);
              } catch (_) {}
            }
          },
        ),
      ],
    );
  }
}

String _consoleTitle(AppLocalizations l10n) =>
    AuthSession.isEmployee ? l10n.employeeConsole : l10n.adminConsole;

/// Under the name in the sidebar: "ADMIN", or the employee's role.
String _roleCaption(BuildContext context, AppUser? user) {
  if (user == null || !user.isEmployee) {
    return user?.role.toUpperCase() ?? 'ADMIN';
  }
  return EmployeeRole.resolve(
    user.employeeRole,
    user.permissions,
  ).label(AppLocalizations.of(context)).toUpperCase();
}

/// Opens [item]'s screen. Inside the protected group the password dialog comes
/// first unless the group is already unlocked.
Future<void> _openNavItem(
  BuildContext context,
  _AdminNavItemData item, {
  bool closeDrawer = false,
}) async {
  final access = StorefrontAccess.controller;
  if (item.isProtected && !access.unlocked) {
    final ok = await showStorefrontUnlockDialog(context, access);
    if (!ok || !context.mounted) return;
  }
  if (closeDrawer && context.mounted) Navigator.of(context).pop();
  if (!context.mounted) return;
  try {
    context.go(item.route);
  } catch (_) {}
}

/// Title of the password-protected group, with its lock: tap to unlock (which
/// opens the password dialog) or to lock again.
class _ProtectedGroupHeader extends StatelessWidget {
  const _ProtectedGroupHeader({required this.title, required this.padding});

  final String title;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: StorefrontAccess.controller,
      builder: (context, _) {
        final access = StorefrontAccess.controller;
        final unlocked = access.unlocked;
        return Padding(
          padding: padding,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.8,
                    ),
                  ),
                ),
              ),
              IconButton(
                key: const Key('storefront-group-lock'),
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                tooltip: unlocked
                    ? l10n.storefrontUnlockedTooltip
                    : l10n.storefrontLockTooltip,
                icon: Icon(
                  unlocked ? Icons.lock_open_rounded : Icons.lock_rounded,
                  color: unlocked ? AppColors.green.shade700 : null,
                ),
                onPressed: () {
                  if (unlocked) {
                    StorefrontAccess.confirmAndLock(context);
                  } else {
                    showStorefrontUnlockDialog(context, access);
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
