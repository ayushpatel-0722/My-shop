// Firebase options for the **PROD** environment.
//
// Generated from Firebase project "mega-basket-hub".
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// PROD [FirebaseOptions] — points to Firebase project **mega-basket-hub**.
class ProdFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        throw UnsupportedError(
          'ProdFirebaseOptions have not been configured for linux - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      default:
        throw UnsupportedError(
          'ProdFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyB4lLNGZBubJ8OJ1pCDWZzqbIolZPd87LM',
    appId: '1:123390474291:web:a8f24ef7e2ec59088d8b46',
    messagingSenderId: '123390474291',
    projectId: 'mega-basket-hub',
    authDomain: 'mega-basket-hub.firebaseapp.com',
    storageBucket: 'mega-basket-hub.firebasestorage.app',
    measurementId: 'G-8DT49J32J3',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBdOr75Diq2htwd3J8xZKnT69FEVBsnCKg',
    appId: '1:123390474291:android:5434169e2330f14e8d8b46',
    messagingSenderId: '123390474291',
    projectId: 'mega-basket-hub',
    storageBucket: 'mega-basket-hub.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyC2PDw95jpCHVE3MTAthDoIuLwRDztTvs4',
    appId: '1:123390474291:ios:407416f592ca4e018d8b46',
    messagingSenderId: '123390474291',
    projectId: 'mega-basket-hub',
    storageBucket: 'mega-basket-hub.firebasestorage.app',
    iosBundleId: 'com.example.megabaskethub',
  );

  static const FirebaseOptions macos = FirebaseOptions(
    apiKey: 'AIzaSyC2PDw95jpCHVE3MTAthDoIuLwRDztTvs4',
    appId: '1:123390474291:ios:407416f592ca4e018d8b46',
    messagingSenderId: '123390474291',
    projectId: 'mega-basket-hub',
    storageBucket: 'mega-basket-hub.firebasestorage.app',
    iosBundleId: 'com.example.megabaskethub',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyB4lLNGZBubJ8OJ1pCDWZzqbIolZPd87LM',
    appId: '1:123390474291:web:60875053e034ef2a8d8b46',
    messagingSenderId: '123390474291',
    projectId: 'mega-basket-hub',
    authDomain: 'mega-basket-hub.firebaseapp.com',
    storageBucket: 'mega-basket-hub.firebasestorage.app',
    measurementId: 'G-NWTS8GTGQT',
  );
}
