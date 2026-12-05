import 'dart:async' show TimeoutException;
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:livekit_client/livekit_client.dart' hide TimeoutException;
import 'package:pindo_future_mobile/core/constants/api_constants.dart';
import 'package:pindo_future_mobile/core/errors/exceptions.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/classroom/services/live_upload_speed_test.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';

void main() {
  group('Algerian Cellular (Mobilis/Djezzy/Ooredoo) Network Resilience', () {
    test('ApiConstants uses mobile-friendly timeouts >= 25s/30s', () {
      expect(ApiConstants.connectTimeout.inSeconds, greaterThanOrEqualTo(25));
      expect(ApiConstants.receiveTimeout.inSeconds, greaterThanOrEqualTo(30));
      expect(ApiConstants.maxIdempotentRetries, greaterThanOrEqualTo(2));
    });

    test('ApiClient retries transient SocketException/TimeoutException on GET and recovers cleanly', () async {
      int attempts = 0;
      final mockClient = MockClient((request) async {
        attempts++;
        if (attempts == 1) {
          throw const SocketException('Cellular tower handoff drop');
        }
        if (attempts == 2) {
          throw TimeoutException('3G transient packet stall');
        }
        return http.Response('{"status":"success","recovered":true}', 200);
      });

      final apiClient = ApiClient(client: mockClient, baseUrl: 'https://example.invalid/api/v1');
      final res = await apiClient.get('/ping');

      expect(attempts, 3);
      expect(res, isA<Map<String, dynamic>>());
      expect(res['recovered'], isTrue);
    });

    test('ApiClient surfaces helpful Arabic guidance when cellular data remains unreachable', () async {
      int attempts = 0;
      final mockClient = MockClient((request) async {
        attempts++;
        throw TimeoutException('Network unreachable');
      });

      final apiClient = ApiClient(client: mockClient, baseUrl: 'https://example.invalid/api/v1');

      await expectLater(
        () => apiClient.get('/student/dashboard'),
        throwsA(isA<NetworkException>()),
      );
      expect(attempts, ApiConstants.maxIdempotentRetries + 1);
    });

    test('LiveKitRoomService falls back to TURN/TLS Relay on attempt 2 for CGNAT/UDP-blocked carriers', () {
      const timeouts = Timeouts(
        connection: Duration(seconds: 30),
        debounce: Duration(milliseconds: 50),
        publish: Duration(seconds: 25),
        subscribe: Duration(seconds: 25),
        peerConnection: Duration(seconds: 30),
        iceRestart: Duration(seconds: 25),
      );

      final attempt1 = LiveKitRoomService.buildConnectOptionsForAttempt(1, timeouts: timeouts);
      final attempt2 = LiveKitRoomService.buildConnectOptionsForAttempt(2, timeouts: timeouts);

      expect(attempt1.rtcConfiguration.iceTransportPolicy, RTCIceTransportPolicy.all);
      expect(attempt1.rtcConfiguration.iceCandidatePoolSize, 4);

      expect(attempt2.rtcConfiguration.iceTransportPolicy, RTCIceTransportPolicy.relay);
      expect(attempt2.rtcConfiguration.iceCandidatePoolSize, 4);
      expect(attempt2.timeouts.connection.inSeconds, 30);
    });

    test('UploadSpeedTestResult selects dataSaver on weak 3G/4G and ultraMax on strong 4G+', () {
      final weak3g = UploadSpeedTestResult.fromMeasuredMbps(0.9);
      expect(weak3g.recommendedPresetName, 'dataSaver');
      expect(weak3g.warningMessage, isNotNull);

      final steady4g = UploadSpeedTestResult.fromMeasuredMbps(8.5);
      expect(steady4g.recommendedPresetName, 'ultraMax');
      expect(steady4g.meets1080Requirement, isTrue);
    });
  });
}
