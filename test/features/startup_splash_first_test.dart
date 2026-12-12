import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/features/splash/splash_screen.dart';
import 'package:myshop/main.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The splash is the first thing drawn: it is on screen before the services
/// have started, and the app takes over when they are ready.
void main() {
  setUp(SplashClock.reset);

  testWidgets('the splash shows at once, before the services are ready', (
    tester,
  ) async {
    final gate = Completer<bool>();
    await tester.pumpWidget(
      StartupApp(
        initialize: () => gate.future,
        appBuilder: (_) => const MaterialApp(home: Text('THE APP')),
      ),
    );

    // The very first frame: the splash, nothing blank, no app yet.
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('Mega Basket Hub'), findsOneWidget);
    expect(find.text('THE APP'), findsNothing);

    // Still starting: the splash stays (and animates) while it waits.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('THE APP'), findsNothing);
  });

  testWidgets('the services start only after the first frame is drawn', (
    tester,
  ) async {
    var started = false;
    await tester.pumpWidget(
      StartupApp(
        initialize: () async {
          started = true;
          return true;
        },
        appBuilder: (_) => const MaterialApp(home: Text('THE APP')),
      ),
    );
    // The first frame has been built; the heavy work has not begun yet.
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(started, isFalse);
    await tester.pump(const Duration(milliseconds: 20));
    expect(started, isTrue);
  });

  testWidgets('when the services are ready the app takes over', (tester) async {
    final gate = Completer<bool>();
    bool? seen;
    await tester.pumpWidget(
      StartupApp(
        initialize: () => gate.future,
        appBuilder: (ready) {
          seen = ready;
          return const MaterialApp(home: Text('THE APP'));
        },
      ),
    );
    gate.complete(true);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('THE APP'), findsOneWidget);
    expect(find.byType(SplashScreen), findsNothing);
    expect(seen, isTrue);
  });

  testWidgets('a start-up failure still opens the app (in mock mode)', (
    tester,
  ) async {
    bool? seen;
    await tester.pumpWidget(
      StartupApp(
        initialize: () async => throw StateError('boom'),
        appBuilder: (ready) {
          seen = ready;
          return const MaterialApp(home: Text('THE APP'));
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('THE APP'), findsOneWidget);
    expect(seen, isFalse);
  });

  testWidgets('the preview splash only draws: no navigation, no session', (
    tester,
  ) async {
    // No router, no AuthCubit above it: it must not need either.
    await tester.pumpWidget(
      const MaterialApp(home: SplashScreen(preview: true)),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('the splash display time counts from its first frame', () {
    SplashClock.start();
    expect(SplashClock.sinceFirstFrame, lessThan(const Duration(seconds: 2)));
  });

  group('responsive layouts', () {
    Future<void> open(
      WidgetTester tester,
      Size size, {
      double safeTop = 28,
      double safeBottom = 0,
    }) async {
      PackageInfo.setMockInitialValues(
        appName: 'Mega Basket Hub',
        packageName: 'com.example.megabaskethub',
        version: '2.4.0',
        buildNumber: '1',
        buildSignature: '',
      );
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: EdgeInsets.only(top: safeTop, bottom: safeBottom),
          ),
          child: const MaterialApp(home: SplashScreen(preview: true)),
        ),
      );
    }

    final logo = find.byKey(const Key('splash-logo'));
    Rect rectOf(WidgetTester tester, Finder f) => tester.getRect(f.first);

    // Checks common to every layout, once the logo has settled.
    void commonChecks(WidgetTester tester, Size size, {required bool wide}) {
      final screen = Offset.zero & size;
      final logoRect = rectOf(tester, logo);
      final title = rectOf(tester, find.text('Mega Basket Hub'));
      final tagline = rectOf(
        tester,
        find.text('Smart Shopping, Delivered Fresh'),
      );

      // The logo keeps its proportions and sits on the middle line.
      expect(logoRect.width, closeTo(logoRect.height, 0.01));
      expect(logoRect.center.dx, closeTo(size.width / 2, 0.6));
      expect(logoRect.width, greaterThanOrEqualTo(60));
      if (!wide) expect(logoRect.width, closeTo(110, 0.6));

      // Logo, title and tagline stack in that order without touching.
      expect(logoRect.bottom, lessThanOrEqualTo(title.top));
      expect(title.bottom, lessThanOrEqualTo(tagline.top));
      expect(title.center.dx, closeTo(size.width / 2, 1));
      expect(tagline.center.dx, closeTo(size.width / 2, 1));

      // Everything is on the screen.
      for (final r in [logoRect, title, tagline]) {
        expect(screen.inflate(0.5).contains(r.topLeft), isTrue);
        expect(screen.inflate(0.5).contains(r.bottomRight), isTrue);
      }
      expect(logoRect.top, greaterThanOrEqualTo(28));

      // The loading part is below the branding and has a progress bar.
      final bar = rectOf(tester, find.byKey(const Key('splash-progress')));
      expect(bar.top, greaterThan(tagline.bottom));
      expect(bar.bottom, lessThanOrEqualTo(size.height));
      expect(find.byKey(const Key('splash-percent')), findsOneWidget);
      expect(find.text('Loading shopping experience...'), findsOneWidget);

      expect(tester.takeException(), isNull);
    }

    group('mobile', () {
      for (final w in const [375.0, 390.0, 426.0, 430.0]) {
        testWidgets('$w px wide', (tester) async {
          final size = Size(w, w * 2.2);
          await open(tester, size);

          // First frame: where the native launch screen has the logo.
          var r = rectOf(tester, logo);
          expect((r.center.dx - w / 2).abs(), lessThan(0.6));
          expect((r.center.dy - size.height / 2).abs(), lessThan(0.6));
          expect(r.width, closeTo(SplashScreen.nativeLogoDp, 0.6));

          // Midway it is moving up, growing, still centred sideways.
          await tester.pump(const Duration(milliseconds: 500));
          r = rectOf(tester, logo);
          expect(r.center.dy, lessThan(size.height / 2));
          expect(r.center.dx, closeTo(w / 2, 0.6));

          await tester.pump(const Duration(seconds: 2));
          commonChecks(tester, size, wide: false);

          // "MEGA BASKET HUB COMMERCE" centred near the top.
          final brand = rectOf(tester, find.byKey(const Key('splash-brand')));
          expect(find.text('MEGA BASKET HUB COMMERCE'), findsOneWidget);
          expect(brand.center.dx, closeTo(w / 2, 1));
          expect(brand.bottom, lessThan(rectOf(tester, logo).top));

          // Loading text left and percentage right on one row, bar below,
          // version below the bar, all near the bottom.
          final loading = rectOf(
            tester,
            find.text('Loading shopping experience...'),
          );
          final pct = rectOf(tester, find.byKey(const Key('splash-percent')));
          final bar = rectOf(tester, find.byKey(const Key('splash-progress')));
          final version = rectOf(
            tester,
            find.byKey(const Key('splash-version')),
          );
          expect((loading.center.dy - pct.center.dy).abs(), lessThan(8));
          expect(loading.left, lessThan(w / 2));
          expect(pct.right, greaterThan(w / 2));
          expect(bar.top, greaterThan(loading.bottom));
          expect(version.top, greaterThanOrEqualTo(bar.bottom));
          expect(bar.top, greaterThan(size.height * 0.75));
          // No wide-layout elements.
          expect(find.text('Mega Basket Hub Web'), findsNothing);
          expect(find.byKey(const Key('splash-loading-card')), findsNothing);
        });
      }

      testWidgets('a short phone keeps everything clear', (tester) async {
        const size = Size(360, 560);
        await open(tester, size);
        await tester.pump(const Duration(seconds: 2));
        commonChecks(tester, size, wide: false);
      });
    });

    group('wide (tablet and web)', () {
      for (final size in const [
        Size(768, 1024), // tablet portrait
        Size(1024, 768), // tablet landscape / small web
        Size(1280, 800),
        Size(1398, 1126), // the reference
        Size(1920, 1080),
      ]) {
        testWidgets('${size.width.toInt()} x ${size.height.toInt()}', (
          tester,
        ) async {
          await open(tester, size, safeTop: 0);

          // First frame: the native logo's place and size.
          var r = rectOf(tester, logo);
          expect((r.center.dx - size.width / 2).abs(), lessThan(0.6));
          expect((r.center.dy - size.height / 2).abs(), lessThan(0.6));
          expect(r.width, closeTo(SplashScreen.nativeLogoDp, 0.6));

          await tester.pump(const Duration(seconds: 2));
          commonChecks(tester, size, wide: true);
          r = rectOf(tester, logo);
          expect(r.width, inInclusiveRange(76, 160.6));

          // Top-left brand, top-right version, footer left and right.
          final brand = rectOf(tester, find.text('Mega Basket Hub Web'));
          final version = rectOf(
            tester,
            find.byKey(const Key('splash-version')),
          );
          expect(brand.center.dx, lessThan(size.width / 3));
          expect(brand.top, lessThan(size.height * 0.1));
          expect(version.left, greaterThan(size.width * 0.6));
          expect(version.top, lessThan(size.height * 0.1));
          final footerL = rectOf(
            tester,
            find.text('Mega Basket Hub Commerce Platform'),
          );
          final footerR = rectOf(
            tester,
            find.text('Delivery · Secure Checkout'),
          );
          expect(footerL.center.dx, lessThan(size.width / 2));
          expect(footerR.center.dx, greaterThan(size.width / 2));
          expect(footerL.top, greaterThan(size.height * 0.85));
          expect((footerL.center.dy - footerR.center.dy).abs(), lessThan(4));

          // The loading card: compact, centred, below the tagline, with the
          // percentage, the bar and the sync message inside.
          final card = rectOf(
            tester,
            find.byKey(const Key('splash-loading-card')),
          );
          final tagline = rectOf(
            tester,
            find.text('Smart Shopping, Delivered Fresh'),
          );
          expect(card.center.dx, closeTo(size.width / 2, 1));
          expect(card.width, inInclusiveRange(300, 520.5));
          expect(card.top, greaterThan(tagline.bottom));
          expect(card.bottom, lessThan(footerL.top));
          for (final k in ['splash-percent', 'splash-progress']) {
            final inner = rectOf(tester, find.byKey(Key(k)));
            expect(card.contains(inner.topLeft), isTrue, reason: k);
            expect(card.contains(inner.bottomRight), isTrue, reason: k);
          }
          expect(
            find.text('Syncing fresh catalog & personalized deals'),
            findsOneWidget,
          );
          expect(find.text('MEGA BASKET HUB COMMERCE'), findsNothing);
        });
      }
    });

    testWidgets('the percentage climbs and never goes backwards', (
      tester,
    ) async {
      await open(tester, const Size(390, 844));
      int pct() => int.parse(
        (tester.widget<Text>(find.byKey(const Key('splash-percent'))).data!)
            .replaceAll('%', ''),
      );
      var last = pct();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 600));
        final now = pct();
        expect(now, greaterThanOrEqualTo(last));
        last = now;
      }
      expect(last, greaterThan(50));
      expect(last, lessThanOrEqualTo(99), reason: '100 only on leaving');
    });

    testWidgets('rebuilding does not restart the animation', (tester) async {
      const size = Size(390, 844);
      await open(tester, size);
      await tester.pump(const Duration(seconds: 2));
      final settled = rectOf(tester, logo);
      // A rebuild (a size change that keeps the layout) leaves it settled.
      tester.view.physicalSize = const Size(392, 846);
      await tester.pump(const Duration(milliseconds: 50));
      final after = rectOf(tester, logo);
      expect((after.width - settled.width).abs(), lessThan(0.6));
      expect(after.top, greaterThan(settled.top - 30));
    });
  });
}
