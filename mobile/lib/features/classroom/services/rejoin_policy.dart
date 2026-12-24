import 'package:livekit_client/livekit_client.dart' show DisconnectReason;

/// Decides when a class that was cut off is joined again, and when to stop trying.
///
/// LiveKit already repairs short cuts by itself (about 40 seconds). This takes over when it gives
/// up, or when the media server itself went away: the app then asks our API for a new pass, which
/// may name another media server.
class RejoinPolicy {
  /// Long enough for a line that comes and goes, or for a phone that changes network.
  static const Duration giveUpAfter = Duration(minutes: 10);

  /// Our API answered but refused: retried a few times (it may be restarting), not forever.
  static const int maxRefusals = 4;

  static const List<int> _delaysSeconds = [1, 2, 4, 8];
  static const int _longestDelaySeconds = 12;

  const RejoinPolicy._();

  /// Someone ended it on purpose: the student or teacher left, was removed, opened the class on
  /// another device, or the class is over. Anything else is an accident.
  static bool shouldRejoin(DisconnectReason? reason) => switch (reason) {
        DisconnectReason.clientInitiated ||
        DisconnectReason.duplicateIdentity ||
        DisconnectReason.participantRemoved ||
        DisconnectReason.roomDeleted ||
        DisconnectReason.roomClosed =>
          false,
        _ => true,
      };

  /// Wait before attempt number [attempt] (from 0).
  static Duration delayBefore(int attempt) =>
      Duration(seconds: attempt < _delaysSeconds.length ? _delaysSeconds[attempt] : _longestDelaySeconds);
}
