import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../core/models/company.dart';
import '../../../core/models/customer.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/location_service.dart';
import '../../../core/services/service_locator.dart';
import '../../account/widgets/add_edit_address_dialog.dart';
import '../../auth/auth_cubit.dart';
import '../../auth/widgets/auth_bottom_sheet.dart';

/// Flipkart / Amazon style Location & Address Selector Bottom Sheet.
class LocationPickerSheet extends StatefulWidget {
  final Company? company;

  const LocationPickerSheet({super.key, this.company});

  static Future<AddressEntry?> show(BuildContext context, {Company? company}) {
    AuthCubit? authCubit;
    try {
      authCubit = context.read<AuthCubit>();
    } catch (_) {}

    return showModalBottomSheet<AddressEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) {
        final sheet = LocationPickerSheet(company: company);
        if (authCubit != null) {
          return BlocProvider<AuthCubit>.value(value: authCubit, child: sheet);
        }
        return sheet;
      },
    );
  }

  @override
  State<LocationPickerSheet> createState() => _LocationPickerSheetState();
}

class _LocationPickerSheetState extends State<LocationPickerSheet> {
  final _pincodeSearchCtrl = TextEditingController();
  bool _detectingLocation = false;

  @override
  void dispose() {
    _pincodeSearchCtrl.dispose();
    super.dispose();
  }

