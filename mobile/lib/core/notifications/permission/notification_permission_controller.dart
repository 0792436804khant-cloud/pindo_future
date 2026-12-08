import 'package:flutter/foundation.dart';

import 'browser_notification_permission.dart';
import 'notification_permission_platform.dart';

/// Where browser notifications stand for this user.
enum NotificationPermissionStatus {
  /// Notifications work.
  enabled,

  /// Never asked: one tap on "enable" shows the browser prompt.
  askable,

  /// The user (or the browser) blocked notifications: no site can ask again, only the
  /// browser's site settings can lift it, so the app shows the exact steps.
  blocked,

  /// iPhone / iPad Safari: notifications only exist once the site is added to the home screen.
  needsHomeScreen,

  /// Not a browser, or a browser without notifications at all.
  unavailable,
}

enum BrowserFamily { chrome, edge, firefox, safari, samsung, opera, other }

/// Drives the "enable notifications" card and dialog on the web app.
class NotificationPermissionController extends ChangeNotifier {
  NotificationPermissionController({
    required NotificationPermissionPlatform platform,
    DateTime Function()? clock,
    this.snoozeFor = const Duration(days: 3),
  })  : _platform = platform,
        _clock = clock ?? DateTime.now;

  static final NotificationPermissionController instance =
      NotificationPermissionController(platform: const BrowserNotificationPermission());

  final NotificationPermissionPlatform _platform;
  final DateTime Function() _clock;

  /// How long a closed card stays away before it is offered again.
  final Duration snoozeFor;

  bool _started = false;
  NotificationPermissionStatus _status = NotificationPermissionStatus.unavailable;
  bool _justEnabled = false;

  NotificationPermissionStatus get status => _status;

  /// Set when notifications became enabled while the app was open (for a "done" message).
  bool get justEnabled => _justEnabled;

  bool get isEnabled => _status == NotificationPermissionStatus.enabled;

  /// Something the user can act on (enable, unblock, add to home screen).
  bool get needsAction =>
      _status == NotificationPermissionStatus.askable ||
      _status == NotificationPermissionStatus.blocked ||
      _status == NotificationPermissionStatus.needsHomeScreen;

  /// Offer the card automatically: action needed and not closed recently.
  bool get shouldOfferAutomatically {
    if (!needsAction) return false;
    final dismissed = _platform.readDismissedAt();
    return dismissed == null || _clock().difference(dismissed) >= snoozeFor;
  }

  String get _ua => _platform.userAgent;

  bool get isAppleMobile {
    final ua = _ua;
    return ua.contains('iPhone') || ua.contains('iPad') || ua.contains('iPod');
  }

  bool get isMobile => isAppleMobile || _ua.contains('Android') || _ua.contains('Mobile');

  BrowserFamily get browser {
    final ua = _ua;
    if (ua.contains('Edg/') || ua.contains('EdgA/') || ua.contains('EdgiOS/')) return BrowserFamily.edge;
    if (ua.contains('OPR/') || ua.contains('Opera')) return BrowserFamily.opera;
    if (ua.contains('SamsungBrowser')) return BrowserFamily.samsung;
    if (ua.contains('Firefox/') || ua.contains('FxiOS')) return BrowserFamily.firefox;
    if (ua.contains('Chrome/') || ua.contains('CriOS')) return BrowserFamily.chrome;
    if (ua.contains('Safari/')) return BrowserFamily.safari;
    return BrowserFamily.other;
  }

  void start() {
    if (_started) return;
    _started = true;
    _refresh();
    _platform.watch(_refresh);
  }

  /// One tap: shows the browser prompt when it can still be shown.
  Future<void> request() async {
    if (_status != NotificationPermissionStatus.askable) {
      _refresh();
      return;
    }
    await _platform.requestPermission();
    _refresh();
  }

  /// The user closed the card: do not offer it again for [snoozeFor].
  void snooze() {
    _platform.writeDismissedAt(_clock());
    notifyListeners();
  }

  void clearJustEnabled() {
    if (!_justEnabled) return;
    _justEnabled = false;
    notifyListeners();
  }

  /// Re-reads the browser permission (also called by the browser watchers).
  void refresh() => _refresh();

  void _refresh() {
    final next = _computeStatus();
    if (next == _status) return;
    final wasWaiting = _status != NotificationPermissionStatus.enabled &&
        _status != NotificationPermissionStatus.unavailable &&
        _started;
    _status = next;
    if (next == NotificationPermissionStatus.enabled && wasWaiting) _justEnabled = true;
    notifyListeners();
  }

  NotificationPermissionStatus _computeStatus() {
    if (!_platform.isWeb) return NotificationPermissionStatus.unavailable;
    switch (_platform.readPermission()) {
      case 'granted':
        return NotificationPermissionStatus.enabled;
      case 'denied':
        return NotificationPermissionStatus.blocked;
      case 'default':
        return NotificationPermissionStatus.askable;
      default:
        return isAppleMobile && !_platform.isStandalone
            ? NotificationPermissionStatus.needsHomeScreen
            : NotificationPermissionStatus.unavailable;
    }
  }

  /// Steps to lift a block, written for the user's own browser.
  List<String> get unblockSteps {
    if (isAppleMobile) {
      return const [
        'افتح «الإعدادات» في الآيفون.',
        'اختر «الإشعارات» ثم «Pindo Future».',
        'فعّل «السماح بالإشعارات»، ثم ارجع إلى التطبيق.',
      ];
    }
    switch (browser) {
      case BrowserFamily.firefox:
        return const [
          'اضغط على أيقونة القفل 🔒 بجانب عنوان الموقع في أعلى المتصفح.',
          'بجانب «إرسال الإشعارات» اضغط ✕ لإزالة الحظر.',
          'ارجع هنا واضغط «تفعيل الإشعارات».',
        ];
      case BrowserFamily.safari:
        return const [
          'من قائمة Safari اختر «الإعدادات» ثم «مواقع الويب».',
          'اختر «الإشعارات» من القائمة الجانبية.',
          'بجانب هذا الموقع اختر «سماح».',
        ];
      case BrowserFamily.chrome:
      case BrowserFamily.edge:
      case BrowserFamily.samsung:
      case BrowserFamily.opera:
      case BrowserFamily.other:
        if (isMobile) {
          return const [
            'اضغط على الأيقونة بجانب عنوان الموقع في أعلى الشاشة.',
            'اختر «الأذونات» ثم «الإشعارات».',
            'اختر «سماح».',
          ];
        }
        return const [
          'اضغط على الأيقونة بجانب عنوان الموقع في أعلى المتصفح (🔒 أو ⚙).',
          'بجانب «الإشعارات» اختر «سماح».',
          'ارجع إلى هذه الصفحة: يتم التفعيل تلقائياً.',
        ];
    }
  }

  /// iPhone / iPad: notifications need the site on the home screen.
  static const List<String> homeScreenSteps = [
    'افتح الموقع في Safari.',
    'اضغط زر المشاركة ⬆️ في أسفل الشاشة.',
    'اختر «إضافة إلى الشاشة الرئيسية» ثم «إضافة».',
    'افتح Pindo Future من أيقونته واضغط «تفعيل الإشعارات».',
  ];
}
