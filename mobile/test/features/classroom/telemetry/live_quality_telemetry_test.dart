import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/classroom/data/models/room_connection_details_model.dart';
import 'package:pindo_future_mobile/features/classroom/services/telemetry/live_quality_sample.dart';
import 'package:pindo_future_mobile/features/classroom/services/telemetry/live_quality_telemetry.dart';
import 'package:pindo_future_mobile/features/classroom/services/telemetry/live_telemetry_uploader.dart';
import 'package:pindo_future_mobile/features/classroom/services/telemetry/webrtc_stats_parser.dart';

/// Answers the telemetry endpoint and remembers what it received.
class FakeServer {
  final List<Map<String, dynamic>> batches = [];
  Future<http.Response> Function()? failure;
  bool enabled = true;

  late final ApiClient api = ApiClient(
    baseUrl: 'http://api.test/api/v1',
    client: MockClient((request) async {
      if (failure != null) return failure!();
      expect(request.url.path, '/api/v1/live/telemetry');
      expect(request.headers['Authorization'], 'Bearer token');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      batches.add(body);
      return http.Response(jsonEncode({'status': 'success', 'enabled': enabled}), 202);
    }),
  );

  List<dynamic> get samples => [for (final b in batches) ...b['samples'] as List];
}

void main() {
  late FakeServer server;
  late Duration clock;

  setUp(() {
    server = FakeServer();
    clock = Duration.zero;
  });

  LiveTelemetryUploader uploader({String? token = 'token'}) => LiveTelemetryUploader(
        apiClient: server.api,
        authToken: () async => token,
        sessionId: 'SES_1',
        platform: 'web',
        now: () => clock,
      );

  LiveQualitySample sample(int n) => LiveQualitySample(networkType: 'wifi', metrics: {'n': n});

  group('uploader', () {
    test('sends how old each sample is, not the date of the device', () async {
      final up = uploader()..add(sample(1));
      clock = const Duration(seconds: 5);
      up.add(sample(2));
      clock = const Duration(seconds: 12);
      await up.flush();

      expect(server.batches.single['session_id'], 'SES_1');
      expect(server.samples.map((s) => s['age_ms']), [12000, 7000]);
      expect(server.samples.first['network_type'], 'wifi');
      expect(up.buffered, 0);
    });

    test('keeps samples while offline and catches up in batches the server accepts', () async {
      final up = uploader();
      server.failure = () async => throw const SocketException('offline');
      for (var i = 0; i < 30; i++) {
        up.add(sample(i));
      }
      await up.flush();
      expect(up.buffered, 30);

      server.failure = null;
      await up.flush();
      expect(server.batches.map((b) => (b['samples'] as List).length), [24, 6]);
      expect(server.samples.map((s) => s['metrics']['n']), List.generate(30, (i) => i));
    });

    test('never holds more than ten minutes of samples', () async {
      final up = uploader();
      for (var i = 0; i < 200; i++) {
        up.add(sample(i));
      }
      expect(up.buffered, LiveTelemetryUploader.maxBuffered);
      await up.flush();
      expect(server.samples.first['metrics']['n'], 80, reason: 'the oldest samples go first');
    });

    test('drops a refused batch but keeps one that was throttled', () async {
      final up = uploader()..add(sample(1));
      server.failure = () async => http.Response('{"message":"slow down"}', 429);
      await up.flush();
      expect(up.buffered, 1);
      server.failure = () async => http.Response('{"message":"invalid"}', 422);
      await up.flush();
      expect(up.buffered, 0);
    });

    test('stops when the server switches measuring off', () async {
      server.enabled = false;
      final up = uploader()..add(sample(1));
      await up.flush();
      expect(up.buffered, 0);
      up.add(sample(2));
      expect(up.buffered, 0, reason: 'nothing is collected for a server that does not want it');
    });

    test('sends nothing for a guest', () async {
      final up = uploader(token: null)..add(sample(1));
      await up.flush();
      expect(server.batches, isEmpty);
      expect(up.buffered, 0);
    });

    test('the last samples are sent when the class ends', () async {
      final up = uploader()..add(sample(1));
      await up.close();
      expect(server.samples, hasLength(1));
    });
  });

  group('measuring', () {
    const reading = RoomReading(
      serverHost: 'sfu.test',
      quality: 'good',
      preset: 'highHd',
      recording: true,
      outgoing: [
        TrackReading('camera', [
          RawStat('T', 'transport', {'selectedCandidatePairId': 'CP'}),
          RawStat('CP', 'candidate-pair', {'localCandidateId': 'L', 'currentRoundTripTime': 0.1}),
          RawStat('L', 'local-candidate', {'protocol': 'tcp', 'candidateType': 'prflx', 'networkType': 'wifi'}),
          RawStat('O', 'outbound-rtp', {'framesPerSecond': 25, 'frameHeight': 720, 'frameWidth': 1280}),
        ]),
      ],
    );

    test('a sample carries the path, the tracks and the state of the class', () async {
      final up = uploader();
      final telemetry = LiveQualityTelemetry(now: () => clock, readRoom: () async => reading, uploader: up);
      await telemetry.measure();
      await up.flush();

      final metrics = server.samples.single['metrics'] as Map<String, dynamic>;
      expect(metrics['server_host'], 'sfu.test');
      expect(metrics['recording'], true);
      expect(metrics['send'], {'path': 'tcp', 'candidate': 'prflx', 'rtt_ms': 100.0});
      expect(metrics['out'].single, {'source': 'camera', 'fps': 25.0, 'width': 1280, 'height': 720});
      expect(metrics.containsKey('recv'), isFalse);
    });

    test('each sample is handed to the class even when nothing is reported', () async {
      final samples = <LiveQualitySample>[];
      final telemetry = LiveQualityTelemetry(
        now: () => clock,
        readRoom: () async => const RoomReading(
          serverHost: 'sfu.test',
          quality: 'poor',
          preset: 'highHd',
          recording: false,
          outgoing: [
            TrackReading('camera', [
              RawStat('O1', 'outbound-rtp', {'rid': 'q', 'qualityLimitationReason': 'none', 'frameHeight': 180}),
            ]),
            TrackReading('screen_share', [
              RawStat('O2', 'outbound-rtp', {'rid': 'f', 'qualityLimitationReason': 'cpu', 'frameHeight': 1080}),
            ]),
          ],
        ),
        onSample: samples.add,
      );
      await telemetry.measure();
      expect(samples.single.quality, 'poor');
      expect(samples.single.videoLimit, 'cpu', reason: 'the worst limit of all tracks');
    });

    test('a failing read never reaches the class', () async {
      final up = uploader();
      final telemetry = LiveQualityTelemetry(now: () => clock, readRoom: () async => throw StateError('gone'), uploader: up);
      await telemetry.measure();
      expect(up.buffered, 0);
    });

    test('stop ends the timer and can be called twice', () async {
      final telemetry = LiveQualityTelemetry(now: () => clock, readRoom: () async => reading, uploader: uploader())
        ..start(const Duration(seconds: 30));
      expect(telemetry.isRunning, isTrue);
      telemetry
        ..stop()
        ..stop();
      expect(telemetry.isRunning, isFalse);
    });
  });

  group('server switch', () {
    test('is off when an older server does not mention it', () {
      expect(RoomConnectionDetailsModel.fromJson(const {}).telemetry.enabled, isFalse);
    });

    test('follows the room token answer', () {
      final telemetry = RoomConnectionDetailsModel.fromJson(const {
        'telemetry': {'enabled': true, 'interval_seconds': 10, 'flush_seconds': 0},
      }).telemetry;
      expect(telemetry.enabled, isTrue);
      expect(telemetry.interval, const Duration(seconds: 10));
      expect(telemetry.flushPeriod, const Duration(seconds: 30), reason: 'an invalid period falls back');
    });
  });
}
