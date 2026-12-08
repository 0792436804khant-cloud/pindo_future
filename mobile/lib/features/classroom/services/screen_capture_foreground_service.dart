import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android 10+ only allows MediaProjection (screen capture) while a foreground service of type
/// `mediaProjection` runs. This talks to `ScreenCaptureService` in the Android app.
///
/// On every other platform it is a no-op that reports success.
class ScreenCaptureForegroundService {
  ScreenCaptureForegroundService._();

  static const MethodChannel _channel = MethodChannel('pindo_future/screen_capture');

  static bool get isRequired => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Starts the service; resolves to true once it is really running in the foreground.
  static Future<bool> start() async {
    if (!isRequired) return true;
    try {
      return await _channel.invokeMethod<bool>('start') ?? false;
    } catch (e) {
      debugPrint('ScreenCaptureForegroundService.start failed: $e');
      return false;
    }
  }

  static Future<void> stop() async {
    if (!isRequired) return;
    try {
      await _channel.invokeMethod<bool>('stop');
    } catch (e) {
      debugPrint('ScreenCaptureForegroundService.stop failed: $e');
    }
  }
}
