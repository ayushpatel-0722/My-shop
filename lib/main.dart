import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/l10n/locale_cubit.dart';
import 'core/cache/app_images.dart';
import 'core/cache/cache_consent.dart';
import 'core/cache/cache_consent_controller.dart';
import 'core/cache/firestore_cache.dart';
import 'core/cache/shared_streams.dart';
import 'core/config/app_config.dart';
import 'core/config/environment.dart';
import 'core/services/auth_session.dart';
import 'core/services/notification_service.dart';
import 'core/services/service_locator.dart';
import 'core/services/supabase_storage_service.dart';
import 'core/utils/orientation_lock.dart';
import 'core/utils/startup_trace.dart';
import 'features/auth/auth_cubit.dart';
import 'features/checkout/cart/cart_cubit.dart';
import 'features/checkout/cart/wishlist_cubit.dart';
import 'features/splash/splash_screen.dart';

Future<void> main() async {
  StartupTrace.mark('main');
  WidgetsFlutterBinding.ensureInitialized();
  // Suppress all Dart debugPrint output in release builds (prevents leaking
  // internal state/logs to Chrome DevTools console or device logcat/Console).
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  // Phones stay upright (tablets and the web rotate freely).
  unawaited(OrientationLock.apply());
  // The splash is the very first thing drawn: nothing is awaited before it.
  // The services start behind it (see [StartupApp]).
  runApp(const StartupApp());
}

/// Shows the splash at once, starts the app's services behind it, and swaps
/// in the real app (with the same splash carrying on) when they are ready.
///
/// Before this, `main()` waited for Firebase, App Check, Supabase and the
/// cache set-up before the first frame, so the shopper looked at a blank
/// launch window for a second or more.
class StartupApp extends StatefulWidget {
  const StartupApp({super.key, this.initialize, this.appBuilder});

  /// How the services are started (replaced in tests).
  final Future<bool> Function()? initialize;

  /// Builds the real app once the services are ready (replaced in tests).
  final Widget Function(bool firebaseReady)? appBuilder;

  @override
  State<StartupApp> createState() => _StartupAppState();
}

class _StartupAppState extends State<StartupApp> {
  bool? _firebaseReady; // null: still starting

  @override
  void initState() {
    super.initState();
    // The services start only once the splash's first frame has been drawn:
    // Firebase's own start-up holds the platform thread for a while, and it
    // must not be what the first frame waits for.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    // One more turn of the event loop: the first frame is on its way to the
    // screen before the heavy work begins.
    await Future<void>.delayed(Duration.zero);
    bool ready;
    try {
      ready = await (widget.initialize ?? _initializeServices)();
    } catch (e) {
      debugPrint('Start-up warning: $e');
      ready = false;
    }
    if (!mounted) return;
    StartupTrace.mark('app ready');
    setState(() => _firebaseReady = ready);
  }

  @override
  Widget build(BuildContext context) {
    final ready = _firebaseReady;
    if (ready == null) {
      // Only the splash's look: it has nothing to wait on, so it draws at
      // once. The router's splash screen carries on from this moment.
      return const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: SplashScreen(preview: true),
      );
    }
    return widget.appBuilder?.call(ready) ?? Bootstrap(firebaseReady: ready);
  }
}

/// Starts everything the app needs before its first real screen. Returns
/// whether Firebase is ready (false: the app runs on the in-memory data).
///
/// The independent steps run together, not one after another: the storage and
/// preference set-up start at once, next to Firebase; App Check (which must
/// come before the first Firestore read) and the Firestore cache clean-up
/// follow Firebase together.
Future<bool> _initializeServices() async {
  // Fail fast if a Production build is missing required Supabase configuration
  // or accidentally points to UAT.
  EnvironmentConfig.validateProductionConfig();

  // Independent of Firebase: started straight away.
  final supabaseReady = _guard(
    SupabaseStorageService.instance.init,
    'Supabase Storage init warning',
  );
  final prefsWarm = _guard(
    SharedPreferences.getInstance,
    'Preferences warm-up skipped',
  );
  var storedConsent = CacheConsent.undecided;
  final consentRead = kIsWeb
      ? _guard(() async {
          storedConsent = await CacheConsentStore().read();
          return null;
        }, 'Consent read skipped')
      : Future<void>.value();
  AppImages.init();

  // ------------------------------------------------------------------
  // Firebase initialization
  // ------------------------------------------------------------------
  var firebaseReady = false;
  try {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: EnvironmentConfig.firebaseOptions,
        );
      }
    } catch (initErr) {
      if (initErr.toString().contains('duplicate-app') ||
          Firebase.apps.isNotEmpty) {
        debugPrint('Firebase default app already initialized.');
      } else {
        rethrow;
      }
    }
    firebaseReady = true;
    StartupTrace.mark('firebase ready');
    debugPrint(
      '\u2705 Firebase initialized for ${EnvironmentConfig.current.name.toUpperCase()} environment.',
    );

    // FCM background handler (works even when the app is terminated).
    if (!kIsWeb) {
      try {
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
      } catch (fcmErr) {
        debugPrint('FCM background handler setup warning: $fcmErr');
      }
    }
  } catch (e) {
    debugPrint(
      '!! Firebase is not configured yet — running in MOCK mode.\n'
      '   Run `flutterfire configure` (see README.md). Error: $e',
    );
    firebaseReady = false;
  }

  // ------------------------------------------------------------------
  // Dependency wiring
  // ------------------------------------------------------------------
  ServiceLocator.instance.init(firebaseReady: firebaseReady);
  StartupTrace.mark('services wired');

  // The force-update flags are fetched in the background: the app is not held
  // up for the network. The update gate checks them as soon as they arrive.
  if (firebaseReady) {
    unawaited(ServiceLocator.instance.remoteConfigService?.start());
  }

  await Future.wait<void>([
    if (firebaseReady) _guard(_initAppCheck, 'App Check init warning'),
    if (firebaseReady)
      _guard(
        () => FirestoreCache.clearIfPending(FirebaseFirestore.instance),
        'Cache clear skipped',
      ),
    supabaseReady,
    prefsWarm,
    consentRead,
  ]);
  StartupTrace.mark('set-up done');

  // On the web, a first-time visitor is asked over the running app (see
  // CacheConsentPrompt); until answered nothing is kept on disk. Everyone
  // else gets their stored answer applied now.
  final consentController = CacheConsentController(
    initial: storedConsent,
    isWeb: kIsWeb,
    onApply: (consent) {
      if (firebaseReady) {
        FirestoreCache.apply(FirebaseFirestore.instance, consent: consent);
      }
    },
  );
  CacheConsentController.instance = consentController;
  consentController.start();

  return firebaseReady;
}

