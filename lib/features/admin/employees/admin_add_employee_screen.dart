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
import '../../../core/widgets/modern_button.dart';
import '../../../core/widgets/modern_card.dart';
import '../../../core/widgets/submission_loading_overlay.dart';
import 'employee_role_labels.dart';

/// Screen for creating and editing an Employee (Section 6.3 & 17.1).
///
/// Features:
/// - Create mode: fresh form, auto-assigned companyId from session.
/// - Edit mode: pre-filled fields, preserves employee ID.
/// - Required fields validation:
///   - `name`: Full name of staff member.
///   - `email`: Login email.
///   - `password`: Required on create, optional on update.
///   - `role`: Designation (Picker, Manufacturer, Manager, Dispatcher, etc.).
///   - `gender`: male | female | other.
///   - `dob`: Date of birth.
///   - `address`: Residential address.
///   - `details`: Notes, emergency contact, qualifications.
///   - `salary` & `salaryType`: Monthly or yearly compensation.
///   - `shiftActive`: Gates login to scheduled hours.
///   - `permissions`: Granular map (canPack, canDispatch, canManageInventory, canViewReports).
///   - `companyId`: Auto-assigned from admin session, read-only.
class AdminAddEmployeeScreen extends StatefulWidget {
  final Employee? employee;
  final String? employeeId;

  const AdminAddEmployeeScreen({super.key, this.employee, this.employeeId});

  @override
  State<AdminAddEmployeeScreen> createState() => _AdminAddEmployeeScreenState();
}

class _AdminAddEmployeeScreenState extends State<AdminAddEmployeeScreen> {
  final _formKey = GlobalKey<FormState>();

  // Controllers
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();
  final _salaryCtrl = TextEditingController();

  // State values
  String _companyId = '';
  String _companyName = '';
  String _gender = 'male';
  DateTime? _selectedDob;
  String _salaryType = 'monthly'; // 'monthly' | 'yearly'
  bool _shiftActive = true;
  bool _isSaving = false;
  bool _isLoadingEmployee = false;
  String? _loadedEmployeeId;

  EmployeeRole _employeeRole = EmployeeRole.orderPacker;

  bool get isEditMode => widget.employee != null || widget.employeeId != null;

  @override
  void initState() {
    super.initState();
    final sessionCompanyId = AuthSession.currentUser?.companyId ?? '';
    final sessionCompanyName = AuthSession.currentUser?.companyName ?? '';
    _companyId = sessionCompanyId;
    _companyName = sessionCompanyName;

    if (_companyName.isEmpty && _companyId.isNotEmpty) {
      _loadCompanyName(_companyId);
    }

    if (widget.employee != null) {
      _initFromEmployee(widget.employee!);
    } else if (widget.employeeId != null && widget.employeeId!.isNotEmpty) {
      _loadEmployeeById(widget.employeeId!);
    }
  }

  Future<void> _loadCompanyName(String cid) async {
    try {
      final comp = await repo.company(cid);
      if (comp != null && comp.name.isNotEmpty && mounted) {
        setState(() => _companyName = comp.name);
      }
    } catch (_) {}
  }

  void _initFromEmployee(Employee emp) {
    _loadedEmployeeId = emp.id;
    _nameCtrl.text = emp.name;
    _emailCtrl.text = emp.email;
    _addressCtrl.text = emp.address;
    _detailsCtrl.text = emp.details;
    _salaryCtrl.text = emp.salary > 0 ? emp.salary.toStringAsFixed(0) : '';
    _gender = (emp.gender.isNotEmpty) ? emp.gender.toLowerCase() : 'male';
    _salaryType = emp.salaryType.isNotEmpty ? emp.salaryType : 'monthly';
    _shiftActive = emp.shiftActive;

    if (emp.dob != null && emp.dob!.isNotEmpty) {
      try {
        _selectedDob = DateTime.tryParse(emp.dob!);
      } catch (_) {}
    }

    _employeeRole = EmployeeRole.resolve(emp.role, emp.permissions);

    if (emp.companyId.isNotEmpty) {
      _companyId = emp.companyId;
    }
  }

