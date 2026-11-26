import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/domain/employee_roles.dart';
import '../../../core/models/employee.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/modern_card.dart';
import '../admin_shell.dart';
import 'employee_role_labels.dart';

/// Employee management screen — list staff, view status & permissions, navigate to add/edit.
class AdminEmployeesScreen extends StatelessWidget {
  const AdminEmployeesScreen({super.key});

  Future<void> _confirmDelete(BuildContext context, Employee emp) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context).deleteEmployeeAccount),
        content: Text(
          AppLocalizations.of(context)
              .areYouSureYouWantToRemoveFromTheCompany(emp.name, emp.email),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(AppLocalizations.of(context).delete),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      try {
        await repo.deleteEmployee(emp.companyId, emp.id);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).employeeDeleted(emp.name),
              ),
              backgroundColor: AppColors.green.shade700,
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).failedToDeleteEmployee('$e'),
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final companyId = AuthSession.currentUser?.companyId ?? '';
    // Only the admin sees full details and may add, edit or delete. Every
    // employee role gets a short read-only list: name, role and shift.
    final isAdmin = AuthSession.isAdmin;

    return AdminShell(
      showBack: false,
      backRoute: AppRoutes.admin,
      title: AppLocalizations.of(context).employees,
      actions: [
        if (isAdmin)
          IconButton(
            icon: const Icon(Icons.person_add_outlined),
            tooltip: AppLocalizations.of(context).provisionEmployee,
            onPressed: () => context.push(AppRoutes.adminAddEmployee),
          ),
      ],
      child: StreamBuilder<List<Employee>>(
        stream: repo.employees(companyId),
        builder: (context, snap) {
          final list = snap.data ?? const <Employee>[];
          if (list.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.badge_outlined,
                    size: 64,
                    color: AppColors.grey,
                  ),
                  AppSpacing.v16,
                  Text(
                    AppLocalizations.of(context).noEmployeesProvisioned,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  AppSpacing.v8,
                  Text(
                    AppLocalizations.of(
                      context,
                    ).provisionStaffAccountsWithCustomDesignationsSalaryAndOperationalAccess,
                    style: const TextStyle(color: AppColors.grey),
                  ),
                  AppSpacing.v16,
                  if (isAdmin)
                    FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: Text(
                        AppLocalizations.of(context).provisionEmployee,
                      ),
                      onPressed: () => context.push(AppRoutes.adminAddEmployee),
                    ),
                ],
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, i) => AppSpacing.v10,
            itemBuilder: (context, i) {
              final e = list[i];
              return ModernCard(
                child: Material(
                  color: AppColors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: !isAdmin
                        ? null
                        : () => context.push(
                            AppRoutes.adminEditEmployeePath(e.id),
                            extra: e,
                          ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                backgroundColor: theme.colorScheme.primary
                                    .withValues(alpha: 0.15),
                                foregroundColor: theme.colorScheme.primary,
                                child: Text(
                                  e.name.isNotEmpty
                                      ? e.name[0].toUpperCase()
                                      : 'E',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              AppSpacing.h12,
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            e.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        AppSpacing.h8,
                                        // Shift Active status badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: e.shiftActive
                                                ? AppColors.green.withValues(
                                                    alpha: 0.15,
                                                  )
                                                : AppColors.grey.withValues(
                                                    alpha: 0.15,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Text(
                                            e.shiftActive
                                                ? AppLocalizations.of(context)
                                                      .activeShift
                                                : AppLocalizations.of(context)
                                                      .offShift,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: e.shiftActive
                                                  ? AppColors.green.shade700
                                                  : AppColors.grey,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    AppSpacing.v2,
                                    Text(
                                      isAdmin
                                          ? '${EmployeeRole.resolve(e.role, e.permissions).label(AppLocalizations.of(context))} • ${e.email}'
                                          : EmployeeRole.resolve(
                                              e.role,
                                              e.permissions,
                                            ).label(
                                              AppLocalizations.of(context),
                                            ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? AppTheme.textSecondaryDark
                                            : AppTheme.textSecondaryLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isAdmin)
                                IconButton(
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 20,
                                  ),
                                  tooltip: AppLocalizations.of(context)
                                      .editEmployee,
                                  onPressed: () => context.push(
                                    AppRoutes.adminEditEmployeePath(e.id),
                                    extra: e,
                                  ),
                                ),
                              if (isAdmin)
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 20,
                                    color: AppColors.redAccent,
                                  ),
                                  tooltip: AppLocalizations.of(context)
                                      .deleteEmployee,
                                  onPressed: () => _confirmDelete(context, e),
                                ),
                            ],
                          ),
                          if (isAdmin) ...[
                            AppSpacing.v12,
                            const Divider(height: 1),
                            AppSpacing.v10,

                            // Salary & Permissions details row
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                // Salary badge
                                if (e.salary > 0)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.currency_rupee,
                                        size: 14,
                                        color: theme.colorScheme.primary,
                                      ),
                                      Text(
                                        '${formatCurrency(e.salary)} / ${e.salaryType}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  )
                                else
                                  Text(
                                    AppLocalizations.of(context)
                                        .salaryNotSpecified,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? AppTheme.textSecondaryDark
                                          : AppTheme.textSecondaryLight,
                                    ),
                                  ),

                                // Role chip
                                Builder(
                                  builder: (context) {
                                    final role = EmployeeRole.resolve(
                                      e.role,
                                      e.permissions,
                                    );
                                    return _permissionChip(
                                      role.label(AppLocalizations.of(context)),
                                      role.color,
                                    );
                                  },
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _permissionChip(String label, MaterialColor color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: color.shade700,
        ),
      ),
    );
  }
}
