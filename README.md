# Mega Basket Hub

A multi-tenant e-commerce marketplace built with Flutter and Firebase. Customers browse stores and order products, store admins manage their catalog and orders, and employees pick and pack orders. The UI supports English, Hindi, and Gujarati.

## Features

| Role | Capabilities |
| --- | --- |
| **Customer** | Browse stores, categories and products, search, cart and wishlist with variant snapshots, checkout with saved addresses, vouchers and delivery charges, order tracking with ETA, reviews, notifications, QR scan and deep links |
| **Admin** | Dashboard, products (variants and structured content), categories (drag ordering), vouchers, delivery charges by pincode, banners, recommendations, reviews, employees and admins, QR codes, Excel/PDF reports |
| **Employee** | Order queue and packing screen |

Other features:

- Company onboarding creates a store and its first admin through a Cloud Function.
- A mock mode runs the whole app with in-memory data, with no backend.
- Force-update gate driven by Firebase Remote Config.
- Push notifications (FCM), App Check, and secure session cache.

## Tech stack

- **Flutter** 3.44+ / Dart ^3.12
- **State:** `flutter_bloc` (cubits). **Routing:** `go_router`
- **Backend:** Firebase Auth, Firestore, Realtime Database, Cloud Functions, Messaging, Remote Config, App Check, Storage
- **i18n:** ARB files + `flutter gen-l10n`

## Project structure

```
lib/
├── main.dart                    # Firebase init, DI wiring, release log suppression
├── main_uat.dart                # UAT entry point (myshop-8bd4d)
├── main_prod.dart               # PROD entry point (mega-basket-hub)
├── firebase_options_uat.dart    # UAT FirebaseOptions
├── firebase_options_prod.dart   # PROD FirebaseOptions
├── app/                         # App widget, router, theme, l10n (en/hi/gu)
├── core/
│   ├── config/          # AppConfig (flags, min version)
│   ├── domain/          # Pure business logic (pricing, vouchers, order status, ...)
│   ├── models/          # Data models
│   ├── repositories/    # AppRepository interface
│   ├── database/        # FirebaseAppRepository + MockAppRepository
│   ├── services/        # Auth session, notifications, deep links, reports, ...
│   ├── utils/           # Formatters, responsive helpers, route logger
│   └── widgets/         # Shared UI components
└── features/            # One folder per feature: account, admin, auth, checkout,
                         # employee, marketplace, product, reviews, ...
functions/               # Firebase Cloud Functions (Node)
platform_setup/          # Deep-link / manifest reference files
test/                    # Domain, model, repository and widget tests
```

Screens talk only to the `AppRepository` interface (`repo` from `service_locator.dart`). `ServiceLocator.init` picks the Firebase or mock implementation at startup.

## Getting started

### Prerequisites

