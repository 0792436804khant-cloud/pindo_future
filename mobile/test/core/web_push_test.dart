import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/notifications/push_service.dart';
import 'package:pindo_future_mobile/core/notifications/web_push/web_push_bridge.dart';
import 'package:pindo_future_mobile/core/notifications/web_push/web_push_subscription.dart';

import '../features/notifications/notification_center_test.dart' show FakeNotificationDataSource;

class FakeBrowser implements WebPushBridge {
  bool allowed = false;
  String? subscribedWith;
  void Function()? onMessage;

  @override
  bool get isReady => allowed;

  @override
  Future<WebPushSubscription?> subscribe(String serverKey) async {
    subscribedWith = serverKey;
    return (endpoint: 'https://web.push.apple.com/me', p256dh: 'p', auth: 'a');
  }

  @override
  Future<String?> unsubscribe() async => subscribedWith == null ? null : 'https://web.push.apple.com/me';

  @override
  void listen(void Function() onMessage) => this.onMessage = onMessage;

  @override
  void stopListening() => onMessage = null;
}

void main() {
  test('the iPhone registers once notifications are allowed and leaves at sign-out', () async {
    final browser = FakeBrowser();
    final server = FakeNotificationDataSource();
    final push = PushService.withBridge(browser);
    var refreshed = 0;
    Future<bool> start() => push.startInBrowser(dataSource: server, onMessage: () async => refreshed++);

    expect(await start(), isFalse);
    expect(server.calls, isEmpty);
    expect(push.browserShowsAlerts, isFalse, reason: 'without push the app still shows alerts itself');

    browser.allowed = true;
    expect(await start(), isTrue);
    expect(browser.subscribedWith, 'server-key');
    expect(server.calls, ['browser:https://web.push.apple.com/me']);
    expect(push.browserShowsAlerts, isTrue);

    browser.onMessage!();
    expect(refreshed, 1);

    await push.unregister(server);
    expect(server.calls.last, 'browser-off:https://web.push.apple.com/me');
    expect(push.browserShowsAlerts, isFalse);
    expect(browser.onMessage, isNull);
  });
}
