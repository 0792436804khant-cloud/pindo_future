import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../classroom/presentation/widgets/protected_web_video_player.dart';

/// YouTube-style controls drawn over a protected recording.
///
/// - Tap: show / hide the controls (they hide by themselves 3 s after playback resumes).
/// - Double tap on the left / right half: back / forward 10 seconds.
/// - Big centre button: play, pause or replay; ±10 s buttons beside it.
/// - Bottom bar: progress with what is already loaded, time, volume, speed, full screen.
/// - Keyboard: Space / K play-pause, ← → 5 s, J / L 10 s, M mute, F full screen.
///
/// Deliberately absent (the library's protection rules): download, share, picture-in-picture,
/// casting / AirPlay.
class RecordingPlayerControls extends StatefulWidget {
  final ProtectedVideoController controller;
  final bool isFullScreen;
  final VoidCallback onToggleFullScreen;

  /// Called instead of [ProtectedVideoController.togglePlayPause] when the viewer plays or
  /// pauses, so the screen can keep its own state in step.
  final VoidCallback? onPlayPause;

  final Duration autoHideAfter;

  const RecordingPlayerControls({
    super.key,
    required this.controller,
    required this.isFullScreen,
    required this.onToggleFullScreen,
    this.onPlayPause,
    this.autoHideAfter = const Duration(seconds: 3),
  });

  static const List<double> speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const double skipSeconds = 10;

  @override
  State<RecordingPlayerControls> createState() => _RecordingPlayerControlsState();
}

class _RecordingPlayerControlsState extends State<RecordingPlayerControls> {
  static const Color _accent = Color(0xFF00E5FF);

  bool _visible = true;
  Timer? _hideTimer;
  double? _dragSeconds;
  Offset? _doubleTapAt;
  ({bool forward, int seconds})? _skipFlash;
  Timer? _skipFlashTimer;
  bool _wasPlaying = false;