- Flutter SDK 3.44+ ([install](https://docs.flutter.dev/get-started/install))
- Node.js 18+ and the [Firebase CLI](https://firebase.google.com/docs/cli) (only for backend work)
- `make` (preinstalled on macOS and Linux)

### Install and run

```bash
make setup      # flutter pub get + functions npm install
make run-mock   # run with in-memory data, no Firebase required
make run        # run against Firebase
make run-uat    # UAT flavor (lib/main_uat.dart)
make run-prod   # PROD flavor (lib/main_prod.dart)
make run DEVICE=chrome   # pick a device
```

Run `make help` to list every command.

### Environments (UAT & Production)

The app separates **UAT** and **Production** across Firebase projects, Android product flavors, iOS Xcode schemes, and Dart entry points (`com.example.megabaskethub`):

| Environment | Flavor / Scheme | Entry Point | Firebase Project | App Display Name |
| --- | --- | --- | --- | --- |
| **UAT** (default) | `uat` | `lib/main_uat.dart` | `myshop-8bd4d` | Mega Basket Hub UAT |
| **Production** | `prod` | `lib/main_prod.dart` | `mega-basket-hub` | Mega Basket Hub |

Platform Firebase config files:
- Android: `android/app/src/uat/google-services.json` and `android/app/src/prod/google-services.json`
- iOS / macOS: `ios/config/uat/GoogleService-Info.plist` and `ios/config/prod/GoogleService-Info.plist`

### Build & Run Commands (UAT & PROD)

#### Run locally (Debug)

```bash
# Android / iOS
flutter run --flavor uat -t lib/main_uat.dart
flutter run --flavor prod -t lib/main_prod.dart

# Web (Chrome)
flutter run -d chrome -t lib/main_uat.dart
flutter run -d chrome -t lib/main_prod.dart
```

#### Android Release Builds

```bash
# UAT APK / Play App Bundle (obfuscated + R8 minified)
flutter build apk --release --flavor uat -t lib/main_uat.dart --obfuscate --split-debug-info=build/debug-info/android-uat
flutter build appbundle --release --flavor uat -t lib/main_uat.dart --obfuscate --split-debug-info=build/debug-info/android-uat

# PROD APK / Play App Bundle (obfuscated + R8 minified)
flutter build apk --release --flavor prod -t lib/main_prod.dart --obfuscate --split-debug-info=build/debug-info/android-prod
flutter build appbundle --release --flavor prod -t lib/main_prod.dart --obfuscate --split-debug-info=build/debug-info/android-prod
```

#### Web Release Builds

```bash
# UAT Web (no source maps emitted)
flutter build web --release -t lib/main_uat.dart --no-source-maps

# PROD Web (no source maps emitted)
flutter build web --release -t lib/main_prod.dart --no-source-maps
```

#### iOS Release Builds

```bash
# UAT IPA (requires Apple signing profile) / unsigned device bundle
flutter build ipa --release --flavor uat -t lib/main_uat.dart --obfuscate --split-debug-info=build/debug-info/ios-uat
flutter build ios --release --flavor uat -t lib/main_uat.dart --no-codesign --obfuscate --split-debug-info=build/debug-info/ios-uat

# PROD IPA (requires Apple signing profile) / unsigned device bundle
flutter build ipa --release --flavor prod -t lib/main_prod.dart --obfuscate --split-debug-info=build/debug-info/ios-prod
flutter build ios --release --flavor prod -t lib/main_prod.dart --no-codesign --obfuscate --split-debug-info=build/debug-info/ios-prod
```

*(Note: Keep `build/debug-info/` safely backed up for stack-trace symbolication, and never distribute debug-info directories with the app binaries.)*

### Firebase CLI & Deployment

1. Switch project alias in `.firebaserc`:
   ```bash
   firebase use uat     # myshop-8bd4d (active default)
   firebase use prod    # mega-basket-hub
   ```
2. Deploy rules, indexes, and functions:
   ```bash
   make rules-deploy
   make functions-deploy
   ```
3. Optional: for App Check on debug builds, set the debug tokens in [`lib/core/config/app_config.dart`](lib/core/config/app_config.dart). On web, App Check requires a reCAPTCHA Enterprise/v3 site key.

If Firebase fails to initialize, the app falls back to mock mode automatically.

## Common commands

| Command | Description |
| --- | --- |
| `make run` / `run-uat` / `run-prod` | Run the app (default / UAT flavor / PROD flavor) |
| `make run-mock` / `make web` | Run with mock data / in Chrome on :8080 |
| `make format` / `make format-check` | Format Dart code / verify formatting |
| `make analyze` | Static analysis |
| `make test` / `make coverage` | Run tests / with coverage |
| `make check` | Format check, analyze and test (run before pushing) |
| `make l10n` | Regenerate localizations after editing `.arb` files |
| `make build-apk-uat` / `build-apk-prod` | Obfuscated UAT / PROD release APK |
| `make build-aab-uat` / `build-aab-prod` | Obfuscated UAT / PROD release App Bundle |
| `make build-web-uat` / `build-web-prod` | UAT / PROD release web bundle (no source maps) |
| `make build-ios-uat` / `build-ios-prod` | Obfuscated UAT / PROD release iOS IPA |
| `make functions-deploy` / `rules-deploy` | Deploy Cloud Functions / security rules |

## Localization

Strings live in `lib/app/l10n/app_en.arb` (template), `app_hi.arb` and `app_gu.arb`. Add a key to all three, then run `make l10n`. Use it as `AppLocalizations.of(context).yourKey`.

## Testing

Tests cover domain logic (`test/domain`), models, the mock repositories, and widget tests for the main screens. Shared setup is in `test/helpers/test_harness.dart`.

```bash
make test
flutter test test/domain          # one folder
flutter test test/features/cart_screen_test.dart
```

## Deep links

Universal and app links are configured through the files in [`platform_setup/`](platform_setup/): `apple-app-site-association`, `assetlinks.json`, and the Android manifest and iOS Info.plist reference snippets. Route builders are in `AppRoutes` ([`app_router.dart`](lib/app/routes/app_router.dart)).

## Security notes

### Release Build & Inspection Hardening

- **Release log suppression (`kReleaseMode`)**: [`lib/main.dart`](lib/main.dart) replaces `debugPrint` with a no-op in release builds, and [`AppRouteLogger`](lib/core/utils/app_route_logger.dart) and [`StartupTrace`](lib/core/utils/startup_trace.dart) skip all logging in `kReleaseMode`. Browser DevTools Console, Android `logcat`, and iOS Console receive no internal app/route/auth logs in release builds.
- **Android R8 minification & manifest hardening**: [`android/app/build.gradle.kts`](android/app/build.gradle.kts) enables `isMinifyEnabled = true`, `isShrinkResources = true`, and [`android/app/proguard-rules.pro`](android/app/proguard-rules.pro) (which strips Android `Log.v/d/i` calls in release). [`AndroidManifest.xml`](android/app/src/main/AndroidManifest.xml) sets `android:allowBackup="false"` and `android:usesCleartextTraffic="false"`.
- **Binary & Web obfuscation**: Android and iOS release build commands pass `--obfuscate --split-debug-info=...` to strip readable Dart class/method symbols from native binaries. Web release builds use `--release --no-source-maps` so `.dart`/`.map` sources are not served to Chrome DevTools.
- **Encrypted local session cache**: [`SecureSessionCache`](lib/core/services/secure_session_cache.dart) encrypts stored user session payloads with authenticated HMAC-SHA256 CTR encryption (`EncryptionHelper`) before writing to `SharedPreferences` / Keychain / EncryptedSharedPreferences.
- **Web DevTools reality**: Because web clients run in the user's browser, browser DevTools network requests cannot be blocked purely by client-side JavaScript; true data protection on Web and Mobile is enforced server-side by `firestore.rules`, `database.rules.json`, Cloud Functions, and Firebase App Check.

**Company (shop) password.** It is stored as a salted PBKDF2-SHA256 hash
(`lib/core/services/company_password.dart`). Passwords saved as plain text
before this existed still work and are upgraded to a hash automatically the
next time that shop's admin signs in.

What is **not** solved yet, and needs a deployment with Firebase credentials:

- Shop documents are publicly readable (`firestore.rules`), so the *hash* is
  public too, and the password is still checked inside the app. To close this
  properly:
  1. Add a Cloud Function (for example `verifyCompanyPassword`) that checks the
     password on the server and returns only pass/fail.
  2. Move the hash out of the public `companies/{id}` document into a
     server-only location, and deny client reads of it in `firestore.rules`.
  3. Switch the two login checks (`admin_login_screen.dart` step 1 and
     `FirebaseAppRepository.adminLogin`) to call the function.
  4. Deploy: `make functions-deploy` and `make rules-deploy`.
- Do the deployment steps together; switching the app before the function is
  live would stop every admin from logging in.

## Contributing

1. Create a branch from `main`.
2. Keep business logic in `core/domain` so it can be unit tested without Flutter.
3. Run `make check` before opening a PR.