  Future<void> _loadEmployeeById(String id) async {
    setState(() => _isLoadingEmployee = true);
    try {
      final emp = await repo.employee(id, companyId: _companyId);
      if (emp != null && mounted) {
        _initFromEmployee(emp);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingEmployee = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _addressCtrl.dispose();
    _detailsCtrl.dispose();
    _salaryCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDob ?? DateTime(now.year - 22, now.month, now.day),
      firstDate: DateTime(1950),
      lastDate: DateTime(now.year - 14, now.month, now.day),
    );
    if (picked != null) {
      setState(() => _selectedDob = picked);
    }
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    if (_companyId.isEmpty) {
      final sessionCompany = AuthSession.currentUser?.companyId ?? '';
      if (sessionCompany.isNotEmpty) {
        _companyId = sessionCompany;
      } else {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).noCompanyScopeFoundForCurrentAdmin,
            ),
          ),
        );
        return;
      }
    }

    final empId =
        _loadedEmployeeId ?? widget.employee?.id ?? widget.employeeId ?? '';

    setState(() => _isSaving = true);

    try {
      final parsedSalary = double.tryParse(_salaryCtrl.text.trim()) ?? 0.0;
      final dobStr = _selectedDob != null
          ? '${_selectedDob!.year.toString().padLeft(4, '0')}-${_selectedDob!.month.toString().padLeft(2, '0')}-${_selectedDob!.day.toString().padLeft(2, '0')}'
          : null;

      final emp = Employee(
        id: empId,
        companyId: _companyId,
        name: _nameCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        address: _addressCtrl.text.trim(),
        details: _detailsCtrl.text.trim(),
        role: _employeeRole.id,
        gender: _gender,
        dob: dobStr,
        salary: parsedSalary,
        salaryType: _salaryType,
        shiftActive: _shiftActive,
        createdBy: AuthSession.currentUser?.id ?? '',
        permissions: _employeeRole.fullPermissions,
      );

      if (isEditMode && empId.isNotEmpty) {
        await repo.saveEmployee(emp);
      } else {
        final password = _passwordCtrl.text.trim();
        await repo.createEmployeeAccount(emp, password: password);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            isEditMode
                ? AppLocalizations.of(context)
                      .employeeUpdatedSuccessfully(emp.name)
                : AppLocalizations.of(context)
                      .employeeProvisionedSuccessfully(emp.name),
          ),
          backgroundColor: AppColors.green.shade700,
        ),
      );

      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.adminEmployees);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).failedToSaveEmployee('$e'),
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (_isLoadingEmployee) {
      return Scaffold(
        appBar: AppBar(
          title: Text(AppLocalizations.of(context).loadingEmployee),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return PopScope(
      canPop: !_isSaving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            isEditMode
                ? AppLocalizations.of(context).editEmployee
                : AppLocalizations.of(context).provisionEmployee,
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _isSaving
                ? null
                : () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go(AppRoutes.adminEmployees);
                    }
                  },
          ),
        ),
        body: SubmissionLoadingOverlay(
          overlayKey: const Key('employee-saving-overlay'),
          isLoading: _isSaving,
          title: isEditMode
              ? 'Updating employee...'
              : 'Creating employee account...',
          subtitle: 'Please wait while we save employee details.',
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 24,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header & Read-only Company Scope Pill
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isEditMode
                                      ? AppLocalizations.of(context)
                                            .employeeProfile
                                      : AppLocalizations.of(context)
                                            .staffProvisioning,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                AppSpacing.v4,
                                Text(
                                  AppLocalizations.of(
                                    context,
                                  ).manageStaffAccountDesignationSalaryAndOperationalAccess,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: isDark
                                        ? AppTheme.textSecondaryDark
                                        : AppTheme.textSecondaryLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AppSpacing.h12,
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.1,
                              ),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.3,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.store,
                                  size: 16,
                                  color: theme.colorScheme.primary,
                                ),
                                AppSpacing.h6,
                                Text(
                                  _companyName.isNotEmpty
                                      ? _companyName
                                      : (_companyId.isNotEmpty
                                            ? AppLocalizations.of(context)
                                                  .companyScope
                                            : AppLocalizations.of(context)
                                                  .globalScope),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.v24,

                      // Card 1: Account & Profile Information
                      ModernCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.person_outline,
                                  color: theme.colorScheme.primary,
                                  size: 20,
                                ),
                                AppSpacing.h8,
                                Text(
                                  AppLocalizations.of(context).basicInformation,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            AppSpacing.v16,
                            TextFormField(
                              controller: _nameCtrl,
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)
                                    .fullName,
                                hintText: AppLocalizations.of(context)
                                    .eGRameshKumar,
                                prefixIcon: const Icon(Icons.badge_outlined),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? AppLocalizations.of(context)
                                        .fullNameIsRequired
                                  : null,
                            ),
                            AppSpacing.v16,
                            TextFormField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)
                                    .loginEmail,
                                hintText: AppLocalizations.of(context)
                                    .eGRameshCompanyCom,
                                prefixIcon: const Icon(Icons.email_outlined),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return AppLocalizations.of(context)
                                      .emailIsRequired;
                                }
                                if (!v.contains('@') || !v.contains('.')) {
                                  return AppLocalizations.of(context)
                                      .enterAValidEmail;
                                }
                                return null;
                              },
                            ),
                            if (!isEditMode) ...[
                              AppSpacing.v16,
                              TextFormField(
                                controller: _passwordCtrl,
                                obscureText: true,
                                decoration: InputDecoration(
                                  labelText: AppLocalizations.of(context)
                                      .initialPassword,
                                  hintText: AppLocalizations.of(context)
                                      .minimum6Characters,
                                  prefixIcon: const Icon(Icons.lock_outline),
                                ),
                                validator: (v) {
                                  if (!isEditMode &&
                                      (v == null || v.trim().length < 6)) {
                                    return AppLocalizations.of(context)
                                        .passwordMustBeAtLeast6Characters;
                                  }
                                  return null;
                                },
                              ),
                            ],
                            AppSpacing.v16,
                            DropdownButtonFormField<EmployeeRole>(
                              key: const Key('employee-role-field'),
                              initialValue: _employeeRole,
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)
                                    .designationRole,
                                prefixIcon: const Icon(Icons.work_outline),
                              ),
                              items: [
                                for (final r in EmployeeRole.values)
                                  DropdownMenuItem(
                                    value: r,
                                    child: Text(
                                      r.label(AppLocalizations.of(context)),
                                    ),
                                  ),
                              ],
                              onChanged: (v) => setState(
                                () => _employeeRole =
                                    v ?? EmployeeRole.orderPacker,
                              ),
                            ),
                            AppSpacing.v8,
                            Text(
                              _employeeRole.description(
                                AppLocalizations.of(context),
                              ),
                              key: const Key('employee-role-description'),
                              style: theme.textTheme.bodySmall,
                            ),
                            AppSpacing.v16,
                            Text(
                              AppLocalizations.of(context).gender,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            AppSpacing.v8,
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<String>(
                                segments: [
                                  ButtonSegment(
                                    value: 'male',
                                    label: Text(
                                      AppLocalizations.of(context).male,
                                    ),
                                    icon: const Icon(Icons.male, size: 18),
                                  ),
                                  ButtonSegment(
                                    value: 'female',
                                    label: Text(
                                      AppLocalizations.of(context).female,
                                    ),
                                    icon: const Icon(Icons.female, size: 18),
                                  ),
                                  ButtonSegment(
                                    value: 'other',
                                    label: Text(
                                      AppLocalizations.of(context).other,
                                    ),
                                    icon: const Icon(Icons.person, size: 18),
                                  ),
                                ],
                                selected: {_gender},
                                onSelectionChanged: (set) =>
                                    setState(() => _gender = set.first),
                              ),
                            ),
                            AppSpacing.v16,
                            InkWell(
                              onTap: _pickDate,
                              borderRadius: BorderRadius.circular(12),
                              child: InputDecorator(
                                decoration: InputDecoration(
                                  labelText: AppLocalizations.of(context)
                                      .dateOfBirth,
                                  prefixIcon: const Icon(Icons.cake_outlined),
                                  suffixIcon: const Icon(
                                    Icons.calendar_today_outlined,
                                    size: 18,
                                  ),
                                ),
                                child: Text(
                                  _selectedDob != null
                                      ? '${_selectedDob!.day.toString().padLeft(2, '0')}/${_selectedDob!.month.toString().padLeft(2, '0')}/${_selectedDob!.year}'
                                      : AppLocalizations.of(context)
                                            .selectDateOfBirth,
                                  style: TextStyle(
                                    color: _selectedDob != null
                                        ? (isDark
                                              ? AppColors.white
                                              : AppColors.black87)
                                        : AppColors.grey,
                                  ),
                                ),
                              ),
                            ),
                            AppSpacing.v16,
                            TextFormField(
                              controller: _addressCtrl,
                              maxLines: 2,
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)
                                    .residentialAddress,
                                hintText: AppLocalizations.of(context)
                                    .streetAreaCityPincode,
                                prefixIcon: const Icon(Icons.home_outlined),
                                alignLabelWithHint: true,
                              ),
                            ),
                            AppSpacing.v16,
                            TextFormField(
                              controller: _detailsCtrl,
                              maxLines: 2,
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)
                                    .notesQualifications,
                                hintText: AppLocalizations.of(
                                  context,
                                ).emergencyContactCertificationsQualifications,
                                prefixIcon: const Icon(Icons.notes_outlined),
                                alignLabelWithHint: true,
                              ),
                            ),
                          ],
                        ),
                      ),

                      AppSpacing.v20,

                      // Card 2: Compensation / Salary (Monthly or Yearly)
                      ModernCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.currency_rupee,
                                  color: theme.colorScheme.primary,
                                  size: 20,
                                ),
                                AppSpacing.h8,
                                Text(
                                  AppLocalizations.of(context)
                                      .compensationSalary,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            AppSpacing.v6,
                            Text(
                              AppLocalizations.of(
                                context,
                              ).defineStaffCompensationPackageAndPaymentFrequency,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: isDark
                                    ? AppTheme.textSecondaryDark
                                    : AppTheme.textSecondaryLight,
                              ),
                            ),
                            AppSpacing.v16,
                            TextFormField(
                              controller: _salaryCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)
                                    .salaryAmount,
                                hintText: AppLocalizations.of(context).eG25000,
                                prefixIcon: const Icon(
                                  Icons.account_balance_wallet_outlined,
                                ),
                              ),
                            ),
                            AppSpacing.v16,
                            Text(
                              AppLocalizations.of(context).salaryFrequency,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            AppSpacing.v8,
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<String>(
                                segments: [
                                  ButtonSegment(
                                    value: 'monthly',
                                    label: Text(
                                      AppLocalizations.of(context).monthlyMonth,
                                    ),
                                    icon: const Icon(
                                      Icons.calendar_month_outlined,
                                      size: 18,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: 'yearly',
                                    label: Text(
                                      AppLocalizations.of(context)
                                          .yearlyCtcYear,
                                    ),
                                    icon: const Icon(
                                      Icons.date_range_outlined,
                                      size: 18,
                                    ),
                                  ),
                                ],
                                selected: {_salaryType},
                                onSelectionChanged: (set) =>
                                    setState(() => _salaryType = set.first),
                              ),
                            ),
                          ],
                        ),
                      ),

                      AppSpacing.v20,

                      // Card 3: Shift & Work Schedule Controls
                      ModernCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.schedule,
                                  color: theme.colorScheme.primary,
                                  size: 20,
                                ),
                                AppSpacing.h8,
                                Text(
                                  AppLocalizations.of(context).shiftWorkStatus,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            AppSpacing.v12,
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                AppLocalizations.of(context).shiftActive,
                              ),
                              subtitle: Text(
                                AppLocalizations.of(
                                  context,
                                ).gatesLoginToScheduledWorkingHoursWhenDisabledTheEmployeeCannotLogIntoTheMobileApp,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? AppTheme.textSecondaryDark
                                      : AppTheme.textSecondaryLight,
                                ),
                              ),
                              value: _shiftActive,
                              onChanged: (v) =>
                                  setState(() => _shiftActive = v),
                            ),
                          ],
                        ),
                      ),

                      AppSpacing.v20,

                      // Card 4: Granular Operational Permissions
                      AppSpacing.v32,

                      // Save Action Button
                      ModernButton(
                        key: const Key('employee-save-button'),
                        text: isEditMode
                            ? AppLocalizations.of(context).saveChanges
                            : AppLocalizations.of(context)
                                  .provisionEmployeeAccount,
                        icon: const Icon(Icons.check, size: 20),
                        isLoading: _isSaving,
                        loadingText: isEditMode
                            ? 'Updating employee...'
                            : 'Creating employee...',
                        height: 52,
                        onPressed: _isSaving ? null : _handleSave,
                      ),

                      AppSpacing.v40,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
