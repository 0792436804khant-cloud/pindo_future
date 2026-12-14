import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/services/telemetry/webrtc_stats_parser.dart';

List<RawStat> connection({
  String protocol = 'udp',
  String type = 'host',
  String? relayProtocol,
  bool viaTransport = true,
  bool? selected,
}) =>
    [
      if (viaTransport) const RawStat('T1', 'transport', {'selectedCandidatePairId': 'CP2'}),
      const RawStat('CP1', 'candidate-pair', {
        'localCandidateId': 'L1',
        'state': 'succeeded',
        'nominated': true,
        'bytesSent': 10,
      }),
      RawStat('CP2', 'candidate-pair', {
        'localCandidateId': 'L2',
        'state': 'succeeded',
        'nominated': true,
        'bytesSent': 5000,
        'currentRoundTripTime': 0.0825,
        'availableOutgoingBitrate': 1200000,
        if (selected != null) 'selected': selected,
      }),
      const RawStat('L1', 'local-candidate', {'protocol': 'udp', 'candidateType': 'host'}),
      RawStat('L2', 'local-candidate', {
        'protocol': protocol,
        'candidateType': type,
        'networkType': '4g',
        'address': '41.1.2.3',
        if (relayProtocol != null) 'relayProtocol': relayProtocol,
      }),
    ];

RawStat layer(String rid, {required num bytes, num fps = 0, num height = 0, String? limit, num packets = 0}) =>
    RawStat('O$rid', 'outbound-rtp', {
      'rid': rid,
      'bytesSent': bytes,
      'packetsSent': packets,
      'framesPerSecond': fps,
      'frameWidth': height * 16 ~/ 9,
      'frameHeight': height,
      'codecId': 'C1',
      'remoteId': 'R$rid',
      if (limit != null) 'qualityLimitationReason': limit,
    });

