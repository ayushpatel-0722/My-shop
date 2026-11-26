import 'package:material_ui/material_ui.dart';

/// Single source of truth for the app's raw colors.
///
/// Brand and semantic colors are named by role. Neutrals follow the
/// slate/gray ramp (the hex values are the Tailwind palette), so the number
/// in the name tells you how light or dark it is (50 lightest, 900 darkest).
/// Widgets must use these instead of writing `Color(0x...)` inline.
class AppColors {
  AppColors._();

  // ── Brand ────────────────────────────────────────────────────────────
  /// Vibrant coral – primary brand color.
  static const Color primary = Color(0xFFFF5247);

  /// Very light coral tint used for soft badges and backgrounds.
  static const Color primarySoft = Color(0xFFFFEBEA);

  /// Royal blue – secondary brand color.
  static const Color secondary = Color(0xFF3D38D9);

  // ── Status ───────────────────────────────────────────────────────────
  /// Deep emerald used for success text and icons.
  static const Color success = Color(0xFF1E8F66);

  /// Red used for destructive actions and validation errors.
  static const Color danger = Color(0xFFDC2626);

  /// Dark red used for error text on light surfaces.
  static const Color errorDeep = Color(0xFFB3261E);

  // ── Text ─────────────────────────────────────────────────────────────
  /// Dark charcoal – default text on light surfaces.
  static const Color textPrimary = Color(0xFF1E2229);

  // ── Slate neutrals ───────────────────────────────────────────────────
  static const Color slate50 = Color(0xFFF8FAFC);
  static const Color slate100 = Color(0xFFF1F5F9);
  static const Color slate200 = Color(0xFFE2E8F0);
  static const Color slate300 = Color(0xFFCBD5E1);
  static const Color slate400 = Color(0xFF94A3B8);
  static const Color slate500 = Color(0xFF64748B);
  static const Color slate600 = Color(0xFF475569);
  static const Color slate700 = Color(0xFF334155);
  static const Color slate800 = Color(0xFF1E293B);

  // ── Gray neutrals ────────────────────────────────────────────────────
  static const Color gray200 = Color(0xFFE5E7EB);
  static const Color gray400 = Color(0xFF9CA3AF);
  static const Color gray500 = Color(0xFF6B7280);
  static const Color gray600 = Color(0xFF4B5563);

  // --- Material palette, aliased so screens never reach for `Colors.*` ------
  // Same values as the Flutter palette (nothing changes on screen); edit here
  // to restyle everywhere.
  static const Color white = Colors.white;
  static const Color black = Colors.black;
  static const Color transparent = Colors.transparent;
  static const MaterialColor grey = Colors.grey;
  static const MaterialColor red = Colors.red;
  static const MaterialAccentColor redAccent = Colors.redAccent;
  static const MaterialColor green = Colors.green;
  static const MaterialColor orange = Colors.orange;
  static const MaterialColor deepOrange = Colors.deepOrange;
  static const MaterialColor amber = Colors.amber;
  static const MaterialColor blue = Colors.blue;
  static const MaterialAccentColor blueAccent = Colors.blueAccent;
  static const MaterialColor blueGrey = Colors.blueGrey;
  static const MaterialColor teal = Colors.teal;
  static const MaterialColor indigo = Colors.indigo;
  static const MaterialColor purple = Colors.purple;
  static const MaterialColor deepPurple = Colors.deepPurple;
  static const MaterialColor pink = Colors.pink;
  static const MaterialColor cyan = Colors.cyan;
  static const MaterialColor brown = Colors.brown;
  static const Color black12 = Colors.black12;
  static const Color black26 = Colors.black26;
  static const Color black45 = Colors.black45;
  static const Color black54 = Colors.black54;
  static const Color black87 = Colors.black87;
  static const Color white10 = Colors.white10;
  static const Color white12 = Colors.white12;
  static const Color white24 = Colors.white24;
  static const Color white30 = Colors.white30;
  static const Color white38 = Colors.white38;
  static const Color white54 = Colors.white54;
  static const Color white60 = Colors.white60;
  static const Color white70 = Colors.white70;

  // --- Soft tints (category tiles, chips, card borders) ---------------------
  static const Color tintMint = Color(0xFFE6F7F2);
  static const Color tintIce = Color(0xFFEBF5FF);
  static const Color tintLavender = Color(0xFFF3E8FF);
  static const Color tintPeach = Color(0xFFFFF0E6);
  static const Color tintAmber = Color(0xFFFFF8E6);
  static const Color tintCyan = Color(0xFFE6F9FB);
  static const Color tintCoral = Color(0xFFFFD6D3);
  static const Color tintGreen = Color(0xFFE8F5E9);
  static const Color gray100 = Color(0xFFF3F4F6);
  static const Color gray50 = Color(0xFFF0F2F5);
  static const Color ink = Color(0xFF2D3139);
  static const Color iconOrange = Color(0xFFFF9800);
  static const Color iconGreen = Color(0xFF4CAF50);
  static const Color iconBlue = Color(0xFF2196F3);
}
