import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/core/notifications/local_notifier.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/core/notifications/push_service.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/notifications/data/datasources/notification_remote_datasource.dart';
import 'package:pindo_future_mobile/features/notifications/data/models/app_notification_model.dart';

import 'floating_live_alert_banner.dart';
import 'notification_center_sheet.dart';

/// Wraps a signed-in dashboard: runs the notification center for this account, registers the
/// phone for push, rings for new alerts and shows the "class is live" banner above any screen.
class NotificationScope extends StatefulWidget {
  final User user;
  final AuthController authController;
  final Widget child;

  /// Injected in tests; real sessions talk to the API.
  final NotificationRemoteDataSource? dataSource;
  final bool enablePush;

  const NotificationScope({
    super.key,
    required this.user,
    required this.authController,
    required this.child,
    this.dataSource,
    this.enablePush = true,
  });

  @override
  State<NotificationScope> createState() => _NotificationScopeState();
}

class _NotificationScopeState extends State<NotificationScope> {
  late final NotificationRemoteDataSource _dataSource;
  late final NotificationCenter _center;
  StreamSubscription<AppNotificationModel>? _incomingSub;
  OverlayEntry? _bannerEntry;
  Timer? _bannerTimer;

  static const Duration _bannerDuration = Duration(seconds: 90);

  @override
  void initState() {
    super.initState();
    _dataSource = widget.dataSource ??
        NotificationRemoteDataSourceImpl(apiClient: ApiClient(), authLocalDataSource: AuthLocalDataSourceImpl());
    _center = NotificationCenter(
      dataSource: _dataSource,
      notifier: widget.enablePush ? LocalNotifier.instance : null,
    );
    _center.openHandler = _handleOpen;
    _incomingSub = _center.incoming.listen(_onIncoming);
    // Sets NotificationCenter.instance synchronously, before the dashboard below builds its bell.
    unawaited(_center.start());

    widget.authController.beforeLogout = _beforeLogout;
    if (widget.enablePush) unawaited(_startDeviceNotifications());
  }

  Future<void> _startDeviceNotifications() async {
    final notifier = LocalNotifier.instance;
    notifier.onTap = _center.handleOpen;
    await notifier.initialize();
    // Android 13+ asks once; browsers only show the prompt after a tap, so web offers a button.
    if (!kIsWeb) {
      await notifier.requestPermission();
    } else if (notifier.webPermission == 'default') {
      _offerWebPermission();
    }

    await PushService.instance.start(
      dataSource: _dataSource,
      onForegroundMessage: _center.onPushReceived,
      onOpened: _center.handleOpen,
    );

    final launch = await notifier.launchPayload();
    if (launch != null && mounted) _center.handleOpen(launch);
  }

  void _offerWebPermission() {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 20),
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF1E1B4B),
      content: const Text(
        'فعّل إشعارات المتصفح ليصلك تنبيه بدء الحصة حتى وأنت في تبويب آخر.',
        textDirection: TextDirection.rtl,
      ),
      action: SnackBarAction(
        label: 'تفعيل',
        textColor: const Color(0xFF00E5FF),
        onPressed: () async {
          final granted = await LocalNotifier.instance.requestPermission();
          if (!mounted) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
            content: Text(
              granted
                  ? 'تم تفعيل الإشعارات في هذا المتصفح.'
                  : 'لم يُسمح بالإشعارات. يمكنك تفعيلها من إعدادات الموقع في المتصفح.',
              textDirection: TextDirection.rtl,
            ),
          ));
        },
      ),
    ));
  }

  Future<void> _beforeLogout() async {
    _hideBanner();
    if (!widget.enablePush) return;
    await PushService.instance.unregister(_dataSource);
    // The next person on this phone must not see the previous account's alerts.
    await LocalNotifier.instance.cancelAll();
  }

  void _onIncoming(AppNotificationModel n) {
    if (n.channel == 'live') _showBanner(n);
  }

  void _handleOpen(Map<String, dynamic> data) {
    if (!mounted) return;
    final sessionId = data['session_id']?.toString();
    final isLive = data['channel'] == 'live' || data['channel'] == 'pindo_live' || data['type'] == 'live_session_started';
    final join = _center.joinLiveHandler;
    if (isLive && sessionId != null && sessionId.isNotEmpty && join != null) {
      _hideBanner();
      join(sessionId);
      return;
    }
    NotificationCenterSheet.show(context, _center);
  }

  void _showBanner(AppNotificationModel n) {
    if (!mounted) return;
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    _hideBanner();

    final canJoin = _center.joinLiveHandler != null;
    _bannerEntry = OverlayEntry(
      builder: (context) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: SafeArea(
          bottom: false,
          child: Material(
            type: MaterialType.transparency,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: FloatingLiveAlertBanner(
                    key: const ValueKey('live_alert_banner'),
                    notification: n,
                    actionLabel: canJoin ? 'انضم الآن' : 'عرض',
                    onJoinLive: () {
                      _hideBanner();
                      _handleOpen({...n.data, 'type': n.type, 'channel': n.channel, 'notification_id': n.id});
                      _center.markRead(n.id);
                    },
                    onDismiss: _hideBanner,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_bannerEntry!);
    _bannerTimer = Timer(_bannerDuration, _hideBanner);
  }

  void _hideBanner() {
    _bannerTimer?.cancel();
    _bannerTimer = null;
    _bannerEntry?.remove();
    _bannerEntry = null;
  }

  @override
  void dispose() {
    _hideBanner();
    _incomingSub?.cancel();
    if (widget.authController.beforeLogout == _beforeLogout) widget.authController.beforeLogout = null;
    if (widget.enablePush) {
      unawaited(PushService.instance.stop());
      if (LocalNotifier.instance.onTap == _center.handleOpen) LocalNotifier.instance.onTap = null;
    }
    _center.shutdown();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
