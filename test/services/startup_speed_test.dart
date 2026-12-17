import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/models/app_user.dart';
import 'package:myshop/core/services/secure_session_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Verifies [SecureSessionCache] security and non-blocking guarantees:
/// - Sensitive session metadata is stored only in OS secure storage (never in
///   plaintext SharedPreferences).
/// - Legacy SharedPreferences session keys are purged on restore/clear.
/// - Slow/hanging secure storage times out safely without crashing startup.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const user = AppUser(
    id: 'u1',
    name: 'Asha',
    email: 'a@b.c',
    mobileNumber: '9876543210',
    role: 'user',
  );

  test('saves and restores via secure storage without writing to SharedPreferences', () async {
    final vault = <String, String>{};
    SharedPreferences.setMockInitialValues({
      'cached_app_user_v2': 'legacy_blob',
      'cached_app_user': 'legacy_blob_v1',
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments as Map? ?? const {};
          final key = args['key']?.toString();
          switch (call.method) {
            case 'write':
              if (key != null) vault[key] = args['value']?.toString() ?? '';
              return null;
            case 'read':
              return key != null ? vault[key] : null;
            case 'delete':
              if (key != null) vault.remove(key);
              return null;
          }
          return null;
        });

    await SecureSessionCache.instance.save(user);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('secure_app_user_v3'), isFalse);

    final restored = await SecureSessionCache.instance.restore();
    expect(restored?.id, 'u1');
    expect(restored?.mobileNumber, '9876543210');
    // Legacy plaintext/static-key entries are purged.
    expect(prefs.containsKey('cached_app_user_v2'), isFalse);
    expect(prefs.containsKey('cached_app_user'), isFalse);

    await SecureSessionCache.instance.clear();
    expect(await SecureSessionCache.instance.restore(), isNull);
  });

  test('times out safely when secure storage hangs', () async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) => Completer<Object?>().future,
        );

    await SecureSessionCache.instance.save(user);
    expect(await SecureSessionCache.instance.restore(), isNull);
  });
}
