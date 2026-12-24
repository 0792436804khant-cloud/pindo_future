import 'dart:math' as math;
import 'package:livekit_client/livekit_client.dart' show VideoParameters;

/// Decides when a video must get lighter, and when it may get richer again: the teacher's while
/// publishing, and each student's own while watching.
///
/// Pure state machine fed with one observation every few seconds. Going down is quick (a class
/// that stutters is unusable), going up is slow, and an upgrade that fails doubles the wait before
/// the next one, so quality never bounces up and down.
///
/// A `bandwidth` limit only starts the first step down: once the video is lighter, our own lower
/// limits can be reported the same way, and believing them would keep the class low for good.
class LiveQualityGovernor {
  /// The teacher's last step: the voice, the lesson at its lightest, a tiny camera.
  static const int lightest = 3;

  /// The student's last step: the voice and the whiteboard, no video at all.
  static const int voiceOnly = 2;

  /// The step this governor never goes below.
  final int floor;

  LiveQualityGovernor({this.floor = lightest});

  static const Duration downAfter = Duration(seconds: 10);
  static const Duration upAfter = Duration(seconds: 60);
  static const Duration longestUpAfter = Duration(minutes: 10);

  /// Right after publishing or changing, the bandwidth estimate is still climbing: ignore it.
  static const Duration settling = Duration(seconds: 10);

  int _level = 0;
  Duration _upAfter = upAfter;
  Duration? _changedAt;
  Duration? _badSince;
  Duration? _goodSince;
  bool _lastWentUp = false;

  /// 0 = everything the preset allows, [floor] = the minimum that keeps the class going.
  int get level => _level;

  /// Starts again from full quality, e.g. when the teacher picks another preset.
  void reset(Duration at) {
    _level = 0;
    _upAfter = upAfter;
    _changedAt = at;
    _badSince = _goodSince = null;
    _lastWentUp = false;
  }

  /// [quality] is LiveKit's connection quality, [limit] what holds the encoder back
  /// (`cpu`, `bandwidth`, `none` or unknown). Returns true when [level] changed.
  bool update({required Duration at, required String quality, String? limit, bool reconnecting = false}) {
    _changedAt ??= at;
    if (reconnecting) {
      _badSince = _goodSince = null;
      _changedAt = at;
      return false;
    }
    if (at - _changedAt! < settling) return false;

    final bad = quality == 'poor' || quality == 'lost' || limit == 'cpu' || (limit == 'bandwidth' && _level == 0);
    if (bad) {
      _goodSince = null;
      _badSince ??= at;
      if (_level >= floor || at - _badSince! < downAfter) return false;
      if (_lastWentUp && at - _changedAt! < upAfter * 2) {
        _upAfter = Duration(seconds: math.min(_upAfter.inSeconds * 2, longestUpAfter.inSeconds));
      }
      _change(_level + 1, at, up: false);
      return true;
    }

    _badSince = null;
    _goodSince ??= at;
    final goodFor = at - _goodSince!;
    if (_level == 0) {
      if (goodFor >= longestUpAfter) _upAfter = upAfter;
      return false;
    }
    if (goodFor < _upAfter) return false;
    _change(_level - 1, at, up: true);
    return true;
  }

  void _change(int level, Duration at, {required bool up}) {
    _level = level;
    _changedAt = at;
    _badSince = _goodSince = null;
    _lastWentUp = up;
  }
}

/// What one simulcast layer may send.
class LayerPlan {
  final bool active;
  final int maxBitrate;
  final int maxFramerate;

  const LayerPlan({required this.active, required this.maxBitrate, required this.maxFramerate});
}

/// Camera: one layer less per level. While the screen is shared the camera is only a thumbnail, so
/// its smallest layer is enough and the upload goes to the lesson itself. On the last step that
/// layer becomes a few small pictures per second, to leave the line to the voice.
///
/// [layers] are the preset's lighter copies (smallest first) and [main] the full video; [count] is
/// how many the track really publishes.
List<LayerPlan> planCameraLayers({
  required VideoParameters main,
  required List<VideoParameters> layers,
  required int count,
  required int level,
  required bool screenShared,
}) {
  final all = _published(main, layers, count);
  final allowed = screenShared ? 1 : math.max(1, all.length - level);
  final last = level >= LiveQualityGovernor.lightest;
  return [
    for (final (index, layer) in all.indexed)
      LayerPlan(
        active: index < allowed,
        maxBitrate: last ? math.min(layer.encoding!.maxBitrate, 80 * 1000) : layer.encoding!.maxBitrate,
        maxFramerate: last ? math.min(layer.encoding!.maxFramerate, 8) : layer.encoding!.maxFramerate,
      ),
  ];
}

/// Shared screen: text must stay readable, so first the frame rate and the bitrate go down, and only
/// then the heaviest copies stop. The lightest copy always keeps its full bitrate: it is what
/// students on a weak connection read.
List<LayerPlan> planScreenLayers({
  required VideoParameters main,
  required List<VideoParameters> layers,
  required int count,
  required int level,
}) {
  final step = level.clamp(0, LiveQualityGovernor.lightest);
  final share = const [1.0, 0.6, 0.6, 0.6][step];
  final fps = const [30, 8, 5, 3][step];
  final all = _published(main, layers, count);
  final allowed = switch (step) { 0 || 1 => all.length, 2 => math.max(1, all.length - 1), _ => 1 };
  return [
    for (final (index, layer) in all.indexed)
      LayerPlan(
        active: index < allowed,
        maxBitrate: index == 0 ? layer.encoding!.maxBitrate : (layer.encoding!.maxBitrate * share).round(),
        maxFramerate: math.min(layer.encoding!.maxFramerate, fps),
      ),
  ];
}

List<VideoParameters> _published(VideoParameters main, List<VideoParameters> layers, int count) {
  // A small video gets fewer copies: LiveKit then keeps the lightest ones.
  return [...layers.take(math.max(0, count - 1)), main];
}
