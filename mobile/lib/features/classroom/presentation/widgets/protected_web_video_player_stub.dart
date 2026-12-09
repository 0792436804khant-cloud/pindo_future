import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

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

/// Recorded-lesson player for the Android / iOS apps (the web app uses the `<video>` element in
/// protected_web_video_player_web.dart). Plays through the platform player (ExoPlayer /
/// AVPlayer) via `video_player`; the screen stays protected by FLAG_SECURE / the iOS capture
/// shield from AntiPiracyShield, and nothing here offers download, sharing or casting.
class ProtectedWebVideoPlayer extends StatefulWidget {
  final String streamUrl;
  final bool isPlaying;
  final ProtectedVideoController? controller;
  final VoidCallback? onSecurityViolation;

  /// Tests replace the platform player with a fake.
  @visibleForTesting
  static VideoPlayerController Function(Uri url)? createPlayerForTest;

  const ProtectedWebVideoPlayer({
    super.key,
    required this.streamUrl,
    this.isPlaying = true,
    this.controller,
    this.onSecurityViolation,
  });

  @override
  State<ProtectedWebVideoPlayer> createState() => _NativeVideoPlayerState();
}

class _NativeVideoPlayerState extends State<ProtectedWebVideoPlayer> {
  static const String _loadError = 'تعذر تحميل الفيديو المسجل أو انتهت صلاحية رابط الحماية.';

  VideoPlayerController? _player;

  bool get _validUrl => widget.streamUrl.startsWith('http://') || widget.streamUrl.startsWith('https://');

  @override
  void initState() {
    super.initState();
    if (_validUrl) _open(widget.streamUrl);
  }

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    final player = ProtectedWebVideoPlayer.createPlayerForTest?.call(uri) ?? VideoPlayerController.networkUrl(uri);
    _player = player;
    final c = widget.controller;
    c?.attach(
      onPlay: () => player.play(),
      onPause: () => player.pause(),
      onSeek: (seconds) => player.seekTo(Duration(milliseconds: (seconds * 1000).round())),
      onMute: (muted) => player.setVolume(muted ? 0 : 1),
      onSpeed: (speed) => player.setPlaybackSpeed(speed),
    );
    player.addListener(_sync);
    // _open runs from initState / didUpdateWidget, i.e. during a build: let it finish before the
    // controls (listening to the controller) are told to rebuild.
    await Future<void>.microtask(() {});
    if (!mounted || _player != player) return;
    c?.updateState(buffering: true, error: false);
    try {
      await player.initialize();
      if (!mounted || _player != player) return;
      if (c != null) {
        await player.setVolume(c.isMuted ? 0 : 1);
        if (c.playbackSpeed != 1.0) await player.setPlaybackSpeed(c.playbackSpeed);
      }
      if (widget.isPlaying) await player.play();
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Recording player failed to open: $e');
      if (mounted && _player == player) {
        widget.controller?.updateState(playing: false, buffering: false, error: true, errMsg: _loadError);
      }
    }
  }

  void _sync() {
    final player = _player;
    final c = widget.controller;
    if (player == null || c == null) return;
    final v = player.value;
    if (v.hasError) {
      c.updateState(playing: false, buffering: false, error: true, errMsg: _loadError);
      return;
    }
    if (!v.isInitialized) return;
    double seconds(Duration d) => d.inMilliseconds / 1000;
    var bufferedEnd = 0.0;
    for (final range in v.buffered) {
      if (seconds(range.end) > bufferedEnd) bufferedEnd = seconds(range.end);
    }
    c.updateState(
      playing: v.isPlaying,
      buffering: v.isBuffering,
      position: seconds(v.position),
      duration: seconds(v.duration),
      buffered: bufferedEnd,
      ended: v.isCompleted,
    );
  }

  Future<void> _close() async {
    final player = _player;
    _player = null;
    if (player == null) return;
    player.removeListener(_sync);
    await player.dispose();
  }

  @override
  void didUpdateWidget(covariant ProtectedWebVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamUrl != widget.streamUrl) {
      _close();
      if (_validUrl) _open(widget.streamUrl);
      return;
    }
    final player = _player;
    if (player != null && player.value.isInitialized && oldWidget.isPlaying != widget.isPlaying) {
      widget.isPlaying ? player.play() : player.pause();
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_validUrl) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: const Text('رابط الفيديو غير متاح حالياً.', style: TextStyle(color: Colors.white70, fontSize: 13)),
      );
    }
    final player = _player;
    return ColoredBox(
      color: Colors.black,
      child: player != null && player.value.isInitialized
          ? Center(
              child: AspectRatio(
                aspectRatio: player.value.aspectRatio > 0 ? player.value.aspectRatio : 16 / 9,
                child: VideoPlayer(player),
              ),
            )
          : const SizedBox.expand(),
    );
  }
}
