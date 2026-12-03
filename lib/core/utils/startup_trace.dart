import 'package:flutter/foundation.dart';

/// Marks the steps of the app's start (debug / profile builds only), with the
/// time since `main()` began, so what a start spends time on can be read from
/// the log: `[startup] +812ms firebase ready`.
class StartupTrace {
  StartupTrace._();

  static final Stopwatch _clock = Stopwatch()..start();
  static final Set<String> _seen = <String>{};

  /// Milliseconds since `main()` started.
  static int get elapsedMs => _clock.elapsedMilliseconds;

  /// Logs [step] once (a repeated step is ignored).
  static void mark(String step) {
    if (kReleaseMode || !_seen.add(step)) return;
    debugPrint('[startup] +${_clock.elapsedMilliseconds}ms $step');
  }
}
