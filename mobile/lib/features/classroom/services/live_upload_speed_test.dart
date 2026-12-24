import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../../core/constants/api_constants.dart';

class UploadSpeedTestResult {
  /// Upload needed for the 720p camera and the 1080p screen together, with room to spare for the
  /// voice and for a line that slows down during the class.
  static const double highHdMbps = 4.0;

  /// Same for the 480p camera with the 1080p screen.
  static const double balancedMbps = 2.2;

  final double? measuredUploadMbps;
  final String recommendedPresetName; // highHd | balanced | dataSaver
  final String? warningMessage;
  final bool probeFailed;

  const UploadSpeedTestResult({
    required this.measuredUploadMbps,
    required this.recommendedPresetName,
    this.warningMessage,
    this.probeFailed = false,
  });

  factory UploadSpeedTestResult.fromMeasuredMbps(double mbps) {
    final speed = mbps.toStringAsFixed(1);
    if (mbps >= highHdMbps) {
      return UploadSpeedTestResult(measuredUploadMbps: mbps, recommendedPresetName: 'highHd');
    }
    if (mbps >= balancedMbps) {
      return UploadSpeedTestResult(
        measuredUploadMbps: mbps,
        recommendedPresetName: 'balanced',
        warningMessage: 'سرعة الرفع لديك ($speed Mbps) لا تكفي لكاميرا 720p. '
            'ضبطنا الكاميرا على 480p حتى لا تتقطع الحصة، وتبقى شاشة الدرس واضحة.',
      );
    }
    return UploadSpeedTestResult(
      measuredUploadMbps: mbps,
      recommendedPresetName: 'dataSaver',
      warningMessage: 'سرعة الرفع لديك ضعيفة ($speed Mbps). شغّلنا وضع الإنترنت الضعيف (360p) حتى '
          'يبقى صوتك واضحاً. اقترب من جهاز الواي فاي أو أوقف التنزيلات الأخرى.',
    );
  }

  /// Nothing could be measured, which rarely happens on a good line: start in the middle. The
  /// screen stays at 1080p and the teacher can still choose the high quality.
  const UploadSpeedTestResult.unavailable()
      : measuredUploadMbps = null,
        recommendedPresetName = 'balanced',
        warningMessage = null,
        probeFailed = true;
}

/// Measures the teacher's real upload against `/api/v1/sessions/network-probe` before the class.
///
/// A new connection starts slowly, so one small upload makes every line look slower than it is:
/// a first request opens the line up, and a bigger one then shows what it can really do.
class LiveUploadSpeedTestService {
  static const int _firstBytes = 128 * 1024;
  static const int _secondBytes = 384 * 1024;

  /// Both together stay under the time the classroom waits for this check.
  static const Duration _firstTimeout = Duration(milliseconds: 2500);
  static const Duration _secondTimeout = Duration(milliseconds: 2000);

  /// Below this the line is weak whatever the second upload says.
  static const double _clearlyWeakMbps = 0.6;

  final http.Client? _externalClient;
  final String _baseUrl;

  LiveUploadSpeedTestService({
    http.Client? client,
    String? baseUrl,
  })  : _externalClient = client,
        _baseUrl = baseUrl ?? ApiConstants.defaultBaseUrl;

  Future<UploadSpeedTestResult> measureUpload({String? authToken}) async {
    final client = _externalClient ?? http.Client();
    try {
      final first = await _upload(client, authToken, _firstBytes, _firstTimeout);
      if (first == null) return const UploadSpeedTestResult.unavailable();
      if (first < _clearlyWeakMbps) return UploadSpeedTestResult.fromMeasuredMbps(first);

      final second = await _upload(client, authToken, _secondBytes, _secondTimeout);
      return UploadSpeedTestResult.fromMeasuredMbps(math.max(first, second ?? 0));
    } catch (e) {
      debugPrint('Pre-live upload probe skipped cleanly: $e');
      return const UploadSpeedTestResult.unavailable();
    } finally {
      if (_externalClient == null) client.close();
    }
  }

  /// Mbps reached by one upload, or null when the server refused it. An upload that does not finish
  /// in time is not a failure but a slow line: the result is the most it can have reached.
  Future<double?> _upload(http.Client client, String? authToken, int bytes, Duration timeout) async {
    final body = jsonEncode({'payload': _payload(bytes)});
    double mbps(Duration time) => body.length * 8 / math.max(time.inMicroseconds, 1);

    final clock = Stopwatch()..start();
    try {
      final response = await client.post(
        Uri.parse('$_baseUrl/sessions/network-probe'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (authToken != null && authToken.isNotEmpty) 'Authorization': 'Bearer $authToken',
        },
        body: body,
      ).timeout(timeout);
      return response.statusCode ~/ 100 == 2 ? mbps(clock.elapsed) : null;
    } on TimeoutException {
      return mbps(timeout);
    }
  }

  /// Random text, so that no compression on the way makes it smaller.
  static String _payload(int length) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrstuvwxyz-_';
    final random = math.Random();
    return String.fromCharCodes(
      Iterable.generate(length, (_) => alphabet.codeUnitAt(random.nextInt(alphabet.length))),
    );
  }
}
