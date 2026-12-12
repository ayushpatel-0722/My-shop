import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_constants.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/routes/app_router.dart';
import '../../core/config/environment.dart';
import '../../core/services/app_mode_service.dart';
import '../../core/services/auth_session.dart';
import '../../core/utils/startup_trace.dart';
import '../auth/auth_cubit.dart';

/// Modern, attractive splash screen for Mega Basket Hub.
///
/// Features:
/// - Deep multi-stop gradient background with ambient light spheres.
/// - Floating decorative shopping elements with gentle sine-wave animation.
/// - Branded logo entrance with scale, bounce and soft shadow glow.
/// - Stylized "Mega Basket Hub" typography with gradient shader mask.
/// - Consistent 5-second display, counted from its first frame.
/// - Automatic navigation to the Shopper Home Screen (`/home`).
/// - Graceful error and retry handling so the user is never stuck.
class SplashScreen extends StatefulWidget {
  /// [preview]: only the splash's look and animation, with nothing behind it
  /// (no session, no navigation). It is what the first frame shows while the
  /// app's services start, before the router exists; the real splash then
  /// carries on from the same moment of the animation (see [SplashClock]).
  const SplashScreen({super.key, this.preview = false});

  final bool preview;

  /// The part of its full size the logo has when the splash begins: what the
  /// native launch screens (Android, iOS, web) draw. Their images are made at
  /// this scale.
  static const double launchLogoScale = 0.65;

  /// The size, in logical pixels, of the logo badge the native launch screens
  /// draw (the badge's reference size of 110 at [launchLogoScale]). The splash
  /// starts its logo at exactly this size, whatever size the logo ends at.
  static const double nativeLogoDp = 110 * launchLogoScale;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entranceCtrl;
  late final Animation<double> _bgFade;
  late final Animation<double> _logoMove;
  late final Animation<double> _logoGrow;
  late final Animation<double> _textFade;
  late final Animation<Offset> _textSlide;

  late final AnimationController _floatingCtrl;

  /// The loading percentage's clock (display only): the splash's 5 seconds.
  late final AnimationController _progressCtrl;
  double _progressFloor = 0;
  final ValueNotifier<String> _version = ValueNotifier<String>('');

  bool _navigated = false;
  Timer? _splashTimer;
  bool _hasError = false;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();

