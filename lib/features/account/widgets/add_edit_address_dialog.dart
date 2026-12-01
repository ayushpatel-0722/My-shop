import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../core/models/customer.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/location_service.dart';
import '../../../core/services/service_locator.dart';
import '../../auth/auth_cubit.dart';

/// Modal bottom sheet for adding or editing a delivery address (up to 3 addresses).
class AddEditAddressSheet extends StatefulWidget {
  final AddressEntry? initialAddress;
  final bool isFirstAddress;
  final AuthCubit? authCubit;
  final Future<LocationResult> Function()? locationFetcher;

  const AddEditAddressSheet({
    super.key,
    this.initialAddress,
    this.isFirstAddress = false,
    this.authCubit,
    this.locationFetcher,
  });

  static Future<AddressEntry?> show(
    BuildContext context, {
    AddressEntry? initialAddress,
    bool isFirstAddress = false,
    Future<LocationResult> Function()? locationFetcher,
  }) {
    AuthCubit? cubit;
    try {
      cubit = context.read<AuthCubit>();
    } catch (_) {}

    return showModalBottomSheet<AddressEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) {
        final sheet = AddEditAddressSheet(
          initialAddress: initialAddress,
          isFirstAddress: isFirstAddress,
          authCubit: cubit,
          locationFetcher: locationFetcher,
        );
        if (cubit != null) {
          return BlocProvider<AuthCubit>.value(value: cubit, child: sheet);
        }
        return sheet;
      },
    );
  }

  @override
  State<AddEditAddressSheet> createState() => _AddEditAddressSheetState();
}

