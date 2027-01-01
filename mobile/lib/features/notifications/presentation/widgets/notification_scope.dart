import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/free/join_requests_sheet.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/my_cohort_sheet.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_screens.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/open_teacher_page.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/core/notifications/local_notifier.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/core/notifications/permission/notification_permission_controller.dart';
import 'package:pindo_future_mobile/core/notifications/push_service.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/notifications/data/datasources/notification_remote_datasource.dart';
import 'package:pindo_future_mobile/features/notifications/data/models/app_notification_model.dart';

import 'floating_live_alert_banner.dart';
import 'notification_center_sheet.dart';
import 'notification_permission_prompt.dart';

/// Wraps a signed-in dashboard: runs the notification center for this account, registers the
/// phone for push, rings for new alerts and shows the "class is live" banner above any screen.
class NotificationScope extends StatefulWidget {
  final User user;
  final AuthController authController;
  final Widget child;

  /// Injected in tests; real sessions talk to the API.
  final NotificationRemoteDataSource? dataSource;
  final bool enablePush;

  /// Browser notification permission; injected in tests, the shared instance on the web.
  final NotificationPermissionController? permissionController;
  final Duration permissionOfferDelay;

  const NotificationScope({
    super.key,
    required this.user,
    required this.authController,
    required this.child,
    this.dataSource,
    this.enablePush = true,
    this.permissionController,
    this.permissionOfferDelay = const Duration(seconds: 2),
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
  NotificationPermissionController? _permission;
  Timer? _offerTimer;

  static const Duration _bannerDuration = Duration(seconds: 90);

  @override
  void initState() {
    super.initState();
    _dataSource = widget.dataSource ??
        NotificationRemoteDataSourceImpl(apiClient: ApiClient(), authLocalDataSource: AuthLocalDataSourceImpl());
    _center = NotificationCenter(
      dataSource: _dataSource,
      notifier: widget.enablePush ? LocalNotifier.instance : null,
      systemShowsAlerts: () => PushService.instance.browserShowsAlerts,
    );
    _center.openHandler = _handleOpen;
    _incomingSub = _center.incoming.listen(_onIncoming);
    // Sets NotificationCenter.instance synchronously, before the dashboard below builds its bell.
    unawaited(_center.start());

    widget.authController.beforeLogout = _beforeLogout;
    if (widget.enablePush) unawaited(_startDeviceNotifications());
    if ((widget.enablePush && kIsWeb) || widget.permissionController != null) _startWebPermissionOffer();
  }

  Future<void> _startDeviceNotifications() async {
    final notifier = LocalNotifier.instance;
    notifier.onTap = _center.handleOpen;
    await notifier.initialize();
    // Android 13+ asks once; browsers only show the prompt after a tap, so web offers a button.
    if (!kIsWeb) await notifier.requestPermission();

    await PushService.instance.start(
      dataSource: _dataSource,
      onForegroundMessage: _center.onPushReceived,
      onOpened: _center.handleOpen,
    );

    final launch = await notifier.launchPayload();
    if (launch != null && mounted) _center.handleOpen(launch);
  }

  /// Web: offer notifications in a one-tap dialog shortly after the dashboard opens, then keep
  /// following the browser permission so enabling it from the site settings is picked up live.
  void _startWebPermissionOffer() {
    final permission = widget.permissionController ?? NotificationPermissionController.instance;
    _permission = permission;
    permission.start();
    permission.addListener(_onPermissionChanged);
    _offerTimer = Timer(widget.permissionOfferDelay, () {
      if (!mounted || !permission.shouldOfferAutomatically) return;
      if (ModalRoute.of(context)?.isCurrent == false) return; // another dialog is up: try next visit
      NotificationPermissionDialog.show(context, permission);
    });
  }

  void _onPermissionChanged() {
    final permission = _permission;
    if (permission == null || !permission.justEnabled || !mounted) return;
    permission.clearJustEnabled();
    if (widget.enablePush) {
      unawaited(PushService.instance.startInBrowser(dataSource: _dataSource, onMessage: _center.onPushReceived));
    }
    if (NotificationPermissionDialog.isOpen) return; // the dialog says it itself
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Color(0xFF065F46),
      content: Text('تم تفعيل الإشعارات ✓', textDirection: TextDirection.rtl),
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
    final caseId = int.tryParse('${data['case_id']}');
    if (data['type'] == 'support_case' && caseId != null) {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SupportConversationScreen(type: data['case_type'] == 'report' ? 'reports' : 'cases', id: caseId),
      ));
      return;
    }
    final teacherId = data['teacher_id']?.toString() ?? '';
    if (data['type'] == 'teacher_new_cohort' && teacherId.isNotEmpty) {
      openTeacherPage(Navigator.of(context),
          teacherId: teacherId, viewer: widget.user, cohortId: int.tryParse('${data['cohort_id']}'));
      return;
    }
    final cohortId = int.tryParse('${data['cohort_id']}');
    if (data['action'] == 'renew' && cohortId != null) {
      // Ended already: the teacher's page offers to come back.
      void comeBack() {
        if (mounted && teacherId.isNotEmpty) {
          openTeacherPage(Navigator.of(context), teacherId: teacherId, viewer: widget.user, cohortId: cohortId);
        }
      }

      data['type'] == 'subscription_ended' && teacherId.isNotEmpty
          ? comeBack()
          : showMyCohort(context, cohortId: cohortId, onNotMember: comeBack);
      return;
    }
    if (data['type'] == 'cohort_join_requested') {
      JoinRequestsSheet.show(context, cohortId: int.tryParse('${data['cohort_id']}'));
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
    _offerTimer?.cancel();
    _permission?.removeListener(_onPermissionChanged);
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
