import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';

import '../../../app/routes/app_router.dart';
import '../../../core/utils/auth_guard.dart';

/// Reusable 4-item bottom navigation bar for the shopper / marketplace experience:
/// 1. Home
/// 2. Categories (All shops & shop categories)
/// 3. Orders
/// 4. Account
class MarketplaceBottomNav extends StatelessWidget {
  const MarketplaceBottomNav({
    super.key,
    required this.currentIndex,
    this.onReselect,
  });

  final int currentIndex;

  /// Called when the Home tab is tapped while Home is already the screen
  /// shown (the Home screen passes "scroll to top"). Nothing else happens.
  final VoidCallback? onReselect;

  /// Brings tab [index] to the front. Inside the tab shell that keeps the
  /// tab's own state; from a page outside it (a shop page, say) it navigates
  /// to the tab's route.
  static void _openTab(BuildContext context, int index, String route) {
    final shell = StatefulNavigationShell.maybeOf(context);
    if (shell != null) {
      // A page opened on top of a tab ("See all", a category) leaves the shell
      // still on that tab. Asking for the tab you are "on" must then bring its
      // own screen back — start the tab from its first page — rather than do
      // nothing, which made the first tap on Home appear dead.
      shell.goBranch(index, initialLocation: index == shell.currentIndex);
    } else {
      context.go(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final navBg = isDark ? const Color(0xFF0F172A) : AppColors.white;
    final borderColor = isDark ? AppColors.slate800 : const Color(0xFFECEEF1);

    return Container(
      decoration: BoxDecoration(
        color: navBg,
        border: Border(top: BorderSide(color: borderColor, width: 1)),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(30, 34, 41, 0.06),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Align(
        alignment: Alignment.center,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: NavigationBar(
            selectedIndex: currentIndex.clamp(0, 3),
            height: 64,
            elevation: 0,
            backgroundColor: navBg,
            indicatorColor: isDark
                ? const Color(0xFF332022)
                : AppColors.primarySoft,
            onDestinationSelected: (index) {
              // Tapping the tab you are on does nothing (on Home it brings the
              // page back to the top); the others are only brought to the
              // front (their screens were kept alive), so they show what they
              // already have instead of starting again.
              if (index == currentIndex) {
                if (index == 0) onReselect?.call();
                return;
              }
              switch (index) {
                case 0:
                  _openTab(context, 0, AppRoutes.home);
                case 1:
                  _openTab(context, 1, AppRoutes.categories);
                case 2:
                  AuthGuard.runWithAuth(
                    context,
                    message: 'Please log in to view your orders.',
                    onAuthenticated: () =>
                        _openTab(context, 2, AppRoutes.orders),
                  );
                case 3:
                  _openTab(context, 3, AppRoutes.account);
              }
            },
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home, color: AppColors.primary),
                label: AppLocalizations.of(context).home,
              ),
              NavigationDestination(
                icon: const Icon(Icons.grid_view_outlined),
                selectedIcon: const Icon(
                  Icons.grid_view_rounded,
                  color: AppColors.primary,
                ),
                label: AppLocalizations.of(context).categories,
              ),
              NavigationDestination(
                icon: const Icon(Icons.receipt_long_outlined),
                selectedIcon: const Icon(
                  Icons.receipt_long_rounded,
                  color: AppColors.primary,
                ),
                label: AppLocalizations.of(context).orders,
              ),
              NavigationDestination(
                icon: const Icon(Icons.person_outline),
                selectedIcon: const Icon(
                  Icons.person,
                  color: AppColors.primary,
                ),
                label: AppLocalizations.of(context).account,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