  void _useCurrentLocation() async {
    if (_detectingLocation) return;
    setState(() => _detectingLocation = true);

    final result = await LocationService.getCurrentLocationResult();

    if (!mounted) return;
    setState(() => _detectingLocation = false);

    // 1. Handle Location Service (GPS) disabled
    if (result.isServiceDisabled) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.location_off_outlined, color: Color(0xFFD46B08)),
              AppSpacing.h8,
              Expanded(
                child: Text(
                  'GPS is Turned Off',
                  style: TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
          content: const Text(
            'Location services (GPS) are turned off on your device. Please turn on GPS to fetch your accurate current location.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                Geolocator.openLocationSettings();
              },
              child: const Text('Open GPS Settings'),
            ),
          ],
        ),
      );
      return;
    }

    // 2. Handle Location Permission permanently denied
    if (result.isPermissionPermanentlyDenied) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.security_outlined, color: AppColors.danger),
              AppSpacing.h8,
              Expanded(
                child: Text(
                  'Permission Required',
                  style: TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
          content: const Text(
            'Location permission is permanently denied. Please grant location access in App Settings to detect your delivery address.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                Geolocator.openAppSettings();
              },
              child: const Text('Open App Settings'),
            ),
          ],
        ),
      );
      return;
    }

    // 3. Handle Location Permission denied
    if (result.isPermissionDenied) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: const Text(
            'Location permission was denied. Please allow location access to fetch your delivery address.',
          ),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Allow',
            onPressed: _useCurrentLocation,
          ),
        ),
      );
      return;
    }

    // 4. Handle other errors or timeouts without a fallback address
    if (!result.isSuccess || result.address == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            result.errorMessage ??
                'Unable to fetch current location. Please try again.',
          ),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Retry',
            onPressed: _useCurrentLocation,
          ),
        ),
      );
      return;
    }

    // 5. Success: Display address confirmation sheet before saving
    await _showAddressConfirmationDialog(result.address!);
  }

  Future<void> _showAddressConfirmationDialog(AddressEntry detected) async {
    if (!mounted) return;
    final confirmed = await showModalBottomSheet<AddressEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final isDark = theme.brightness == Brightness.dark;

        return Container(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
          ),
          decoration: BoxDecoration(
            color: isDark ? AppColors.textPrimary : AppColors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: const [
              BoxShadow(
                color: Color.fromRGBO(0, 0, 0, 0.12),
                blurRadius: 16,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.gray600 : const Color(0xFFD1D5DB),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Title Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.location_on_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                  AppSpacing.h12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Confirm Delivery Location',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? AppColors.white
                                : AppColors.textPrimary,
                          ),
                        ),
                        AppSpacing.v2,
                        Text(
                          'Accurate address detected via GPS',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? AppColors.gray400
                                : AppColors.gray500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              AppSpacing.v16,

              // Address Preview Box
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF111827)
                      : const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark ? const Color(0xFF374151) : AppColors.gray200,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (detected.houseNo.isNotEmpty) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.apartment_rounded,
                            size: 16,
                            color: AppColors.gray500,
                          ),
                          AppSpacing.h8,
                          Expanded(
                            child: Text(
                              detected.houseNo,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? AppColors.white
                                    : const Color(0xFF111827),
                              ),
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.v6,
                    ],
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.near_me_outlined,
                          size: 16,
                          color: AppColors.gray500,
                        ),
                        AppSpacing.h8,
                        Expanded(
                          child: Text(
                            '${detected.address}, ${detected.city}',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? AppColors.gray200
                                  : const Color(0xFF374151),
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.v4,
                    Padding(
                      padding: const EdgeInsets.only(left: 24),
                      child: Text(
                        '${detected.state} - ${detected.pincode}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: isDark ? AppColors.gray400 : AppColors.gray500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              AppSpacing.v20,

              // Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(sheetCtx);
                        if (!mounted) return;
                        final edited = await AddEditAddressSheet.show(
                          context,
                          initialAddress: detected,
                        );
                        if (edited != null && mounted) {
                          context.read<AuthCubit>().selectActiveAddress(edited);
                          Navigator.of(context).pop(edited);
                        }
                      },
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Edit Details'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  AppSpacing.h12,
                  Expanded(
                    flex: 1,
                    child: FilledButton.icon(
                      key: const Key('confirm-delivery-location-btn'),
                      onPressed: () => Navigator.pop(sheetCtx, detected),
                      icon: const Icon(Icons.check_circle_outline, size: 16),
                      label: const Text('Confirm'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );

    if (confirmed != null && mounted) {
      final l10n = AppLocalizations.of(context);
      final scaffoldMessenger = ScaffoldMessenger.of(context);
      context.read<AuthCubit>().selectActiveAddress(confirmed);
      Navigator.of(context).pop(confirmed);
      scaffoldMessenger.hideCurrentSnackBar();
      scaffoldMessenger.showAppToast(
        SnackBar(
          content: Text(
            l10n.deliveryLocationSetTo(
              confirmed.shortLocation,
              confirmed.pincode,
            ),
          ),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _applyPincode(String pincode) {
    final cleanPin = pincode.trim();
    if (cleanPin.length != 6) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).pleaseEnterAValid6DigitPincode,
          ),
          backgroundColor: AppColors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final (city, state) = LocationService.resolveCityStateFromPincode(cleanPin);
    final finalCity = city.isNotEmpty ? city : 'India';
    final finalState = state.isNotEmpty ? state : '';

    final pinAddress = AddressEntry(
      id: 'pin_$cleanPin',
      name: AppLocalizations.of(context).deliverTo(cleanPin),
      address: finalCity,
      city: finalCity,
      state: finalState,
      pincode: cleanPin,
      label: AppLocalizations.of(context).pincode3(cleanPin),
      isDefault: true,
    );

    context.read<AuthCubit>().selectActiveAddress(pinAddress);
    Navigator.of(context).pop(pinAddress);

    ScaffoldMessenger.of(context).showAppToast(
      SnackBar(
        content: Text(
          AppLocalizations.of(context)
              .deliveryLocationUpdatedTo(finalCity, cleanPin),
        ),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _onAddNewAddress(BuildContext context, List<AddressEntry> addresses) {
    if (addresses.length >= 3) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)
                .maximum3AddressesAllowedPleaseEditOrRemoveAnAddress,
          ),
          backgroundColor: AppColors.orange,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final user = context.read<AuthCubit>().currentUser;
    if (user == null) {
      AuthBottomSheet.show(
        context,
        requireAddress: true,
        onAuthenticated: () {
          AddEditAddressSheet.show(context, isFirstAddress: addresses.isEmpty);
        },
      );
      return;
    }

    AddEditAddressSheet.show(context, isFirstAddress: addresses.isEmpty);
  }

  void _onEditAddress(BuildContext context, AddressEntry addr) {
    AddEditAddressSheet.show(context, initialAddress: addr);
  }

  void _onDeleteAddress(BuildContext context, AddressEntry addr) async {
    final authCubit = context.read<AuthCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(l10n.deleteAddress),
        content: Text(
          l10n.areYouSureYouWantToDelete2(addr.label, addr.shortLocation),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final ok = await authCubit.deleteUserAddress(addr.id);
      if (ok) {
        messenger.showAppToast(
          SnackBar(
            content: Text(l10n.addressDeleted),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authCubit = context.watch<AuthCubit>();
    final user = authCubit.currentUser;
    final addresses = user?.addresses ?? const <AddressEntry>[];
    final active = AuthSession.activeAddress;
    final viewInsets = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(bottom: viewInsets),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          AppSpacing.v12,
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
          AppSpacing.v12,

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocalizations.of(context).selectDeliveryLocation,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        AppLocalizations.of(
                          context,
                        ).selectAnAddressToSeeProductAvailabilityAndDeliveryFees,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.gray500,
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
          ),
          const Divider(height: 16),

          // Search Pincode Bar (Amazon/Flipkart Style)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.slate50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.slate200),
              ),
              child: Row(
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Icon(
                      Icons.search,
                      color: AppColors.slate500,
                      size: 20,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _pincodeSearchCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      decoration: InputDecoration(
                        hintText: AppLocalizations.of(context)
                            .enter6DigitDeliveryPincode,
                        hintStyle: const TextStyle(
                          color: AppColors.slate400,
                          fontSize: 13,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                        ),
                      ),
                      onSubmitted: _applyPincode,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _applyPincode(_pincodeSearchCtrl.text),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    child: Text(
                      AppLocalizations.of(context).apply,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          AppSpacing.v8,

          // Scrollable Options & Saved Addresses
          Flexible(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              physics: const BouncingScrollPhysics(),
              children: [
                // 1. Use Current Location Action
                _buildActionCard(
                  icon: Icons.my_location,
                  iconColor: AppColors.primary,
                  bgColor: AppColors.primarySoft,
                  title: AppLocalizations.of(context).useCurrentLocation,
                  subtitle: _detectingLocation
                      ? AppLocalizations.of(context)
                            .detectingYourCurrentLocation
                      : AppLocalizations.of(context)
                            .autoDetectViaGpsDeviceNetwork,
                  isLoading: _detectingLocation,
                  onTap: _detectingLocation ? null : _useCurrentLocation,
                ),

                AppSpacing.v10,

                // 2. Add New Address Action
                _buildActionCard(
                  key: const Key('location-picker-add-address'),
                  icon: Icons.add_location_alt_outlined,
                  iconColor: AppColors.secondary,
                  bgColor: const Color(0xFFECEBFF),
                  title: AppLocalizations.of(context).addNewAddress,
                  subtitle: addresses.length >= 3
                      ? AppLocalizations.of(context).maximum3AddressesSaved
                      : AppLocalizations.of(context)
                            .saveHomeWorkOrOtherAddressSaved3(
                              '${addresses.length}',
                            ),
                  trailingBadge: '${addresses.length}/3',
                  onTap: () => _onAddNewAddress(context, addresses),
                ),

                if (addresses.isNotEmpty) ...[
                  AppSpacing.v20,
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        AppLocalizations.of(context).savedAddresses,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: AppColors.gray500,
                        ),
                      ),
                      Text(
                        AppLocalizations.of(context)
                            .of3Added('${addresses.length}'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.gray400,
                        ),
                      ),
                    ],
                  ),
                  AppSpacing.v10,

                  // List of saved addresses
                  ...addresses.map((addr) {
                    final isSelected =
                        active?.id == addr.id ||
                        (active == null && addr.isDefault);

                    return _buildAddressCard(
                      context,
                      addr: addr,
                      isSelected: isSelected,
                      company: widget.company,
                      onSelect: () {
                        context.read<AuthCubit>().selectActiveAddress(addr);
                        Navigator.of(context).pop(addr);
                      },
                      onEdit: () => _onEditAddress(context, addr),
                      onDelete: () => _onDeleteAddress(context, addr),
                    );
                  }),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCard({
    Key? key,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required String title,
    required String subtitle,
    String? trailingBadge,
    bool isLoading = false,
    VoidCallback? onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.gray200),
          boxShadow: const [
            BoxShadow(
              color: Color.fromRGBO(0, 0, 0, 0.02),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
              child: isLoading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: iconColor,
                      ),
                    )
                  : Icon(icon, color: iconColor, size: 20),
            ),
            AppSpacing.h14,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  AppSpacing.v2,
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.gray500,
                    ),
                  ),
                ],
              ),
            ),
            if (trailingBadge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  trailingBadge,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: AppColors.gray600,
                  ),
                ),
              )
            else
              const Icon(Icons.chevron_right, color: AppColors.gray400),
          ],
        ),
      ),
    );
  }

  Widget _buildAddressCard(
    BuildContext context, {
    required AddressEntry addr,
    required bool isSelected,
    Company? company,
    required VoidCallback onSelect,
    required VoidCallback onEdit,
    required VoidCallback onDelete,
  }) {
    final label = addr.label.isNotEmpty
        ? addr.label
        : AppLocalizations.of(context).home;
    final isHome = label.toLowerCase() == 'home';
    final isWork = label.toLowerCase() == 'work';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFFFFF8F7) : AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelected ? AppColors.primary : AppColors.gray200,
          width: isSelected ? 1.5 : 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, 0.03),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top label, custom radio indicator, default badge
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isHome
                          ? AppColors.primarySoft
                          : isWork
                          ? const Color(0xFFECEBFF)
                          : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isHome
                              ? Icons.home
                              : isWork
                              ? Icons.work
                              : Icons.location_on,
                          size: 13,
                          color: isHome
                              ? AppColors.primary
                              : isWork
                              ? AppColors.secondary
                              : AppColors.gray600,
                        ),
                        AppSpacing.h4,
                        Text(
                          label.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: isHome
                                ? AppColors.primary
                                : isWork
                                ? AppColors.secondary
                                : AppColors.gray600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (addr.isDefault) ...[
                    AppSpacing.h8,
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE6F7F2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        AppLocalizations.of(context).defaultBadge,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF00875A),
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  // Modern custom radio circle indicator (0 deprecations)
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : const Color(0xFFD1D5DB),
                        width: isSelected ? 6 : 1.5,
                      ),
                      color: AppColors.white,
                    ),
                  ),
                ],
              ),

              AppSpacing.v8,

              // Name & Phone
              if (addr.name.isNotEmpty || addr.phone.isNotEmpty) ...[
                Row(
                  children: [
                    if (addr.name.isNotEmpty)
                      Text(
                        addr.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    if (addr.name.isNotEmpty && addr.phone.isNotEmpty)
                      const Text(
                        '  •  ',
                        style: TextStyle(color: AppColors.grey),
                      ),
                    if (addr.phone.isNotEmpty)
                      Text(
                        addr.phone,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.gray600,
                        ),
                      ),
                  ],
                ),
                AppSpacing.v4,
              ],

              // Formatted Address
              Text(
                addr.formattedAddress,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.gray600,
                  height: 1.35,
                ),
              ),

              // Store delivery availability check if company is passed
              if (company != null) ...[
                AppSpacing.v8,
                _buildCompanyDeliveryStatus(company, addr),
              ],

              const Divider(height: 18),

              // Bottom Actions: Edit & Delete
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: AppColors.gray600,
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: Text(
                      AppLocalizations.of(context).edit,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    onPressed: onEdit,
                  ),
                  AppSpacing.h8,
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: AppColors.redAccent,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: Text(
                      AppLocalizations.of(context).delete,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    onPressed: onDelete,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompanyDeliveryStatus(Company company, AddressEntry addr) {
    if (company.isSelfPickupOnly ||
        (!company.allowsHomeDelivery && company.allowsSelfPickup)) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF3E0),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.storefront, size: 14, color: Color(0xFFE65100)),
            AppSpacing.h6,
            Text(
              AppLocalizations.of(context).storeOnlySupportsSelfPickup,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFFE65100),
              ),
            ),
          ],
        ),
      );
    }

    return FutureBuilder(
      future: repo.deliveryCharge(addr.pincode, company.id),
      builder: (context, snap) {
        final charge = snap.data;
        final delivers = charge != null || addr.pincode.isNotEmpty;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: delivers ? const Color(0xFFE6F7F2) : const Color(0xFFFFEBEE),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                delivers ? Icons.check_circle_outline : Icons.error_outline,
                size: 14,
                color: delivers ? const Color(0xFF00875A) : AppColors.red,
              ),
              AppSpacing.h6,
              Text(
                delivers
                    ? AppLocalizations.of(context).deliveryAvailableTo(
                        addr.pincode.isNotEmpty
                            ? addr.pincode
                            : AppLocalizations.of(context).thisAddress,
                      )
                    : AppLocalizations.of(context)
                          .deliveryNotAvailableToThisPincode,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: delivers ? const Color(0xFF00875A) : AppColors.red,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
