import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/models/app_user.dart';
import 'package:myshop/core/services/secure_session_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Start-up must not wait on a slow platform store. Some phones' secure
/// storage takes over a second to answer; the saved session must still come
/// back at once, and saving must not wait for it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const user = AppUser(
    id: 'u1',
    name: 'Asha',
    email: 'a@b.c',
    mobileNumber: '9876543210',
    role: 'user',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // A secure storage that never answers (the worst case).
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) => Completer<Object?>().future,
        );
  });

  test('saving does not wait for the secure store', () async {
    final clock = Stopwatch()..start();
    await SecureSessionCache.instance.save(user);
    expect(clock.elapsedMilliseconds, lessThan(600));
  });

  test(
    'the saved session is restored at once, whatever the secure store does',
    () async {
      await SecureSessionCache.instance.save(user);

      final clock = Stopwatch()..start();
      final restored = await SecureSessionCache.instance.restore();
      expect(restored?.id, 'u1');
      expect(restored?.mobileNumber, '9876543210');
      expect(
        clock.elapsedMilliseconds,
        lessThan(600),
        reason: 'it used to wait ~1.2 s for the secure store first',
      );
    },
  );

  test(
    'without a saved session it still asks the secure store (and gives up)',
    () async {
      final restored = await SecureSessionCache.instance.restore();
      expect(restored, isNull);
    },
  );

  test('sign-out clears the session', () async {
    await SecureSessionCache.instance.save(user);
    await SecureSessionCache.instance.clear();
    expect(await SecureSessionCache.instance.restore(), isNull);
  });
}
