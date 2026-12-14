import 'dart:async';
import 'dart:math' as math;
import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';
import 'live_quality_sample.dart';

/// Sends quality samples to `POST /live/telemetry` in small batches.
///
/// It never throws and never holds more than [maxBuffered] samples, so a bad connection (exactly
/// when measuring matters) cannot slow the class down or fill the memory.
class LiveTelemetryUploader {
  /// Same limit as the server's StoreLiveTelemetryRequest.
  static const int maxBatch = 24;

  /// Ten minutes of samples; the oldest ones go first.
  static const int maxBuffered = 120;

  final ApiClient apiClient;
  final Future<String?> Function() authToken;
  final String sessionId;
  final String platform;

  /// A clock that never jumps, unlike the date of the device.
  final Duration Function() now;

  /// Called when the server says measuring is switched off.
  final void Function()? onDisabled;

  LiveTelemetryUploader({
    required this.apiClient,
    required this.authToken,
    required this.sessionId,
    required this.platform,
    required this.now,
    this.onDisabled,
  });

  final List<({Duration at, LiveQualitySample sample})> _buffer = [];
  Timer? _timer;
  Future<void>? _sending;

  int get buffered => _buffer.length;

  /// The first batch waits a random part of the period, so a full class does not send all at once.
  void start(Duration period, {math.Random? random}) {
    _timer?.cancel();
    final firstDelay = period * (0.5 + (random ?? math.Random()).nextDouble() / 2);
    _timer = Timer(firstDelay, () {
      unawaited(flush());
      _timer = Timer.periodic(period, (_) => unawaited(flush()));
    });
  }

  void add(LiveQualitySample sample) {
    _buffer.add((at: now(), sample: sample));
    if (_buffer.length > maxBuffered) _buffer.removeRange(0, _buffer.length - maxBuffered);
  }

  /// Sends everything waiting; a call made while another is running joins it.
  Future<void> flush() => _sending ??= _send().whenComplete(() => _sending = null);

  /// Stops the timer and sends the last samples.
  Future<void> close() async {
    _timer?.cancel();
    _timer = null;
    await _sending;
    await flush();
  }

  Future<void> _send() async {
    try {
      final token = await authToken();
      if (token == null || token.isEmpty) {
        _buffer.clear(); // Guests are not measured.
        return;
      }
      while (_buffer.isNotEmpty) {
        final batch = _buffer.take(maxBatch).toList();
        if (!await _post(batch, token)) return;
        batch.forEach(_buffer.remove);
      }
    } catch (_) {
      // Measuring must never disturb the class.
    }
  }

  /// False when the batch must wait for the next attempt.
  Future<bool> _post(List<({Duration at, LiveQualitySample sample})> batch, String token) async {
    final sentAt = now();
    try {
      final response = await apiClient.post(
        '/live/telemetry',
        token: token,
        body: {
          'session_id': sessionId,
          'platform': platform,
          'samples': [
            for (final item in batch)
              {
                'age_ms': math.max(0, (sentAt - item.at).inMilliseconds),
                if (item.sample.networkType != null) 'network_type': item.sample.networkType,
                'metrics': item.sample.metrics,
              },
          ],
        },
      );
      if (response is Map && response['enabled'] == false) {
        _timer?.cancel();
        _buffer.clear();
        onDisabled?.call();
        return false;
      }
      return true;
    } on ServerException catch (e) {
      final status = e.statusCode ?? 500;
      // Refused for good (not a participant, invalid): sending the same batch again is pointless.
      return status >= 400 && status < 500 && status != 408 && status != 429;
    } catch (_) {
      return false;
    }
  }
}
