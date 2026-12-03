import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/utils/orientation_lock.dart';

void main() {
  bool lock(
    double side, {
    bool web = false,
    TargetPlatform p = TargetPlatform.android,
  }) => OrientationLock.shouldLock(shortestSide: side, isWeb: web, platform: p);

  test('phones are held upright on Android and iOS', () {
    expect(lock(360), isTrue);
    expect(lock(430, p: TargetPlatform.iOS), isTrue);
    expect(lock(599), isTrue);
  });

  test('tablets rotate freely', () {
    expect(lock(600), isFalse);
    expect(lock(768, p: TargetPlatform.iOS), isFalse);
  });

  test('the web and desktop are never locked', () {
    expect(lock(360, web: true), isFalse);
    expect(lock(360, p: TargetPlatform.macOS), isFalse);
    expect(lock(360, p: TargetPlatform.windows), isFalse);
  });
}
