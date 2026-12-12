import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_constants.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/utils/auth_guard.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/back_to_admin_button.dart';
import '../../checkout/cart/cart_cubit.dart';
import 'location_picker_sheet.dart';

/// Sticky desktop web header (≥1024 px).
///
/// Layout: [Logo | Location] ── [Search bar] ── [Nav links | Cart | Account]
///
/// Hidden on mobile/tablet — use [MarketplaceBottomNav] there.
class WebHeader extends StatefulWidget {
  /// 0=Home, 1=Categories, 2=Orders, 3=Account, –1=none
  final int currentIndex;

  /// Called when Home is tapped while Home is already the page shown (the Home
  /// screen passes "scroll to top"), instead of going to Home again.
  final VoidCallback? onHomeReselect;

  const WebHeader({
    super.key,
    this.currentIndex = -1,
    this.onHomeReselect,
    this.searchController,
    this.onSearchChanged,
    this.onSearchSubmitted,
    this.onSearchCleared,
    this.searchHintText,
    this.searchFieldKey,
    this.autofocusSearch = false,
  });

  /// Optional external controller (e.g. from [SearchScreen]) so the page and
  /// header share one single search field without duplicating inputs.
  final TextEditingController? searchController;
  final ValueChanged<String>? onSearchChanged;
  final ValueChanged<String>? onSearchSubmitted;
  final VoidCallback? onSearchCleared;
  final String? searchHintText;
  final Key? searchFieldKey;
  final bool autofocusSearch;

  @override
  State<WebHeader> createState() => _WebHeaderState();
}

class _WebHeaderState extends State<WebHeader> {
  final _ownSearchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searchFocused = false;
  GoRouterDelegate? _routerDelegate;
  String? _lastRouterPath;

