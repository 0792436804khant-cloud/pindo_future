/// Turns raw WebRTC `getStats` reports into the few figures the live quality report needs.
///
/// Pure Dart on purpose: no LiveKit or WebRTC type is used here, so every platform's report shape
/// can be covered by tests. A figure a platform does not expose stays null; it is never guessed.
library;

/// One raw WebRTC stats entry.
class RawStat {
  final String id;
  final String type;
  final Map<dynamic, dynamic> values;

  const RawStat(this.id, this.type, this.values);

  num? number(String key) {
    final value = values[key];
    if (value is num) return value.isFinite ? value : null;
    if (value is String) return num.tryParse(value);
    return null;
  }

  String? text(String key) {
    final value = values[key];
    return value is String && value.isNotEmpty ? value : null;
  }
}

/// How the media really travels: `udp`, `tcp` or `relay` (through a TURN server).
class ConnectionPath {
  final String? path;

  /// Only for `relay`: how this device reaches the TURN server (`udp`, `tcp` or `tls`).
  final String? relayProtocol;
  final String? candidateType;
  final String? networkType;
  final double? rttMs;
  final double? availableKbps;

  const ConnectionPath({
    this.path,
    this.relayProtocol,
    this.candidateType,
    this.networkType,
    this.rttMs,
    this.availableKbps,
  });

  Map<String, dynamic> toJson() => _withoutNulls({
        'path': path,
        'relay_protocol': relayProtocol,
        'candidate': candidateType,
        'rtt_ms': _round(rttMs),
        'available_kbps': _round(availableKbps),
      });
}

/// Figures of one published track over the last interval, all simulcast layers together.
class OutgoingTrackStats {
  final String source;

  /// True for the second encoding LiveKit adds for viewers who cannot decode the main codec.
  final bool backup;
  final String? codec;
  final String? encoder;
  final double? kbps;
  final double? fps;
  final int? width;
  final int? height;

  /// `cpu`, `bandwidth`, `other` or `none`: what is holding the encoder back.
  final String? limit;
  final double? lossPct;
  final double? rttMs;
  final double? jitterMs;

  const OutgoingTrackStats({
    required this.source,
    this.backup = false,
    this.codec,
    this.encoder,
    this.kbps,
    this.fps,
    this.width,
    this.height,
    this.limit,
    this.lossPct,
    this.rttMs,
    this.jitterMs,
  });

  Map<String, dynamic> toJson() => _withoutNulls({
        'source': source,
        'backup': backup ? true : null,
        'codec': codec,
        'encoder': encoder,
        'kbps': _round(kbps),
        'fps': _round(fps),
        'width': width,
        'height': height,
        'limit': limit,
        'loss_pct': _round(lossPct),
        'rtt_ms': _round(rttMs),
        'jitter_ms': _round(jitterMs),
      });
}

/// Figures of one received track over the last interval.
class IncomingTrackStats {
  final String source;
  final String? codec;
  final String? decoder;
  final double? kbps;
  final double? fps;
  final int? width;
  final int? height;
  final double? lossPct;
  final double? jitterMs;
  final int? freezes;
  final double? freezeMs;

  /// Share of the sound the device had to make up because packets did not arrive in time.
  final double? concealedPct;

  const IncomingTrackStats({
    required this.source,
    this.codec,
    this.decoder,
    this.kbps,
    this.fps,
    this.width,
    this.height,
    this.lossPct,
    this.jitterMs,
    this.freezes,
    this.freezeMs,
    this.concealedPct,
  });

  Map<String, dynamic> toJson() => _withoutNulls({
        'source': source,
        'codec': codec,
        'decoder': decoder,
        'kbps': _round(kbps),
        'fps': _round(fps),
        'width': width,
        'height': height,
        'loss_pct': _round(lossPct),
        'jitter_ms': _round(jitterMs),
        'freezes': freezes,
        'freeze_ms': _round(freezeMs),
        'concealed_pct': _round(concealedPct),
      });
}

/// Remembers the previous counters of every stream, because WebRTC reports totals since the start
/// while the report needs what happened during the last interval.
class WebRtcStatsParser {
  final Map<String, _Counters> _previous = {};

