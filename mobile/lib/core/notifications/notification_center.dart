import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/widgets.dart';
import 'package:pindo_future_mobile/features/notifications/data/datasources/notification_remote_datasource.dart';
import 'package:pindo_future_mobile/features/notifications/data/models/app_notification_model.dart';

import 'local_notifier.dart';

/// What the dashboard on screen can open for a notification.
class DashboardActions {
  final void Function(int index) openTab;
  final void Function(int recordingId)? openRecording;
  final void Function(int cohortId)? openCohort;

  const DashboardActions({required this.openTab, this.openRecording, this.openCohort});
}

/// Single source of truth for the signed-in user's notifications, shared by every screen
/// (bell badge, center sheet, live banner) so they never disagree with each other.
///
/// - Polls the server every [pollInterval] while the app is in the foreground (only new rows,
///   via `after_id`), and does a full sync every [fullSyncInterval], on resume and when the
///   center is opened, so notifications the server retired (cancelled/ended class) disappear.
/// - New notifications that arrive while the app is open ring/vibrate through [LocalNotifier];
///   ones that arrived while it was closed were already shown by the system (FCM), so they
///   are only added to the list, never shown twice.
class NotificationCenter extends ChangeNotifier with WidgetsBindingObserver {
  NotificationCenter({
    required NotificationRemoteDataSource dataSource,
    LocalNotifier? notifier,
    this.pollInterval = const Duration(seconds: 20),
    this.fullSyncInterval = const Duration(minutes: 2),
    DateTime Function()? clock,
    bool? pollInBackground,
    bool Function()? systemShowsAlerts,
  })  : _dataSource = dataSource,
        _notifier = notifier,
        _clock = clock ?? DateTime.now,
        _pollInBackground = pollInBackground ?? kIsWeb,
        _systemShowsAlerts = systemShowsAlerts;

  static NotificationCenter? _instance;

  /// The center of the current session, or null when nobody is signed in.
  static NotificationCenter? get instance => _instance;

  @visibleForTesting
  static set instance(NotificationCenter? value) => _instance = value;

  final NotificationRemoteDataSource _dataSource;
  final LocalNotifier? _notifier;
  final DateTime Function() _clock;

  /// A browser without push must keep polling and showing notifications from a hidden tab,
  /// otherwise nothing would arrive until the student came back to the tab.
  final bool _pollInBackground;

  /// True while the browser itself shows every alert (web push): the app then only lists them.
  final bool Function()? _systemShowsAlerts;
  final Duration pollInterval;
  final Duration fullSyncInterval;

  /// Alerts created longer ago than this are history, not news: never ring for them.
  static const Duration freshness = Duration(minutes: 3);

  List<AppNotificationModel> _items = const [];
  int _unreadCount = 0;
  int _latestId = 0;
  bool _loading = false;
  bool _loadedOnce = false;
  bool _started = false;
  bool _inForeground = true;
  bool _syncing = false;
  Timer? _pollTimer;
  DateTime _lastFullSync = DateTime.fromMillisecondsSinceEpoch(0);

  final StreamController<AppNotificationModel> _incoming = StreamController.broadcast();
  final Set<int> _ringedIds = <int>{};

  List<AppNotificationModel> get items => _items;
  int get unreadCount => _unreadCount;
  bool get isLoading => _loading;
  bool get hasLoaded => _loadedOnce;

  /// Fresh notifications that just arrived while the app is open (drives the live banner).
  Stream<AppNotificationModel> get incoming => _incoming.stream;

  /// Live classes the user can still join, newest first.
  AppNotificationModel? get activeLiveAlert {
    for (final n in _items) {
      if (n.channel == 'live' && !n.isRead && _isFresh(n, const Duration(hours: 3))) return n;
    }
    return null;
  }

  /// Set by the student dashboard: opens the live classroom for a session id.
  void Function(String sessionId)? joinLiveHandler;

  DashboardActions? _dashboard;
  void Function(DashboardActions dashboard)? _waitingForDashboard;

