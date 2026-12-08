import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'notification_permission_platform.dart';

class BrowserNotificationPermission implements NotificationPermissionPlatform {
  const BrowserNotificationPermission();

  static const String _dismissedKey = 'pindo_notif_card_dismissed_at';

  static bool get _hasNotificationApi => globalContext.has('Notification');

  @override
  bool get isWeb => true;

  @override
  String readPermission() {
    if (!_hasNotificationApi) return 'unsupported';
    try {
      return web.Notification.permission;
    } catch (_) {
      return 'unsupported';
    }
  }

  @override
  Future<String> requestPermission() async {
    if (!_hasNotificationApi) return 'unsupported';
    try {
      final result = await web.Notification.requestPermission().toDart;
      return result.toDart;
    } catch (_) {
      return readPermission();
    }
  }

  @override
  void watch(void Function() onChange) {
    // Chrome, Edge and Firefox report changes made in the site settings directly.
    try {
      final descriptor = <String, Object?>{'name': 'notifications'}.jsify() as JSObject;
      web.window.navigator.permissions.query(descriptor).toDart.then((status) {
        status.onchange = ((web.Event _) => onChange()).toJS;
      }).catchError((Object _) {});
    } catch (_) {}
    // Every browser: re-read when the user comes back to the page (e.g. from the settings).
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.document.visibilityState == 'visible') onChange();
      }).toJS,
    );
    web.window.addEventListener('focus', ((web.Event _) => onChange()).toJS);
  }

  @override
  String get userAgent {
    try {
      return web.window.navigator.userAgent;
    } catch (_) {
      return '';
    }
  }

  @override
  bool get isStandalone {
    try {
      if (web.window.matchMedia('(display-mode: standalone)').matches) return true;
      final navigator = web.window.navigator as JSObject;
      return navigator.getProperty<JSAny?>('standalone'.toJS)?.dartify() == true;
    } catch (_) {
      return false;
    }
  }

  @override
  DateTime? readDismissedAt() {
    try {
      final raw = web.window.localStorage.getItem(_dismissedKey);
      final ms = raw == null ? null : int.tryParse(raw);
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  @override
  void writeDismissedAt(DateTime at) {
    try {
      web.window.localStorage.setItem(_dismissedKey, at.millisecondsSinceEpoch.toString());
    } catch (_) {}
  }
}