  /// The candidate pair in use, found as the LiveKit SDK does: named by the transport, otherwise
  /// marked as selected; browsers that do neither leave the busiest pair that succeeded.
  static ConnectionPath? parsePath(List<RawStat> stats) {
    final pairs = stats.where((s) => s.type == 'candidate-pair').toList();
    if (pairs.isEmpty) return null;

    final selectedIds = stats
        .where((s) => s.type == 'transport')
        .map((s) => s.text('selectedCandidatePairId'))
        .whereType<String>()
        .toSet();

    var pair = pairs.where((p) => selectedIds.contains(p.id)).firstOrNull ??
        pairs.where((p) => p.values['selected'] == true).firstOrNull;
    if (pair == null) {
      final working = pairs.where((p) => p.text('state') == 'succeeded' && p.values['nominated'] == true).toList()
        ..sort((a, b) => _traffic(b).compareTo(_traffic(a)));
      pair = working.firstOrNull;
    }
    if (pair == null) return null;

    final localId = pair.text('localCandidateId');
    final local = stats.where((s) => s.type == 'local-candidate' && s.id == localId).firstOrNull;
    final candidateType = local?.text('candidateType')?.toLowerCase();
    final isRelay = candidateType == 'relay';
    final protocol = local?.text('protocol')?.toLowerCase();
    final relayProtocol = local?.text('relayProtocol')?.toLowerCase();

    return ConnectionPath(
      path: isRelay
          ? 'relay'
          : const {'udp', 'tcp'}.contains(protocol)
              ? protocol
              : null,
      relayProtocol: isRelay && const {'udp', 'tcp', 'tls'}.contains(relayProtocol) ? relayProtocol : null,
      candidateType: const {'host', 'srflx', 'prflx', 'relay'}.contains(candidateType) ? candidateType : null,
      networkType: _networkType(local?.text('networkType')),
      rttMs: _times(pair.number('currentRoundTripTime'), 1000),
      availableKbps: _times(pair.number('availableOutgoingBitrate'), 1 / 1000),
    );
  }

  /// [at] is the time of the measurement on a clock that never jumps.
  OutgoingTrackStats? parseOutgoing(
    String source,
    List<RawStat> stats, {
    required Duration at,
    bool backup = false,
  }) {
    final layers = stats.where((s) => s.type == 'outbound-rtp').toList();
    if (layers.isEmpty) return null;

    double? kbps;
    num lost = 0;
    num sent = 0;
    num? rtt;
    num? jitter;
    RawStat? top; // The largest layer that is really being sent.
    final limits = <String>{};

    for (final layer in layers) {
      final remoteId = layer.text('remoteId');
      final remote = stats
          .where((s) => s.type == 'remote-inbound-rtp' && (s.id == remoteId || s.text('localId') == layer.id))
          .firstOrNull;
      final delta = _delta(layer.id, at, {
        'bytes': layer.number('bytesSent'),
        'sent': layer.number('packetsSent'),
        'lost': remote?.number('packetsLost'),
      });
      final layerKbps = delta.kbps('bytes');
      if (layerKbps != null) kbps = (kbps ?? 0) + layerKbps;
      if (delta['sent'] != null && delta['lost'] != null) {
        sent += delta['sent']!;
        lost += delta['lost']!;
      }
      rtt = _max(rtt, remote?.number('roundTripTime'));
      jitter = _max(jitter, remote?.number('jitter'));

      final limit = layer.text('qualityLimitationReason')?.toLowerCase();
      if (limit != null) limits.add(limit);

      final active = (layer.number('framesPerSecond') ?? 0) > 0;
      if (active && (top == null || _height(layer) > _height(top))) top = layer;
    }

    return OutgoingTrackStats(
      source: source,
      backup: backup,
      codec: _codec(stats, (top ?? layers.first).text('codecId')),
      encoder: _plain(layers.map((l) => l.text('encoderImplementation')).whereType<String>().firstOrNull),
      kbps: kbps,
      fps: top?.number('framesPerSecond')?.toDouble(),
      width: top?.number('frameWidth')?.round(),
      height: top?.number('frameHeight')?.round(),
      // Each layer has its own reason: any limited layer means the encoder is being held back.
      limit: limits.isEmpty
          ? null
          : const ['cpu', 'bandwidth', 'other'].where(limits.contains).firstOrNull ?? 'none',
      lossPct: _percent(lost, sent),
      rttMs: _times(rtt, 1000),
      jitterMs: _times(jitter, 1000),
    );
  }

