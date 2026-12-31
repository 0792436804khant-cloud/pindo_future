import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The raised-hand ring on the phone: `ClassAlert` in the Android app plays it and vibrates.
class HandRaiseRinger {
  static const MethodChannel _channel = MethodChannel('pindo_future/class_alert');

  /// Nothing to prepare outside the browser.
  void prepare() {}

  Future<void> ring() async {
    try {
      await _channel.invokeMethod<void>('handRaised');
    } catch (e) {
      debugPrint('HandRaiseRinger failed: $e');
    }
  }

  void dispose() {}
}
