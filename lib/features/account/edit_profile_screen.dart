import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../app/routes/app_router.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/app_user.dart';
import '../auth/auth_cubit.dart';
import '../auth/widgets/auth_bottom_sheet.dart';

/// Edit the signed-in user's own profile: name, mobile, email and picture.
///
/// Saves through [AuthCubit.updateProfile], so the account screen, the
/// checkout details and everything else that shows the user update at once.
/// Addresses are managed elsewhere and are not touched here.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();

  AppUser? _loaded;
  bool _saving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _phone]) {
      c.addListener(_onEdited);
    }
    final cubit = context.read<AuthCubit>();
    _fill(cubit.currentUser);
    // The number may be on the user's account but not in this session yet
    // (an admin / employee session is built from another record): read it
    // when the screen opens, and show it as soon as it arrives.
    cubit.refreshProfile();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _fill(AppUser? user) {
    _loaded = user;
    if (user == null) return;
    _name.text = user.name;
    _phone.text = user.mobileNumber;
    _dirty = false;
  }

  void _onEdited() {
    final u = _loaded;
    if (u == null) return;
    final dirty =
        _name.text.trim() != u.name ||
        (!_phoneLocked(u) && _nationalNumber(_phone.text) != u.mobileNumber);
    // Validity is re-read on every edit, so Save follows it.
    setState(() => _dirty = dirty);
  }

  /// The required fields (full name, mobile number) are filled in correctly.
  /// The email is read-only and is not checked.
  bool _valid(AppUser u) =>
      _nameError(_name.text) == null && _phoneError(u, _phone.text) == null;

  String? _nameError(String v) => v.trim().length < 2
      ? AppLocalizations.of(context).profileNameRequired
      : null;

  String? _phoneError(AppUser u, String v) {
    if (_phoneLocked(u)) return null;
    final l10n = AppLocalizations.of(context);
    final national = _nationalNumber(v);
    if (national.isEmpty) return l10n.profilePhoneRequired;
    return national.length == 10 ? null : l10n.profilePhoneInvalid;
  }

  /// A phone-login account signs in with its number, so the number is its
  /// identity and stays as it is. (The email is never editable here.)
  bool _phoneLocked(AppUser u) =>
      u.authProvider == 'phone' && u.mobileNumber.trim().isNotEmpty;

  /// The 10-digit number in [v], without a +91 / 91 prefix or separators.
  String _nationalNumber(String v) {
    final d = v.replaceAll(RegExp(r'[^0-9]'), '');
    return d.length > 10 && d.startsWith('91') ? d.substring(d.length - 10) : d;
  }

  Future<void> _save() async {
    final user = _loaded;
    if (user == null || _saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final cubit = context.read<AuthCubit>();
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);

    // Only what changed is written; the rest of the profile stays as it is.
    try {
      final newName = _name.text.trim();
      final newPhone = _nationalNumber(_phone.text);
      final ok = await cubit.updateProfile(
        name: newName != user.name ? newName : null,
        mobileNumber: (!_phoneLocked(user) && newPhone != user.mobileNumber)
            ? newPhone
            : null,
      );
      if (!mounted) return;
      if (!ok) throw StateError('save failed');

      setState(() => _saving = false);
      _fill(cubit.currentUser);
      messenger.showAppToast(
        SnackBar(
          key: const Key('profile-saved-toast'),
          content: Text(l10n.profileUpdated),
          behavior: SnackBarBehavior.floating,
        ),
      );
      if (mounted) _back();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showAppToast(
        SnackBar(
          key: const Key('profile-save-failed-toast'),
          content: Text(l10n.profileUpdateFailed),
          backgroundColor: AppColors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.account);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Follows the signed-in user: signing out here leaves nothing to edit.
    final user = context.watch<AuthCubit>().currentUser;

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      appBar: AppBar(
        title: Text(l10n.editProfile),
        leading: BackButton(onPressed: _back),
        backgroundColor: AppColors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      body: user == null
          ? Center(
              key: const Key('profile-login-required'),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.profileLoginRequired,
                      textAlign: TextAlign.center,
                    ),
                    AppSpacing.v16,
                    FilledButton(
                      onPressed: () => AuthBottomSheet.show(context),
                      child: Text(l10n.login),
                    ),
                  ],
                ),
              ),
            )
          : _form(context, user, l10n),
    );
  }

  Widget _form(BuildContext context, AppUser user, AppLocalizations l10n) {
    // The account may finish loading after this screen opened; an untouched
    // form follows what the account says (a typed value is never replaced).
    final l = _loaded;
    if (l == null ||
        l.id != user.id ||
        (!_dirty &&
            (l.name != user.name || l.mobileNumber != user.mobileNumber))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _fill(user));
      });
    }
    final phoneLocked = _phoneLocked(user);

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextFormField(
                  key: const Key('profile-name-field'),
                  controller: _name,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: l10n.fullName,
                    prefixIcon: const Icon(Icons.person_outline),
                    border: const OutlineInputBorder(),
                  ),
                  autovalidateMode: AutovalidateMode.always,
                  validator: (v) => _nameError(v ?? ''),
                ),
                AppSpacing.v14,
                TextFormField(
                  key: const Key('profile-phone-field'),
                  controller: _phone,
                  enabled: !_saving && !phoneLocked,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s-]')),
                    LengthLimitingTextInputFormatter(15),
                  ],
                  decoration: InputDecoration(
                    labelText: l10n.mobileNumber,
                    prefixIcon: const Icon(Icons.phone_outlined),
                    border: const OutlineInputBorder(),
                    helperText: phoneLocked
                        ? l10n.profileLoginNumberLocked
                        : null,
                  ),
                  autovalidateMode: AutovalidateMode.always,
                  validator: (v) => _phoneError(user, v ?? ''),
                ),
                AppSpacing.v14,
                // The registered email: shown, never editable.
                TextFormField(
                  key: const Key('profile-email-field'),
                  initialValue: user.email.isNotEmpty ? user.email : '—',
                  readOnly: true,
                  enableInteractiveSelection: true,
                  decoration: InputDecoration(
                    labelText: l10n.email,
                    prefixIcon: const Icon(Icons.mail_outline),
                    suffixIcon: const Icon(Icons.lock_outline, size: 18),
                    border: const OutlineInputBorder(),
                    filled: true,
                    fillColor: AppColors.slate50,
                    helperText: l10n.profileEmailReadOnly,
                  ),
                ),
                AppSpacing.v24,
                FilledButton(
                  key: const Key('profile-save-button'),
                  onPressed: (_dirty && !_saving && _valid(user))
                      ? _save
                      : null,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: AppColors.white,
                          ),
                        )
                      : Text(l10n.saveChanges),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
