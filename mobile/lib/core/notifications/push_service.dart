import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
// The backend sends through the FCM HTTP v1 `message.token` field, which takes the classic
// registration token. register()/onRegistered return a Firebase Installation ID instead,
// so the token API is kept on purpose.
// ignore_for_file: deprecated_member_use

import 'package:flutter/foundation.dart';
import 'package:pindo_future_mobile/features/notifications/data/datasources/notification_remote_datasource.dart';

import 'web_push/web_push_bridge.dart';

/// Notifications while the app is closed or the screen is off.
///
/// Android: Firebase Cloud Messaging, with the class ring. iPhone home-screen app and browsers:
/// standard web push through [WebPushBridge], once the person allowed notifications.
///
/// Firebase is optional: without android/app/google-services.json the app still works with
/// in-app polling, and [isEnabled] stays false.
class PushService {
  PushService._({WebPushBridge web = const WebPushBridge()}) : _web = web;
  static final PushService instance = PushService._();

  @visibleForTesting
  PushService.withBridge(WebPushBridge web) : this._(web: web);

  final WebPushBridge _web;
  bool _webActive = false;

  /// The browser shows every alert itself, so the app must not show it a second time.
  bool get browserShowsAlerts => _webActive;

  bool _firebaseReady = false;
  bool _firebaseTried = false;
  String? _token;
  StreamSubscription<String>? _refreshSub;
  StreamSubscription<RemoteMessage>? _messageSub;
  StreamSubscription<RemoteMessage>? _openSub;

  bool get isEnabled => _firebaseReady;

  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> _ensureFirebase() async {
    if (_firebaseTried) return _firebaseReady;
    _firebaseTried = true;
    if (!_supported) return false;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      _firebaseReady = true;
    } catch (e) {
      debugPrint('Push disabled (Firebase not configured): $e');
      _firebaseReady = false;
    }
    return _firebaseReady;
  }

  /// Registers this device for the signed-in user and wires message callbacks.
  Future<void> start({
    required NotificationRemoteDataSource dataSource,
    required Future<void> Function() onForegroundMessage,
    required void Function(Map<String, dynamic> data) onOpened,
  }) async {
    if (await startInBrowser(dataSource: dataSource, onMessage: onForegroundMessage)) return;
    if (!await _ensureFirebase()) return;
    final messaging = FirebaseMessaging.instance;

    try {
      // The system shows pushes itself while the app is in the background; in the foreground
      // the app rings through its own local notification, so don't let FCM show a second one.
      await messaging.setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: false);

      _token = await messaging.getToken();
      if (_token != null) await dataSource.registerDevice(_token!, 'android');

      await _refreshSub?.cancel();
      _refreshSub = messaging.onTokenRefresh.listen((token) async {
        _token = token;
        try {
          await dataSource.registerDevice(token, 'android');
        } catch (_) {}
      });

      await _messageSub?.cancel();
      _messageSub = FirebaseMessaging.onMessage.listen((_) => onForegroundMessage());

      await _openSub?.cancel();
      _openSub = FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpened(Map<String, dynamic>.from(m.data)));

      final initial = await messaging.getInitialMessage();
      if (initial != null) onOpened(Map<String, dynamic>.from(initial.data));
    } catch (e) {
      debugPrint('Push registration failed: $e');
    }
  }

  /// Registers this browser when it can receive messages. Called at sign-in and again when the
  /// person allows notifications; repeating it only refreshes the address.
  Future<bool> startInBrowser({
    required NotificationRemoteDataSource dataSource,
    required Future<void> Function() onMessage,
  }) async {
    if (!_web.isReady) return false;
    try {
      final key = await dataSource.webPushKey();
      if (key == null || key.isEmpty) return false;
      final subscription = await _web.subscribe(key);
      if (subscription == null) return false;
      await dataSource.registerBrowser(subscription);
      _web.listen(() => onMessage());
      _webActive = true;
    } catch (e) {
      debugPrint('Web push registration failed: $e');
    }
    return _webActive;
  }

  /// Must run while the auth token is still valid (before logout clears it).
  Future<void> unregister(NotificationRemoteDataSource dataSource) async {
    await stop();
    try {
      final endpoint = await _web.unsubscribe();
      if (endpoint != null) await dataSource.unregisterBrowser(endpoint);
    } catch (_) {}
    final token = _token;
    if (token == null) return;
    try {
      await dataSource.unregisterDevice(token);
    } catch (_) {}
    try {
      // A fresh token next time: the old one can never deliver to the next account on this phone.
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    _token = null;
  }

  Future<void> stop() async {
    _web.stopListening();
    _webActive = false;
    await _refreshSub?.cancel();
    await _messageSub?.cancel();
    await _openSub?.cancel();
    _refreshSub = null;
    _messageSub = null;
    _openSub = null;
  }
}
