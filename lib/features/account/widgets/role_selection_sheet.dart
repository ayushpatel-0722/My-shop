import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/routes/app_router.dart';
import '../../../core/services/app_mode_service.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../auth/auth_cubit.dart';
import '../../checkout/cart/cart_cubit.dart';

/// Clean, responsive modal / sheet for switching application mode with strict role security.
class RoleSelectionSheet extends StatelessWidget {
  const RoleSelectionSheet({super.key});

  /// Presents the role selection sheet responsive to screen size and returns the selected AppMode.
  static Future<AppMode?> show(BuildContext context) {
    if (context.isDesktop) {
      return showDialog<AppMode>(
        context: context,
        builder: (ctx) => const Dialog(
          backgroundColor: AppColors.transparent,
          insetPadding: EdgeInsets.all(24),
          child: RoleSelectionSheet(),
        ),
      );
    }
    return showModalBottomSheet<AppMode>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => const RoleSelectionSheet(),
    );
  }

  /// Opens the role selection modal and handles authorization checks and navigation
  /// safely on the host screen context.
  static Future<void> selectAndApply(BuildContext context) async {
    final mode = await show(context);
    if (mode == null || !context.mounted) return;

    final user = AuthSession.currentUser;

    switch (mode) {
      case AppMode.shopper:
        await AppModeService.instance.setMode(AppMode.shopper);
        if (context.mounted) context.go(AppRoutes.home);
        break;

      case AppMode.admin:
        if (user == null) {
          _showAdminLoginPrompt(context);
          return;
        }
        if (user.isAdmin) {
          await AppModeService.instance.setMode(AppMode.admin);
          if (context.mounted) context.go(AppRoutes.admin);
          return;
        }
        _showAccessDeniedDialog(
          context,
          roleName: 'Administrator',
          accountInfo: user.email.isNotEmpty ? user.email : user.name,
          onSwitchAccount: () async {
            Navigator.of(context).pop();
            try {
              context.read<CartCubit>().clear();
            } catch (_) {}
            AuthSession.setActiveAddress(null);
            await context.read<AuthCubit>().signOut();
            if (context.mounted) context.push(AppRoutes.adminLogin);
          },
        );
        break;

      case AppMode.employee:
        if (user == null) {
          _showEmployeeLoginPrompt(context);
          return;
        }
        if (user.isEmployee) {
          await AppModeService.instance.setMode(AppMode.employee);
          if (context.mounted) context.go(employeeHomeFor(user));
          return;
        }
        _showAccessDeniedDialog(
          context,
          roleName: 'Employee',
          accountInfo: user.email.isNotEmpty ? user.email : user.name,
          onSwitchAccount: () async {
            Navigator.of(context).pop();
            try {
              context.read<CartCubit>().clear();
            } catch (_) {}
            AuthSession.setActiveAddress(null);
            await context.read<AuthCubit>().signOut();
            if (context.mounted) context.push(AppRoutes.employeeLogin);
          },
        );
        break;
    }
  }

  static void _showAdminLoginPrompt(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.lock_outline, color: AppColors.primary),
            AppSpacing.h10,
            Text(
              AppLocalizations.of(context).adminSignInRequired,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          AppLocalizations.of(context).adminSignInBody,
          style: const TextStyle(
            fontSize: 14,
            color: AppColors.slate600,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              context.push(AppRoutes.adminLogin);
            },
            child: Text(AppLocalizations.of(context).signInAsAdmin),
          ),
        ],
      ),
    );
  }

  static void _showEmployeeLoginPrompt(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.badge_outlined, color: AppColors.secondary),
            AppSpacing.h10,
            Text(
              AppLocalizations.of(context).employeeSignInRequired,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          AppLocalizations.of(context).employeeSignInBody,
          style: const TextStyle(
            fontSize: 14,
            color: AppColors.slate600,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.secondary,
              foregroundColor: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              context.push(AppRoutes.employeeLogin);
            },
            child: Text(AppLocalizations.of(context).signInAsStaff),
          ),
        ],
      ),
    );
  }

  static void _showAccessDeniedDialog(
    BuildContext context, {
    required String roleName,
    required String accountInfo,
    required VoidCallback onSwitchAccount,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.gpp_bad_outlined, color: AppColors.redAccent),
            AppSpacing.h10,
            Text(
              AppLocalizations.of(context).accessDeniedTitle,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          AppLocalizations.of(context).accessDeniedBody(accountInfo, roleName),
          style: const TextStyle(
            fontSize: 14,
            color: AppColors.slate600,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.slate800,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: onSwitchAccount,
            icon: const Icon(Icons.swap_horiz, size: 16),
            label: Text(AppLocalizations.of(context).switchAccount),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeMode = AppModeService.instance.currentMode;
    final isDesktop = context.isDesktop;

    return Center(
      child: Container(
        width: isDesktop ? 540 : double.infinity,
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: isDesktop
              ? BorderRadius.circular(24)
              : const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: const [
            BoxShadow(
              color: AppColors.black12,
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag Handle for Mobile
              if (!isDesktop)
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: AppColors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

              // Header Row
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.switch_account_rounded,
                      color: AppColors.primary,
                      size: 22,
                    ),
                  ),
                  AppSpacing.h14,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLocalizations.of(context).selectAppMode,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        AppSpacing.v2,
                        Text(
                          AppLocalizations.of(context).chooseWorkspace,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.slate500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: AppColors.grey),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),

              AppSpacing.v20,

              // 1. Shopper / User Role Card
              _AppModeTile(
                key: const Key('mode-tile-shopper'),
                icon: Icons.shopping_bag_outlined,
                title: AppLocalizations.of(context).roleShopperUser,
                subtitle: AppLocalizations.of(context).roleShopperDesc,
                badgeText: 'Default Experience',
                badgeColor: const Color(0xFF0F766E),
                iconBgColor: const Color(0xFFE6FFFA),
                iconColor: const Color(0xFF0F766E),
                isActive: activeMode == AppMode.shopper,
                onTap: () => Navigator.of(context).pop(AppMode.shopper),
              ),

              AppSpacing.v12,

              // 2. Admin Role Card
              _AppModeTile(
                key: const Key('mode-tile-admin'),
                icon: Icons.admin_panel_settings_outlined,
                title: AppLocalizations.of(context).admin,
                subtitle: AppLocalizations.of(context).roleAdminDesc,
                badgeText: 'Store Owners & Admins',
                badgeColor: AppColors.primary,
                iconBgColor: AppColors.primarySoft,
                iconColor: AppColors.primary,
                isActive: activeMode == AppMode.admin,
                onTap: () => Navigator.of(context).pop(AppMode.admin),
              ),

              AppSpacing.v12,

              // 3. Employee Role Card
              _AppModeTile(
                key: const Key('mode-tile-employee'),
                icon: Icons.badge_outlined,
                title: AppLocalizations.of(context).authRoleEmployee,
                subtitle: AppLocalizations.of(context).roleEmployeeDesc,
                badgeText: 'Store Staff',
                badgeColor: AppColors.secondary,
                iconBgColor: const Color(0xFFEEF2FF),
                iconColor: AppColors.secondary,
                isActive: activeMode == AppMode.employee,
                onTap: () => Navigator.of(context).pop(AppMode.employee),
              ),

              AppSpacing.v16,
              const Divider(height: 1, color: AppColors.slate100),
              AppSpacing.v8,

              Center(
                child: TextButton.icon(
                  key: const Key('open-full-role-screen-button'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.slate500,
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.push(AppRoutes.role);
                  },
                  icon: const Icon(Icons.fullscreen_rounded, size: 16),
                  label: Text(AppLocalizations.of(context).openRoleSelector),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppModeTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String badgeText;
  final Color badgeColor;
  final Color iconBgColor;
  final Color iconColor;
  final bool isActive;
  final VoidCallback onTap;

  const _AppModeTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badgeText,
    required this.badgeColor,
    required this.iconBgColor,
    required this.iconColor,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isActive ? iconBgColor.withValues(alpha: 0.35) : AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isActive ? iconColor : AppColors.slate200,
          width: isActive ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBgColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 24),
              ),
              AppSpacing.h14,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: badgeColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.v4,
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.slate500,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.h8,
              if (isActive)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: iconColor,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check,
                    size: 14,
                    color: AppColors.white,
                  ),
                )
              else
                Icon(Icons.chevron_right, color: AppColors.grey.shade400),
            ],
          ),
        ),
      ),
    );
  }
}
