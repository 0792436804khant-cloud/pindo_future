import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/notifications/permission/notification_permission_controller.dart';
import 'package:pindo_future_mobile/core/notifications/permission/notification_permission_platform.dart';
import 'package:pindo_future_mobile/features/notifications/presentation/widgets/notification_permission_prompt.dart';

const _chromeDesktop =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36';
const _edgeDesktop = '$_chromeDesktop Edg/131.0';
const _firefoxDesktop = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:133.0) Gecko/20100101 Firefox/133.0';
const _chromeAndroid =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';
const _iphoneSafari =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1';

class FakePermissionPlatform implements NotificationPermissionPlatform {
  FakePermissionPlatform({this.permission = 'default', this.userAgent = _chromeDesktop, this.answer = 'granted'});

  String permission;

  /// What the browser prompt resolves to when the user answers it.
  String answer;
  int requests = 0;
  bool standalone = false;
  DateTime? dismissedAt;
  void Function()? _onChange;

  @override
  final String userAgent;

  @override
  bool get isWeb => true;

  @override
  String readPermission() => permission;

  @override
  Future<String> requestPermission() async {
    requests++;
    permission = answer;
    return permission;
  }

  @override
  void watch(void Function() onChange) => _onChange = onChange;

  /// The user changes the permission in the browser's site settings.
  void changeInSettings(String value) {
    permission = value;
    _onChange?.call();
  }

  @override
  bool get isStandalone => standalone;

  @override
  DateTime? readDismissedAt() => dismissedAt;

  @override
  void writeDismissedAt(DateTime at) => dismissedAt = at;
}

