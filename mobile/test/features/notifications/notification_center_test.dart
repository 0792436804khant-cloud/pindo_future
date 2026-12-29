import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/core/notifications/web_push/web_push_subscription.dart';
import 'package:pindo_future_mobile/features/notifications/data/datasources/notification_remote_datasource.dart';
import 'package:pindo_future_mobile/features/notifications/data/models/app_notification_model.dart';
import 'package:pindo_future_mobile/features/notifications/presentation/widgets/notification_bell.dart';

class FakeNotificationDataSource implements NotificationRemoteDataSource {
  final List<AppNotificationModel> server = [];
  final List<int?> fetchedAfterIds = [];
  final List<String> calls = [];

  int get _unread => server.where((n) => !n.isRead).length;
  int get _latest => server.isEmpty ? 0 : server.map((n) => n.id).reduce((a, b) => a > b ? a : b);

  @override
  Future<NotificationPage> fetch({int? afterId}) async {
    fetchedAfterIds.add(afterId);
    final rows = server.where((n) => afterId == null || n.id > afterId).toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    return NotificationPage(items: rows, unreadCount: _unread, latestId: _latest);
  }

  @override
  Future<int?> markAsRead(int id) async {
    calls.add('read:$id');
    final i = server.indexWhere((n) => n.id == id);
    if (i >= 0) server[i] = server[i].copyWith(isRead: true);
    return _unread;
  }

  @override
  Future<void> markAllAsRead() async {
    calls.add('read-all');
    for (var i = 0; i < server.length; i++) {
      server[i] = server[i].copyWith(isRead: true);
    }
  }

  @override
  Future<int?> dismiss(int id) async {
    calls.add('dismiss:$id');
    server.removeWhere((n) => n.id == id);
    return _unread;
  }

  @override
  Future<void> clearRead() async {
    calls.add('clear-read');
    server.removeWhere((n) => n.isRead);
  }

  @override
  Future<bool> registerDevice(String fcmToken, String platform) async => true;

  @override
  Future<void> unregisterDevice(String fcmToken) async {}

  @override
  Future<String?> webPushKey() async => 'server-key';

  @override
  Future<void> registerBrowser(WebPushSubscription subscription) async =>
      calls.add('browser:${subscription.endpoint}');

  @override
  Future<void> unregisterBrowser(String endpoint) async => calls.add('browser-off:$endpoint');

  @override
  Future<int> broadcastSessionLive(String sessionId) async => 0;
}

