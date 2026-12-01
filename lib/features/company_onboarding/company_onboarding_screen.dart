import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart' show FirebaseDatabase;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/routes/app_router.dart';
import '../../core/config/environment.dart';
import '../../core/models/admin.dart';
import '../../core/models/app_user.dart';
import '../../core/models/company.dart';
import '../../core/repositories/app_repository.dart';
import '../../core/services/company_password.dart';
import '../../core/services/image_picker_service.dart';
import '../../core/services/supabase_storage_service.dart';
import '../auth/auth_cubit.dart';
import '../auth/widgets/auth_page_shell.dart';

/// Company onboarding wizard (Section 8): basic details, weekly hours,
/// delivery types, currency, tenant password and logo. On success it hands off
/// to the Admin Create-Account flow.
class CompanyOnboardingScreen extends StatefulWidget {
  const CompanyOnboardingScreen({super.key});

  @override
  State<CompanyOnboardingScreen> createState() =>
      _CompanyOnboardingScreenState();
}

class _CompanyOnboardingScreenState extends State<CompanyOnboardingScreen> {
  int _step = 0;
  final _nameCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _mapLinkCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _logoUrlCtrl = TextEditingController();
  final _bannerUrlCtrl = TextEditingController();
  final _profileImageUrlCtrl = TextEditingController();
  final _minOrderCtrl = TextEditingController();
  String _currency = 'INR';

  /// The Active / Close switch: true = the new shop is published.
  bool _published = true;
  final List<WeeklyHours> _hours = Company.defaultWeek();
  final Set<String> _deliveryTypes = {'self_pickup', 'home_delivery'};
  bool _busy = false;

  // First admin fields
  final _adminNameCtrl = TextEditingController();
  final _adminEmailCtrl = TextEditingController();
  final _adminMobileCtrl = TextEditingController();
  final _adminPassCtrl = TextEditingController();
  final _adminPassConfirmCtrl = TextEditingController();

  // Validation error states - Step 0
  String? _nameError;
  String? _categoryError;
  String? _detailsError;
  String? _addressError;
  String? _mapLinkError;

  // Validation error states - Step 2
  String? _passwordError;
  String? _logoUrlError;
  String? _bannerUrlError;
  String? _profileImageUrlError;
  String? _adminNameError;
  String? _adminEmailError;
  String? _adminMobileError;
  String? _adminPassError;
  String? _adminPassConfirmError;

  bool _isValidEmail(String email) {
    return RegExp(r'^[\w\.-]+@[\w\.-]+\.\w{2,}$').hasMatch(email.trim());
  }

