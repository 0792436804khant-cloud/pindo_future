import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'web_push_subscription.dart';

/// Browser side of notifications while the app is closed. The worker is `web/push-sw.js`.
class WebPushBridge {
  const WebPushBridge();

  static const String _worker = 'push-sw.js';
  static web.BroadcastChannel? _channel;

  /// The browser can receive messages and the person already allowed notifications.
  bool get isReady {
    try {
      return globalContext.has('PushManager') &&
          globalContext.has('Notification') &&
          (web.window.navigator as JSObject).has('serviceWorker') &&
          web.Notification.permission == 'granted';
    } catch (_) {
      return false;
    }
  }

  Future<WebPushSubscription?> subscribe(String serverKey) async {
    final registration = await _activeRegistration();
    if (registration == null) return null;
    final key = base64Url.decode(base64Url.normalize(serverKey));
    final options = web.PushSubscriptionOptionsInit(userVisibleOnly: true, applicationServerKey: key.toJS);

    web.PushSubscription subscription;
    try {
      subscription = await registration.pushManager.subscribe(options).toDart;
    } catch (_) {
      // Registered with an older key of the server: start again with the current one.
      final old = await registration.pushManager.getSubscription().toDart;
      if (old == null) rethrow;
      await old.unsubscribe().toDart;
      subscription = await registration.pushManager.subscribe(options).toDart;
    }

    final p256dh = subscription.getKey('p256dh');
    final auth = subscription.getKey('auth');
    if (p256dh == null || auth == null) return null;
    return (endpoint: subscription.endpoint, p256dh: _encode(p256dh), auth: _encode(auth));
  }

  /// Stops receiving on this device and clears what is shown. Returns the address that was used.
  Future<String?> unsubscribe() async {
    final registration = await web.window.navigator.serviceWorker.getRegistration(_url).toDart;
    if (registration == null || !_isOurs(registration)) return null;
    for (final shown in (await registration.getNotifications().toDart).toDart) {
      shown.close();
    }
    final subscription = await registration.pushManager.getSubscription().toDart;
    if (subscription == null) return null;
    await subscription.unsubscribe().toDart;
    return subscription.endpoint;
  }

  /// Calls [onMessage] when a message arrives while the app is open.
  void listen(void Function() onMessage) {
    stopListening();
    try {
      _channel = web.BroadcastChannel('pindo-push')..onmessage = ((web.Event _) => onMessage()).toJS;
    } catch (_) {}
  }

  void stopListening() {
    _channel?.close();
    _channel = null;
  }

  static String get _url => Uri.parse(web.document.baseURI).resolve(_worker).toString();

  static bool _isOurs(web.ServiceWorkerRegistration r) =>
      (r.active ?? r.waiting ?? r.installing)?.scriptURL.endsWith('/$_worker') ?? false;

  Future<web.ServiceWorkerRegistration?> _activeRegistration() async {
    final registration = await web.window.navigator.serviceWorker.register(_url.toJS).toDart;
    // The first time, the browser needs a moment to start it.
    for (var i = 0; i < 50 && registration.active == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return registration.active == null ? null : registration;
  }

  static String _encode(JSArrayBuffer bytes) =>
      base64Url.encode(bytes.toDart.asUint8List()).replaceAll('=', '');
}