AppNotificationModel n(int id, {String channel = 'general', bool read = false, DateTime? at, String? session}) {
  return AppNotificationModel(
    id: id,
    type: channel == 'live' ? 'live_session_started' : 'general',
    title: 'title $id',
    body: 'body $id',
    data: session != null ? {'session_id': session} : const {},
    isRead: read,
    createdAt: at ?? DateTime.now(),
    timeAgo: 'الآن',
    channel: channel,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNotificationDataSource ds;
  late NotificationCenter center;

  setUp(() {
    ds = FakeNotificationDataSource();
    center = NotificationCenter(dataSource: ds, pollInterval: const Duration(hours: 1));
  });

  tearDown(() => center.dispose());

  test('first load lists history without announcing it as new', () async {
    ds.server.addAll([n(1), n(2, read: true)]);
    final announced = <AppNotificationModel>[];
    center.incoming.listen(announced.add);

    await center.start();

    expect(center.items.map((e) => e.id), [2, 1]);
    expect(center.unreadCount, 1);
    expect(NotificationCenter.instance, same(center));
    await Future<void>.delayed(Duration.zero);
    expect(announced, isEmpty);
  });

  test('polling fetches only newer rows and announces fresh ones once', () async {
    ds.server.add(n(1));
    await center.start();
    final announced = <int>[];
    center.incoming.listen((e) => announced.add(e.id));

    ds.server.add(n(2, channel: 'live', session: 'SES_A'));
    await center.sync();
    await center.sync();
    await Future<void>.delayed(Duration.zero);

    expect(ds.fetchedAfterIds.last, 2);
    expect(ds.fetchedAfterIds[1], 1, reason: 'incremental after the first full load');
    expect(center.items.map((e) => e.id), [2, 1]);
    expect(announced, [2]);
    expect(center.activeLiveAlert?.id, 2);
  });

  test('old notifications discovered later are listed but never announced', () async {
    await center.start();
    final announced = <int>[];
    center.incoming.listen((e) => announced.add(e.id));

    ds.server.add(n(5, at: DateTime.now().subtract(const Duration(hours: 2))));
    await center.sync();
    await Future<void>.delayed(Duration.zero);

    expect(center.items.single.id, 5);
    expect(announced, isEmpty);
  });

  test('full sync drops notifications the server retired (cancelled class)', () async {
    ds.server.addAll([n(1, channel: 'sessions', session: 'SES_X'), n(2)]);
    await center.start();
    expect(center.items, hasLength(2));

    ds.server.removeWhere((e) => e.id == 1);
    await center.sync(full: true);

    expect(center.items.map((e) => e.id), [2]);
    expect(center.unreadCount, 1);
  });

  test('mark read, mark all, dismiss and clear read keep the badge exact', () async {
    ds.server.addAll([n(1), n(2), n(3), n(4)]);
    await center.start();
    expect(center.unreadCount, 4);

    await center.markRead(4);
    expect(center.unreadCount, 3);
    expect(center.items.firstWhere((e) => e.id == 4).isRead, isTrue);

    await center.dismiss(3);
    expect(center.items.map((e) => e.id), [4, 2, 1]);
    expect(center.unreadCount, 2);

    await center.markAllRead();
    expect(center.unreadCount, 0);

    await center.clearRead();
    expect(center.items, isEmpty);
    expect(ds.calls, ['read:4', 'dismiss:3', 'read-all', 'clear-read']);
  });

  test('tapping a pushed live alert routes to the open handler and marks it read', () async {
    ds.server.add(n(7, channel: 'live', session: 'SES_L'));
    await center.start();
    Map<String, dynamic>? opened;
    center.openHandler = (data) => opened = data;

    center.handleOpen({'notification_id': '7', 'session_id': 'SES_L', 'channel': 'live'});
    await Future<void>.delayed(Duration.zero);

    expect(opened?['session_id'], 'SES_L');
    expect(center.items.single.isRead, isTrue);
    expect(center.activeLiveAlert, isNull);
  });

  test('web: a hidden browser tab keeps polling so alerts still arrive', () async {
    final web = NotificationCenter(
      dataSource: ds,
      pollInterval: const Duration(milliseconds: 40),
      pollInBackground: true,
    );
    addTearDown(web.dispose);
    await web.start();
    final announced = <int>[];
    web.incoming.listen((e) => announced.add(e.id));

    web.didChangeAppLifecycleState(AppLifecycleState.hidden);
    ds.server.add(n(11, channel: 'live', session: 'SES_W'));
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(web.items.map((e) => e.id), contains(11));
    expect(announced, [11]);
  });

  test('mobile: polling pauses in the background (push takes over) and catches up on resume', () async {
    final mobile = NotificationCenter(
      dataSource: ds,
      pollInterval: const Duration(milliseconds: 40),
      pollInBackground: false,
    );
    addTearDown(mobile.dispose);
    await mobile.start();

    mobile.didChangeAppLifecycleState(AppLifecycleState.paused);
    final fetchesWhilePaused = ds.fetchedAfterIds.length;
    ds.server.add(n(12));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(ds.fetchedAfterIds.length, fetchesWhilePaused);

    mobile.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(mobile.items.map((e) => e.id), contains(12));
  });

  test('same session shares one tray slot so newer alerts replace older ones', () {
    expect(
      NotificationCenter.trayIdFor(n(1, session: 'SES_Q')),
      NotificationCenter.trayIdFor(n(9, session: 'SES_Q')),
    );
    expect(NotificationCenter.trayIdFor(n(1)), isNot(NotificationCenter.trayIdFor(n(2))));
  });

  testWidgets('bell shows the live unread count and opens the center', (tester) async {
    ds.server.addAll([n(1), n(2)]);
    await tester.runAsync(center.start);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: NotificationBell()))));
    expect(find.text('2'), findsOneWidget);

    await tester.runAsync(() => center.markRead(2));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byType(NotificationBell));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('الإشعارات'), findsOneWidget);
    expect(find.text('title 1'), findsOneWidget);
    expect(find.text('قراءة الكل'), findsOneWidget);
  });

  test('model reads channel and string flags from the API', () {
    final m = AppNotificationModel.fromJson(const {
      'id': 3,
      'type': 'session_cancelled',
      'title': 't',
      'body': 'b',
      'data': {'session_id': 'SES_Z'},
      'is_read': 0,
      'created_at': '2026-12-07T10:00:00Z',
      'time_ago': 'منذ دقيقة',
    });
    expect(m.channel, 'sessions');
    expect(m.isRead, isFalse);
    expect(m.copyWith(isRead: true).channel, 'sessions');
  });
}
