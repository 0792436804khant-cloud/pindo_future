/// What the browser exposes about notification permission. Implemented for real browsers in
/// browser_notification_permission_web.dart and faked in tests.
abstract class NotificationPermissionPlatform {
  /// Whether this build runs in a browser at all.
  bool get isWeb;

  /// 'granted', 'denied', 'default', or 'unsupported' when the Notification API is missing
  /// (iPhone / iPad Safari outside a home-screen app, very old browsers).
  String readPermission();

  /// Shows the browser prompt (must run from a tap) and returns the resulting permission.
  Future<String> requestPermission();

  /// Calls [onChange] when the permission may have changed: the browser reports a change, or
  /// the user comes back to the page after visiting the browser's settings.
  void watch(void Function() onChange);

  String get userAgent;

  /// Opened as a home-screen app (needed for notifications on iPhone / iPad).
  bool get isStandalone;

  /// When the user last closed the "enable notifications" card, if ever.
  DateTime? readDismissedAt();

  void writeDismissedAt(DateTime at);
}
