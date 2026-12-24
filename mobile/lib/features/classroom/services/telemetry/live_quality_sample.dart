import 'webrtc_stats_parser.dart';

/// Raw statistics of one track, as read from the room.
class TrackReading {
  final String source;
  final List<RawStat> stats;
  final bool backup;

  const TrackReading(this.source, this.stats, {this.backup = false});
}

/// Everything read from the room at one moment.
class RoomReading {
  /// Host name only: which media server the class is using.
  final String? serverHost;

  /// This participant's own LiveKit connection quality.
  final String quality;
  final String? preset;
  final bool recording;
  final bool screenShare;
  final bool relayFallback;
  final bool reconnecting;
  final List<TrackReading> outgoing;
  final List<TrackReading> incoming;

  const RoomReading({
    this.serverHost,
    this.quality = 'unknown',
    this.preset,
    this.recording = false,
    this.screenShare = false,
    this.relayFallback = false,
    this.reconnecting = false,
    this.outgoing = const [],
    this.incoming = const [],
  });
}

/// One row of the live quality report.
class LiveQualitySample {
  final String? networkType;

  /// This participant's LiveKit connection quality.
  final String quality;

  /// What holds the published video back: `cpu`, `bandwidth`, `none`, or null when unknown.
  final String? videoLimit;

  /// The voice breaks up or the teacher's picture freezes on this device.
  final bool struggling;
  final Map<String, dynamic> metrics;

  const LiveQualitySample({
    this.networkType,
    this.quality = 'unknown',
    this.videoLimit,
    this.struggling = false,
    required this.metrics,
  });

  /// Whether what this device receives is unpleasant to follow. A muted microphone also makes the
  /// device "invent" silence, so a voice that sends almost nothing is not judged; a shared screen
  /// is still most of the time, so only the camera's freezes count.
  static bool isStruggling(Iterable<IncomingTrackStats> incoming) => incoming.any((track) => switch (track.source) {
        'microphone' => (track.kbps ?? 0) > 8 && ((track.concealedPct ?? 0) > 8 || (track.lossPct ?? 0) > 12),
        'camera' => (track.freezeMs ?? 0) > 1500,
        _ => false,
      });

  /// The server accepts this many tracks per direction.
  static const int _maxTracks = 8;

  factory LiveQualitySample.fromReading(RoomReading room, WebRtcStatsParser parser, {required Duration at}) {
    final send = _pathOf(room.outgoing);
    final receive = _pathOf(room.incoming);
    final published = [
      for (final track in room.outgoing.take(_maxTracks))
        if (parser.parseOutgoing(track.source, track.stats, at: at, backup: track.backup) case final stats?) stats,
    ];
    final outgoing = [for (final stats in published) stats.toJson()];
    final limits = {for (final stats in published) stats.limit};
    final received = [
      for (final track in room.incoming.take(_maxTracks))
        if (parser.parseIncoming(track.source, track.stats, at: at) case final stats?) stats,
    ];
    final incoming = [for (final stats in received) stats.toJson()];

    return LiveQualitySample(
      networkType: send?.networkType ?? receive?.networkType,
      quality: room.quality,
      videoLimit: const ['cpu', 'bandwidth', 'none'].where(limits.contains).firstOrNull,
      struggling: isStruggling(received),
      metrics: {
        if (room.serverHost case final host? when host.isNotEmpty) 'server_host': host,
        'quality': room.quality,
        if (room.preset != null) 'preset': room.preset,
        'recording': room.recording,
        'screen_share': room.screenShare,
        'relay_fallback': room.relayFallback,
        'reconnecting': room.reconnecting,
        if (send != null) 'send': send.toJson(),
        if (receive != null) 'recv': receive.toJson(),
        if (outgoing.isNotEmpty) 'out': outgoing,
        if (incoming.isNotEmpty) 'in': incoming,
      },
    );
  }

  /// All tracks of one direction share the same connection: the first one that names it is enough.
  static ConnectionPath? _pathOf(List<TrackReading> tracks) {
    ConnectionPath? incomplete;
    for (final track in tracks) {
      final path = WebRtcStatsParser.parsePath(track.stats);
      if (path?.path != null) return path;
      incomplete ??= path;
    }
    return incomplete;
  }
}
