import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'service_locator.dart';

/// Firebase Cloud Messaging handler that runs when the app is terminated.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // In production this also writes to the /notifications collection via a
  // Cloud Function; the client handler just keeps the token alive.
}

/// Push-notification registration (Section 16).
///
/// NOTE: `getToken` / `onTokenRefresh` are deprecated in firebase_messaging 17
/// in favour of `register()` / `onRegistered`, but those hand out a Firebase
/// Installation ID, not the FCM token the backend sends to. Moving to them
/// changes how pushes are addressed, so the FCM-token calls stay (ignored
/// below) until the backend is ready.
class NotificationService {
  final _fcm = FirebaseMessaging.instance;

  Future<void> init({required String userId}) async {
    try {
      if (kIsWeb && !(await _fcm.isSupported())) return;
      await _fcm.requestPermission();
      // ignore: deprecated_member_use
      final token = await _fcm.getToken();
      if (token != null && userId.isNotEmpty) {
        await repo.registerFcmToken(userId, token);
      }
      // ignore: deprecated_member_use
      _fcm.onTokenRefresh.listen((newToken) async {
        if (userId.isNotEmpty) await repo.registerFcmToken(userId, newToken);
      });
    } catch (e) {
      debugPrint('NotificationService init warning: $e');
    }
  }

  Future<String?> getToken() async {
    try {
      if (kIsWeb && !(await _fcm.isSupported())) return null;
      // ignore: deprecated_member_use
      return await _fcm.getToken();
    } catch (e) {
      debugPrint('NotificationService getToken warning: $e');
      return null;
    }
  }

  Stream<RemoteMessage> get onMessage => FirebaseMessaging.onMessage;

  Stream<RemoteMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp;
}
