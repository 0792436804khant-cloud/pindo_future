import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/features/classroom/services/live_upload_speed_test.dart';

void main() {
  LiveUploadSpeedTestService serviceWith(Future<http.Response> Function(int call) answer) {
    var calls = 0;
    return LiveUploadSpeedTestService(
      client: MockClient((_) => answer(++calls)),
      baseUrl: 'https://example.test/api/v1',
    );
  }

  http.Response ok() => http.Response('{"status":"success"}', 200);

  test('a fast line is judged on the second upload, after the slow start', () async {
    final result = await serviceWith((call) async {
      // 128 KB in 400 ms looks like 2.6 Mbps; 384 KB in 300 ms shows about 10 Mbps.
      await Future<void>.delayed(Duration(milliseconds: call == 1 ? 400 : 300));
      return ok();
    }).measureUpload();
    expect(result.measuredUploadMbps, greaterThan(UploadSpeedTestResult.highHdMbps));
    expect(result.recommendedPresetName, 'highHd');
  });

  test('an upload too slow to finish means a weak line, not an unknown one', () async {
    final result = await serviceWith((_) async {
      await Future<void>.delayed(const Duration(seconds: 4));
      return ok();
    }).measureUpload();
    expect(result.probeFailed, isFalse);
    expect(result.recommendedPresetName, 'dataSaver');
  });

  test('a server error says nothing about the line', () async {
    final result = await serviceWith((_) async => http.Response('', 503)).measureUpload();
    expect(result.probeFailed, isTrue);
    expect(result.warningMessage, isNull);
    expect(result.recommendedPresetName, 'balanced');
  });
}
