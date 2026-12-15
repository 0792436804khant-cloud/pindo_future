/// Messages LiveKit's recorder (egress) waits for in the page's console.
const String startRecordingSignal = 'START_RECORDING';
const String endRecordingSignal = 'END_RECORDING';

/// Decides when the recorder page tells LiveKit to start and stop filming the class.
///
/// Filming starts once the teacher's app has sent the state of the class (stage, board), or after
/// [startWait] in the room whatever happens, so a recording is never lost waiting. It ends when the
/// room closes, or when the teacher has been gone for [teacherGone] (class left open).
class RecorderTimeline {
  RecorderTimeline({
    this.startWait = const Duration(seconds: 8),
    this.teacherGone = const Duration(minutes: 10),
  });

  final Duration startWait;
  final Duration teacherGone;

  bool _started = false;
  bool _ended = false;
  DateTime? _connectedAt;
  DateTime? _teacherLeftAt;

  bool get started => _started;
  bool get ended => _ended;

  /// Returns the signal to print now, if any.
  String? update({
    required DateTime now,
    required bool connected,
    required bool teacherPresent,
    required bool hasClassState,
  }) {
    if (_ended) return null;

    if (!_started) {
      if (!connected) return null;
      final since = _connectedAt ??= now;
      if ((teacherPresent && hasClassState) || now.difference(since) >= startWait) {
        _started = true;
        return startRecordingSignal;
      }
      return null;
    }

    if (!connected) return _end();
    if (teacherPresent) {
      _teacherLeftAt = null;
      return null;
    }
    final left = _teacherLeftAt ??= now;
    return now.difference(left) >= teacherGone ? _end() : null;
  }

  String _end() {
    _ended = true;
    return endRecordingSignal;
  }
}