    // 1. Entrance animation (1200ms)
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _bgFade = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.0, 0.5, curve: Curves.easeIn),
    );

    // The native launch screen has been showing the logo at the centre of the
    // screen, at [launchLogoScale] of its full size. The first Flutter frame
    // draws it exactly there - same place, same size, fully visible, so
    // nothing jumps and nothing appears twice - and then it glides up to its
    // place at the top of the splash while it grows to full size. (The native
    // view itself cannot be animated: it is replaced the moment Flutter draws
    // its first frame, so the hand-over is a match, followed by this move.)
    _logoMove = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.15, 0.85, curve: Curves.easeInOutCubic),
    );
    // 0 -> 1 over the same stretch: how much of the way from the native
    // size to its full size the logo has grown.
    _logoGrow = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.15, 0.85, curve: Curves.easeOutCubic),
    );
    _textFade = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.4, 0.9, curve: Curves.easeIn),
    );

    _textSlide = Tween<Offset>(begin: const Offset(0.0, 0.25), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _entranceCtrl,
            curve: const Interval(0.4, 0.9, curve: Curves.easeOutCubic),
          ),
        );

    // A splash that is already on screen (the preview) carries on from where
    // its animation is, instead of starting again.
    SplashClock.start();
    final elapsedMs = SplashClock.sinceFirstFrame.inMilliseconds;
    final entranceFrom = (elapsedMs / 1200).clamp(0.0, 1.0);
    _entranceCtrl.forward(from: entranceFrom);

    final isTest = WidgetsBinding.instance.runtimeType.toString().contains(
      'TestWidgetsFlutterBinding',
    );

    // The loading percentage runs over the splash's display time, from where
    // the splash already is (a preview that has been showing).
    _progressCtrl = AnimationController(vsync: this, duration: _displayTime)
      ..forward(
        from:
            (SplashClock.sinceFirstFrame.inMilliseconds /
                    _displayTime.inMilliseconds)
                .clamp(0.0, 1.0),
      );
    unawaited(_loadVersion());

    // 2. Gentle continuous floating elements animation
    _floatingCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    if (!isTest) {
      // The floating elements' position continues too (a triangle wave over
      // 4 s up, 4 s down).
      final phase = (elapsedMs % 8000) / 4000;
      _floatingCtrl.value = phase <= 1 ? phase : 2 - phase;
      _floatingCtrl.repeat(reverse: true);
    }

    // 3. Kick off startup initialization and navigation (the preview only
    // shows the splash: the real one, once the app is ready, does this).
    if (widget.preview) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => StartupTrace.mark('first splash frame'),
      );
    } else {
      _startInitialization();
    }
  }

  /// "v2.4.0-uat": the app's version, with the environment on the UAT build.
  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      _version.value =
          'v${info.version}${EnvironmentConfig.isUat ? '-uat' : ''}';
    } catch (_) {
      // No version to show (a test, or the plugin is missing): nothing is.
    }
  }

  Future<void> _startInitialization() async {
    final isTest = WidgetsBinding.instance.runtimeType.toString().contains(
      'TestWidgetsFlutterBinding',
    );
    StartupTrace.mark('splash shown');
    // The services are up (this splash only starts once the app is built).
    if (_progressFloor < 0.35) _progressFloor = 0.35;
    try {
      AuthCubit? auth;
      try {
        auth = context.read<AuthCubit>();
      } catch (_) {}

      // The two things the first screen depends on, together: the saved side
      // (Admin / Employee / Shopper) and the restored session. The splash
      // stays only for as long as they take: no minimum, no fixed wait.
      await Future.wait<void>([
        AppModeService.instance.init(),
        if (auth != null && auth.state.restoring)
          auth.stream
              .firstWhere((s) => !s.restoring)
              .timeout(
                // A safety net for a restore that never answers; a normal
                // restore (the cached session) takes a few milliseconds.
                isTest
                    ? const Duration(milliseconds: 100)
                    : const Duration(milliseconds: 2500),
              )
              .then<void>((_) {})
              .catchError((Object _) {}),
      ]);
      if (!mounted) return;
      if (_progressFloor < 0.7) _progressFloor = 0.7;
      StartupTrace.mark('ready to leave splash');

      // The splash keeps its display time: 5 seconds from the moment it first
      // appeared (none in unit tests). The restore above runs inside it.
      final splashDuration = isTest
          ? Duration.zero
          : const Duration(seconds: 5);
      final remaining = splashDuration - SplashClock.sinceFirstFrame;
      if (remaining <= Duration.zero) {
        if (!_navigated) _proceedToStartRoute();
      } else {
        _splashTimer = Timer(remaining, () {
          if (mounted && !_navigated) _proceedToStartRoute();
        });
      }
    } catch (e) {
      debugPrint('[SplashScreen] Initialization warning: $e');
      if (mounted && !_navigated) {
        setState(() {
          _hasError = true;
          _errorMessage = e.toString();
        });
      }
    }
  }

  /// Where the app opens: the side that was active when it was closed (Admin,
  /// Employee or Shopper), but only when the restored session really belongs
  /// to that side. Anything else - no session, an expired one, a role that no
  /// longer matches, an unknown saved value - opens the Shopper app, and the
  /// router's own guards still decide what a protected screen may show.
  String _startRoute() {
    final mode = AppModeService.instance.currentMode;
    final user = AuthSession.currentUser;
    if (user != null && !AuthSession.isRestoring) {
      if (mode == AppMode.admin && user.isAdmin) return AppRoutes.admin;
      if (mode == AppMode.employee && user.isEmployee) {
        return employeeHomeFor(user);
      }
    }
    if (mode != AppMode.shopper) {
      // The saved side is not valid for this session any more: forget it.
      AppModeService.instance.setMode(AppMode.shopper);
    }
    return AppRoutes.home;
  }

  /// The "Continue to Store" button of the error state: always the shop.
  void _proceedToShopperHome() {
    if (_navigated || !mounted) return;
    _navigated = true;
    _splashTimer?.cancel();
    try {
      _floatingCtrl.stop();
    } catch (_) {}
    context.go(AppRoutes.home);
  }

  void _proceedToStartRoute() {
    if (_navigated || !mounted) return;
    _navigated = true;
    _splashTimer?.cancel();
    try {
      _floatingCtrl.stop();
    } catch (_) {}
    context.go(_startRoute());
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    _entranceCtrl.dispose();
    _floatingCtrl.dispose();
    _progressCtrl.dispose();
    _version.dispose();
    super.dispose();
  }

  // --------------------------------------------------------------- Layout --

  /// Screens at least this wide get the wide (web / tablet / desktop)
  /// layout; narrower ones the mobile layout.
  static const double wideBreakpoint = 700;

  /// The splash's 5 seconds of display time: the progress runs over them.
  static const Duration _displayTime = Duration(seconds: 5);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: LayoutBuilder(
        builder: (context, box) {
          final media = MediaQuery.of(context);
          final m = _SplashMetrics(
            width: box.maxWidth,
            height: box.maxHeight,
            safeTop: media.padding.top,
            safeBottom: media.padding.bottom,
            wide: box.maxWidth >= wideBreakpoint,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Deep multi-stop gradient background
              FadeTransition(
                opacity: _bgFade,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF090D16),
                        Color(0xFF0F172A),
                        Color(0xFF1E1B4B),
                        Color(0xFF28112B),
                      ],
                      stops: [0.0, 0.35, 0.75, 1.0],
                    ),
                  ),
                ),
              ),

              // 2. Ambient lighting spheres
              Positioned(
                top: -60,
                right: -40,
                child: _AmbientGlowSphere(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  size: 280,
                ),
              ),
              Positioned(
                bottom: -80,
                left: -50,
                child: _AmbientGlowSphere(
                  color: AppColors.secondary.withValues(alpha: 0.18),
                  size: 320,
                ),
              ),
              Positioned(
                top: m.height * 0.38,
                left: m.width * 0.5 - 130,
                child: _AmbientGlowSphere(
                  color: const Color(0xFFFF6B61).withValues(alpha: 0.12),
                  size: 260,
                ),
              ),

              // 3. Decorative shopping icons, around the edges
              _decorations(m),

              // 4. Branding at the top and, on wide screens, the footer
              ..._chrome(m),

              // 5. The logo: it starts at the centre of the screen (where the
              // native launch screen draws it) and settles in its place.
              _animatedLogo(m),

              // 6. Title and tagline, under the logo's final place
              Positioned(
                top: m.textTop,
                left: 0,
                right: 0,
                child: SlideTransition(
                  position: _textSlide,
                  child: FadeTransition(
                    opacity: _textFade,
                    child: _titleBlock(m),
                  ),
                ),
              ),

              // 7. Loading (or the error notice)
              _loading(m),
            ],
          );
        },
      ),
    );
  }

  // --- the logo ---

  /// Starts where the native launch screen has the logo (the screen's centre,
  /// [SplashScreen.launchLogoScale] of the reference size) and glides to its
  /// place in this layout while it grows to full size. The same moment of the
  /// animation continues from the preview to the real splash (see
  /// [SplashClock]); it never restarts on a rebuild.
  Widget _animatedLogo(_SplashMetrics m) {
    // The box holds the badge and its ring; the badge itself is centred in it.
    final ring = m.logoSize * 0.09;
    final startTop = (m.height - m.logoSize) / 2 - ring;
    final endTop = m.logoTop - ring;
    final startScale = SplashScreen.nativeLogoDp / m.logoSize;
    return Positioned.fill(
      child: AnimatedBuilder(
        animation: _entranceCtrl,
        builder: (context, child) {
          final move = _logoMove.value;
          final top = startTop + (endTop - startTop) * move;
          final scale = startScale + (1.0 - startScale) * _logoGrow.value;
          return Stack(
            children: [
              Positioned(
                top: top,
                left: 0,
                right: 0,
                child: Center(
                  child: Transform.scale(scale: scale, child: child),
                ),
              ),
            ],
          );
        },
        child: _logoBadge(m.logoSize),
      ),
    );
  }

  /// The round white badge with the logo (as the native launch screen shows
  /// it), with a thin ring around it that fades in with the text.
  Widget _logoBadge(double size) {
    final ring = size * 0.09;
    return SizedBox(
      width: size + ring * 2,
      height: size + ring * 2,
      child: Stack(
        alignment: Alignment.center,
        children: [
          FadeTransition(
            opacity: _textFade,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.white.withValues(alpha: 0.14),
                  width: 1.5,
                ),
              ),
            ),
          ),
          Container(
            key: const Key('splash-logo'),
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.white,
              boxShadow: [
                BoxShadow(
                  color: AppColors.black.withValues(alpha: 0.18),
                  blurRadius: 32,
                  spreadRadius: 2,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Center(
              child: Image.asset(
                'assets/images/app_logo_remove_bg.png',
                width: size * 0.62,
                height: size * 0.62,
                // The file is 1254 px: decode it near its on-screen size (3x
                // for sharp phone screens). Its proportions are kept.
                cacheWidth: (size * 0.62 * 3).round(),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.storefront_rounded,
                  size: 56,
                  color: AppColors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _titleBlock(_SplashMetrics m) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: m.hPad),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                colors: [AppColors.white, Color(0xFFFFF1F0), Color(0xFFFF8B82)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ).createShader(bounds),
              child: Text(
                AppConstants.appName,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: m.titleSize,
                  fontWeight: FontWeight.w900,
                  color: AppColors.white,
                  letterSpacing: 1.2,
                  height: 1.15,
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: m.wide ? 10 : 8),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: m.hPad),
          child: Text(
            AppConstants.tagline,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: m.taglineSize,
              fontWeight: FontWeight.w400,
              color: AppColors.white.withValues(alpha: 0.72),
              letterSpacing: 0.6,
              height: 1.25,
            ),
          ),
        ),
      ],
    );
  }

  // --- top branding, footer ---

  List<Widget> _chrome(_SplashMetrics m) {
    final style = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: AppColors.white.withValues(alpha: 0.55),
      letterSpacing: 1.2,
    );
    Widget version() => ValueListenableBuilder<String>(
      valueListenable: _version,
      builder: (context, v, _) => Text(
        v,
        key: const Key('splash-version'),
        style: style.copyWith(letterSpacing: 0.8),
      ),
    );

    if (!m.wide) {
      return [
        Positioned(
          top: m.safeTop + 28,
          left: 0,
          right: 0,
          child: FadeTransition(
            opacity: _textFade,
            child: Center(
              child: Text(
                'MEGA BASKET HUB COMMERCE',
                key: const Key('splash-brand'),
                style: style,
              ),
            ),
          ),
        ),
      ];
    }
    return [
      Positioned(
        top: m.safeTop + 24,
        left: m.hPad,
        child: FadeTransition(
          opacity: _textFade,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.white,
                ),
                padding: const EdgeInsets.all(7),
                child: Image.asset(
                  'assets/images/app_logo_remove_bg.png',
                  cacheWidth: 120,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Mega Basket Hub Web',
                key: const Key('splash-brand'),
                style: TextStyle(
                  fontSize: m.width < 900 ? 14 : 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.white.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
        ),
      ),
      Positioned(
        top: m.safeTop + 36,
        right: m.hPad,
        child: FadeTransition(opacity: _textFade, child: version()),
      ),
      Positioned(
        bottom: m.safeBottom + 28,
        left: m.hPad,
        child: FadeTransition(
          opacity: _textFade,
          child: Text(
            'Mega Basket Hub Commerce Platform',
            style: style.copyWith(letterSpacing: 0.6),
          ),
        ),
      ),
      Positioned(
        bottom: m.safeBottom + 28,
        right: m.hPad,
        child: FadeTransition(
          opacity: _textFade,
          child: Text(
            'Delivery · Secure Checkout',
            style: style.copyWith(letterSpacing: 0.6),
          ),
        ),
      ),
    ];
  }

  // --- loading ---

  /// 0..1: runs over the splash's display time, never behind what has really
  /// been done (the app's services, then the restored session), and reaches
  /// 100 only on leaving. Purely a display: it drives nothing.
  double get _progress {
    if (_navigated) return 1.0;
    final timed = Curves.easeOutQuad.transform(_progressCtrl.value) * 0.99;
    final p = timed > _progressFloor ? timed : _progressFloor;
    return p > 0.99 ? 0.99 : p;
  }

  Widget _progressRow(_SplashMetrics m, {required bool withBar}) {
    const accent = AppColors.primary;
    return AnimatedBuilder(
      animation: _progressCtrl,
      builder: (context, _) {
        final p = _progress;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Loading shopping experience...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: m.wide ? 13 : 12,
                      color: AppColors.white.withValues(alpha: 0.75),
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '${(p * 100).round()}%',
                  key: const Key('splash-percent'),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ],
            ),
            SizedBox(height: m.wide ? 12 : 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const Key('splash-progress'),
                value: p,
                minHeight: m.wide ? 7 : 6,
                backgroundColor: AppColors.white12,
                valueColor: const AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _loading(_SplashMetrics m) {
    final Widget body;
    if (_hasError) {
      body = _errorCard();
    } else if (m.wide) {
      body = Container(
        key: const Key('splash-loading-card'),
        padding: const EdgeInsets.fromLTRB(26, 22, 26, 20),
        decoration: BoxDecoration(
          color: AppColors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.white.withValues(alpha: 0.10)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _progressRow(m, withBar: true),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.sync_rounded,
                  size: 12,
                  color: AppColors.primary.withValues(alpha: 0.9),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Syncing fresh catalog & personalized deals',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.white.withValues(alpha: 0.6),
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _progressRow(m, withBar: true),
          const SizedBox(height: 14),
          ValueListenableBuilder<String>(
            valueListenable: _version,
            builder: (context, v, _) => Text(
              v,
              key: const Key('splash-version'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.white.withValues(alpha: 0.5),
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      );
    }

    final faded = FadeTransition(opacity: _textFade, child: body);
    if (m.wide) {
      return Positioned(
        top: m.cardTop,
        left: 0,
        right: 0,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: m.cardWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: faded,
            ),
          ),
        ),
      );
    }
    return Positioned(
      bottom: m.safeBottom + 44,
      left: m.hPad,
      right: m.hPad,
      child: faded,
    );
  }

  Widget _errorCard() {
    return FadeTransition(
      opacity: _textFade,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.white.withValues(alpha: 0.15)),
        ),
        child: Column(
          children: [
            Text(
              'Startup notice: ${_errorMessage.isNotEmpty ? _errorMessage : "Ready to enter."}',
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.8),
                fontSize: 12,
              ),
              textAlign: TextAlign.center,
            ),
            AppSpacing.v14,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.white70,
                  ),
                  onPressed: () {
                    setState(() {
                      _hasError = false;
                    });
                    _startInitialization();
                  },
                  child: const Text('Retry'),
                ),
                AppSpacing.h12,
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _proceedToShopperHome,
                  child: const Text('Continue to Store'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- decorative icons ---

  Widget _decorations(_SplashMetrics m) {
    final list = m.wide ? _wideDecor : _mobileDecor;
    final size = m.wide ? 60.0 : 52.0;
    return AnimatedBuilder(
      animation: _floatingCtrl,
      builder: (context, _) {
        final val = _floatingCtrl.value;
        return Stack(
          children: [
            for (var i = 0; i < list.length; i++)
              Positioned(
                left: (list[i].x * m.width - size / 2).clamp(
                  4.0,
                  m.width - size - 4,
                ),
                top:
                    (list[i].y * m.height -
                            size / 2 +
                            (i.isEven
                                ? math.sin(val * math.pi + i) * 6
                                : math.cos(val * math.pi + i) * 6))
                        .clamp(m.safeTop + 4, m.height - size - 4),
                child: _decorIcon(list[i], size),
              ),
          ],
        );
      },
    );
  }

  Widget _decorIcon(_Decor d, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.05),
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.white.withValues(alpha: 0.08),
          width: 1,
        ),
      ),
      child: Icon(d.icon, size: size * 0.44, color: d.color),
    );
  }

  static const Color _soft = Color(0x6BC7C9EE); // pale violet
  static const Color _gold = Color(0xB3D9A441);
  static const Color _coral = Color(0xB3E5674F);

  /// Where the icons sit (fractions of the screen) for each layout: around
  /// the edges, clear of the centre, as in the reference designs.
  static const List<_Decor> _mobileDecor = [
    _Decor(Icons.shopping_bag_outlined, 0.12, 0.060, _soft),
    _Decor(Icons.local_offer_outlined, 0.87, 0.095, _soft),
    _Decor(Icons.eco_outlined, 0.40, 0.150, _gold),
    _Decor(Icons.bolt_rounded, 0.80, 0.230, _coral),
    _Decor(Icons.local_shipping_outlined, 0.08, 0.280, _soft),
    _Decor(Icons.auto_awesome, 0.89, 0.685, _gold),
    _Decor(Icons.sell_outlined, 0.22, 0.740, _coral),
    _Decor(Icons.verified_outlined, 0.77, 0.795, _soft),
    _Decor(Icons.percent_rounded, 0.12, 0.935, _coral),
    _Decor(Icons.shopping_cart_outlined, 0.89, 0.940, _soft),
  ];

  static const List<_Decor> _wideDecor = [
    _Decor(Icons.shopping_bag_outlined, 0.062, 0.100, _soft),
    _Decor(Icons.storefront_outlined, 0.050, 0.226, _soft),
    _Decor(Icons.eco_outlined, 0.275, 0.165, _gold),
    _Decor(Icons.bolt_rounded, 0.175, 0.300, _coral),
    _Decor(Icons.local_offer_outlined, 0.650, 0.087, _coral),
    _Decor(Icons.local_offer_outlined, 0.950, 0.133, _soft),
    _Decor(Icons.local_shipping_outlined, 0.820, 0.210, _soft),
    _Decor(Icons.inventory_2_outlined, 0.930, 0.335, _coral),
    _Decor(Icons.auto_awesome, 0.074, 0.685, _gold),
    _Decor(Icons.payments_outlined, 0.225, 0.810, _soft),
    _Decor(Icons.verified_outlined, 0.110, 0.887, _gold),
    _Decor(Icons.schedule_rounded, 0.358, 0.910, _soft),
    _Decor(Icons.sell_outlined, 0.810, 0.717, _gold),
    _Decor(Icons.percent_rounded, 0.730, 0.872, _coral),
    _Decor(Icons.shopping_cart_outlined, 0.945, 0.795, _soft),
    _Decor(Icons.card_giftcard_outlined, 0.920, 0.920, _gold),
  ];
}

