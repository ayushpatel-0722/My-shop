import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/services/company_password.dart';
import '../auth_cubit.dart';
import '../widgets/auth_page_shell.dart';

bool _verifyPassBg(({String entered, String stored}) args) =>
    CompanyPassword.verify(args.entered, args.stored);

/// Two-step Admin login (Section 5.1):
/// Step 1 — Company Name + Company Password (tenant resolution).
/// Step 2 — Admin Email + Password (personal credential).
class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _companyCtrl = TextEditingController();
  final _companyPassCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  int _step = 1;
  bool _validatingStep1 = false;
  String? _companyError;
  String? _companyPassError;
  String? _emailError;
  String? _passError;

  @override
  void dispose() {
    _companyCtrl.dispose();
    _companyPassCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Widget _wrapAutofill({required Key key, required Widget child}) {
    if (kIsWeb) {
      return KeyedSubtree(key: key, child: child);
    }
    return AutofillGroup(key: key, child: child);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BlocConsumer<AuthCubit, AuthState>(
      listener: (context, state) {
        if (state.status == AuthStatus.authenticated) {
          context.go(AppRoutes.admin);
        } else if (state.status == AuthStatus.error) {
          final msg =
              state.error != null &&
                  state.error!.isNotEmpty &&
                  state.error != 'invalid'
              ? state.error!
              : l10n.invalidCredentials;
          ScaffoldMessenger.of(context)
              .showAppToast(SnackBar(content: Text(msg)));
        }
      },
      builder: (context, state) {
        final loading = state.status == AuthStatus.authenticating;
        final busy = loading || _validatingStep1;
        return AuthPageShell(
          title: l10n.adminLogin,
          subtitle: l10n.authAdminSubtitle,
          icon: Icons.admin_panel_settings,
          centerOnPhone: true,
          badge: l10n.authRoleAdmin,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthStepBar(
                current: _step - 1,
                labels: [l10n.authStepCompany, l10n.authStepAccount],
              ),
              AppSpacing.v20,
              if (_step == 1)
                _wrapAutofill(
                  key: const ValueKey('admin_step1_autofill_group'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const ValueKey('company_name_field'),
                        controller: _companyCtrl,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) {
                          if (_companyError != null) {
                            setState(() => _companyError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: l10n.companyName,
                          hintText: l10n.greenleafOrganics,
                          prefixIcon: const Icon(Icons.business),
                          errorText: _companyError,
                        ),
                      ),
                      AppSpacing.v16,
                      AuthPasswordField(
                        key: const ValueKey('company_password_field'),
                        controller: _companyPassCtrl,
                        label: l10n.companyPassword,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => busy ? null : _next(),
                        errorText: _companyPassError,
                        onChanged: (_) {
                          if (_companyPassError != null) {
                            setState(() => _companyPassError = null);
                          }
                        },
                      ),
                    ],
                  ),
                )
              else
                _wrapAutofill(
                  key: const ValueKey('admin_step2_autofill_group'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const ValueKey('admin_email_field'),
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        onChanged: (_) {
                          if (_emailError != null) {
                            setState(() => _emailError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: l10n.email,
                          hintText: l10n.adminCompanyIn,
                          prefixIcon: const Icon(Icons.mail_outline),
                          errorText: _emailError,
                        ),
                      ),
                      AppSpacing.v16,
                      AuthPasswordField(
                        key: const ValueKey('admin_password_field'),
                        controller: _passCtrl,
                        label: l10n.password,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => busy ? null : _next(),
                        errorText: _passError,
                        onChanged: (_) {
                          if (_passError != null) {
                            setState(() => _passError = null);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              AppSpacing.v24,
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: busy ? null : _next,
                child: busy
                    ? const SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(_step == 1 ? l10n.next : l10n.login),
              ),
              if (_step == 2) ...[
                AppSpacing.v8,
                TextButton(
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    setState(() {
                      _step = 1;
                      _emailError = null;
                      _passError = null;
                    });
                  },
                  child: Text(l10n.back),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  bool _isValidEmail(String email) {
    return RegExp(
      r'^[a-zA-Z0-9.!#$%&’*+/=?^_`{|}~-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$',
    ).hasMatch(email);
  }

  Future<void> _next() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);

    if (_step == 1) {
      final companyName = _companyCtrl.text.trim();
      final companyPass = _companyPassCtrl.text;
      String? companyErr;
      String? passErr;

      if (companyName.isEmpty) {
        companyErr = l10n.companyNameAndPasswordAreRequired;
      }
      if (companyPass.isEmpty) {
        passErr = l10n.companyPassword;
      }

      if (companyErr != null || passErr != null) {
        setState(() {
          _companyError = companyErr;
          _companyPassError = passErr;
        });
        messenger.showAppToast(
          SnackBar(
            content: Text(l10n.pleaseEnterCompanyNameAndCompanyPassword),
          ),
        );
        return;
      }

      setState(() => _validatingStep1 = true);
      try {
        final slug = companyName.toLowerCase().replaceAll(RegExp(r'\s+'), '-');
        var docs =
            (await FirebaseFirestore.instance
                    .collection('companies')
                    .where('name', isEqualTo: companyName)
                    .get())
                .docs;
        if (docs.isEmpty) {
          docs =
              (await FirebaseFirestore.instance
                      .collection('companies')
                      .where('slug', isEqualTo: slug)
                      .get())
                  .docs;
        }
        if (docs.isEmpty) {
          docs =
              (await FirebaseFirestore.instance
                      .collection('companies')
                      .where('name', isEqualTo: companyName.toLowerCase())
                      .get())
                  .docs;
        }

        if (!mounted) return;

        if (docs.isEmpty) {
          setState(() {
            _companyError = l10n.companyNotFound(companyName);
          });
          messenger.showAppToast(
            SnackBar(content: Text(l10n.companyNotFound(companyName))),
          );
          return;
        }

        // If the company still has a legacy inline `companyPassword` field,
        // verify it in a background isolate so high-iteration PBKDF2 never
        // freezes the spinner. If it has already been migrated to
        // `secrets/credentials` (field absent), defer verification to Step 2's
        // authenticated `verifyCompanyPassword` Cloud Function.
        final hasInlinePass = docs.any(
          (d) => (d.data()['companyPassword'] ?? '').toString().trim().isNotEmpty,
        );
        if (hasInlinePass) {
          var passMatch = false;
          for (final d in docs) {
            final stored = (d.data()['companyPassword'] ?? '').toString();
            if (stored.trim().isEmpty) continue;
            if (await compute(_verifyPassBg, (
              entered: companyPass,
              stored: stored,
            ))) {
              passMatch = true;
              break;
            }
          }
          if (!mounted) return;
          if (!passMatch) {
            setState(() {
              _companyPassError = l10n.incorrectCompanyPassword;
            });
            messenger.showAppToast(
              SnackBar(content: Text(l10n.incorrectCompanyPassword)),
            );
            return;
          }
        }

        FocusScope.of(context).unfocus();
        setState(() {
          _companyError = null;
          _companyPassError = null;
          _passCtrl.clear();
          _step = 2;
        });
      } catch (e) {
        debugPrint('Step 1 company check error: $e');
        if (mounted) {
          final errMsg = e.toString().contains('permission-denied')
              ? l10n.accessDeniedByServerPleaseCheckYourInternetConnectionAndTryAgain
              : l10n.couldNotVerifyCompanyPleaseTryAgain('$e');
          messenger.showAppToast(SnackBar(content: Text(errMsg)));
        }
      } finally {
        if (mounted) setState(() => _validatingStep1 = false);
      }
    } else {
      final email = _emailCtrl.text.trim();
      final pass = _passCtrl.text;
      String? emailErr;
      String? passErr;

      if (email.isEmpty) {
        emailErr = l10n.adminNameEmailAndPasswordAreRequired;
      } else if (!_isValidEmail(email)) {
        emailErr = l10n.pleaseEnterAdminEmailAndPassword;
      }

      if (pass.isEmpty) {
        passErr = l10n.password;
      } else if (pass.length < 6) {
        passErr = l10n.adminPasswordMustBeAtLeast6Characters;
      }

      if (emailErr != null || passErr != null) {
        setState(() {
          _emailError = emailErr;
          _passError = passErr;
        });
        messenger.showAppToast(
          SnackBar(content: Text(l10n.pleaseEnterAdminEmailAndPassword)),
        );
        return;
      }

      context.read<AuthCubit>().adminLogin(
        companyName: _companyCtrl.text.trim(),
        companyPassword: _companyPassCtrl.text,
        email: email,
        password: pass,
      );
    }
  }
}