  /// Set by each dashboard when it can show its sections, and null when it goes away.
  set dashboard(DashboardActions? value) {
    _dashboard = value;
    final waiting = _waitingForDashboard;
    if (value == null || waiting == null) return;
    _waitingForDashboard = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(_dashboard, value)) waiting(value);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  DashboardActions? get dashboard => _dashboard;

  /// Runs [action] on the dashboard, or as soon as it is ready when a notification started the app.
  void withDashboard(void Function(DashboardActions dashboard) action) {
    final current = _dashboard;
    if (current != null) {
      action(current);
    } else {
      _waitingForDashboard = action;
    }
  }

  /// The listed notification a tap is about. One sent to a whole cohort comes without its own number:
  /// it is the newest of the same kind about the same thing.
  AppNotificationModel? match(Map<String, dynamic> data) {
    final id = int.tryParse('${data['notification_id'] ?? ''}');
    for (final n in _items) {
      if (id != null ? n.id == id : _isSameNews(n, data)) return n;
    }
    return null;
  }

  static bool _isSameNews(AppNotificationModel n, Map<String, dynamic> data) =>
      n.type == data['type'] &&
      const ['session_id', 'cohort_id', 'scheduled_at', 'teacher_id'].every((key) => '${n.data[key] ?? ''}' == '${data[key] ?? ''}');