/// One decorative icon: where it sits (fractions of the screen) and its tint.
class _Decor {
  const _Decor(this.icon, this.x, this.y, this.color);

  final IconData icon;
  final double x;
  final double y;
  final Color color;
}

/// The sizes and places of one layout, worked out from the screen's size, so
/// nothing is placed at a fixed position.
class _SplashMetrics {
  _SplashMetrics({
    required this.width,
    required this.height,
    required this.safeTop,
    required this.safeBottom,
    required this.wide,
  }) {
    // 1. Sizes, from the screen's width and (when it is short) its height.
    final needed = wide ? 470.0 : 215.0; // logo + title + tagline (+ card)
    final top = safeTop + (wide ? 84 : 64);
    final bottom = wide ? 64.0 + safeBottom : 150.0 + safeBottom;
    final room = height - top - bottom;
    final shrink = room >= needed ? 1.0 : (room / needed).clamp(0.55, 1.0);

    final baseLogo = wide ? (width >= 1100 ? 160.0 : 140.0) : 110.0;
    logoSize = baseLogo * shrink;
    titleSize = (wide ? (width >= 1100 ? 52.0 : 44.0) : 36.0) * shrink;
    taglineSize = (wide ? (width >= 1100 ? 20.0 : 18.0) : 14.0) * shrink;
    hPad = wide
        ? (width * 0.077).clamp(32.0, 120.0)
        : (width * 0.094).clamp(24.0, 56.0);
    cardWidth = (width * 0.36).clamp(380.0, 520.0);

    // 2. Places: the logo centred at its share of the height, kept inside the
    // room there is; the text follows it, then (wide) the loading card.
    final ring = logoSize * 0.09;
    final gap = wide ? 30.0 : 26.0;
    final titleH = titleSize * 1.15;
    final taglineH = taglineSize * 1.25;
    final blockH =
        logoSize + ring * 2 + gap + titleH + (wide ? 10 : 8) + taglineH;
    final totalH = wide ? blockH + 40 + 118 : blockH;
    final wantedCentre = height * (wide ? 0.37 : 0.415);
    var logoTopWanted = wantedCentre - logoSize / 2 - ring;
    final maxTop = height - bottom - totalH;
    if (logoTopWanted > maxTop) logoTopWanted = maxTop;
    if (logoTopWanted < top) logoTopWanted = top;
    logoTop = logoTopWanted + ring;
    textTop = logoTop + logoSize + ring + gap;
    cardTop = textTop + titleH + 10 + taglineH + 40;
  }

  final double width;
  final double height;
  final double safeTop;
  final double safeBottom;
  final bool wide;

  late final double logoSize;
  late final double titleSize;
  late final double taglineSize;
  late final double hPad;
  late final double cardWidth;

  /// Top edge of the logo badge once it has settled.
  late final double logoTop;
  late final double textTop;
  late final double cardTop;
}

class _AmbientGlowSphere extends StatelessWidget {
  final Color color;
  final double size;

  const _AmbientGlowSphere({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0.0)],
          stops: const [0.0, 1.0],
        ),
      ),
    );
  }
}

/// When the splash first appeared on screen. The preview shown at the very
/// start and the splash screen of the router are one splash to the shopper:
/// the second continues the first's animation, and the display time counts
/// from the first frame.
class SplashClock {
  SplashClock._();

  static DateTime? _firstFrame;

  /// Notes the first frame (once).
  static void start() => _firstFrame ??= DateTime.now();

  /// Forgets the first frame (tests: each starts a splash afresh).
  @visibleForTesting
  static void reset() => _firstFrame = null;

  /// Time since the splash first appeared (zero before it did).
  static Duration get sinceFirstFrame => _firstFrame == null
      ? Duration.zero
      : DateTime.now().difference(_firstFrame!);
}
