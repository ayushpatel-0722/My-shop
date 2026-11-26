import 'package:material_ui/material_ui.dart';

/// App-wide spacing: one place to define gaps between widgets.
///
/// Use [h] (horizontal gap, e.g. inside a `Row`) and [v] (vertical gap, e.g.
/// inside a `Column`) instead of writing `SizedBox(width: ...)` /
/// `SizedBox(height: ...)` in screens:
///
/// ```dart
/// Row(children: [icon, AppSpacing.h8, label])
/// Column(children: [title, AppSpacing.v12, body])
/// ```
///
/// `AppSpacing.h8` is the same as `SizedBox(width: 8)`; the number is the gap
/// in logical pixels. The scale values ([xs] ... [xxl]) are for padding and
/// custom sizes.
class AppSpacing {
  AppSpacing._();

  // Scale (logical pixels)
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  // Horizontal gaps (width)
  static const SizedBox h2 = SizedBox(width: 2);
  static const SizedBox h3 = SizedBox(width: 3);
  static const SizedBox h4 = SizedBox(width: 4);
  static const SizedBox h5 = SizedBox(width: 5);
  static const SizedBox h6 = SizedBox(width: 6);
  static const SizedBox h7 = SizedBox(width: 7);
  static const SizedBox h8 = SizedBox(width: 8);
  static const SizedBox h10 = SizedBox(width: 10);
  static const SizedBox h12 = SizedBox(width: 12);
  static const SizedBox h14 = SizedBox(width: 14);
  static const SizedBox h16 = SizedBox(width: 16);
  static const SizedBox h18 = SizedBox(width: 18);
  static const SizedBox h20 = SizedBox(width: 20);
  static const SizedBox h24 = SizedBox(width: 24);
  static const SizedBox h32 = SizedBox(width: 32);
  static const SizedBox h36 = SizedBox(width: 36);
  static const SizedBox h40 = SizedBox(width: 40);

  // Vertical gaps (height)
  static const SizedBox v2 = SizedBox(height: 2);
  static const SizedBox v3 = SizedBox(height: 3);
  static const SizedBox v4 = SizedBox(height: 4);
  static const SizedBox v6 = SizedBox(height: 6);
  static const SizedBox v7 = SizedBox(height: 7);
  static const SizedBox v8 = SizedBox(height: 8);
  static const SizedBox v9 = SizedBox(height: 9);
  static const SizedBox v10 = SizedBox(height: 10);
  static const SizedBox v12 = SizedBox(height: 12);
  static const SizedBox v14 = SizedBox(height: 14);
  static const SizedBox v16 = SizedBox(height: 16);
  static const SizedBox v18 = SizedBox(height: 18);
  static const SizedBox v20 = SizedBox(height: 20);
  static const SizedBox v22 = SizedBox(height: 22);
  static const SizedBox v24 = SizedBox(height: 24);
  static const SizedBox v28 = SizedBox(height: 28);
  static const SizedBox v32 = SizedBox(height: 32);
  static const SizedBox v40 = SizedBox(height: 40);
  static const SizedBox v42 = SizedBox(height: 42);
  static const SizedBox v48 = SizedBox(height: 48);
}