void main() {
  group('NotificationPermissionController', () {
    test('maps the browser permission to a status', () {
      for (final (raw, expected) in [
        ('granted', NotificationPermissionStatus.enabled),
        ('default', NotificationPermissionStatus.askable),
        ('denied', NotificationPermissionStatus.blocked),
        ('unsupported', NotificationPermissionStatus.unavailable),
      ]) {
        final c = NotificationPermissionController(platform: FakePermissionPlatform(permission: raw))..start();
        expect(c.status, expected, reason: raw);
      }
    });

    test('iPhone Safari outside the home screen needs the home-screen steps', () {
      final platform = FakePermissionPlatform(permission: 'unsupported', userAgent: _iphoneSafari);
      final c = NotificationPermissionController(platform: platform)..start();
      expect(c.status, NotificationPermissionStatus.needsHomeScreen);
      expect(c.needsAction, isTrue);
    });

    test('one tap asks the browser and enables notifications', () async {
      final platform = FakePermissionPlatform();
      final c = NotificationPermissionController(platform: platform)..start();
      await c.request();
      expect(platform.requests, 1);
      expect(c.status, NotificationPermissionStatus.enabled);
      expect(c.justEnabled, isTrue);
    });

    test('a dismissed prompt stays askable so the user can try again', () async {
      final platform = FakePermissionPlatform(answer: 'default');
      final c = NotificationPermissionController(platform: platform)..start();
      await c.request();
      expect(c.status, NotificationPermissionStatus.askable);
    });

    test('blocked notifications are never re-requested', () async {
      final platform = FakePermissionPlatform(permission: 'denied');
      final c = NotificationPermissionController(platform: platform)..start();
      await c.request();
      expect(platform.requests, 0);
      expect(c.status, NotificationPermissionStatus.blocked);
    });

    test('unblocking in the site settings is picked up live', () {
      final platform = FakePermissionPlatform(permission: 'denied');
      final c = NotificationPermissionController(platform: platform)..start();
      var notified = 0;
      c.addListener(() => notified++);

      platform.changeInSettings('granted');

      expect(c.status, NotificationPermissionStatus.enabled);
      expect(c.justEnabled, isTrue);
      expect(notified, greaterThan(0));
      c.clearJustEnabled();
      expect(c.justEnabled, isFalse);
    });

    test('already enabled at start is not announced', () {
      final c = NotificationPermissionController(platform: FakePermissionPlatform(permission: 'granted'))..start();
      expect(c.justEnabled, isFalse);
      expect(c.shouldOfferAutomatically, isFalse);
    });

    test('closing the card snoozes the automatic offer for three days', () {
      var now = DateTime(2026, 12, 8, 10);
      final platform = FakePermissionPlatform();
      final c = NotificationPermissionController(platform: platform, clock: () => now)..start();
      expect(c.shouldOfferAutomatically, isTrue);

      c.snooze();
      expect(c.shouldOfferAutomatically, isFalse);
      now = now.add(const Duration(days: 2, hours: 23));
      expect(c.shouldOfferAutomatically, isFalse);
      now = now.add(const Duration(hours: 1));
      expect(c.shouldOfferAutomatically, isTrue);
      // Snoozing never hides the action itself (the bell sheet keeps it).
      expect(c.needsAction, isTrue);
    });

    test('unblock steps follow the browser', () {
      NotificationPermissionController withUa(String ua) =>
          NotificationPermissionController(platform: FakePermissionPlatform(permission: 'denied', userAgent: ua));

      expect(withUa(_edgeDesktop).browser, BrowserFamily.edge);
      expect(withUa(_chromeDesktop).browser, BrowserFamily.chrome);
      expect(withUa(_firefoxDesktop).browser, BrowserFamily.firefox);
      expect(withUa(_firefoxDesktop).unblockSteps.join(), contains('✕'));
      expect(withUa(_chromeAndroid).isMobile, isTrue);
      expect(withUa(_chromeAndroid).unblockSteps.join(), contains('الأذونات'));
      expect(withUa(_iphoneSafari).unblockSteps.first, contains('الإعدادات'));
    });
  });

  group('NotificationPermissionDialog', () {
    Future<NotificationPermissionController> open(WidgetTester tester, FakePermissionPlatform platform) async {
      final c = NotificationPermissionController(platform: platform)..start();
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => NotificationPermissionDialog.show(context, c),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      // The blocked state shows a spinner while it waits, so pump frames instead of settling.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      return c;
    }

    testWidgets('askable: one tap enables, then the dialog closes itself', (tester) async {
      final platform = FakePermissionPlatform();
      await open(tester, platform);
      expect(find.text('فعّل الإشعارات'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('enable_notifications_button')));
      await tester.pump();
      expect(platform.requests, 1);
      expect(find.text('تم تفعيل الإشعارات ✓'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationPermissionDialog), findsNothing);
    });

    testWidgets('blocked: shows the steps and turns green when unblocked in settings', (tester) async {
      final platform = FakePermissionPlatform(permission: 'denied');
      await open(tester, platform);
      expect(find.text('الإشعارات محظورة في هذا المتصفح'), findsOneWidget);
      expect(find.textContaining('بجانب «الإشعارات» اختر «سماح»'), findsOneWidget);
      expect(find.byKey(const ValueKey('enable_notifications_button')), findsNothing);

      platform.changeInSettings('granted');
      await tester.pump();
      expect(find.text('تم تفعيل الإشعارات ✓'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationPermissionDialog), findsNothing);
    });

    testWidgets('"not now" snoozes', (tester) async {
      final platform = FakePermissionPlatform();
      await open(tester, platform);
      await tester.tap(find.text('ليس الآن'));
      await tester.pumpAndSettle();
      expect(platform.dismissedAt, isNotNull);
      expect(find.byType(NotificationPermissionDialog), findsNothing);
    });

    testWidgets('iPhone: shows the home-screen steps', (tester) async {
      await open(tester, FakePermissionPlatform(permission: 'unsupported', userAgent: _iphoneSafari));
      expect(find.text('الإشعارات على الآيفون'), findsOneWidget);
      expect(find.textContaining('إضافة إلى الشاشة الرئيسية'), findsOneWidget);
    });
  });

  group('NotificationPermissionTile', () {
    Widget host(NotificationPermissionController c) =>
        MaterialApp(home: Scaffold(body: NotificationPermissionTile(controller: c)));

    testWidgets('askable: enables in one tap, then disappears', (tester) async {
      final platform = FakePermissionPlatform();
      final c = NotificationPermissionController(platform: platform)..start();
      await tester.pumpWidget(host(c));
      expect(find.text('تفعيل'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('notification_permission_tile_action')));
      await tester.pumpAndSettle();
      expect(platform.requests, 1);
      expect(find.text('تفعيل'), findsNothing);
    });

    testWidgets('blocked: opens the steps', (tester) async {
      final c = NotificationPermissionController(platform: FakePermissionPlatform(permission: 'denied'))..start();
      await tester.pumpWidget(host(c));
      await tester.tap(find.text('كيف أفعّلها؟'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(NotificationPermissionDialog), findsOneWidget);
    });

    testWidgets('stays visible after a snooze', (tester) async {
      final c = NotificationPermissionController(platform: FakePermissionPlatform())..start();
      c.snooze();
      await tester.pumpWidget(host(c));
      expect(find.text('تفعيل'), findsOneWidget);
    });
  });
}