class _AddEditAddressSheetState extends State<AddEditAddressSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _pincodeCtrl;
  late final TextEditingController _houseNoCtrl;
  late final TextEditingController _streetCtrl;
  late final TextEditingController _landmarkCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _stateCtrl;

  late String _label;
  late bool _isDefault;
  late double _lat;
  late double _lng;
  bool _busy = false;
  bool _fetchingLocation = false;
  String? _locationFeedback;
  bool _locationFeedbackIsError = false;
  LocationFailureReason? _locationFailureReason;

  AuthCubit? get _effectiveAuthCubit {
    if (widget.authCubit != null) return widget.authCubit;
    try {
      return context.read<AuthCubit>();
    } catch (_) {
      return null;
    }
  }

  /// True for an address that was only detected (GPS "Current Location" or a
  /// typed pincode), as opposed to one the user saved.
  @visibleForTesting
  static bool isDetectedPlace(AddressEntry a) =>
      a.id == 'current_gps' || a.id.startsWith('pin_');

  static String _firstFilled(List<String?> options) {
    for (final o in options) {
      if (o != null && o.trim().isNotEmpty) return o;
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    final init = widget.initialAddress;
    final user = _effectiveAuthCubit?.currentUser ?? AuthSession.currentUser;
    // A detected place (GPS "Current Location", or a typed pincode) is not a
    // saved address: its `name` is only a label for the place ("Current
    // Location", "Deliver to 380001"), never a person. Name and phone come
    // from the profile, and only the place fields are taken from it.
    final detected = init != null && isDetectedPlace(init);

    _nameCtrl = TextEditingController(
      text: _firstFilled([detected ? null : init?.name, user?.name]),
    );
    _phoneCtrl = TextEditingController(
      text: _firstFilled([detected ? null : init?.phone, user?.mobileNumber]),
    );
    _pincodeCtrl = TextEditingController(text: init?.pincode ?? '');
    _houseNoCtrl = TextEditingController(text: init?.houseNo ?? '');
    // A pincode-only place carries just the city in its street line.
    final pinOnly = init != null && init.id.startsWith('pin_');
    _streetCtrl = TextEditingController(
      text: pinOnly ? '' : (init?.address ?? ''),
    );
    _landmarkCtrl = TextEditingController(text: init?.landmark ?? '');
    _cityCtrl = TextEditingController(text: init?.city ?? 'Ahmedabad');
    _stateCtrl = TextEditingController(text: init?.state ?? 'Gujarat');

    _label = init?.label.isNotEmpty == true ? init!.label : '';
    _isDefault = init?.isDefault ?? widget.isFirstAddress;
    _lat = init?.lat ?? 0;
    _lng = init?.lng ?? 0;
  }

  bool _initializedLabel = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedLabel) {
      _initializedLabel = true;
      if (_label.isEmpty) {
        _label = AppLocalizations.of(context).home;
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _pincodeCtrl.dispose();
    _houseNoCtrl.dispose();
    _streetCtrl.dispose();
    _landmarkCtrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    super.dispose();
  }

  Future<void> _useCurrentLocation() async {
    if (_fetchingLocation || _busy) return;
    setState(() {
      _fetchingLocation = true;
      _locationFeedback = null;
      _locationFeedbackIsError = false;
      _locationFailureReason = null;
    });

    try {
      final fetcher =
          widget.locationFetcher ?? LocationService.getCurrentLocationResult;
      final result = await fetcher();
      if (!mounted) return;

      if (!result.isSuccess || result.address == null) {
        final msg =
            result.errorMessage ??
            'Unable to fetch current location. Please check your GPS or internet connection.';
        setState(() {
          _fetchingLocation = false;
          _locationFeedback = msg;
          _locationFeedbackIsError = true;
          _locationFailureReason = result.failureReason;
        });
        return;
      }

      final addr = result.address!;
      final house = addr.houseNo.trim();
      final area = addr.address.trim();
      final street2 = addr.line2.trim();
      final city = addr.city.trim();
      final state = addr.state.trim();
      final pincode = addr.pincode.trim();

      // Combine street line2 + area cleanly without duplicating
      String combinedStreet = area;
      if (street2.isNotEmpty &&
          !area.toLowerCase().contains(street2.toLowerCase())) {
        combinedStreet = area.isNotEmpty ? '$street2, $area' : street2;
      }

      // Only populate non-empty fields so we don't overwrite user-entered data
      // with blanks on partial geocoding responses.
      if (pincode.isNotEmpty) _pincodeCtrl.text = pincode;
      if (city.isNotEmpty) _cityCtrl.text = city;
      if (state.isNotEmpty) _stateCtrl.text = state;
      if (house.isNotEmpty) _houseNoCtrl.text = house;
      if (combinedStreet.isNotEmpty) _streetCtrl.text = combinedStreet;

      if (addr.lat != 0 || addr.lng != 0) {
        _lat = addr.lat;
        _lng = addr.lng;
      }

      final isIncomplete =
          pincode.isEmpty ||
          city.isEmpty ||
          house.isEmpty ||
          combinedStreet.isEmpty;

      setState(() {
        _fetchingLocation = false;
        _locationFeedbackIsError = false;
        _locationFailureReason = null;
        _locationFeedback = isIncomplete
            ? 'Partial address fetched. Please review and complete any missing fields.'
            : 'Current location fetched! Review details and save.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetchingLocation = false;
        _locationFeedback = 'Unable to fetch current location. Please check your connection and try again.';
        _locationFeedbackIsError = true;
        _locationFailureReason = LocationFailureReason.error;
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _busy = true);
    final entry = AddressEntry(
      id: widget.initialAddress?.id ?? '',
      name: _nameCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      houseNo: _houseNoCtrl.text.trim(),
      address: _streetCtrl.text.trim(),
      landmark: _landmarkCtrl.text.trim(),
      city: _cityCtrl.text.trim(),
      state: _stateCtrl.text.trim(),
      pincode: _pincodeCtrl.text.trim(),
      label: _label,
      isDefault: _isDefault,
      lat: _lat,
      lng: _lng,
    );

    final cubit = _effectiveAuthCubit;
    final ok = cubit != null
        ? await cubit.saveUserAddress(entry)
        : await _fallbackSaveAddress(entry);

    if (!mounted) return;
    setState(() => _busy = false);

    if (ok) {
      Navigator.of(context).pop(entry);
    } else {
      final limit = cubit?.lastSaveHitLimit ?? false;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            key: limit ? const Key('address-limit-message') : null,
            limit
                ? AppLocalizations.of(context).addressLimitReached
                : AppLocalizations.of(context)
                      .failedToSaveAddressPleaseTryAgain,
          ),
          backgroundColor: AppColors.redAccent,
        ),
      );
    }
  }

  Future<bool> _fallbackSaveAddress(AddressEntry entry) async {
    final current = AuthSession.currentUser;
    if (current == null) {
      AuthSession.setActiveAddress(entry);
      return true;
    }
    try {
      final id = entry.id.isEmpty
          ? 'addr_${DateTime.now().millisecondsSinceEpoch}'
          : entry.id;
      final savedEntry = entry.copyWith(id: id);
      await repo.saveUserAddress(current.id, savedEntry);
      final updatedList = List<AddressEntry>.from(current.addresses);
      if (savedEntry.isDefault || updatedList.isEmpty) {
        for (var i = 0; i < updatedList.length; i++) {
          updatedList[i] = updatedList[i].copyWith(isDefault: false);
        }
      }
      final idx = updatedList.indexWhere((a) => a.id == id);
      if (idx >= 0) {
        updatedList[idx] = savedEntry;
      } else {
        updatedList.add(savedEntry);
      }
      final updatedUser = current.copyWith(addresses: updatedList);
      AuthSession.set(updatedUser);
      if (savedEntry.isDefault) {
        AuthSession.setActiveAddress(savedEntry);
      }
      return true;
    } catch (e) {
      debugPrint('[AddEditAddressSheet] fallback save address error: $e');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.initialAddress != null;
    final viewInsets = MediaQuery.of(context).viewInsets.bottom;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.textPrimary : AppColors.white,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + viewInsets),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Handle bar
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              AppSpacing.v14,

              // Header Row
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.location_on,
                      color: AppColors.primary,
                      size: 22,
                    ),
                  ),
                  AppSpacing.h12,
                  Expanded(
                    child: Text(
                      isEditing
                          ? AppLocalizations.of(context).editAddress
                          : AppLocalizations.of(context).addNewAddress,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: AppColors.grey),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: AppLocalizations.of(context).close,
                  ),
                ],
              ),
              const Divider(height: 20),

              // Scrollable fields
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Contact Info
                      Text(
                        AppLocalizations.of(context).contactDetails,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.gray500,
                        ),
                      ),
                      AppSpacing.v10,
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _nameCtrl,
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)
                                    .fullName,
                                prefixIcon: const Icon(
                                  Icons.person_outline,
                                  size: 20,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? AppLocalizations.of(context).enterName
                                  : null,
                            ),
                          ),
                          AppSpacing.h12,
                          Expanded(
                            child: TextFormField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(10),
                              ],
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context)
                                    .mobileNumber2,
                                prefixIcon: const Icon(
                                  Icons.phone_outlined,
                                  size: 20,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return AppLocalizations.of(context)
                                      .enterPhone;
                                }
                                if (v.trim().length < 10) {
                                  return AppLocalizations.of(context)
                                      .msg10DigitsRequired;
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.v16,

                      // Address Info
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            AppLocalizations.of(context).addressDetails,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? AppColors.gray400
                                  : AppColors.gray500,
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('use-current-location-btn'),
                            onPressed: (_fetchingLocation || _busy)
                                ? null
                                : _useCurrentLocation,
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              backgroundColor: AppColors.primary.withValues(
                                alpha: 0.08,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: _fetchingLocation
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.primary,
                                    ),
                                  )
                                : const Icon(
                                    Icons.my_location_rounded,
                                    size: 16,
                                  ),
                            label: Text(
                              _fetchingLocation
                                  ? 'Fetching current location...'
                                  : 'Use Current Location',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_locationFeedback != null) ...[
                        AppSpacing.v8,
                        Container(
                          key: const Key('address-location-feedback'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _locationFeedbackIsError
                                ? AppColors.danger.withValues(alpha: 0.08)
                                : AppColors.success.withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _locationFeedbackIsError
                                  ? AppColors.danger.withValues(alpha: 0.3)
                                  : AppColors.success.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _locationFeedbackIsError
                                    ? Icons.error_outline_rounded
                                    : Icons.check_circle_outline_rounded,
                                size: 16,
                                color: _locationFeedbackIsError
                                    ? AppColors.danger
                                    : AppColors.success,
                              ),
                              AppSpacing.h8,
                              Expanded(
                                child: Text(
                                  _locationFeedback!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: _locationFeedbackIsError
                                        ? AppColors.danger
                                        : (isDark
                                              ? const Color(0xFF6EE7B7)
                                              : const Color(0xFF065F46)),
                                  ),
                                ),
                              ),
                              if (_locationFailureReason ==
                                      LocationFailureReason.serviceDisabled ||
                                  _locationFailureReason ==
                                      LocationFailureReason
                                          .permissionPermanentlyDenied)
                                TextButton(
                                  key: const Key('open-location-settings-btn'),
                                  onPressed: () {
                                    if (_locationFailureReason ==
                                        LocationFailureReason.serviceDisabled) {
                                      Geolocator.openLocationSettings();
                                    } else {
                                      Geolocator.openAppSettings();
                                    }
                                  },
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(
                                    _locationFailureReason ==
                                            LocationFailureReason
                                                .serviceDisabled
                                        ? 'Open GPS'
                                        : 'Settings',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.danger,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      AppSpacing.v10,
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _pincodeCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(6),
                              ],
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context).pincode,
                                prefixIcon: const Icon(
                                  Icons.pin_drop_outlined,
                                  size: 20,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return AppLocalizations.of(context)
                                      .enterPincode;
                                }
                                if (v.trim().length < 6) {
                                  return AppLocalizations.of(context)
                                      .msg6Digits;
                                }
                                return null;
                              },
                            ),
                          ),
                          AppSpacing.h12,
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              controller: _cityCtrl,
                              decoration: InputDecoration(
                                labelText: AppLocalizations.of(context).city,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? AppLocalizations.of(context).enterCity
                                  : null,
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.v12,
                      TextFormField(
                        key: const Key('address-state-field'),
                        controller: _stateCtrl,
                        decoration: InputDecoration(
                          labelText: 'State',
                          prefixIcon: const Icon(Icons.map_outlined, size: 20),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                      ),
                      AppSpacing.v12,
                      TextFormField(
                        controller: _houseNoCtrl,
                        decoration: InputDecoration(
                          labelText: AppLocalizations.of(context)
                              .addressLine1HouseFlatBlock,
                          hintText: AppLocalizations.of(context)
                              .eGFlat402BlockA,
                          prefixIcon: const Icon(
                            Icons.home_work_outlined,
                            size: 20,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? AppLocalizations.of(context).enterHouseFlatNumber
                            : null,
                      ),
                      AppSpacing.v12,
                      TextFormField(
                        controller: _streetCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: AppLocalizations.of(context)
                              .addressLine2StreetArea,
                          hintText: AppLocalizations.of(context)
                              .eGVastrapurNearShivTemple,
                          prefixIcon: const Icon(
                            Icons.edit_road_outlined,
                            size: 20,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                      ),
                      AppSpacing.v12,
                      TextFormField(
                        controller: _landmarkCtrl,
                        decoration: InputDecoration(
                          labelText: AppLocalizations.of(context)
                              .landmarkOptional,
                          hintText: AppLocalizations.of(context)
                              .eGOppositeCityMall,
                          prefixIcon: const Icon(
                            Icons.location_searching,
                            size: 20,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                      ),
                      AppSpacing.v16,

                      // Address Type (Home / Work / Other)
                      Text(
                        AppLocalizations.of(context).saveAddressAs,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.gray500,
                        ),
                      ),
                      AppSpacing.v8,
                      Row(
                        children:
                            [
                              AppLocalizations.of(context).home,
                              AppLocalizations.of(context).work,
                              AppLocalizations.of(context).other,
                            ].map((type) {
                              final isSelected =
                                  _label.toLowerCase() == type.toLowerCase();
                              return Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: ChoiceChip(
                                  label: Text(type),
                                  selected: isSelected,
                                  onSelected: (val) {
                                    if (val) setState(() => _label = type);
                                  },
                                  avatar: Icon(
                                    type == AppLocalizations.of(context).home
                                        ? Icons.home
                                        : type ==
                                              AppLocalizations.of(context).work
                                        ? Icons.work
                                        : Icons.location_on,
                                    size: 16,
                                    color: isSelected
                                        ? AppColors.white
                                        : AppColors.gray600,
                                  ),
                                  selectedColor: AppColors.primary,
                                  labelStyle: TextStyle(
                                    color: isSelected
                                        ? AppColors.white
                                        : AppColors.textPrimary,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                  backgroundColor: const Color(0xFFF3F4F6),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              );
                            }).toList(),
                      ),
                      AppSpacing.v12,

                      // Default Address Toggle
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          AppLocalizations.of(context)
                              .setAsDefaultDeliveryAddress,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        value: _isDefault,
                        activeColor: AppColors.primary,
                        onChanged: (val) {
                          setState(() => _isDefault = val ?? false);
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                    ],
                  ),
                ),
              ),

              AppSpacing.v14,

              // Submit Button
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.white,
                          ),
                        )
                      : Text(
                          isEditing
                              ? AppLocalizations.of(context).updateAddress
                              : AppLocalizations.of(context).saveDeliverHere,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
