import 'dart:async';
import 'live_quality_sample.dart';
import 'live_telemetry_uploader.dart';
import 'webrtc_stats_parser.dart';

/// Measures the live connection every few seconds while a class is running. Each sample goes to
/// [onSample] (the teacher's video adapts to it) and, when measuring is reported, to [uploader].
/// Read-only: it changes nothing in the room, and every error is swallowed.
class LiveQualityTelemetry {
  final Future<RoomReading?> Function() readRoom;

  /// A clock that never jumps, unlike the date of the device.
  final Duration Function() now;
  final void Function(LiveQualitySample sample)? onSample;
  final LiveTelemetryUploader? uploader;
  final Duration interval;
  final WebRtcStatsParser _parser = WebRtcStatsParser();

  LiveQualityTelemetry({
    required this.readRoom,
    required this.now,
    this.onSample,
    this.uploader,
    this.interval = const Duration(seconds: 5),
  });

  Timer? _timer;
  bool _reading = false;

  bool get isRunning => _timer != null;

  void start(Duration flushPeriod) {
    if (isRunning) return;
    _timer = Timer.periodic(interval, (_) => unawaited(measure()));
    uploader?.start(flushPeriod);
  }

  /// Takes one sample; skipped when the previous one is still being read on a busy device.
  Future<void> measure() async {
    if (_reading) return;
    _reading = true;
    try {
      final room = await readRoom().timeout(interval);
      if (room == null) return;
      final sample = LiveQualitySample.fromReading(room, _parser, at: now());
      uploader?.add(sample);
      onSample?.call(sample);
    } catch (_) {
      // A sample is missed; the class goes on.
    } finally {
      _reading = false;
    }
  }

  /// Stops measuring at once; the last samples are sent in the background.
  void stop() {
    if (!isRunning) return;
    _timer?.cancel();
    _timer = null;
    final pending = uploader?.close();
    if (pending != null) unawaited(pending);
  }
}
