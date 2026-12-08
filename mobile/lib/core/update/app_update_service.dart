import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'web_update_bridge.dart';

/// Keeps the web app (phone browsers, iPhone / Android home-screen apps, computers) on the
/// latest published build.
///
/// Each web build is compiled with `--dart-define=APP_BUILD_ID=<id>` and published with a
/// `build.json` holding the same id. The service compares the two when the app starts, every
/// few minutes, and whenever the app comes back to the foreground (home-screen apps on iPhone
/// stay in memory for days). A newer build is applied by reloading, unless the user is in a
/// live class or an exam: then a banner offers the update and it is applied once they leave.
class AppUpdateService extends ChangeNotifier with WidgetsBindingObserver {
  AppUpdateService({
    required this.currentBuildId,
    required Future<String?> Function() fetchServerBuildId,
    required Future<void> Function() applyUpdate,
    required String? Function(String key) readSession,
    required void Function(String key, String value) writeSession,
    void Function(void Function() onVisible)? listenForForeground,
    this.checkInterval = const Duration(minutes: 5),
    this.minCheckGap = const Duration(seconds: 20),
    DateTime Function()? clock,
  })  : _fetchServerBuildId = fetchServerBuildId,
        _applyUpdate = applyUpdate,
        _readSession = readSession,
        _writeSession = writeSession,
        _listenForForeground = listenForForeground,
        _clock = clock ?? DateTime.now;

  /// Build id baked into this web build; empty in debug runs and non-web builds.
  static const String compiledBuildId = String.fromEnvironment('APP_BUILD_ID');

  /// Session key remembering which build a reload was already attempted for, so a browser that
  /// keeps serving the old files never ends up in a reload loop.
  static const String attemptKey = 'pindo_update_attempt';

  static final AppUpdateService instance = AppUpdateService(
    currentBuildId: kIsWeb ? compiledBuildId : '',
    fetchServerBuildId: WebUpdateBridge.fetchServerBuildId,
    applyUpdate: WebUpdateBridge.refreshAndReload,
    readSession: WebUpdateBridge.readSession,
    writeSession: WebUpdateBridge.writeSession,
    listenForForeground: WebUpdateBridge.listenForForeground,
  );

  final String currentBuildId;
  final Duration checkInterval;
  final Duration minCheckGap;
  final Future<String?> Function() _fetchServerBuildId;
  final Future<void> Function() _applyUpdate;
  final String? Function(String key) _readSession;
  final void Function(String key, String value) _writeSession;
  final void Function(void Function() onVisible)? _listenForForeground;
  final DateTime Function() _clock;

  Timer? _timer;
  bool _started = false;
  bool _checking = false;
  DateTime? _lastCheck;
  int _holds = 0;
  String? _availableBuildId;
  bool _automaticReloadFailed = false;

  bool get enabled => currentBuildId.isNotEmpty;

  /// A newer build is published and not applied yet.
  bool get updateAvailable => _availableBuildId != null;

  String? get availableBuildId => _availableBuildId;

  /// True while a live class or an exam asks not to be interrupted.
  bool get isHeld => _holds > 0;

  /// The automatic reload already ran for this build but the browser still started the old one.
  bool get automaticReloadFailed => _automaticReloadFailed;

  /// Whether the banner should be shown (the update waits for the user).
  bool get showBanner => updateAvailable && (isHeld || _automaticReloadFailed);

  void start() {
    if (!enabled || _started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _listenForForeground?.call(() => unawaited(check()));
    _timer = Timer.periodic(checkInterval, (_) => check());
    unawaited(check(force: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  /// Asks the server for the published build and applies it when it is newer.
  Future<void> check({bool force = false}) async {
    if (!enabled || _checking) return;
    final now = _clock();
    if (!force && _lastCheck != null && now.difference(_lastCheck!) < minCheckGap) return;
    _lastCheck = now;
    _checking = true;
    try {
      final serverId = await _fetchServerBuildId();
      if (serverId == null || serverId == currentBuildId) return;
      if (_availableBuildId != serverId) {
        _availableBuildId = serverId;
        _automaticReloadFailed = false;
        notifyListeners();
      }
      if (!isHeld) await _apply(manual: false);
    } finally {
      _checking = false;
    }
  }

  /// A live class or an exam calls this on entry; the returned callback releases the hold.
  VoidCallback hold() {
    _holds++;
    notifyListeners();
    var released = false;
    return () {
      if (released) return;
      released = true;
      _holds--;
      notifyListeners();
      if (_holds == 0 && updateAvailable && !_automaticReloadFailed) {
        unawaited(_apply(manual: false));
      }
    };
  }

  /// The user tapped "update now".
  Future<void> applyNow() => _apply(manual: true);

  Future<void> _apply({required bool manual}) async {
    final target = _availableBuildId;
    if (target == null) return;
    if (!manual && _readSession(attemptKey) == target) {
      // Already reloaded once for this build and still running the old one: let the user decide.
      if (!_automaticReloadFailed) {
        _automaticReloadFailed = true;
        notifyListeners();
      }
      return;
    }
    _writeSession(attemptKey, target);
    await _applyUpdate();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_started) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
