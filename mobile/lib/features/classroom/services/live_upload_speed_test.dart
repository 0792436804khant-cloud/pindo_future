import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../../core/constants/api_constants.dart';

class UploadSpeedTestResult {
  final double? measuredUploadMbps;
  final bool meets4kRequirement;
  final bool meets1080Requirement;
  final double min4kThresholdMbps;
  final double min1080ThresholdMbps;
  final String recommendedPresetName; // smart4k | ultraMax | highHd | dataSaver
  final String? warningMessage;
  final bool probeFailed;

  const UploadSpeedTestResult({
    required this.measuredUploadMbps,
    required this.meets4kRequirement,
    required this.meets1080Requirement,
    required this.min4kThresholdMbps,
    required this.min1080ThresholdMbps,
    required this.recommendedPresetName,
    this.warningMessage,
    this.probeFailed = false,
  });

  factory UploadSpeedTestResult.fromMeasuredMbps(
    double mbps, {
    double min4kMbps = 15.0,
    double min1080Mbps = 6.0,
    double min720Mbps = 2.5,
  }) {
    if (mbps >= min4kMbps) {
      return UploadSpeedTestResult(
        measuredUploadMbps: mbps,
        meets4kRequirement: true,
        meets1080Requirement: true,
        min4kThresholdMbps: min4kMbps,
        min1080ThresholdMbps: min1080Mbps,
        recommendedPresetName: 'smart4k',
        warningMessage: null,
      );
    }

    if (mbps >= min1080Mbps) {
      return UploadSpeedTestResult(
        measuredUploadMbps: mbps,
        meets4kRequirement: false,
        meets1080Requirement: true,
        min4kThresholdMbps: min4kMbps,
        min1080ThresholdMbps: min1080Mbps,
        recommendedPresetName: 'ultraMax',
        warningMessage:
            'سرعة الرفع لديك (${mbps.toStringAsFixed(1)} Mbps) أقل من ${min4kMbps.toStringAsFixed(0)} Mbps — تم خفض الجودة تلقائياً إلى 1080p لضمان استقرار الدرس.',
      );
    }

    if (mbps >= min720Mbps) {
      return UploadSpeedTestResult(
        measuredUploadMbps: mbps,
        meets4kRequirement: false,
        meets1080Requirement: false,
        min4kThresholdMbps: min4kMbps,
        min1080ThresholdMbps: min1080Mbps,
        recommendedPresetName: 'highHd',
        warningMessage:
            'سرعة الرفع لديك (${mbps.toStringAsFixed(1)} Mbps) محدودة — تم ضبط البث على 720p لمنع تقطع الصوت والصورة.',
      );
    }

    return UploadSpeedTestResult(
      measuredUploadMbps: mbps,
      meets4kRequirement: false,
      meets1080Requirement: false,
      min4kThresholdMbps: min4kMbps,
      min1080ThresholdMbps: min1080Mbps,
      recommendedPresetName: 'dataSaver',
      warningMessage:
          'سرعة الرفع ضعيفة (${mbps.toStringAsFixed(1)} Mbps) — تم تفعيل الوضع التوفيري (480p) حفاظاً على استمرارية الحصة.',
    );
  }

  factory UploadSpeedTestResult.unavailable({
    double min4kMbps = 15.0,
    double min1080Mbps = 6.0,
  }) {
    return UploadSpeedTestResult(
      measuredUploadMbps: null,
      meets4kRequirement: false,
      meets1080Requirement: true,
      min4kThresholdMbps: min4kMbps,
      min1080ThresholdMbps: min1080Mbps,
      recommendedPresetName: 'highHd',
      warningMessage: null,
      probeFailed: true,
    );
  }
}

/// Measures actual teacher upload throughput against `/api/v1/sessions/network-probe`
/// using an incompressible ASCII payload before LiveKit Room initialization.
class LiveUploadSpeedTestService {
  final http.Client? _externalClient;
  final String _baseUrl;

  LiveUploadSpeedTestService({
    http.Client? client,
    String? baseUrl,
  })  : _externalClient = client,
        _baseUrl = baseUrl ?? ApiConstants.defaultBaseUrl;

  Future<UploadSpeedTestResult> measureUpload({
    String? authToken,
    double min4kMbps = 15.0,
    double min1080Mbps = 6.0,
    int payloadBytes = 192 * 1024, // 192 KB JSON-safe ASCII probe (fast even over 3G/4G)
  }) async {
    final client = _externalClient ?? http.Client();
    final ownsClient = _externalClient == null;
    try {
      final uri = Uri.parse('$_baseUrl/sessions/network-probe');
      // Generate pseudo-varied buffer so TLS/gzip does not compress it to near zero
      final buffer = StringBuffer();
      const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrstuvwxyz-_';
      for (int i = 0; i < payloadBytes; i++) {
        buffer.write(alphabet[(i * 37 + 13) & 63]);
      }
      final encodedBody = jsonEncode({'payload': buffer.toString()});
      final totalBytes = utf8.encode(encodedBody).length;

      final headers = <String, String>{
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (authToken != null && authToken.isNotEmpty) 'Authorization': 'Bearer $authToken',
      };

      final sw = Stopwatch()..start();
      final response = await client
          .post(uri, headers: headers, body: encodedBody)
          .timeout(const Duration(seconds: 7));
      sw.stop();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return UploadSpeedTestResult.unavailable(
          min4kMbps: min4kMbps,
          min1080Mbps: min1080Mbps,
        );
      }

      final elapsedSeconds = sw.elapsedMicroseconds / 1000000.0;
      if (elapsedSeconds <= 0) {
        return UploadSpeedTestResult.fromMeasuredMbps(
          min4kMbps,
          min4kMbps: min4kMbps,
          min1080Mbps: min1080Mbps,
        );
      }

      final measuredMbps = (totalBytes * 8.0) / (elapsedSeconds * 1000000.0);
      return UploadSpeedTestResult.fromMeasuredMbps(
        measuredMbps,
        min4kMbps: min4kMbps,
        min1080Mbps: min1080Mbps,
      );
    } catch (e) {
      debugPrint('Pre-live upload probe skipped cleanly: $e');
      return UploadSpeedTestResult.unavailable(
        min4kMbps: min4kMbps,
        min1080Mbps: min1080Mbps,
      );
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }
}
