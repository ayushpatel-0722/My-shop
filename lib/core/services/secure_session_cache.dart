import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_user.dart';

/// Secure local cache for non-authoritative user display metadata.
///
/// Security properties:
/// - On mobile (Android Keystore / iOS Keychain), stores cached profile metadata
///   in [FlutterSecureStorage] only (never in plaintext `SharedPreferences`).
/// - On Web, relies on Firebase Auth's IndexedDB persistence and never trusts
///   client-cached roles/permissions without verifying Firebase ID token claims.
/// - Purges any legacy `SharedPreferences` session keys (`cached_app_user_v2`,
///   `cached_app_user`) that previously used a static encryption seed.
class SecureSessionCache {
  SecureSessionCache._();
  static final SecureSessionCache instance = SecureSessionCache._();

  static const _key = 'secure_app_user_v3';
  static const _legacyPrefsKeys = ['cached_app_user_v2', 'cached_app_user'];
  static const _timeout = Duration(milliseconds: 1200);

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions.defaultOptions,
    iOptions: IOSOptions.defaultOptions,
  );

  /// Persists non-authoritative user display metadata in OS secure storage on native platforms.
  /// On Web, skips local persistence so roles/claims are always fetched from Firebase Auth.
  Future<void> save(AppUser user) async {
    if (kIsWeb) return;
    try {
      final rawJson = jsonEncode(user.toMap());
      await _storage.write(key: _key, value: rawJson).timeout(_timeout);
    } catch (e) {
      debugPrint('SecureSessionCache storage write: $e');
    }
  }

  /// Restores cached profile metadata from OS secure storage (native only).
  /// Callers MUST verify `FirebaseAuth.instance.currentUser` and ID token claims
  /// before granting any protected role or route access.
  Future<AppUser?> restore() async {
    await _purgeLegacyPrefs();
    if (kIsWeb) return null;

    try {
      final raw = await _storage.read(key: _key).timeout(_timeout);
      if (raw != null && raw.isNotEmpty && !raw.startsWith('ENC:')) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        return AppUser.fromMap(map);
      }
    } catch (e) {
      debugPrint('SecureSessionCache storage read: $e');
    }
    return null;
  }

  Future<void> _purgeLegacyPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in _legacyPrefsKeys) {
        if (prefs.containsKey(k)) {
          await prefs.remove(k);
        }
      }
    } catch (_) {}
  }

  /// Clears all cached session data completely on sign-out or token revocation.
  Future<void> clear() async {
    await Future.wait<void>([
      _purgeLegacyPrefs(),
      if (!kIsWeb)
        _storage.delete(key: _key).timeout(_timeout).catchError((_) {}),
    ]);
  }
}
