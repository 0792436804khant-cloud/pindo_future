/// Decides when a raised hand rings: always for a new hand, but a student pressing the button
/// again and again, or ten hands at once, must not turn the class into an alarm.
class HandRaiseBell {
  HandRaiseBell({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const Duration sameStudent = Duration(seconds: 15);
  static const Duration anyStudent = Duration(seconds: 3);

  final DateTime Function() _clock;
  final Map<String, DateTime> _rangFor = {};
  DateTime? _lastRing;

  bool shouldRing(String identity) {
    final now = _clock();
    final last = _lastRing;
    final own = _rangFor[identity];
    if (last != null && now.difference(last) < anyStudent) return false;
    if (own != null && now.difference(own) < sameStudent) return false;
    _lastRing = _rangFor[identity] = now;
    return true;
  }
}
