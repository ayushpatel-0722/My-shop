import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/routes/app_router.dart';
import '../services/auth_session.dart';

/// App-bar icon that takes an admin or an employee who is previewing the
/// shopper app (via "Shopper App" in their console) back to that console: the
/// admin console for an admin, the employee console (the orders pipeline) for
/// an employee.
///
/// It renders nothing for shoppers and signed-out visitors, so it can sit in
/// every shopper app bar without changing what they see.
class BackToAdminButton extends StatelessWidget {
  /// Colour of the icon; defaults to the surrounding icon theme.
  final Color? color;

  const BackToAdminButton({super.key, this.color});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AuthSession.instance,
      builder: (context, _) {
        final user = AuthSession.currentUser;
        if (user == null || !(user.isAdmin || user.isEmployee)) {
          return const SizedBox.shrink();
        }
        final l10n = AppLocalizations.of(context);
        return IconButton(
          key: const Key('back-to-admin-button'),
          tooltip: user.isEmployee ? l10n.employeeConsole : l10n.adminConsole,
          icon: Icon(Icons.admin_panel_settings_outlined, color: color),
          onPressed: () => context.go(
            user.isEmployee ? employeeHomeFor(user) : AppRoutes.admin,
          ),
        );
      },
    );
  }
}