void main() {
  const codec = RawStat('C1', 'codec', {'mimeType': 'video/H264'});

  group('connection path', () {
    test('reads the pair named by the transport', () {
      final path = WebRtcStatsParser.parsePath(connection())!;
      expect(path.path, 'udp');
      expect(path.networkType, 'cellular');
      expect(path.rttMs, closeTo(82.5, 0.001));
      expect(path.availableKbps, 1200);
    });

    test('tells TCP from UDP', () {
      expect(WebRtcStatsParser.parsePath(connection(protocol: 'tcp'))!.path, 'tcp');
    });

    test('a TURN candidate is relay whatever its protocol, and keeps how TURN is reached', () {
      final path = WebRtcStatsParser.parsePath(connection(type: 'relay', relayProtocol: 'tls'))!;
      expect(path.path, 'relay');
      expect(path.relayProtocol, 'tls');
    });

    test('without a transport report, uses the selected pair, then the busiest working pair', () {
      final bySelected = connection(protocol: 'tcp', viaTransport: false, selected: true);
      expect(WebRtcStatsParser.parsePath(bySelected)!.path, 'tcp');
      final byTraffic = connection(protocol: 'tcp', viaTransport: false);
      expect(WebRtcStatsParser.parsePath(byTraffic)!.path, 'tcp');
    });

    test('is unknown rather than guessed when the report has no pair or candidate', () {
      expect(WebRtcStatsParser.parsePath(const []), isNull);
      final noCandidate = connection().where((s) => s.type != 'local-candidate').toList();
      expect(WebRtcStatsParser.parsePath(noCandidate)!.path, isNull);
    });

    test('never exposes an IP address', () {
      expect(WebRtcStatsParser.parsePath(connection())!.toJson().toString(), isNot(contains('41.1.2.3')));
    });
  });

  group('published track', () {
    test('adds the layers up and describes the largest one being sent', () {
      final parser = WebRtcStatsParser();
      parser.parseOutgoing('camera', [
        codec,
        layer('q', bytes: 0, packets: 0),
        layer('h', bytes: 0, packets: 0),
        const RawStat('Rq', 'remote-inbound-rtp', {'packetsLost': 0}),
        const RawStat('Rh', 'remote-inbound-rtp', {'packetsLost': 0}),
      ], at: Duration.zero);

      final stats = parser.parseOutgoing('camera', [
        codec,
        layer('q', bytes: 62500, packets: 90, fps: 30, height: 180, limit: 'none'),
        layer('h', bytes: 562500, packets: 110, fps: 24, height: 360, limit: 'none'),
        layer('f', bytes: 0, height: 720, limit: 'bandwidth'),
        const RawStat('Rq', 'remote-inbound-rtp', {'packetsLost': 4, 'roundTripTime': 0.05, 'jitter': 0.002}),
        const RawStat('Rh', 'remote-inbound-rtp', {'packetsLost': 6, 'roundTripTime': 0.09, 'jitter': 0.004}),
      ], at: const Duration(seconds: 5))!;

      expect(stats.kbps, 1000); // 625,000 bytes in 5 s
      expect(stats.height, 360, reason: '720p is configured but not being sent');
      expect(stats.fps, 24);
      expect(stats.limit, 'bandwidth');
      expect(stats.lossPct, 5);
      expect(stats.rttMs, closeTo(90, 0.001));
      expect(stats.codec, 'H264');
    });

    test('CPU wins over bandwidth, and an unreported reason stays null', () {
      final parser = WebRtcStatsParser();
      final both = [layer('q', bytes: 1, limit: 'bandwidth'), layer('h', bytes: 1, limit: 'cpu')];
      expect(parser.parseOutgoing('camera', both, at: Duration.zero)!.limit, 'cpu');
      expect(parser.parseOutgoing('camera', [layer('q', bytes: 1)], at: Duration.zero)!.limit, isNull);
    });

    test('the first reading and restarted counters give no rate', () {
      final parser = WebRtcStatsParser();
      expect(parser.parseOutgoing('camera', [layer('q', bytes: 9000)], at: Duration.zero)!.kbps, isNull);
      expect(parser.parseOutgoing('camera', [layer('q', bytes: 10)], at: const Duration(seconds: 5))!.kbps, isNull);
    });
  });

  group('received track', () {
    RawStat inbound(Map<String, dynamic> values) => RawStat('I1', 'inbound-rtp', values);

    test('reports freezes, loss and concealed sound of the last interval only', () {
      final parser = WebRtcStatsParser();
      parser.parseIncoming('camera', [
        inbound({
          'bytesReceived': 1000,
          'packetsReceived': 100,
          'packetsLost': 50,
          'freezeCount': 7,
          'totalFreezesDuration': 12.0,
          'totalSamplesReceived': 1000,
          'concealedSamples': 500,
        }),
      ], at: Duration.zero);
      final stats = parser.parseIncoming('camera', [
        inbound({
          'bytesReceived': 626000,
          'packetsReceived': 190,
          'packetsLost': 60,
          'freezeCount': 9,
          'totalFreezesDuration': 13.5,
          'totalSamplesReceived': 2000,
          'concealedSamples': 700,
          'framesPerSecond': 22,
          'frameHeight': 360,
          'frameWidth': 640,
          'jitter': 0.03,
        }),
      ], at: const Duration(seconds: 5))!;

      expect(stats.kbps, 1000);
      expect(stats.lossPct, 10);
      expect(stats.freezes, 2);
      expect(stats.freezeMs, 1500);
      expect(stats.concealedPct, 20);
      expect(stats.jitterMs, 30);
      expect(stats.height, 360);
    });

    test('leaves out what the platform does not measure', () {
      final parser = WebRtcStatsParser();
      final json = parser.parseIncoming('camera', [inbound({'framesPerSecond': 20})], at: Duration.zero)!.toJson();
      expect(json, {'source': 'camera', 'fps': 20.0});
    });

    test('no inbound stream, no figures', () {
      expect(WebRtcStatsParser().parseIncoming('camera', const [codec], at: Duration.zero), isNull);
    });
  });
}