  IncomingTrackStats? parseIncoming(String source, List<RawStat> stats, {required Duration at}) {
    final inbound = stats.where((s) => s.type == 'inbound-rtp').firstOrNull;
    if (inbound == null) return null;

    final delta = _delta(inbound.id, at, {
      'bytes': inbound.number('bytesReceived'),
      'received': inbound.number('packetsReceived'),
      'lost': inbound.number('packetsLost'),
      'freezes': inbound.number('freezeCount'),
      'freezeSeconds': inbound.number('totalFreezesDuration'),
      'samples': inbound.number('totalSamplesReceived'),
      'concealed': inbound.number('concealedSamples'),
    });
    final lost = delta['lost'];
    final received = delta['received'];
    final samples = delta['samples'];
    final concealed = delta['concealed'];

    return IncomingTrackStats(
      source: source,
      codec: _codec(stats, inbound.text('codecId')),
      decoder: _plain(inbound.text('decoderImplementation')),
      kbps: delta.kbps('bytes'),
      fps: inbound.number('framesPerSecond')?.toDouble(),
      width: inbound.number('frameWidth')?.round(),
      height: inbound.number('frameHeight')?.round(),
      lossPct: lost == null || received == null ? null : _percent(lost, lost + received),
      jitterMs: _times(inbound.number('jitter'), 1000),
      freezes: delta['freezes']?.round(),
      freezeMs: _times(delta['freezeSeconds'], 1000),
      concealedPct: samples == null || concealed == null ? null : _percent(concealed, samples),
    );
  }

  _Delta _delta(String id, Duration at, Map<String, num?> counters) {
    final before = _previous[id];
    _previous[id] = _Counters(at, counters);
    if (before == null || at <= before.at) return const _Delta(null, {});
    final changes = <String, num>{};
    counters.forEach((key, now) {
      final old = before.values[key];
      // A counter that went backwards was restarted: skip it rather than report nonsense.
      if (now != null && old != null && now >= old) changes[key] = now - old;
    });
    return _Delta(at - before.at, changes);
  }

  static num _traffic(RawStat pair) => (pair.number('bytesSent') ?? 0) + (pair.number('bytesReceived') ?? 0);

  static num _height(RawStat layer) => layer.number('frameHeight') ?? 0;

  static String? _codec(List<RawStat> stats, String? codecId) {
    final mime = stats.where((s) => s.type == 'codec' && s.id == codecId).firstOrNull?.text('mimeType');
    return mime?.split('/').last;
  }

  /// Implementation names are free text: keep only what the server accepts.
  static String? _plain(String? name) {
    if (name == null) return null;
    final clean = name.replaceAll(RegExp(r'[^A-Za-z0-9 ._:()/-]'), ' ').trim();
    if (clean.isEmpty) return null;
    return clean.length <= 60 ? clean : clean.substring(0, 60);
  }

  static String? _networkType(String? raw) => switch (raw?.toLowerCase()) {
        null || 'unknown' => null,
        'wifi' => 'wifi',
        'ethernet' => 'ethernet',
        'vpn' => 'vpn',
        'cellular' || '2g' || '3g' || '4g' || '5g' => 'cellular',
        _ => 'other',
      };

  static double? _percent(num part, num whole) => whole <= 0 ? null : (part / whole * 100).clamp(0, 100).toDouble();
}

class _Counters {
  final Duration at;
  final Map<String, num?> values;
  const _Counters(this.at, this.values);
}

class _Delta {
  final Duration? elapsed;
  final Map<String, num> changes;
  const _Delta(this.elapsed, this.changes);

  num? operator [](String key) => changes[key];

  double? kbps(String key) {
    final bytes = changes[key];
    final ms = elapsed?.inMilliseconds ?? 0;
    return bytes == null || ms <= 0 ? null : bytes * 8 / ms;
  }
}

num? _max(num? a, num? b) => a == null ? b : (b == null || a >= b ? a : b);

double? _times(num? value, num factor) => value == null ? null : (value * factor).toDouble();

double? _round(double? value) => value == null ? null : (value * 10).roundToDouble() / 10;

Map<String, dynamic> _withoutNulls(Map<String, dynamic> map) => map..removeWhere((_, value) => value == null);
