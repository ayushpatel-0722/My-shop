import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../core/services/app_mode_service.dart';
import 'role_selection_sheet.dart';

/// Card displayed on the Account / Settings screen showing the active app mode
/// and giving users the option to switch between Shopper, Admin, and Employee modes.
class AccountAppModeCard extends StatelessWidget {
  const AccountAppModeCard({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppModeService.instance,
      builder: (context, _) {
        final mode = AppModeService.instance.currentMode;
        final modeName = AppModeService.instance.currentModeName;
        final modeDesc = AppModeService.instance.currentModeDescription;
        final icon = AppModeService.instance.currentModeIcon;

        Color accentColor;
        Color bgLightColor;
        switch (mode) {
          case AppMode.shopper:
            accentColor = const Color(0xFF0F766E);
            bgLightColor = const Color(0xFFF0FDFA);
            break;
          case AppMode.admin:
            accentColor = AppColors.primary;
            bgLightColor = AppColors.primarySoft;
            break;
          case AppMode.employee:
            accentColor = AppColors.secondary;
            bgLightColor = const Color(0xFFEEF2FF);
            break;
        }

        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: accentColor.withValues(alpha: 0.2),
              width: 1.2,
            ),
          ),
          color: AppColors.white,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: bgLightColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: accentColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          AppSpacing.h5,
                          Text(
                            'CURRENT MODE',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5,
                              color: accentColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            size: 12,
                            color: Color(0xFF059669),
                          ),
                          AppSpacing.h4,
                          Text(
                            'Active',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                AppSpacing.v12,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: bgLightColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: accentColor, size: 24),
                    ),
                    AppSpacing.h14,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            modeName,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          AppSpacing.v2,
                          Text(
                            modeDesc,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.slate500,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                AppSpacing.v16,
                const Divider(height: 1, color: AppColors.slate100),
                AppSpacing.v12,
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('change-mode-button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.slate800,
                      side: const BorderSide(color: AppColors.slate300),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                    onPressed: () => RoleSelectionSheet.selectAndApply(context),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    label: const Text(
                      'Change Mode',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