  TextEditingController get _searchCtrl =>
      widget.searchController ?? _ownSearchCtrl;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() {
      setState(() => _searchFocused = _searchFocus.hasFocus);
    });
  }

  String? _readRouterPath() {
    final delegate = _routerDelegate;
    if (delegate == null) return null;
    try {
      return delegate.state.uri.path;
    } catch (_) {
      return null;
    }
  }

  void _onRouterChanged() {
    if (!mounted || widget.searchController != null) return;
    final nextPath = _readRouterPath();
    if (nextPath == null) return;
    final prevPath = _lastRouterPath;
    _lastRouterPath = nextPath;
    // Clear stale local query once navigation settles on a non-search route
    // (for example, after clearing search on SearchScreen and tapping Home/logo).
    if (prevPath != nextPath &&
        nextPath != AppRoutes.search &&
        _ownSearchCtrl.text.isNotEmpty) {
      _ownSearchCtrl.clear();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.searchController != null) return;
    try {
      final delegate = GoRouter.maybeOf(context)?.routerDelegate;
      if (delegate != null && delegate != _routerDelegate) {
        _routerDelegate?.removeListener(_onRouterChanged);
        _routerDelegate = delegate;
        _routerDelegate!.addListener(_onRouterChanged);
        _lastRouterPath = _readRouterPath();
      }
      final state = GoRouterState.of(context);
      if (state.uri.path == AppRoutes.search) {
        final q =
            state.uri.queryParameters['q'] ??
            state.uri.queryParameters['query'] ??
            '';
        if (q.isNotEmpty && _searchCtrl.text != q && !_searchFocus.hasFocus) {
          _searchCtrl.text = q;
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _routerDelegate?.removeListener(_onRouterChanged);
    _ownSearchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _submitSearch(String query) {
    if (widget.onSearchSubmitted != null) {
      widget.onSearchSubmitted!(query);
      _searchFocus.unfocus();
      return;
    }
    final q = query.trim();
    String currentPath = '';
    try {
      currentPath = GoRouterState.of(context).uri.path;
    } catch (_) {}
    final isAlreadyOnSearch = currentPath == AppRoutes.search;

    if (q.isEmpty) {
      if (!isAlreadyOnSearch) {
        context.push(AppRoutes.search);
      }
    } else {
      final target = '${AppRoutes.search}?q=${Uri.encodeComponent(q)}';
      if (isAlreadyOnSearch) {
        context.go(target);
      } else {
        context.push(target);
      }
    }
    _searchFocus.unfocus();
  }

  Future<void> _openAddressPicker(BuildContext context) async {
    await LocationPickerSheet.show(context);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Only show on desktop
    if (!context.isDesktop) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);

    final bg = isDark ? const Color(0xFF0F172A) : AppColors.white;
    final border = isDark ? AppColors.slate800 : AppColors.gray200;
    const accent = AppColors.primary;

    return ListenableBuilder(
      listenable: AuthSession.instance,
      builder: (context, _) {
        final user = AuthSession.currentUser;
        final address = AuthSession.activeAddress;
        final locationLabel = address != null
            ? (address.shortLocation.isNotEmpty
                  ? address.shortLocation
                  : address.label.isNotEmpty
                  ? address.label
                  : address.name)
            : null;

        return Container(
          decoration: BoxDecoration(
            color: bg,
            border: Border(bottom: BorderSide(color: border, width: 1)),
            boxShadow: [
              BoxShadow(
                color: AppColors.black.withValues(alpha: isDark ? 0.3 : 0.06),
                blurRadius: 12,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 64,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.isDesktop ? 24 : 16,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 1100;
                    return Row(
                      children: [
                        // ── Left: Logo + Location ───────────────────────────
                        _LogoSection(
                          locationLabel: locationLabel,
                          isDark: isDark,
                          compact: compact,
                          onLogoTap: () => context.go(AppRoutes.home),
                          onLocationTap: () => _openAddressPicker(context),
                        ),

                        if (compact) AppSpacing.h8 else AppSpacing.h20,

                        // ── Center: Search bar (fluid full-width) ─────────────
                        Expanded(
                          child: _SearchBar(
                            controller: _searchCtrl,
                            focusNode: _searchFocus,
                            focused: _searchFocused,
                            isDark: isDark,
                            l10n: l10n,
                            fieldKey: widget.searchFieldKey,
                            hintText: widget.searchHintText,
                            autofocus: widget.autofocusSearch,
                            onChanged: widget.onSearchChanged,
                            onClear: widget.onSearchCleared,
                            onSubmit: _submitSearch,
                          ),
                        ),

                        if (compact) AppSpacing.h8 else AppSpacing.h20,

                        // Admins previewing the shopper app get a way back.
                        const BackToAdminButton(),

                        // ── Right: Nav links + Cart + Account ───────────────
                        _NavActions(
                          currentIndex: widget.currentIndex,
                          onHomeReselect: widget.onHomeReselect,
                          user: user,
                          isDark: isDark,
                          accent: accent,
                          l10n: l10n,
                          compact: compact,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Logo + Location pill
// ---------------------------------------------------------------------------
class _LogoSection extends StatelessWidget {
  const _LogoSection({
    required this.locationLabel,
    required this.isDark,
    required this.onLogoTap,
    required this.onLocationTap,
    this.compact = false,
  });

  final String? locationLabel;
  final bool isDark;
  final VoidCallback onLogoTap;
  final VoidCallback onLocationTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Branded Logo Image + App/Store Name (navigates Home)
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: InkWell(
            key: const Key('web-header-logo-button'),
            borderRadius: BorderRadius.circular(8),
            onTap: onLogoTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    key: const Key('web-header-app-logo'),
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/images/app_logo.png',
                      width: 38,
                      height: 38,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) => Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.storefront,
                          color: AppColors.white,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                  if (compact) AppSpacing.h6 else AppSpacing.h10,
                  Text(
                    AppConstants.appName,
                    key: const Key('web-header-app-name'),
                    style: TextStyle(
                      fontSize: compact ? 17 : 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.primary,
                      letterSpacing: -0.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Location pill (independent clickable trigger for Address Selection)
        if (locationLabel != null) ...[
          if (compact) AppSpacing.h8 else AppSpacing.h12,
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: InkWell(
              key: const Key('web-header-location-button'),
              borderRadius: BorderRadius.circular(20),
              onTap: onLocationTap,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.slate800 : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark ? AppColors.slate700 : AppColors.gray200,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.location_on,
                      size: 13,
                      color: AppColors.primary,
                    ),
                    AppSpacing.h4,
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: compact ? 86 : 120),
                      child: Text(
                        locationLabel!,
                        key: const Key('web-header-location-text'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: isDark
                              ? AppColors.slate300
                              : const Color(0xFF374151),
                        ),
                      ),
                    ),
                    AppSpacing.h2,
                    Icon(
                      Icons.keyboard_arrow_down,
                      key: const Key('web-header-location-dropdown'),
                      size: 14,
                      color: isDark ? AppColors.slate400 : AppColors.gray500,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Search bar
// ---------------------------------------------------------------------------
class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.focused,
    required this.isDark,
    required this.l10n,
    required this.onSubmit,
    this.fieldKey,
    this.hintText,
    this.autofocus = false,
    this.onChanged,
    this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool focused;
  final bool isDark;
  final AppLocalizations l10n;
  final void Function(String) onSubmit;
  final Key? fieldKey;
  final String? hintText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final borderColor = focused
        ? AppColors.primary
        : isDark
        ? AppColors.slate700
        : AppColors.slate200;

    final fillColor = focused
        ? (isDark ? const Color(0xFF1E293B) : AppColors.white)
        : (isDark ? AppColors.slate800 : AppColors.slate50);

    return LayoutBuilder(
      builder: (context, constraints) {
        final showButtonText = constraints.maxWidth >= 280;
        final showLeadingIcon = constraints.maxWidth >= 140;
        return AnimatedContainer(
          key: const Key('web-header-search-bar'),
          duration: const Duration(milliseconds: 180),
          height: 46,
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor, width: focused ? 1.5 : 1),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : [
                    BoxShadow(
                      color: AppColors.black.withValues(
                        alpha: isDark ? 0.15 : 0.03,
                      ),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ],
          ),
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, val, _) {
              final hasText = val.text.trim().isNotEmpty;

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (showLeadingIcon)
                    Padding(
                      padding: const EdgeInsets.only(left: 16, right: 10),
                      child: Icon(
                        Icons.search_rounded,
                        color: focused
                            ? AppColors.primary
                            : (isDark
                                  ? AppColors.slate400
                                  : AppColors.slate500),
                        size: 20,
                      ),
                    )
                  else
                    AppSpacing.h16,
                  Expanded(
                    child: TextField(
                      key: fieldKey,
                      controller: controller,
                      focusNode: focusNode,
                      autofocus: autofocus,
                      textInputAction: TextInputAction.search,
                      textAlignVertical: TextAlignVertical.center,
                      onChanged: onChanged,
                      onSubmitted: onSubmit,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: isDark
                            ? AppColors.white
                            : const Color(0xFF111827),
                      ),
                      decoration: InputDecoration(
                        hintText:
                            hintText ?? l10n.searchProductsCategoriesOrStores,
                        hintStyle: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                          color: isDark
                              ? AppColors.slate400
                              : AppColors.slate400,
                        ),
                        filled: false,
                        fillColor: Colors.transparent,
                        hoverColor: Colors.transparent,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 11,
                        ),
                      ),
                    ),
                  ),
                  AppSpacing.h4,
                  if (hasText)
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: isDark ? AppColors.slate400 : AppColors.slate500,
                      ),
                      tooltip: 'Clear',
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(28, 28),
                      ),
                      onPressed: () {
                        if (onClear != null) {
                          onClear!();
                        } else {
                          controller.clear();
                        }
                      },
                    ),
                  Padding(
                    padding: const EdgeInsets.only(
                      left: 4,
                      top: 4,
                      right: 5,
                      bottom: 4,
                    ),
                    child: Material(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        key: const Key('web-header-search-submit'),
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => onSubmit(controller.text),
                        child: Container(
                          height: 34,
                          padding: EdgeInsets.symmetric(
                            horizontal: showButtonText ? 14 : 11,
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                showButtonText
                                    ? Icons.search_rounded
                                    : Icons.arrow_forward_rounded,
                                color: AppColors.white,
                                size: 17,
                              ),
                              if (showButtonText) ...[
                                AppSpacing.h6,
                                Text(
                                  l10n.search,
                                  style: const TextStyle(
                                    color: AppColors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Nav actions (Home, Categories, Orders, Notifications, Cart, Account)
// ---------------------------------------------------------------------------
class _NavActions extends StatelessWidget {
  const _NavActions({
    required this.currentIndex,
    this.onHomeReselect,
    required this.user,
    required this.isDark,
    required this.accent,
    required this.l10n,
    this.compact = false,
  });

  final int currentIndex;
  final VoidCallback? onHomeReselect;
  final dynamic user;
  final bool isDark;
  final Color accent;
  final AppLocalizations l10n;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final labelColor = isDark ? AppColors.slate300 : const Color(0xFF374151);
    final activeColor = accent;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _NavItem(
          icon: Icons.home_outlined,
          activeIcon: Icons.home,
          label: l10n.home,
          isActive: currentIndex == 0,
          labelColor: labelColor,
          activeColor: activeColor,
          isDark: isDark,
          compact: compact,
          onTap: () {
            if (currentIndex == 0 && onHomeReselect != null) {
              onHomeReselect!();
            } else {
              context.go(AppRoutes.home);
            }
          },
        ),
        _NavItem(
          icon: Icons.grid_view_outlined,
          activeIcon: Icons.grid_view_rounded,
          label: l10n.categories,
          isActive: currentIndex == 1,
          labelColor: labelColor,
          activeColor: activeColor,
          isDark: isDark,
          compact: compact,
          onTap: () => context.go(AppRoutes.categories),
        ),
        _NavItem(
          icon: Icons.receipt_long_outlined,
          activeIcon: Icons.receipt_long_rounded,
          label: l10n.orders,
          isActive: currentIndex == 2,
          labelColor: labelColor,
          activeColor: activeColor,
          isDark: isDark,
          compact: compact,
          onTap: () => AuthGuard.runWithAuth(
            context,
            message: 'Please log in to view your orders.',
            onAuthenticated: () => context.go(AppRoutes.orders),
          ),
        ),
        AppSpacing.h4,

        // Notifications icon
        _NotificationButton(isDark: isDark),

        // Cart with badge
        _CartButton(isDark: isDark, accent: accent),

        AppSpacing.h4,

        // Account avatar / login
        _AccountButton(user: user, isDark: isDark, accent: accent),
      ],
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.labelColor,
    required this.activeColor,
    required this.isDark,
    required this.onTap,
    this.compact = false,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final Color labelColor;
  final Color activeColor;
  final bool isDark;
  final VoidCallback onTap;
  final bool compact;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.isActive
        ? widget.activeColor
        : _hovered
        ? widget.activeColor.withValues(alpha: 0.8)
        : widget.labelColor;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: Tooltip(
          message: widget.compact ? widget.label : '',
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 8 : 12,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: widget.isActive
                  ? widget.activeColor.withValues(alpha: 0.08)
                  : _hovered
                  ? (widget.isDark
                        ? AppColors.white.withValues(alpha: 0.05)
                        : AppColors.black.withValues(alpha: 0.04))
                  : AppColors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.isActive ? widget.activeIcon : widget.icon,
                  color: color,
                  size: 20,
                ),
                if (!widget.compact) ...[
                  AppSpacing.v2,
                  Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: widget.isActive
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationButton extends StatefulWidget {
  const _NotificationButton({required this.isDark});
  final bool isDark;

  @override
  State<_NotificationButton> createState() => _NotificationButtonState();
}

class _NotificationButtonState extends State<_NotificationButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => AuthGuard.runWithAuth(
          context,
          message: AppLocalizations.of(context).loginToViewNotifications,
          onAuthenticated: () => context.push(AppRoutes.notifications),
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: _hovered
                ? (widget.isDark
                      ? AppColors.white.withValues(alpha: 0.06)
                      : AppColors.black.withValues(alpha: 0.04))
                : AppColors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          alignment: Alignment.center,
          child: Badge(
            smallSize: 7,
            backgroundColor: AppColors.primary,
            child: Icon(
              Icons.notifications_outlined,
              size: 22,
              color: widget.isDark
                  ? AppColors.slate300
                  : const Color(0xFF374151),
            ),
          ),
        ),
      ),
    );
  }
}

class _CartButton extends StatefulWidget {
  const _CartButton({required this.isDark, required this.accent});
  final bool isDark;
  final Color accent;

  @override
  State<_CartButton> createState() => _CartButtonState();
}

class _CartButtonState extends State<_CartButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CartCubit, CartState>(
      builder: (context, state) {
        final count = state.totalItems;
        return MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () {
              if (AuthSession.currentUser == null) {
                AuthGuard.runWithAuth(
                  context,
                  message: 'Please log in to view your cart.',
                  onAuthenticated: () => context.push(AppRoutes.cart),
                );
              } else {
                context.push(AppRoutes.cart);
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _hovered
                    ? widget.accent.withValues(alpha: 0.08)
                    : AppColors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _hovered
                      ? widget.accent.withValues(alpha: 0.3)
                      : AppColors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Badge(
                    isLabelVisible: count > 0,
                    label: Text(
                      '$count',
                      style: const TextStyle(
                        color: AppColors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    backgroundColor: widget.accent,
                    child: Icon(
                      Icons.shopping_cart_outlined,
                      size: 22,
                      color: widget.isDark
                          ? AppColors.slate300
                          : const Color(0xFF374151),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AccountButton extends StatefulWidget {
  const _AccountButton({
    required this.user,
    required this.isDark,
    required this.accent,
  });
  final dynamic user;
  final bool isDark;
  final Color accent;

  @override
  State<_AccountButton> createState() => _AccountButtonState();
}

class _AccountButtonState extends State<_AccountButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final firstName = user != null && (user.name as String).isNotEmpty
        ? (user.name as String).split(' ').first
        : null;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => context.go(AppRoutes.account),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: _hovered
                ? (widget.isDark
                      ? AppColors.white.withValues(alpha: 0.06)
                      : AppColors.black.withValues(alpha: 0.04))
                : AppColors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Avatar circle
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: user != null
                      ? widget.accent.withValues(alpha: 0.12)
                      : (widget.isDark
                            ? AppColors.slate800
                            : const Color(0xFFF3F4F6)),
                  border: Border.all(
                    color: user != null
                        ? widget.accent.withValues(alpha: 0.3)
                        : (widget.isDark
                              ? AppColors.slate700
                              : const Color(0xFFD1D5DB)),
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: user != null
                    ? Text(
                        (user.name as String).isNotEmpty
                            ? (user.name as String)[0].toUpperCase()
                            : 'U',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: widget.accent,
                        ),
                      )
                    : Icon(
                        Icons.person_outline,
                        size: 16,
                        color: widget.isDark
                            ? AppColors.slate400
                            : AppColors.gray500,
                      ),
              ),
              AppSpacing.h6,
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user != null ? 'Hi, ${firstName ?? 'User'}' : 'Sign In',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: widget.isDark
                          ? AppColors.white
                          : const Color(0xFF111827),
                    ),
                  ),
                  Text(
                    user != null ? 'My Account' : 'or Sign Up',
                    style: TextStyle(
                      fontSize: 10,
                      color: widget.isDark
                          ? AppColors.slate500
                          : AppColors.gray400,
                    ),
                  ),
                ],
              ),
              AppSpacing.h2,
              Icon(
                Icons.keyboard_arrow_down,
                size: 14,
                color: widget.isDark ? AppColors.slate500 : AppColors.gray400,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
