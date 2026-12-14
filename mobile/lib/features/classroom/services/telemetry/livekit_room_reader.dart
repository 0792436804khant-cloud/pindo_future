import 'package:livekit_client/livekit_client.dart';
import 'live_quality_sample.dart';
import 'webrtc_stats_parser.dart';

/// Reads raw WebRTC statistics from a LiveKit room through the SDK's public API. The statistics of
/// a sender or receiver include the connection it uses, so the room's internals are not needed.
class LiveKitRoomReader {
  const LiveKitRoomReader._();

  static Future<List<TrackReading>> outgoing(Room room) async {
    final readings = <TrackReading>[];
    for (final pub in room.localParticipant?.trackPublications.values.toList() ?? const <LocalTrackPublication>[]) {
      final track = pub.track;
      if (track == null) continue;
      final source = _sourceName(pub.source);
      final stats = await _read(() async {
        final reports = await track.sender?.getStats();
        return [for (final s in reports ?? const []) RawStat(s.id, s.type, s.values)];
      });
      if (stats.isNotEmpty) readings.add(TrackReading(source, stats));

      if (track is! LocalVideoTrack) continue;
      for (final extra in track.simulcastCodecs.values.toList()) {
        final stats = await _read(() async {
          final reports = await extra.sender?.getStats();
          return [for (final s in reports ?? const []) RawStat(s.id, s.type, s.values)];
        });
        if (stats.isNotEmpty) readings.add(TrackReading(source, stats, backup: true));
      }
    }
    return readings;
  }

  static Future<List<TrackReading>> incoming(Room room) async {
    final readings = <TrackReading>[];
    for (final participant in room.remoteParticipants.values.toList()) {
      for (final pub in participant.trackPublications.values.toList()) {
        final stats = await _read(() async {
          final reports = await pub.track?.receiver?.getStats();
          return [for (final s in reports ?? const []) RawStat(s.id, s.type, s.values)];
        });
        if (stats.isNotEmpty) readings.add(TrackReading(_sourceName(pub.source), stats));
      }
    }
    return readings;
  }

  /// A track can be replaced while it is being read: only that track is missed, not the sample.
  static Future<List<RawStat>> _read(Future<List<RawStat>> Function() stats) async {
    try {
      return await stats();
    } catch (_) {
      return const [];
    }
  }

  static String _sourceName(TrackSource source) => switch (source) {
        TrackSource.camera => 'camera',
        TrackSource.microphone => 'microphone',
        TrackSource.screenShareVideo => 'screen_share',
        TrackSource.screenShareAudio => 'screen_share_audio',
        TrackSource.unknown => 'unknown',
      };
}
