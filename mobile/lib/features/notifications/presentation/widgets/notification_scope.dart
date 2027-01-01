import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/free/join_requests_sheet.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/my_cohort_sheet.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_screens.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/open_teacher_page.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/teacher_cohort_library_modal.dart';
import 'package:pindo_future_mobile/core/constants/api_constants.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/core/notifications/local_notifier.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/core/notifications/permission/notification_permission_controller.dart';
import 'package:pindo_future_mobile/core/notifications/push_service.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/live_class_route.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/screens/teacher_institutions_screen.dart';
import 'package:pindo_future_mobile/features/notifications/data/datasources/notification_remote_datasource.dart';
import 'package:pindo_future_mobile/features/notifications/data/models/app_notification_model.dart';
import 'package:url_launcher/url_launcher.dart';

import '../notification_destination.dart';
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

  /// Opens what the notification is about, wherever the tap came from: the list, the banner, the
  /// phone's tray or the browser.
  void _handleOpen(Map<String, dynamic> data) {
    if (!mounted) return;
    final to = NotificationDestination.of(data, widget.user.role);
    final join = _center.joinLiveHandler;
    if (to.target == NotificationTarget.live && join != null) {
      _hideBanner();
      join('${data['session_id']}');
      return;
    }
    // Someone in a live class stays in it: they read the message above the class.
    if (LiveClassRoute.isOpen) {
      unawaited(_showMessage(data));
      return;
    }

    final navigator = Navigator.of(context);
    switch (to.target) {
      case NotificationTarget.supportCase:
        navigator.push(MaterialPageRoute<void>(builder: (_) => SupportConversationScreen(type: to.page!, id: to.id!)));
      case NotificationTarget.teacherPage:
        openTeacherPage(navigator, teacherId: to.teacherId!, viewer: widget.user, cohortId: to.id);
      case NotificationTarget.myCohort:
        showMyCohort(context, cohortId: to.id!, onNotMember: () {
          if (!mounted) return;
          // Not inside (any more): the teacher's page shows what is open now.
          if (to.teacherId != null) {
            openTeacherPage(navigator, teacherId: to.teacherId!, viewer: widget.user, cohortId: to.id);
          } else {
            unawaited(_showMessage(data));
          }
        });
      case NotificationTarget.recording:
        _center.withDashboard((d) => d.openRecording?.call(to.id!));
      case NotificationTarget.cohortStudents:
        _center.withDashboard((d) => d.openCohort?.call(to.id!));
      case NotificationTarget.joinRequests:
        JoinRequestsSheet.show(context, cohortId: to.id);
      case NotificationTarget.teacherLibrary:
        TeacherCohortLibraryModal.show(context);
      case NotificationTarget.teacherInstitutions:
        navigator.push(MaterialPageRoute<void>(builder: (_) => const TeacherInstitutionsScreen()));
      case NotificationTarget.tab:
        navigator.popUntil((route) => route.isFirst); // the section is behind whatever is open
        _center.withDashboard((d) => d.openTab(to.tab!));
      case NotificationTarget.controlCenter:
        unawaited(launchUrl(Uri.parse('${ApiConstants.webOrigin}/control/${to.page}'), mode: LaunchMode.externalApplication));
      case NotificationTarget.live || NotificationTarget.message:
        unawaited(_showMessage(data));
    }
  }

  /// The whole text of a notification that has nothing else to open.
  Future<void> _showMessage(Map<String, dynamic> data) async {
    if (_center.match(data) == null) await _center.sync(ring: false);
    if (!mounted) return;
    final item = _center.match(data);
    if (item == null) {
      unawaited(NotificationCenterSheet.show(context, _center));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          key: const Key('notification_message'),
          backgroundColor: const Color(0xFF0F172A),
          title: Text(item.title, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(item.body, style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.7)),
                const SizedBox(height: 12),
                Text(item.timeAgo, style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('حسناً', style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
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
