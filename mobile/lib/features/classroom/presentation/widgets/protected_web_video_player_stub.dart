import 'package:flutter/material.dart';

class ProtectedVideoController extends ChangeNotifier {
  bool isPlaying = false;
  bool isMuted = false;
  bool isBuffering = false;
  bool hasError = false;
  String? errorMessage;
  double positionSeconds = 0;
  double durationSeconds = 0;
  double bufferedSeconds = 0;
  bool isEnded = false;
  double playbackSpeed = 1.0;

  void Function()? _playFn;
  void Function()? _pauseFn;
  void Function(double seconds)? _seekFn;
  void Function(bool muted)? _muteFn;
  void Function(double speed)? _speedFn;

  void attach({
    required void Function() onPlay,
    required void Function() onPause,
    required void Function(double seconds) onSeek,
    required void Function(bool muted) onMute,
    required void Function(double speed) onSpeed,
  }) {
    _playFn = onPlay;
    _pauseFn = onPause;
    _seekFn = onSeek;
    _muteFn = onMute;
    _speedFn = onSpeed;
  }

  void updateState({
    bool? playing,
    bool? muted,
    bool? buffering,
    bool? error,
    String? errMsg,
    double? position,
    double? duration,
    double? buffered,
    bool? ended,
    double? speed,
  }) {
    if (playing != null) isPlaying = playing;
    if (muted != null) isMuted = muted;
    if (buffering != null) isBuffering = buffering;
    if (error != null) hasError = error;
    if (errMsg != null) errorMessage = errMsg;
    if (position != null) positionSeconds = position;
    if (duration != null) durationSeconds = duration;
    if (buffered != null) bufferedSeconds = buffered;
    if (ended != null) isEnded = ended;
    if (speed != null) playbackSpeed = speed;
    notifyListeners();
  }

  void play() => _playFn?.call();
  void pause() => _pauseFn?.call();
  void togglePlayPause() => isPlaying ? pause() : play();

  void seekTo(double seconds) {
    final target = durationSeconds > 0 ? seconds.clamp(0.0, durationSeconds) : seconds.clamp(0.0, double.infinity);
    positionSeconds = target.toDouble();
    if (isEnded && target < durationSeconds) isEnded = false;
    _seekFn?.call(positionSeconds);
    notifyListeners();
  }

  /// Jumps forwards (positive) or backwards (negative), staying inside the video.
  void seekBy(double deltaSeconds) => seekTo(positionSeconds + deltaSeconds);

  /// Starts again from the beginning once the video has ended.
  void replay() {
    seekTo(0);
    play();
  }

  void toggleMute() {
    final next = !isMuted;
    isMuted = next;
    _muteFn?.call(next);
    notifyListeners();
  }

  void setSpeed(double speed) {
    playbackSpeed = speed;
    _speedFn?.call(speed);
    notifyListeners();
  }
}

class ProtectedWebVideoPlayer extends StatelessWidget {
  final String streamUrl;
  final bool isPlaying;
  final ProtectedVideoController? controller;
  final VoidCallback? onSecurityViolation;

  const ProtectedWebVideoPlayer({
    super.key,
    required this.streamUrl,
    this.isPlaying = true,
    this.controller,
    this.onSecurityViolation,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isPlaying ? Icons.play_circle_fill : Icons.pause_circle_filled,
              size: 64,
              color: const Color(0xFF00E5FF).withValues(alpha: 0.85),
            ),
            const SizedBox(height: 10),
            Text(
              isPlaying
                  ? 'البث المسجل المشفر متاح بأمان كامل عبر تطبيق الويب المحمي (PWA)'
                  : 'التسجيل متوقف مؤقتاً',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.75),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