  ProtectedVideoController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant RecordingPlayerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    _c.removeListener(_onControllerChanged);
    _hideTimer?.cancel();
    _skipFlashTimer?.cancel();
    super.dispose();
  }

  void _onControllerChanged() {
    if (_c.isPlaying == _wasPlaying) return;
    _wasPlaying = _c.isPlaying;
    // Paused or finished: keep the controls on screen. Playing again: hide them after a while.
    if (_c.isPlaying) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
      if (!_visible && mounted) setState(() => _visible = true);
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(widget.autoHideAfter, () {
      if (!mounted || !_c.isPlaying || _dragSeconds != null) return;
      setState(() => _visible = false);
    });
  }

  /// Any interaction brings the controls back and restarts the auto-hide countdown.
  void _poke() {
    if (!_visible) setState(() => _visible = true);
    if (_c.isPlaying) _scheduleHide();
  }

  void _playPause() {
    if (_c.isEnded) {
      _c.replay();
    } else if (widget.onPlayPause != null) {
      widget.onPlayPause!();
    } else {
      _c.togglePlayPause();
    }
    _poke();
  }

  void _skip(double seconds) {
    _c.seekBy(seconds);
    _skipFlashTimer?.cancel();
    final previous = _skipFlash;
    final forward = seconds > 0;
    // Repeated double taps add up, like YouTube: "20 ثانية", "30 ثانية"...
    final total = previous != null && previous.forward == forward
        ? previous.seconds + seconds.abs().round()
        : seconds.abs().round();
    setState(() => _skipFlash = (forward: forward, seconds: total));
    _skipFlashTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _skipFlash = null);
    });
  }

  void _onTap() {
    if (_visible && _c.isPlaying) {
      _hideTimer?.cancel();
      setState(() => _visible = false);
    } else {
      _poke();
    }
  }

  void _onDoubleTap(double width) {
    final at = _doubleTapAt;
    if (at == null || width <= 0) return;
    _skip(at.dx < width / 2 ? -RecordingPlayerControls.skipSeconds : RecordingPlayerControls.skipSeconds);
  }

  static String formatTime(double seconds) => RecordingPlayerControlsLabels.time(seconds);

  static String formatSpeed(double speed) => RecordingPlayerControlsLabels.speed(speed);

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _playPause,
        const SingleActivator(LogicalKeyboardKey.keyK): _playPause,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _skip(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _skip(5),
        const SingleActivator(LogicalKeyboardKey.keyJ): () => _skip(-RecordingPlayerControls.skipSeconds),
        const SingleActivator(LogicalKeyboardKey.keyL): () => _skip(RecordingPlayerControls.skipSeconds),
        const SingleActivator(LogicalKeyboardKey.keyM): () {
          _c.toggleMute();
          _poke();
        },
        const SingleActivator(LogicalKeyboardKey.keyF): widget.onToggleFullScreen,
      },
      child: Focus(
        autofocus: true,
        child: Directionality(
          // Video timelines run left to right everywhere, also in the Arabic interface.
          textDirection: TextDirection.ltr,
          child: MouseRegion(
            onHover: (_) => _poke(),
            cursor: _visible ? MouseCursor.defer : SystemMouseCursors.none,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return ListenableBuilder(
                  listenable: _c,
                  builder: (context, _) => Stack(
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          key: const ValueKey('player_gesture_area'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _onTap,
                          onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
                          onDoubleTap: () => _onDoubleTap(constraints.maxWidth),
                        ),
                      ),
                      if (_skipFlash != null) _buildSkipFlash(_skipFlash!),
                      Positioned.fill(
                        child: IgnorePointer(
                          ignoring: !_visible,
                          child: AnimatedOpacity(
                            key: const ValueKey('player_controls'),
                            opacity: _visible ? 1 : 0,
                            duration: const Duration(milliseconds: 200),
                            child: _buildControls(compact: constraints.maxWidth < 420),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSkipFlash(({bool forward, int seconds}) flash) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Align(
          alignment: flash.forward ? const Alignment(0.6, 0) : const Alignment(-0.6, 0),
          child: Container(
            key: const ValueKey('player_skip_flash'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(40),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(flash.forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded, color: Colors.white),
                const SizedBox(width: 6),
                Text(
                  '${flash.seconds} ثانية',
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControls({required bool compact}) {
    final duration = _c.durationSeconds;
    final position = _dragSeconds ?? _c.positionSeconds;
    final canSeek = duration > 0;
    final bigIcon = _c.isEnded ? Icons.replay_rounded : (_c.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded);

    return Stack(
      children: [
        // Shade behind the controls so white icons stay readable on bright video.
        // IgnorePointer: the shade must not swallow taps meant for the video (tap / double tap).
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.75),
                  ],
                  stops: const [0, 0.25, 0.6, 1],
                ),
              ),
            ),
          ),
        ),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _roundButton(
                key: const ValueKey('player_back_10'),
                icon: Icons.replay_10_rounded,
                tooltip: 'رجوع 10 ثوانٍ',
                size: compact ? 30 : 36,
                onPressed: canSeek ? () => _skip(-RecordingPlayerControls.skipSeconds) : null,
              ),
              SizedBox(width: compact ? 18 : 36),
              _roundButton(
                key: const ValueKey('player_play_pause'),
                icon: bigIcon,
                tooltip: _c.isEnded ? 'إعادة' : (_c.isPlaying ? 'إيقاف مؤقت' : 'تشغيل'),
                size: compact ? 44 : 56,
                filled: true,
                onPressed: _playPause,
              ),
              SizedBox(width: compact ? 18 : 36),
              _roundButton(
                key: const ValueKey('player_forward_10'),
                icon: Icons.forward_10_rounded,
                tooltip: 'تقديم 10 ثوانٍ',
                size: compact ? 30 : 36,
                onPressed: canSeek ? () => _skip(RecordingPlayerControls.skipSeconds) : null,
              ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Padding(
            padding: EdgeInsets.fromLTRB(8, 0, 8, widget.isFullScreen ? 10 : 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                    activeTrackColor: _accent,
                    secondaryActiveTrackColor: Colors.white.withValues(alpha: 0.45),
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
                    thumbColor: _accent,
                    disabledActiveTrackColor: Colors.white24,
                    disabledInactiveTrackColor: Colors.white12,
                    disabledThumbColor: Colors.white38,
                  ),
                  child: SizedBox(
                    height: 24,
                    child: Slider(
                      key: const ValueKey('player_progress'),
                      min: 0,
                      max: canSeek ? duration : 1,
                      value: canSeek ? position.clamp(0.0, duration) : 0,
                      secondaryTrackValue: canSeek ? _c.bufferedSeconds.clamp(0.0, duration) : null,
                      onChangeStart: canSeek
                          ? (v) {
                              _hideTimer?.cancel();
                              setState(() => _dragSeconds = v);
                            }
                          : null,
                      onChanged: canSeek ? (v) => setState(() => _dragSeconds = v) : null,
                      onChangeEnd: canSeek
                          ? (v) {
                              setState(() => _dragSeconds = null);
                              _c.seekTo(v);
                              _poke();
                            }
                          : null,
                    ),
                  ),
                ),
                Row(
                  children: [
                    _barButton(
                      icon: bigIcon,
                      tooltip: _c.isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
                      onPressed: _playPause,
                    ),
                    _barButton(
                      key: const ValueKey('player_mute'),
                      icon: _c.isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      tooltip: _c.isMuted ? 'تشغيل الصوت' : 'كتم الصوت',
                      onPressed: () {
                        _c.toggleMute();
                        _poke();
                      },
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${formatTime(position)} / ${formatTime(duration)}',
                      key: const ValueKey('player_time'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    _speedMenu(),
                    _barButton(
                      key: const ValueKey('player_fullscreen'),
                      icon: widget.isFullScreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                      tooltip: widget.isFullScreen ? 'الخروج من ملء الشاشة' : 'ملء الشاشة',
                      onPressed: widget.onToggleFullScreen,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _speedMenu() {
    return PopupMenuButton<double>(
      key: const ValueKey('player_speed'),
      tooltip: 'سرعة التشغيل',
      color: const Color(0xFF0F172A),
      initialValue: _c.playbackSpeed,
      onOpened: () => _hideTimer?.cancel(),
      onCanceled: _poke,
      onSelected: (rate) {
        _c.setSpeed(rate);
        _poke();
      },
      itemBuilder: (_) => RecordingPlayerControls.speeds
          .map(
            (r) => PopupMenuItem<double>(
              value: r,
              child: Row(
                children: [
                  SizedBox(
                    width: 22,
                    child: r == _c.playbackSpeed ? const Icon(Icons.check_rounded, size: 16, color: _accent) : null,
                  ),
                  Text(
                    r == 1.0 ? 'عادي' : formatSpeed(r),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ),
            ),
          )
          .toList(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.speed_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 3),
            Text(
              formatSpeed(_c.playbackSpeed),
              style: const TextStyle(color: _accent, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  Widget _barButton({Key? key, required IconData icon, required String tooltip, VoidCallback? onPressed}) {
    return IconButton(
      key: key,
      icon: Icon(icon, color: Colors.white, size: 22),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
  }

  Widget _roundButton({
    Key? key,
    required IconData icon,
    required String tooltip,
    required double size,
    bool filled = false,
    VoidCallback? onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        key: key,
        color: filled ? Colors.black.withValues(alpha: 0.45) : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: EdgeInsets.all(filled ? 10 : 6),
            child: Icon(icon, size: size, color: onPressed == null ? Colors.white38 : Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Labels shown by the player: "1:05", "1:02:05", "1.5x".
abstract final class RecordingPlayerControlsLabels {
  static String time(double seconds) {
    final total = seconds.isFinite ? seconds.round().clamp(0, 359999) : 0;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = (total % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }

  static String speed(double speed) => speed == speed.roundToDouble() ? '${speed.toStringAsFixed(0)}x' : '${speed}x';
}
