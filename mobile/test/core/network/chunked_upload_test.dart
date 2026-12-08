import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/errors/exceptions.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';

/// A tiny stand-in for the Laravel chunked-upload endpoints.
class _FakeServer {
  _FakeServer({this.chunkSize = 4, this.loseChunkOnce, this.failChunkTimes = 0});

  final int chunkSize;

  /// This part is "lost" the first time (as on a dropped connection the server never saw).
  final int? loseChunkOnce;

  /// The first N chunk requests fail with a 503.
  int failChunkTimes;

  Map<String, dynamic>? init;
  final Map<int, List<int>> parts = {};
  int completeCalls = 0;
  bool _lost = false;

  int get totalChunks => ((init!['total_size_bytes'] as int) + chunkSize - 1) ~/ chunkSize;

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (path.endsWith('/uploads/init')) {
      init = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({'upload_id': 'UPL_TEST1234', 'chunk_size_bytes': chunkSize, 'total_chunks': totalChunks}),
        201,
      );
    }
    if (path.endsWith('/chunk')) {
      if (failChunkTimes > 0) {
        failChunkTimes--;
        return http.Response('{"message":"busy"}', 503);
      }
      final body = latin1.decode(request.bodyBytes);
      final index = int.parse(RegExp(r'name="chunk_index"\r\n\r\n(\d+)').firstMatch(body)!.group(1)!);
      final fileStart = body.indexOf('\r\n\r\n', body.indexOf('name="chunk_file"')) + 4;
      final fileEnd = body.indexOf('\r\n--', fileStart);
      if (index == loseChunkOnce && !_lost) {
        _lost = true;
      } else {
        parts[index] = request.bodyBytes.sublist(fileStart, fileEnd);
      }
      return http.Response('{"status":"success"}', 200);
    }
    if (path.endsWith('/complete')) {
      completeCalls++;
      final missing = [for (var i = 0; i < totalChunks; i++) if (!parts.containsKey(i)) i];
      if (missing.isNotEmpty) {
        return http.Response(jsonEncode({'message': 'missing', 'missing_chunks': missing}), 422);
      }
      return http.Response('{"status":"success"}', 201);
    }
    return http.Response('not found', 404);
  }

  List<int> assembled() => [for (var i = 0; i < totalChunks; i++) ...parts[i]!];
}

void main() {
  setUp(() => ApiClient.chunkRetryDelay = Duration.zero);

  final video = Uint8List.fromList(List.generate(10, (i) => 65 + i)); // "ABCDEFGHIJ"

  Future<dynamic> upload(_FakeServer server) {
    final api = ApiClient(client: MockClient(server.handle), baseUrl: 'http://api.test/api/v1');
    return api.uploadChunkedRecording(
      sessionId: 'S1',
      filename: 'live.webm',
      mimeType: 'video/webm',
      totalSizeBytes: video.length,
      readChunk: (start, end) async => Uint8List.sublistView(video, start, end),
      title: 'حصة',
      chunkSizeBytes: 3,
    );
  }

  test('slices by the chunk size the server returned and announces its own', () async {
    final server = _FakeServer(chunkSize: 4);
    await upload(server);
    expect(server.init!['chunk_size_bytes'], 3);
    expect(server.parts.length, 3); // 4 + 4 + 2 bytes
    expect(server.assembled(), video);
    expect(server.completeCalls, 1);
  });

  test('a part the server never received is sent again before giving up', () async {
    final server = _FakeServer(loseChunkOnce: 1);
    await upload(server);
    expect(server.completeCalls, 2);
    expect(server.assembled(), video);
  });

  test('a busy server (5xx) is retried', () async {
    final server = _FakeServer(failChunkTimes: 3);
    await upload(server);
    expect(server.assembled(), video);
  });

  test('a refusal (4xx) is reported, not retried forever', () async {
    final api = ApiClient(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/init')) {
          return http.Response('{"upload_id":"UPL_TEST1234","chunk_size_bytes":4,"total_chunks":3}', 201);
        }
        return http.Response('{"message":"Unauthorized upload session."}', 403);
      }),
      baseUrl: 'http://api.test/api/v1',
    );
    expect(
      () => api.uploadChunkedRecording(
        sessionId: 'S1',
        filename: 'live.webm',
        mimeType: 'video/webm',
        totalSizeBytes: video.length,
        readChunk: (start, end) async => Uint8List.sublistView(video, start, end),
        title: 'حصة',
      ),
      throwsA(isA<ServerException>().having((e) => e.statusCode, 'status', 403)),
    );
  });
}
