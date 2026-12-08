import 'notification_permission_platform.dart';

/// Outside the browser, notification permission is handled by the OS (see LocalNotifier).
class BrowserNotificationPermission implements NotificationPermissionPlatform {
  const BrowserNotificationPermission();

  @override
  bool get isWeb => false;

  @override
  String readPermission() => 'unsupported';

  @override
  Future<String> requestPermission() async => 'unsupported';

  @override
  void watch(void Function() onChange) {}

  @override
  String get userAgent => '';

  @override
  bool get isStandalone => false;

  @override
  DateTime? readDismissedAt() => null;

  @override
  void writeDismissedAt(DateTime at) {}
}
