import 'web_push_subscription.dart';

/// Outside the browser, notifications arrive through Firebase (see PushService).
class WebPushBridge {
  const WebPushBridge();

  bool get isReady => false;

  Future<WebPushSubscription?> subscribe(String serverKey) async => null;

  Future<String?> unsubscribe() async => null;

  void listen(void Function() onMessage) {}

  void stopListening() {}
}
