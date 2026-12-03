import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/app/l10n/locale_cubit.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../app/routes/app_router.dart';
import '../../app/theme/app_theme.dart';
import '../../core/services/auth_session.dart';
import '../../core/utils/auth_guard.dart';
import '../../core/utils/responsive_extensions.dart';
import '../../core/widgets/back_to_admin_button.dart';
import '../auth/auth_cubit.dart';
import '../auth/widgets/auth_bottom_sheet.dart';
import '../checkout/cart/cart_cubit.dart';
import '../marketplace/widgets/app_bar_cart_button.dart';
import '../marketplace/widgets/location_picker_sheet.dart';
import '../marketplace/widgets/marketplace_bottom_nav.dart';
import '../marketplace/widgets/web_header.dart';
import 'account_stat_cards.dart';

/// Full-screen Account/Profile screen with AppBar and MarketplaceBottomNav.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  /// Opens the liked-products list (after login, for a guest).
  void _openLiked(BuildContext context) {
    AuthGuard.runWithAuth(
      context,
      message: AppLocalizations.of(context).favLoginRequired,
      onAuthenticated: () => context.push(AppRoutes.favorites),
    );
  }

  /// Display name of a supported language code (shown in its own script).
  static String _languageName(String code) {
    switch (code) {
      case 'hi':
        return 'हिन्दी (Hindi)';
      case 'gu':
        return 'ગુજરાતી (Gujarati)';
      default:
        return 'English';
    }
  }

  Widget _sectionHeader(
    BuildContext context,
    String title, {
    VoidCallback? onViewAll,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          if (onViewAll != null)
            TextButton(
              onPressed: onViewAll,
              child: Text(
                AppLocalizations.of(context).view,
                style: const TextStyle(color: AppColors.primary),
              ),
            ),
        ],
      ),
    );
  }

  /// Back to the role selection screen. A signed-in shopper has to be signed
  /// out first (the router keeps signed-in users off the login screens), so
  /// that case asks for confirmation.
  Future<void> _switchRole(
    BuildContext context,
    AuthCubit authCubit,
    bool signedIn,
  ) async {
    if (signedIn) {
      final l10n = AppLocalizations.of(context);
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.switchRole),
          content: Text(l10n.switchRoleConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const Key('switch-role-confirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.continueLabel),
            ),
          ],
        ),
      );
      if (ok != true) return;
      await authCubit.signOut();
      if (context.mounted) {
        try {
          context.read<CartCubit>().clear();
        } catch (_) {}
        AuthSession.setActiveAddress(null);
      }
    }
    if (context.mounted) context.go(AppRoutes.role);
  }

  @override
  Widget build(BuildContext context) {
    final authCubit = context.watch<AuthCubit>();
    final user = authCubit.currentUser;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          context.go(AppRoutes.home);
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.backgroundLight,
        appBar: context.isDesktop
            ? const PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: WebHeader(currentIndex: 3),
              )
            : AppBar(
                title: Text(
                  AppLocalizations.of(context).account,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 19,
                  ),
                ),
                automaticallyImplyLeading: false,
                backgroundColor: AppColors.white,
                elevation: 0,
                scrolledUnderElevation: 1,
                actions: const [
                  BackToAdminButton(),
                  AppBarCartButton(),
                  AppSpacing.h8,
                ],
              ),
        body: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: context.isDesktop ? 24 : 16,
            vertical: 16,
          ),
          children: [
            // Reads the user's own details when this screen opens.
            const _ProfileRefresher(),

            // Profile overview
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFF0F2F5)),
                boxShadow: const [
                  BoxShadow(
                    color: Color.fromRGBO(0, 0, 0, 0.03),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: AppColors.primarySoft,
                    child: Text(
                      user != null && user.name.isNotEmpty
                          ? user.name[0].toUpperCase()
                          : 'G',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  AppSpacing.h14,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name ?? 'Guest Customer',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        AppSpacing.v4,
                        Text(
                          user?.email.isNotEmpty == true
                              ? user!.email
                              : (user?.mobileNumber.isNotEmpty == true
                                    ? user!.mobileNumber
                                    : 'Sign in to sync your cart and orders'),
                          style: const TextStyle(
                            color: AppColors.gray500,
                            fontSize: 13,
                          ),
                        ),
                        if (user != null &&
                            user.email.isNotEmpty &&
                            user.mobileNumber.isNotEmpty) ...[
                          AppSpacing.v2,
                          Text(
                            user.mobileNumber,
                            key: const Key('account-mobile'),
                            style: const TextStyle(
                              color: AppColors.gray500,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        AppSpacing.v8,
                        if (user == null)
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 0,
                            ),
                            onPressed: () => AuthBottomSheet.show(context),
                            icon: const Icon(Icons.login, size: 16),
                            label: Text(
                              AppLocalizations.of(context).signIn,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.symmetric(
                              vertical: 4,
                              horizontal: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFFAF5),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              AppLocalizations.of(context).verifiedMember,
                              style: const TextStyle(
                                color: AppColors.success,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            AppSpacing.v14,

            // Orders / Vouchers / Saved: live counts, each opens its screen.
            AccountStatCards(userId: user?.id),

            AppSpacing.v16,

            _sectionHeader(context, 'My Activity'),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
              color: AppColors.white,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.receipt_long_outlined,
                      color: AppColors.primary,
                    ),
                    title: Text(AppLocalizations.of(context).myOrders),
                    subtitle: Text(
                      AppLocalizations.of(context).ordersTrackingStatus,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      AuthGuard.runWithAuth(
                        context,
                        message: 'Please log in to view your orders.',
                        onAuthenticated: () {
                          context.go(AppRoutes.orders);
                        },
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    key: const Key('account-liked-products'),
                    leading: const Icon(
                      Icons.favorite_border_rounded,
                      color: AppColors.primary,
                    ),
                    title: Text(
                      AppLocalizations.of(context).likedProductsTitle,
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context).likedProductsSubtitle,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openLiked(context),
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: const Icon(
                      Icons.notifications_none,
                      color: AppColors.secondary,
                    ),
                    title: Text(
                      AppLocalizations.of(context).notificationCentre,
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context).orderUpdatesPromoAlerts,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => AuthGuard.runWithAuth(
                      context,
                      message: AppLocalizations.of(context)
                          .loginToViewNotifications,
                      onAuthenticated: () =>
                          context.push(AppRoutes.notifications),
                    ),
                  ),
                ],
              ),
            ),

            if (user != null && (user.isAdmin || user.isEmployee)) ...[
              AppSpacing.v14,
              _sectionHeader(context, 'Portals & Admin'),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
                color: AppColors.white,
                child: Column(
                  children: [
                    if (user.isAdmin)
                      ListTile(
                        leading: const Icon(
                          Icons.admin_panel_settings_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(
                          AppLocalizations.of(context).adminDashboard,
                        ),
                        subtitle: Text(
                          AppLocalizations.of(context)
                              .manageProductsCategoriesOrders,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.go(AppRoutes.admin),
                      ),
                    if (user.isAdmin && user.isEmployee)
                      const Divider(height: 1, indent: 56),
                    if (user.isEmployee)
                      ListTile(
                        leading: const Icon(
                          Icons.badge_outlined,
                          color: AppColors.secondary,
                        ),
                        title: Text(
                          AppLocalizations.of(context).employeePortal,
                        ),
                        subtitle: Text(
                          AppLocalizations.of(context)
                              .packingOrderQueueFulfillment,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.go(AppRoutes.employeeLogin),
                      ),
                  ],
                ),
              ),
            ],

            AppSpacing.v14,
            _sectionHeader(context, 'Account Settings'),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
              color: AppColors.white,
              child: Column(
                children: [
                  if (user != null) ...[
                    ListTile(
                      key: const Key('account-edit-profile'),
                      leading: const Icon(Icons.person_outline),
                      title: Text(AppLocalizations.of(context).editProfile),
                      // The name, from the signed-in profile: it follows an edit
                      // at once, as this screen watches the same user.
                      subtitle: Text(
                        user.name.trim().isNotEmpty
                            ? user.name
                            : AppLocalizations.of(context).editProfileSubtitle,
                        key: const Key('account-settings-name'),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(AppRoutes.editProfile),
                    ),
                    const Divider(height: 1, indent: 56),
                  ],
                  BlocBuilder<LocaleCubit, Locale>(
                    builder: (context, locale) {
                      return ListTile(
                        leading: const Icon(Icons.language_outlined),
                        title: Text(
                          AppLocalizations.of(context).selectLanguage,
                        ),
                        subtitle: Text(_languageName(locale.languageCode)),
                        trailing: DropdownButton<String>(
                          value: locale.languageCode,
                          underline: const SizedBox.shrink(),
                          items: const [
                            DropdownMenuItem(
                              value: 'en',
                              child: Text('English'),
                            ),
                            DropdownMenuItem(
                              value: 'hi',
                              child: Text('हिन्दी (Hindi)'),
                            ),
                            DropdownMenuItem(
                              value: 'gu',
                              child: Text('ગુજરાતી (Gujarati)'),
                            ),
                          ],
                          onChanged: (code) {
                            if (code != null) {
                              context.read<LocaleCubit>().setByCode(code);
                            }
                          },
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(AppLocalizations.of(context).savedAddresses2),
                    subtitle: user != null && user.addresses.isNotEmpty
                        ? Text(
                            AppLocalizations.of(context).msg3(
                              user.defaultAddress?.label ??
                                  AppLocalizations.of(context).default2,
                              user.defaultAddress?.shortLocation ??
                                  user.defaultAddress?.formattedAddress ??
                                  '',
                              '${user.addresses.length}',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : Text(
                            AppLocalizations.of(context)
                                .manageDeliveryLocations03,
                          ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      AuthGuard.runWithAuth(
                        context,
                        message:
                            'Please log in to manage your saved addresses.',
                        onAuthenticated: () {
                          LocationPickerSheet.show(context);
                        },
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: const Icon(Icons.help_outline),
                    title: Text(AppLocalizations.of(context).helpSupport),
                    subtitle: Text(
                      AppLocalizations.of(context)
                          .faqsCustomerHelplineQueryForm,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(AppRoutes.helpSupport),
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    key: const Key('switch-role-tile'),
                    leading: const Icon(Icons.swap_horiz),
                    title: Text(AppLocalizations.of(context).switchRole),
                    subtitle: Text(
                      AppLocalizations.of(context).switchRoleSubtitle,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _switchRole(context, authCubit, user != null),
                  ),
                ],
              ),
            ),

            AppSpacing.v20,
            if (user != null)
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primarySoft,
                  foregroundColor: AppColors.primary,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () async {
                  await authCubit.signOut();
                  if (context.mounted) {
                    try {
                      context.read<CartCubit>().clear();
                    } catch (_) {}
                    AuthSession.setActiveAddress(null);
                    context.go(AppRoutes.home);
                  }
                },
                icon: const Icon(Icons.logout),
                label: Text(
                  AppLocalizations.of(context).logOut,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
            AppSpacing.v32,
          ],
        ),
        bottomNavigationBar: context.isDesktop
            ? null
            : const MarketplaceBottomNav(currentIndex: 3),
      ),
    );
  }
}

/// Asks [AuthCubit] to read the signed-in user's own account details once,
/// when the screen it sits in opens (the screen follows the cubit, so the
/// name and mobile number appear as soon as they arrive).
class _ProfileRefresher extends StatefulWidget {
  const _ProfileRefresher();

  @override
  State<_ProfileRefresher> createState() => _ProfileRefresherState();
}

class _ProfileRefresherState extends State<_ProfileRefresher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        context.read<AuthCubit>().refreshProfile();
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