  bool _isValidMobile(String mobile) {
    final clean = mobile.replaceAll(RegExp(r'[^0-9]'), '');
    return clean.length == 10;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _categoryCtrl.dispose();
    _detailsCtrl.dispose();
    _addressCtrl.dispose();
    _mapLinkCtrl.dispose();
    _passwordCtrl.dispose();
    _logoUrlCtrl.dispose();
    _bannerUrlCtrl.dispose();
    _profileImageUrlCtrl.dispose();
    _minOrderCtrl.dispose();
    _adminNameCtrl.dispose();
    _adminEmailCtrl.dispose();
    _adminMobileCtrl.dispose();
    _adminPassCtrl.dispose();
    _adminPassConfirmCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wide = AuthPageShell.isWide(context);
    final stepLabels = [
      l10n.onboardingStepBusiness,
      l10n.onboardingStepHours,
      l10n.onboardingStepSetup,
    ];
    final pad = wide ? 24.0 : 16.0;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLow,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        surfaceTintColor: AppColors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leadingWidth: 64,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Center(
            child: IconButton.filledTonal(
              style: IconButton.styleFrom(
                backgroundColor: scheme.primary.withValues(alpha: 0.1),
                foregroundColor: scheme.primary,
              ),
              tooltip: l10n.authChangeRole,
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              onPressed: () {
                if (_step > 0) {
                  setState(() => _step--);
                } else if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppRoutes.role);
                }
              },
            ),
          ),
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.createNewCompany,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              l10n.authStepOf(_step + 1, stepLabels.length),
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(
            height: 1,
            thickness: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(pad, 16, pad, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.onboardingSubtitle,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            AppSpacing.v16,
                            _OnboardingStepper(
                              current: _step,
                              labels: stepLabels,
                            ),
                          ],
                        ),
                      ),
                      AppSpacing.v8,
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: pad),
                          child: _stepBody(context, l10n),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  top: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: Row(
                      children: [
                        if (_step > 0)
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(52),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: () => setState(() => _step--),
                              child: Text(l10n.back),
                            ),
                          ),
                        if (_step > 0) AppSpacing.h12,
                        Expanded(
                          flex: 2,
                          child: ElevatedButton(
                            key: Key(
                              _step < 2
                                  ? 'onboarding_next_button'
                                  : 'onboarding_save_button',
                            ),
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _step < 2
                                ? _next
                                : (_busy ? null : _finish),
                            child: _busy
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                    ),
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(_step < 2 ? l10n.next : l10n.save),
                                      AppSpacing.h8,
                                      Icon(
                                        _step < 2
                                            ? Icons.arrow_forward_rounded
                                            : Icons.check_rounded,
                                        size: 18,
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepBody(BuildContext context, AppLocalizations l10n) {
    switch (_step) {
      case 0:
        return ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            AuthFormSection(
              title: l10n.onboardingStepBusiness,
              icon: Icons.storefront_outlined,
              children: [
                TextField(
                  key: const Key('company_name_field'),
                  controller: _nameCtrl,
                  onChanged: (v) {
                    if (_nameError != null) setState(() => _nameError = null);
                  },
                  decoration: InputDecoration(
                    labelText: '${l10n.companyName} *',
                    hintText: AppLocalizations.of(context).eGOmMartExpress,
                    prefixIcon: const Icon(Icons.business),
                    errorText: _nameError,
                  ),
                ),
                AppSpacing.v16,
                TextField(
                  key: const Key('store_category_field'),
                  controller: _categoryCtrl,
                  onChanged: (v) {
                    if (_categoryError != null) {
                      setState(() => _categoryError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText:
                        '${AppLocalizations.of(context).storeCategory} *',
                    hintText: AppLocalizations.of(context)
                        .eGGroceryStaplesSupermarketElectronics,
                    prefixIcon: const Icon(Icons.category_outlined),
                    errorText: _categoryError,
                  ),
                ),
                AppSpacing.v16,
                TextField(
                  key: const Key('app_subtitle_field'),
                  controller: _detailsCtrl,
                  maxLines: 2,
                  onChanged: (v) {
                    if (_detailsError != null) {
                      setState(() => _detailsError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '${l10n.appSubtitle} *',
                    hintText: AppLocalizations.of(context)
                        .eGFreshOrganicGroceriesDeliveredDaily,
                    prefixIcon: const Icon(Icons.description_outlined),
                    errorText: _detailsError,
                  ),
                ),
                AppSpacing.v16,
                TextField(
                  key: const Key('store_address_field'),
                  controller: _addressCtrl,
                  onChanged: (v) {
                    if (_addressError != null) {
                      setState(() => _addressError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '${l10n.address} *',
                    hintText: AppLocalizations.of(context)
                        .eG12MarketStreetAhmedabad,
                    prefixIcon: const Icon(Icons.location_on_outlined),
                    errorText: _addressError,
                  ),
                ),
                AppSpacing.v16,
                // Same field and rules as "Shop settings": an optional http(s)
                // link to the shop on a map.
                TextField(
                  key: const Key('company_map_link_field'),
                  controller: _mapLinkCtrl,
                  keyboardType: TextInputType.url,
                  onChanged: (v) {
                    if (_mapLinkError != null) {
                      setState(() => _mapLinkError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: l10n.shopMapLabel,
                    hintText: 'https://maps.google.com/...',
                    helperText: l10n.shopMapHelp,
                    helperMaxLines: 2,
                    prefixIcon: const Icon(Icons.map_outlined),
                    errorText: _mapLinkError,
                  ),
                ),
              ],
            ),
          ],
        );
      case 1:
        return ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            AuthFormSection(
              title: l10n.onboardingStepHours,
              icon: Icons.schedule_rounded,
              children: [
                Text(
                  l10n.openNow,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                for (var i = 0; i < _hours.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(width: 48, child: Text(_hours[i].day)),
                        Switch(
                          value: !_hours[i].isClosed,
                          onChanged: (open) => setState(() {
                            _hours[i] = WeeklyHours(
                              day: _hours[i].day,
                              openTime: _hours[i].openTime,
                              closeTime: _hours[i].closeTime,
                              isClosed: !open,
                            );
                          }),
                        ),
                        if (!_hours[i].isClosed)
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: TextEditingController(
                                      text: _hours[i].openTime,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: AppLocalizations.of(context)
                                          .open,
                                    ),
                                    onChanged: (v) => setState(() {
                                      _hours[i] = WeeklyHours(
                                        day: _hours[i].day,
                                        openTime: v,
                                        closeTime: _hours[i].closeTime,
                                        isClosed: false,
                                      );
                                    }),
                                  ),
                                ),
                                AppSpacing.h8,
                                Expanded(
                                  child: TextField(
                                    controller: TextEditingController(
                                      text: _hours[i].closeTime,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: AppLocalizations.of(context)
                                          .close,
                                    ),
                                    onChanged: (v) => setState(() {
                                      _hours[i] = WeeklyHours(
                                        day: _hours[i].day,
                                        openTime: _hours[i].openTime,
                                        closeTime: v,
                                        isClosed: false,
                                      );
                                    }),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        );
      default:
        return ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            AuthFormSection(
              title: l10n.onboardingStepSetup,
              icon: Icons.tune,
              children: [
                Text(AppLocalizations.of(context).currency),
                AppSpacing.v8,
                SegmentedButton<String>(
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.12),
                    selectedForegroundColor: Theme.of(context)
                        .colorScheme
                        .primary,
                  ),
                  segments: [
                    ButtonSegment(
                      value: 'INR',
                      label: Text(AppLocalizations.of(context).inr),
                    ),
                    ButtonSegment(
                      value: 'USD',
                      label: Text(AppLocalizations.of(context).usd),
                    ),
                  ],
                  selected: {_currency},
                  onSelectionChanged: (s) =>
                      setState(() => _currency = s.first),
                ),
                AppSpacing.v16,
                SwitchListTile(
                  key: const Key('company_status_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _published
                        ? AppLocalizations.of(context).shopStatusActive
                        : AppLocalizations.of(context).shopStatusClose,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    AppLocalizations.of(context).shopStatusSwitchHint,
                  ),
                  value: _published,
                  onChanged: (v) => setState(() => _published = v),
                ),
                AppSpacing.v24,
                Text(AppLocalizations.of(context).deliveryTypes),
                AppSpacing.v8,
                CheckboxListTile(
                  key: const Key('delivery_self_pickup_tile'),
                  value: _deliveryTypes.contains('self_pickup'),
                  onChanged: (v) => _toggleDelivery('self_pickup', v),
                  title: Text(AppLocalizations.of(context).selfPickup2),
                ),
                CheckboxListTile(
                  key: const Key('delivery_home_delivery_tile'),
                  value: _deliveryTypes.contains('home_delivery'),
                  onChanged: (v) => _toggleDelivery('home_delivery', v),
                  title: Text(AppLocalizations.of(context).homeDelivery),
                ),
                if (_deliveryTypes.contains('home_delivery')) ...[
                  AppSpacing.v12,
                  TextField(
                    key: const Key('min_order_field'),
                    controller: _minOrderCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                          .minimumOrderForDelivery(
                            _currency == 'USD' ? '\$' : '₹',
                          ),
                      hintText: AppLocalizations.of(context).eG1990ForNoMinimum,
                      prefixIcon: const Icon(Icons.shopping_bag_outlined),
                    ),
                  ),
                ],
                AppSpacing.v24,
                AuthPasswordField(
                  key: const Key('company_password_field'),
                  controller: _passwordCtrl,
                  label: '${l10n.companyPassword} *',
                  errorText: _passwordError,
                  onChanged: (v) {
                    if (_passwordError != null) {
                      setState(() => _passwordError = null);
                    }
                  },
                ),
              ],
            ),
            AuthFormSection(
              title: AppLocalizations.of(context).companyBrandingImages,
              icon: Icons.image_outlined,
              children: [
                TextField(
                  key: const Key('company_logo_url_field'),
                  controller: _logoUrlCtrl,
                  keyboardType: TextInputType.url,
                  onChanged: (v) {
                    if (_logoUrlError != null) {
                      setState(() => _logoUrlError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText:
                        '${AppLocalizations.of(context).companyLogoUrl} *',
                    hintText: AppLocalizations.of(context)
                        .httpsExampleComLogoPng,
                    prefixIcon: const Icon(
                      Icons.photo_size_select_actual_outlined,
                    ),
                    errorText: _logoUrlError,
                  ),
                ),
                _imagePickerRow(StorageType.shopLogo, _logoUrlCtrl),
                AppSpacing.v6,
                TextField(
                  key: const Key('company_banner_url_field'),
                  controller: _bannerUrlCtrl,
                  keyboardType: TextInputType.url,
                  onChanged: (v) {
                    if (_bannerUrlError != null) {
                      setState(() => _bannerUrlError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText:
                        '${AppLocalizations.of(context).companyBannerUrl} *',
                    hintText: AppLocalizations.of(context)
                        .httpsExampleComStoreBannerJpg,
                    prefixIcon: const Icon(Icons.panorama_outlined),
                    errorText: _bannerUrlError,
                  ),
                ),
                _imagePickerRow(StorageType.shopBanner, _bannerUrlCtrl),
                AppSpacing.v6,
                TextField(
                  key: const Key('company_profile_image_url_field'),
                  controller: _profileImageUrlCtrl,
                  keyboardType: TextInputType.url,
                  onChanged: (v) {
                    if (_profileImageUrlError != null) {
                      setState(() => _profileImageUrlError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText:
                        '${AppLocalizations.of(context).companyStorefrontProfileImageUrl} *',
                    hintText: AppLocalizations.of(context)
                        .httpsExampleComStorefrontPhotoJpg,
                    prefixIcon: const Icon(Icons.storefront_outlined),
                    errorText: _profileImageUrlError,
                  ),
                ),
                _imagePickerRow(StorageType.shopFront, _profileImageUrlCtrl),
              ],
            ),
            AuthFormSection(
              title: AppLocalizations.of(context).firstAdminAccount,
              icon: Icons.person_outline,
              children: [
                TextField(
                  key: const Key('admin_name_field'),
                  controller: _adminNameCtrl,
                  onChanged: (v) {
                    if (_adminNameError != null) {
                      setState(() => _adminNameError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '${AppLocalizations.of(context).adminName} *',
                    prefixIcon: const Icon(Icons.person),
                    errorText: _adminNameError,
                  ),
                ),
                AppSpacing.v12,
                TextField(
                  key: const Key('admin_email_field'),
                  controller: _adminEmailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  onChanged: (v) {
                    if (_adminEmailError != null) {
                      setState(() => _adminEmailError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '${AppLocalizations.of(context).adminEmail} *',
                    prefixIcon: const Icon(Icons.mail_outline),
                    errorText: _adminEmailError,
                  ),
                ),
                AppSpacing.v12,
                TextField(
                  key: const Key('admin_mobile_field'),
                  controller: _adminMobileCtrl,
                  keyboardType: TextInputType.phone,
                  onChanged: (v) {
                    if (_adminMobileError != null) {
                      setState(() => _adminMobileError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '${l10n.mobileNumber} *',
                    hintText: 'e.g. 9876543210',
                    prefixIcon: const Icon(Icons.phone_outlined),
                    errorText: _adminMobileError,
                  ),
                ),
                AppSpacing.v12,
                AuthPasswordField(
                  key: const Key('admin_password_field'),
                  controller: _adminPassCtrl,
                  label: '${AppLocalizations.of(context).password} *',
                  errorText: _adminPassError,
                  onChanged: (v) {
                    if (_adminPassError != null) {
                      setState(() => _adminPassError = null);
                    }
                  },
                ),
                AppSpacing.v12,
                AuthPasswordField(
                  key: const Key('admin_password_confirm_field'),
                  controller: _adminPassConfirmCtrl,
                  label: '${AppLocalizations.of(context).confirmPassword} *',
                  errorText: _adminPassConfirmError,
                  onChanged: (v) {
                    if (_adminPassConfirmError != null) {
                      setState(() => _adminPassConfirmError = null);
                    }
                  },
                ),
              ],
            ),
          ],
        );
    }
  }

  void _toggleDelivery(String type, bool? on) {
    setState(() {
      if (on == true) {
        _deliveryTypes.add(type);
      } else {
        _deliveryTypes.remove(type);
      }
    });
  }

  void _next() {
    if (_step == 0) {
      final name = _nameCtrl.text.trim();
      final category = _categoryCtrl.text.trim();
      final details = _detailsCtrl.text.trim();
      final address = _addressCtrl.text.trim();

      bool hasError = false;
      setState(() {
        if (name.isEmpty) {
          _nameError = 'Company name is required';
          hasError = true;
        } else {
          _nameError = null;
        }

        if (category.isEmpty) {
          _categoryError = 'Store category is required';
          hasError = true;
        } else {
          _categoryError = null;
        }

        if (details.isEmpty) {
          _detailsError = 'Company subtitle/details are required';
          hasError = true;
        } else {
          _detailsError = null;
        }

        if (address.isEmpty) {
          _addressError = 'Address is required';
          hasError = true;
        } else {
          _addressError = null;
        }

        // Optional, but when given it must be a link (as in Shop settings).
        final map = _mapLinkCtrl.text.trim();
        if (map.isNotEmpty &&
            !map.startsWith('http://') &&
            !map.startsWith('https://')) {
          _mapLinkError = AppLocalizations.of(context).shopMapLinkInvalid;
          hasError = true;
        } else {
          _mapLinkError = null;
        }
      });

      if (hasError) {
        ScaffoldMessenger.of(context).showAppToast(
          const SnackBar(
            content: Text('Please fill in all required company fields'),
          ),
        );
        return;
      }
    }

    setState(() => _step++);
  }

  Widget _imagePickerRow(StorageType type, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(
        children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.photo_library_outlined, size: 16),
            label: const Text('Gallery', style: TextStyle(fontSize: 12)),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            ),
            onPressed: () => _pickAndUpload(
              type: type,
              controller: controller,
              isCamera: false,
            ),
          ),
          AppSpacing.h8,
          OutlinedButton.icon(
            icon: const Icon(Icons.camera_alt_outlined, size: 16),
            label: const Text('Camera', style: TextStyle(fontSize: 12)),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            ),
            onPressed: () => _pickAndUpload(
              type: type,
              controller: controller,
              isCamera: true,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickAndUpload({
    required StorageType type,
    required TextEditingController controller,
    required bool isCamera,
  }) async {
    try {
      final img = isCamera
          ? await ImagePickerService.instance.captureFromCamera(
              maxSizeInBytes: EnvironmentConfig.shopMaxImageSize,
            )
          : await ImagePickerService.instance.pickFromGallery(
              maxSizeInBytes: EnvironmentConfig.shopMaxImageSize,
            );
      if (img == null) return;

      final companyName = _nameCtrl.text.trim();
      final slug = companyName.isNotEmpty
          ? companyName.toLowerCase().replaceAll(RegExp(r'\s+'), '-')
          : 'temp';

      final url = await SupabaseStorageService.instance.uploadCompanyImage(
        companyId: slug,
        type: type,
        image: img,
      );
      if (mounted) {
        setState(() {
          controller.text = url;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: AppColors.red.shade700,
          ),
        );
      }
    }
  }

  Future<void> _finish() async {
    if (_deliveryTypes.isEmpty) {
      ScaffoldMessenger.of(context).showAppToast(
        const SnackBar(
          content: Text('Please select at least one delivery option'),
        ),
      );
      return;
    }

    final companyName = _nameCtrl.text.trim();
    final companyPass = _passwordCtrl.text;
    final logoUrl = _logoUrlCtrl.text.trim();
    final bannerUrl = _bannerUrlCtrl.text.trim();
    final profileImageUrl = _profileImageUrlCtrl.text.trim();

    final adminName = _adminNameCtrl.text.trim();
    final adminEmail = _adminEmailCtrl.text.trim();
    final adminMobile = _adminMobileCtrl.text.trim();
    final adminPass = _adminPassCtrl.text;
    final adminPassConfirm = _adminPassConfirmCtrl.text;

    // Validate all Step 2 fields (Company security, branding, and Admin account)
    bool hasError = false;
    setState(() {
      if (companyPass.isEmpty) {
        _passwordError = 'Company password is required';
        hasError = true;
      } else if (companyPass.length < 6) {
        _passwordError = 'Company password must be at least 6 characters';
        hasError = true;
      } else {
        _passwordError = null;
      }

      if (logoUrl.isEmpty) {
        _logoUrlError = 'Company logo URL is required';
        hasError = true;
      } else if (!logoUrl.startsWith('http://') &&
          !logoUrl.startsWith('https://')) {
        _logoUrlError = 'Please enter a valid HTTP or HTTPS URL';
        hasError = true;
      } else {
        _logoUrlError = null;
      }

      if (bannerUrl.isEmpty) {
        _bannerUrlError = 'Company banner URL is required';
        hasError = true;
      } else if (!bannerUrl.startsWith('http://') &&
          !bannerUrl.startsWith('https://')) {
        _bannerUrlError = 'Please enter a valid HTTP or HTTPS URL';
        hasError = true;
      } else {
        _bannerUrlError = null;
      }

      if (profileImageUrl.isEmpty) {
        _profileImageUrlError = 'Storefront profile image URL is required';
        hasError = true;
      } else if (!profileImageUrl.startsWith('http://') &&
          !profileImageUrl.startsWith('https://')) {
        _profileImageUrlError = 'Please enter a valid HTTP or HTTPS URL';
        hasError = true;
      } else {
        _profileImageUrlError = null;
      }

      if (adminName.isEmpty) {
        _adminNameError = 'Admin name is required';
        hasError = true;
      } else {
        _adminNameError = null;
      }

      if (adminEmail.isEmpty) {
        _adminEmailError = 'Admin email is required';
        hasError = true;
      } else if (!_isValidEmail(adminEmail)) {
        _adminEmailError = 'Please enter a valid email address';
        hasError = true;
      } else {
        _adminEmailError = null;
      }

      if (adminMobile.isEmpty) {
        _adminMobileError = 'Admin mobile number is required';
        hasError = true;
      } else if (!_isValidMobile(adminMobile)) {
        _adminMobileError = 'Please enter a valid 10-digit mobile number';
        hasError = true;
      } else {
        _adminMobileError = null;
      }

      if (adminPass.isEmpty) {
        _adminPassError = 'Admin password is required';
        hasError = true;
      } else if (adminPass.length < 6) {
        _adminPassError = 'Admin password must be at least 6 characters';
        hasError = true;
      } else {
        _adminPassError = null;
      }

      if (adminPassConfirm.isEmpty) {
        _adminPassConfirmError = 'Please confirm your password';
        hasError = true;
      } else if (adminPass != adminPassConfirm) {
        _adminPassConfirmError = 'Passwords do not match';
        hasError = true;
      } else {
        _adminPassConfirmError = null;
      }
    });

    if (hasError) {
      ScaffoldMessenger.of(context).showAppToast(
        const SnackBar(
          content: Text('Please fill in all required fields correctly'),
        ),
      );
      return;
    }

    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      // 1. Create or authenticate Admin Auth user first.
      // This ensures we don't leave orphaned company records if auth fails,
      // and guarantees write permissions for subsequent Firestore/RTDB calls.
      UserCredential userCred;
      try {
        userCred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: adminEmail,
          password: adminPass,
        );
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          try {
            userCred = await FirebaseAuth.instance.signInWithEmailAndPassword(
              email: adminEmail,
              password: adminPass,
            );
          } on FirebaseAuthException catch (signInError) {
            if (signInError.code == 'invalid-credential' ||
                signInError.code == 'wrong-password') {
              throw FirebaseAuthException(
                code: 'email-already-in-use',
                message: l10n
                    .thisEmailIsAlreadyRegisteredButThePasswordProvidedDoesNotMatchPleaseEnterYourExistingPasswordSignInViaAdminLoginOrUseADifferentEmail,
              );
            }
            rethrow;
          }
        } else {
          rethrow;
        }
      }

      final uid = userCred.user?.uid;
      if (uid == null) {
        throw Exception(l10n.failedToObtainAuthenticatedUserId);
      }

      // 2. Create Company in Firestore & Realtime Database
      final companyRef = FirebaseFirestore.instance
          .collection('companies')
          .doc();
      final companyId = companyRef.id;

      final company = Company(
        id: companyId,
        name: companyName,
        slug: companyName.toLowerCase().replaceAll(RegExp(r'\s+'), '-'),
        // Stored as a salted hash, never as plain text.
        companyPassword: CompanyPassword.hash(companyPass),
        details: _detailsCtrl.text.trim(),
        category: _categoryCtrl.text.trim(),
        address: _addressCtrl.text.trim(),
        location: _mapLinkCtrl.text.trim(),
        logoUrl: _logoUrlCtrl.text.trim(),
        bannerUrl: _bannerUrlCtrl.text.trim(),
        profileImageUrl: _profileImageUrlCtrl.text.trim(),
        status: _published ? 'active' : 'inactive',
        currency: _currency,
        deliveryTypes: _deliveryTypes.toList(),
        weeklyHours: _hours,
        openingDate: DateTime.now(),
        minOrderAmount: double.tryParse(_minOrderCtrl.text.trim()) ?? 0.0,
      );

      // Save to Cloud Firestore
      await companyRef.set(company.toMap());

      // Save to Realtime Database
      try {
        await FirebaseDatabase.instance
            .ref('companies/$companyId')
            .set(company.toMap());
      } catch (rtdbErr) {
        debugPrint('Realtime Database company sync: $rtdbErr');
      }

      // 3. Create Admin document in Firestore & Realtime Database
      final admin = Admin(
        id: uid,
        companyId: companyId,
        name: adminName,
        email: adminEmail,
        mobileNumber: adminMobile,
        address: _addressCtrl.text.trim(),
      );

      final adminMap = {...admin.toMap(), 'id': uid};

      // Save to Cloud Firestore in subcollection: companies/{companyId}/admins/{uid}
      await FirebaseFirestore.instance
          .collection('companies')
          .doc(companyId)
          .collection('admins')
          .doc(uid)
          .set(adminMap);

      // Save user pointer document to users/{uid} for immediate reload resolution
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'id': uid,
        'role': 'admin',
        'companyId': companyId,
        'email': adminEmail,
        'name': adminName,
        'mobileNumber': adminMobile,
      }, SetOptions(merge: true));

      // Save to Realtime Database
      try {
        await FirebaseDatabase.instance
            .ref('companies/$companyId/admins/$uid')
            .set(adminMap);
      } catch (rtdbErr) {
        debugPrint('Realtime Database admin sync: $rtdbErr');
      }

      // 4. Save media link if an image URL was specified
      // User is now authenticated, so media_links rules (auth != null) allow the write!
      final logoUrl = _logoUrlCtrl.text.trim();
      if (logoUrl.isNotEmpty) {
        final media = MediaUrlPayload(
          id: companyId,
          imageUrl: logoUrl,
          videoUrl: '',
          updatedAt: DateTime.now().toIso8601String(),
        );
        try {
          await saveMediaToFirestore(media);
          await saveMediaToRealtimeDatabase(media);
        } catch (mediaErr) {
          debugPrint('Media links sync: $mediaErr');
        }
      }

      // 5. Establish authenticated session
      final appUser = AppUser(
        id: uid,
        companyId: companyId,
        companyName: companyName,
        name: adminName,
        email: adminEmail,
        mobileNumber: adminMobile,
        role: 'admin',
      );

      if (!mounted) return;
      context.read<AuthCubit>().setAuthenticatedUser(appUser);

      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(l10n.companyRegisteredSuccessfully(companyName)),
        ),
      );

      context.go(AppRoutes.admin);
    } on FirebaseAuthException catch (e) {
      debugPrint(
        'FirebaseAuthException during onboarding: ${e.code} ${e.message}',
      );
      String userMsg = e.message ?? l10n.authenticationErrorOccurred;
      if (e.code == 'weak-password') {
        userMsg = l10n.passwordIsTooWeakPleaseUseAtLeast6Characters;
      } else if (e.code == 'email-already-in-use') {
        userMsg =
            e.message ??
            l10n.thatEmailIsAlreadyRegisteredPleaseSignInViaAdminLoginOrUseADifferentEmail;
      } else if (e.code == 'invalid-email') {
        userMsg = l10n.pleaseEnterAValidEmailAddress;
      } else if (e.code == 'invalid-credential' || e.code == 'wrong-password') {
        userMsg = l10n
            .invalidCredentialsIfYouAlreadyHaveAnAccountEnterItsExistingPasswordOrSignInViaAdminLogin;
      } else if (e.code == 'too-many-requests') {
        userMsg = l10n.tooManyAttemptsPleaseWaitAMomentAndTryAgain;
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showAppToast(SnackBar(content: Text(userMsg)));
      }
    } catch (e, st) {
      debugPrint('Unexpected error during onboarding: $e');
      debugPrint('Stack: $st');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showAppToast(SnackBar(content: Text(l10n.error(e.toString()))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Numbered progress for the wizard: done steps show a check, the current one
/// is filled and the rest are outlined, joined by a line.
class _OnboardingStepper extends StatelessWidget {
  const _OnboardingStepper({required this.current, required this.labels});

  final int current;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = scheme.outlineVariant.withValues(alpha: 0.7);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 2,
                        color: i == 0
                            ? AppColors.transparent
                            : (i <= current ? scheme.primary : line),
                      ),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i <= current ? scheme.primary : scheme.surface,
                        border: Border.all(
                          color: i <= current ? scheme.primary : line,
                          width: 2,
                        ),
                        boxShadow: i == current
                            ? [
                                BoxShadow(
                                  color: scheme.primary.withValues(alpha: 0.25),
                                  blurRadius: 10,
                                  spreadRadius: 2,
                                ),
                              ]
                            : null,
                      ),
                      child: i < current
                          ? Icon(
                              Icons.check_rounded,
                              size: 18,
                              color: scheme.onPrimary,
                            )
                          : Text(
                              '${i + 1}',
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: i == current
                                    ? scheme.onPrimary
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                    ),
                    Expanded(
                      child: Container(
                        height: 2,
                        color: i == labels.length - 1
                            ? AppColors.transparent
                            : (i < current ? scheme.primary : line),
                      ),
                    ),
                  ],
                ),
                AppSpacing.v8,
                Text(
                  labels[i],
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: i == current
                        ? FontWeight.w800
                        : FontWeight.w500,
                    color: i <= current
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
