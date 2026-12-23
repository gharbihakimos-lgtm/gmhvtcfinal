import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

@pragma('vm:entry-point')
Future<void> _clientBackgroundMessageHandler(RemoteMessage message) async {
  debugPrint('Client background message: ${message.messageId}');
}

class PushNotificationService {
  static final PushNotificationService _instance =
      PushNotificationService._internal();
  factory PushNotificationService() => _instance;
  PushNotificationService._internal();

  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  bool _initialized = false;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  void Function(RemoteMessage message)? _onForegroundMessage;

  void setForegroundHandler(void Function(RemoteMessage message)? handler) {
    _onForegroundMessage = handler;
  }

  Future<void> initialize() async {
    if (kIsWeb) return;
    if (_initialized) {
      await saveFCMToken();
      return;
    }
    _initialized = true;

    try {
      await _fcm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      await _fcm.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.onBackgroundMessage(_clientBackgroundMessageHandler);

      _tokenRefreshSub?.cancel();
      _tokenRefreshSub = _fcm.onTokenRefresh.listen((newToken) {
        _updateTokenInFirestore(newToken);
      });

      _foregroundSub?.cancel();
      _foregroundSub = FirebaseMessaging.onMessage.listen((message) {
        debugPrint('Client foreground push: ${message.notification?.title}');
        _onForegroundMessage?.call(message);
      });

      await saveFCMToken();
    } catch (e) {
      debugPrint('Client FCM initialization error: $e');
    }
  }

  Future<void> saveFCMToken() async {
    try {
      final token = await _fcm.getToken();
      if (token != null && token.isNotEmpty) {
        await _updateTokenInFirestore(token);
      }
    } catch (e) {
      debugPrint('Error retrieving client FCM token: $e');
    }
  }

  Future<void> _updateTokenInFirestore(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set(
        {
          'fcmToken': token,
          'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('Error saving client FCM token: $e');
    }
  }
}