/// Runs one start-up step; a failure is logged and never stops the start.
Future<void> _guard(FutureOr<Object?> Function() step, String label) async {
  try {
    await step();
  } catch (e) {
    debugPrint('$label: $e');
  }
}

Future<void> _initAppCheck() async {
  try {
    if (kIsWeb) {
      const recaptchaKey = String.fromEnvironment('RECAPTCHA_SITE_KEY');
      if (recaptchaKey.isEmpty) {
        debugPrint(
          '[AppCheck] RECAPTCHA_SITE_KEY not configured for Web; skipping Web App Check activation.',
        );
        return;
      }
      await FirebaseAppCheck.instance.activate(
        providerWeb: ReCaptchaV3Provider(recaptchaKey),
      );
      return;
    }

    // Debug providers are strictly limited to Debug builds.
    if (kDebugMode &&
        defaultTargetPlatform == TargetPlatform.android &&
        AppConfig.appCheckDebugTokenAndroid.isNotEmpty) {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: const AndroidDebugProvider(),
      );
      return;
    }
    if (kDebugMode &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        AppConfig.appCheckDebugTokenApple.isNotEmpty) {
      await FirebaseAppCheck.instance.activate(
        providerApple: const AppleDebugProvider(),
      );
      return;
    }

    await FirebaseAppCheck.instance.activate(
      providerAndroid: const AndroidPlayIntegrityProvider(),
      providerApple: const AppleAppAttestProvider(),
    );
  } catch (e, st) {
    debugPrint('[AppCheck] Activation failed: $e\n$st');
  }
}

class Bootstrap extends StatefulWidget {
  final bool firebaseReady;
  const Bootstrap({super.key, required this.firebaseReady});

  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  final LocaleCubit _localeCubit = LocaleCubit();
  final AuthCubit _authCubit = AuthCubit();
  final CartCubit _cartCubit = CartCubit();
  final WishlistCubit _wishlistCubit = WishlistCubit();

  @override
  void initState() {
    super.initState();
    _localeCubit.load();
    // Favourites belong to whoever is signed in: follow the session so a
    // sign-out or an account switch never shows the previous user's list.
    AuthSession.instance.addListener(_syncFavorites);
    AuthSession.instance.addListener(_onAccountChanged);
    _syncFavorites();
  }

  String? _lastUserId = AuthSession.currentUser?.id;

  void _syncFavorites() => _wishlistCubit.bindUser(AuthSession.currentUser?.id);

  /// Private data must not outlive the account it belongs to: when a signed-in
  /// account signs out (or another signs in), the in-memory shared queries are
  /// dropped and Firestore's on-device cache is cleared at the next start.
  void _onAccountChanged() {
    final id = AuthSession.currentUser?.id;
    final previous = _lastUserId;
    if (id == previous) return;
    _lastUserId = id;
    if (previous != null || id == null) {
      SharedStreams.instance.clear();
      FirestoreCache.markForClearing();
      _cartCubit.clear();
      AuthSession.setActiveAddress(null);
    }
  }

  @override
  void dispose() {
    AuthSession.instance.removeListener(_syncFavorites);
    AuthSession.instance.removeListener(_onAccountChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return App(
      localeCubit: _localeCubit,
      providers: [
        BlocProvider<LocaleCubit>.value(value: _localeCubit),
        BlocProvider<AuthCubit>.value(value: _authCubit),
        BlocProvider<CartCubit>.value(value: _cartCubit),
        BlocProvider<WishlistCubit>.value(value: _wishlistCubit),
      ],
      firebaseReady: widget.firebaseReady,
    );
  }
}
