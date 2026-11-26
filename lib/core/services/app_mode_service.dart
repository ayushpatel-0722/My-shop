import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Available application operating modes.
enum AppMode {
  shopper,
  admin,
  employee;

  String get label {
    switch (this) {
      case AppMode.shopper:
        return 'Shopper / User';
      case AppMode.admin:
        return 'Admin';
      case AppMode.employee:
        return 'Employee';
    }
  }

  String get description {
    switch (this) {
      case AppMode.shopper:
        return 'Browse products, search, view categories, cart, and orders.';
      case AppMode.admin:
        return 'Manage catalog, inventory, categories, banners, and settings.';
      case AppMode.employee:
        return 'Order processing, packing queue, and fulfillment workflow.';
    }
  }

  IconData get icon {
    switch (this) {
      case AppMode.shopper:
        return Icons.shopping_bag_outlined;
      case AppMode.admin:
        return Icons.admin_panel_settings_outlined;
      case AppMode.employee:
        return Icons.badge_outlined;
    }
  }
}

/// Service to persist and manage the user's active application mode preference.
///
/// Note: On app startup, the app always starts in Shopper mode by default.
/// The persisted preference is maintained for Settings display and user choice memory.
class AppModeService with ChangeNotifier {
  AppModeService._();
  static final AppModeService instance = AppModeService._();

  static const String _prefKey = 'active_app_mode';

  AppMode _currentMode = AppMode.shopper;

  AppMode get currentMode => _currentMode;

  bool get isShopper => _currentMode == AppMode.shopper;
  bool get isAdmin => _currentMode == AppMode.admin;
  bool get isEmployee => _currentMode == AppMode.employee;

  String get currentModeName => _currentMode.label;
  String get currentModeDescription => _currentMode.description;
  IconData get currentModeIcon => _currentMode.icon;

  /// Loads the persisted app mode from SharedPreferences.
  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedStr = prefs.getString(_prefKey);
      if (savedStr != null) {
        _currentMode = AppMode.values.firstWhere(
          (m) => m.name == savedStr,
          orElse: () => AppMode.shopper,
        );
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[AppModeService] Failed to load mode: $e');
    }
  }

  /// Updates and persists the active app mode.
  Future<void> setMode(AppMode mode) async {
    _currentMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, mode.name);
    } catch (e) {
      debugPrint('[AppModeService] Failed to persist mode: $e');
    }
  }
}
