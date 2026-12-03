import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Phones stay upright: on Android and iOS, a screen whose shorter side is
/// under 600 logical pixels (a phone) is held in portrait, so turning the
/// phone does not rotate the app. Tablets, the web and desktop are left free
/// to rotate and resize.
class OrientationLock {
  const OrientationLock._();

  /// The shorter side (in logical pixels) from which a screen counts as a
  /// tablet and may rotate.
  static const double tabletShortestSide = 600;

  /// Whether a device of this [shortestSide] on this platform is held upright.
  static bool shouldLock({
    required double shortestSide,
    required bool isWeb,
    required TargetPlatform platform,
  }) {
    if (isWeb) return false;
    final mobile =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    return mobile && shortestSide < tabletShortestSide;
  }

  /// Applies the lock for the device this runs on (does nothing elsewhere).
  static Future<void> apply() async {
    final view = ui.PlatformDispatcher.instance.implicitView;
    if (view == null) return;
    final size = view.physicalSize / view.devicePixelRatio;
    final shortest = size.width < size.height ? size.width : size.height;
    if (!shouldLock(
      shortestSide: shortest,
      isWeb: kIsWeb,
      platform: defaultTargetPlatform,
    )) {
      return;
    }
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  }
}
