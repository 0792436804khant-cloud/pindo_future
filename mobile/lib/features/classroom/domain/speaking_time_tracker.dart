/// Speaking mode: adds up how long each student is heard, from LiveKit's "is speaking" flags read
/// once a second on the teacher's device. Whole seconds are handed out for upload; fractions wait.
class SpeakingTimeTracker {
  /// A longer pause between two readings (app in the background, frozen tab) counts as this much.
  final Duration maxGap;

  SpeakingTimeTracker({this.maxGap = const Duration(seconds: 2)});

  DateTime? _last;
  final Map<String, double> _pending = {};

  bool get hasPending => _pending.values.any((s) => s >= 1);

  /// Records that these identities were speaking since the previous reading.
  void tick(DateTime now, Iterable<String> speaking) {
    final last = _last;
    _last = now;
    if (last == null) return;
    var gap = now.difference(last).inMilliseconds / 1000.0;
    if (gap <= 0) return;
    final cap = maxGap.inMilliseconds / 1000.0;
    if (gap > cap) gap = cap;
    for (final identity in speaking) {
      _pending[identity] = (_pending[identity] ?? 0) + gap;
    }
  }

  /// Whole seconds per identity, removed from the tracker. Fractions stay for the next batch.
  Map<String, int> takeWholeSeconds() {
    final out = <String, int>{};
    _pending.updateAll((identity, seconds) {
      final whole = seconds.floor();
      if (whole > 0) out[identity] = whole;
      return seconds - whole;
    });
    _pending.removeWhere((_, s) => s <= 0);
    return out;
  }

  /// Puts back seconds whose upload failed.
  void restore(Map<String, int> seconds) {
    seconds.forEach((identity, s) => _pending[identity] = (_pending[identity] ?? 0) + s);
  }

  /// Stops counting until the next reading (e.g. the class was left).
  void pause() => _last = null;
}
