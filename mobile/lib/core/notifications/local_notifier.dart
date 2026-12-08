import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'notification_channels.dart';

typedef NotificationTapHandler = void Function(Map<String, dynamic> data);

/// Shows notifications in the phone's tray (Android) or the browser (PWA) with the right
/// channel: loud custom ring for live classes, normal sound for reminders, quiet otherwise.
class LocalNotifier {
  LocalNotifier._();
  static final LocalNotifier instance = LocalNotifier._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _available = false;
  NotificationTapHandler? onTap;

  bool get isAvailable => _available;

  /// Browser notification permission: 'granted', 'denied' or 'default' (not asked yet).
  /// Always null outside the web.
  String? get webPermission {
    if (!kIsWeb) return null;
    try {
      return _plugin.resolvePlatformSpecificImplementation<WebFlutterLocalNotificationsPlugin>()?.permissionStatus.name;
    } catch (_) {
      return null;
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final ok = await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_stat_pindo'),
          web: WebInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload == null || payload.isEmpty) return;
          try {
            final decoded = jsonDecode(payload);
            if (decoded is Map) onTap?.call(Map<String, dynamic>.from(decoded));
          } catch (_) {}
        },
      );
      _available = ok ?? false;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await _createAndroidChannels();
      }
    } catch (e) {
      debugPrint('LocalNotifier unavailable: $e');
      _available = false;
    }
  }

  Future<void> _createAndroidChannels() async {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    await android.createNotificationChannel(const AndroidNotificationChannel(
      NotificationChannels.liveId,
      NotificationChannels.liveName,
      description: NotificationChannels.liveDescription,
      importance: Importance.max,
      sound: RawResourceAndroidNotificationSound(NotificationChannels.liveSound),
      enableVibration: true,
      enableLights: true,
      ledColor: Color(0xFFEF4444),
    ));
    await android.createNotificationChannel(const AndroidNotificationChannel(
      NotificationChannels.sessionsId,
      NotificationChannels.sessionsName,
      description: NotificationChannels.sessionsDescription,
      importance: Importance.high,
    ));
    await android.createNotificationChannel(const AndroidNotificationChannel(
      NotificationChannels.generalId,
      NotificationChannels.generalName,
      description: NotificationChannels.generalDescription,
      importance: Importance.defaultImportance,
    ));
  }

  /// Android 13+ runtime permission (and the browser prompt on web, which must follow a tap).
  Future<bool> requestPermission() async {
    await initialize();
    try {
      if (kIsWeb) {
        final web = _plugin.resolvePlatformSpecificImplementation<WebFlutterLocalNotificationsPlugin>();
        return await web?.requestNotificationsPermission() ?? false;
      }
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String channel,
    Map<String, dynamic> data = const {},
  }) async {
    await initialize();
    if (!_available) return;
    final isLive = channel == 'live';
    final channelId = NotificationChannels.idFor(channel);
    final sessionId = data['session_id']?.toString();

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelId == NotificationChannels.liveId
            ? NotificationChannels.liveName
            : channelId == NotificationChannels.sessionsId
                ? NotificationChannels.sessionsName
                : NotificationChannels.generalName,
        importance: isLive ? Importance.max : (channel == 'sessions' ? Importance.high : Importance.defaultImportance),
        priority: isLive ? Priority.max : Priority.high,
        sound: isLive ? const RawResourceAndroidNotificationSound(NotificationChannels.liveSound) : null,
        category: isLive ? AndroidNotificationCategory.event : AndroidNotificationCategory.reminder,
        visibility: NotificationVisibility.public,
        // Same tag for the same session: a newer alert replaces the older one instead of stacking.
        tag: sessionId != null ? 'session_$sessionId' : null,
        styleInformation: BigTextStyleInformation(body),
        color: isLive ? const Color(0xFFEF4444) : const Color(0xFF7C4DFF),
        ticker: title,
      ),
      web: WebNotificationDetails(
        requireInteraction: isLive,
        renotify: isLive,
        lang: 'ar',
        direction: WebNotificationDirection.rightToLeft,
        iconUrl: kIsWeb ? Uri.base.resolve('/app/icons/Icon-192.png') : null,
        badgeUrl: kIsWeb ? Uri.base.resolve('/app/icons/Icon-maskable-192.png') : null,
      ),
    );

    Future<void> attempt() => _plugin.show(
          id: id,
          title: title,
          body: body,
          notificationDetails: details,
          payload: jsonEncode(data),
        );

    try {
      await attempt();
    } catch (e) {
      if (!kIsWeb || webPermission != 'granted') {
        debugPrint('LocalNotifier.show failed: $e');
        return;
      }
      // Right after the first visit the browser is still activating the notifications
      // service worker; give it a moment instead of losing the alert.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      try {
        await attempt();
      } catch (e2) {
        debugPrint('LocalNotifier.show failed: $e2');
      }
    }
  }

  Future<void> cancel(int id) async {
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }

  Future<void> cancelAll() async {
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }

  /// The notification that launched the app from a killed state, if any.
  Future<Map<String, dynamic>?> launchPayload() async {
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      final payload = details?.notificationResponse?.payload;
      if (details?.didNotificationLaunchApp == true && payload != null && payload.isNotEmpty) {
        final decoded = jsonDecode(payload);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }
}