  /// Set by the notification scope: what to do when a notification is tapped
  /// (from the tray, the browser, or the banner).
  void Function(Map<String, dynamic> data)? openHandler;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _instance = this;
    WidgetsBinding.instance.addObserver(this);
    await sync(full: true, ring: false);
    _schedulePolling();
  }

  /// Stops polling and detaches from the app. Widgets still animating out may keep listening
  /// for a moment after sign-out, so this does not dispose the notifier itself.
  void shutdown() {
    if (!_started && !identical(_instance, this)) return;
    _started = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    WidgetsBinding.instance.removeObserver(this);
    if (identical(_instance, this)) _instance = null;
    if (!_incoming.isClosed) _incoming.close();
    joinLiveHandler = null;
    openHandler = null;
    _dashboard = null;
    _waitingForDashboard = null;
  }

  @override
  void dispose() {
    shutdown();
    super.dispose();
  }

  void _schedulePolling() {
    _pollTimer?.cancel();
    if (!_started || !_inForeground) return;
    _pollTimer = Timer.periodic(pollInterval, (_) {
      final full = _clock().difference(_lastFullSync) >= fullSyncInterval;
      sync(full: full);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_pollInBackground) {
      // Browsers throttle timers in hidden tabs: catch up as soon as the tab is visible again.
      if (state == AppLifecycleState.resumed) sync();
      return;
    }
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _inForeground) return;
    _inForeground = foreground;
    if (foreground) {
      // Anything that arrived while away was already shown by the system (push): list it, don't re-ring.
      sync(full: true, ring: false);
    }
    _schedulePolling();
  }

  /// Called when a push arrives while the app is open: fetch right away instead of waiting for the poll.
  Future<void> onPushReceived() => sync();

  /// Fetches from the server. [full] replaces the list (drops retired rows); otherwise only
  /// rows newer than the latest known id are fetched. [ring] shows new fresh rows in the tray.
  Future<void> sync({bool full = false, bool ring = true}) async {
    if (_syncing) return;
    _syncing = true;
    final firstLoad = !_loadedOnce;
    if (firstLoad) {
      _loading = true;
      notifyListeners();
    }
    try {
      final incremental = !full && _loadedOnce && _latestId > 0;
      final page = await _dataSource.fetch(afterId: incremental ? _latestId : null);
      final knownIds = _items.map((n) => n.id).toSet();
      final List<AppNotificationModel> next;

      if (incremental) {
        next = [...page.items.where((n) => !knownIds.contains(n.id)), ..._items];
      } else {
        next = page.items;
        _lastFullSync = _clock();
        // Retired on the server (class cancelled/ended, dismissed elsewhere): clear them from the tray too.
        final nextIds = next.map((n) => n.id).toSet();
        for (final gone in _items.where((n) => !nextIds.contains(n.id))) {
          unawaited(_notifier?.cancel(trayIdFor(gone)) ?? Future<void>.value());
        }
      }

      final newOnes = _loadedOnce
          ? page.items.where((n) => !knownIds.contains(n.id) && n.id > _latestId).toList()
          : const <AppNotificationModel>[];

      next.sort((a, b) => b.id.compareTo(a.id));
      _items = List.unmodifiable(next);
      _unreadCount = page.unreadCount;
      if (page.latestId > _latestId) _latestId = page.latestId;
      _loadedOnce = true;

      for (final n in newOnes.reversed) {
        if (n.isRead || !_isFresh(n, freshness)) continue;
        if (!_incoming.isClosed) _incoming.add(n);
        if (ring && _inForeground) _ring(n);
      }
    } catch (e) {
      debugPrint('NotificationCenter sync failed: $e');
    } finally {
      _syncing = false;
      _loading = false;
      if (_started) notifyListeners();
    }
  }

  bool _isFresh(AppNotificationModel n, Duration window) => _clock().difference(n.createdAt).abs() <= window;

  void _ring(AppNotificationModel n) {
    if (!_ringedIds.add(n.id)) return;
    if (_systemShowsAlerts?.call() ?? false) return;
    unawaited(_notifier?.show(
          id: trayIdFor(n),
          title: n.title,
          body: n.body,
          channel: n.channel,
          data: {...n.data, 'notification_id': n.id, 'type': n.type, 'channel': n.channel},
        ) ??
        Future<void>.value());
  }

  /// One tray slot per class, so a newer alert about the same session replaces the older one.
  static int trayIdFor(AppNotificationModel n) {
    final sessionId = n.data['session_id']?.toString();
    if (sessionId != null && sessionId.isNotEmpty) return sessionId.hashCode & 0x3fffffff;
    return n.id & 0x3fffffff;
  }

  Future<void> markRead(int id) async {
    final index = _items.indexWhere((n) => n.id == id);
    if (index < 0 || _items[index].isRead) return;
    _replace(index, _items[index].copyWith(isRead: true, readAt: _clock()));
    _unreadCount = (_unreadCount - 1).clamp(0, 1 << 30);
    notifyListeners();
    try {
      final serverCount = await _dataSource.markAsRead(id);
      if (serverCount != null) {
        _unreadCount = serverCount;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> markAllRead() async {
    if (_unreadCount == 0 && _items.every((n) => n.isRead)) return;
    final now = _clock();
    _items = List.unmodifiable(_items.map((n) => n.isRead ? n : n.copyWith(isRead: true, readAt: now)));
    _unreadCount = 0;
    notifyListeners();
    try {
      await _dataSource.markAllAsRead();
    } catch (_) {}
  }

  Future<void> dismiss(int id) async {
    final index = _items.indexWhere((n) => n.id == id);
    if (index < 0) return;
    final removed = _items[index];
    _items = List.unmodifiable([..._items]..removeAt(index));
    if (!removed.isRead) _unreadCount = (_unreadCount - 1).clamp(0, 1 << 30);
    notifyListeners();
    unawaited(_notifier?.cancel(trayIdFor(removed)) ?? Future<void>.value());
    try {
      final serverCount = await _dataSource.dismiss(id);
      if (serverCount != null) {
        _unreadCount = serverCount;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> clearRead() async {
    final before = _items.length;
    _items = List.unmodifiable(_items.where((n) => !n.isRead));
    if (_items.length == before) return;
    notifyListeners();
    try {
      await _dataSource.clearRead();
    } catch (_) {}
  }

  /// Handles a tap on a notification coming from outside the list (tray, browser, banner).
  void handleOpen(Map<String, dynamic> data) {
    final id = int.tryParse('${data['notification_id'] ?? ''}') ?? match(data)?.id;
    if (id != null) markRead(id);
    openHandler?.call(data);
  }

  void _replace(int index, AppNotificationModel value) {
    final copy = [..._items];
    copy[index] = value;
    _items = List.unmodifiable(copy);
  }
}
