import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';
import '../errors/exceptions.dart';

class ApiClient {
  final http.Client client;
  final String baseUrl;

  ApiClient({
    http.Client? client,
    String? baseUrl,
  })  : client = client ?? http.Client(),
        baseUrl = baseUrl ?? ApiConstants.defaultBaseUrl;

  Map<String, String> _headers(String? token) {
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// Executes an idempotent HTTP operation with automatic exponential-backoff
  /// retry to survive transient 3G/4G tower handoffs and CGNAT micro-drops.
  Future<http.Response> _executeWithCellularRetry(
    Future<http.Response> Function() requestFn,
    Uri uri, {
    int maxRetries = ApiConstants.maxIdempotentRetries,
  }) async {
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        return await requestFn().timeout(ApiConstants.receiveTimeout);
      } on TimeoutException {
        if (attempt >= maxRetries) {
          throw const NetworkException(
            message: 'انتهت مهلة الاتصال بالخادم — يرجى التحقق من تغطية البيانات الخلوية (4G/3G) أو الوايفاي والمحاولة مجدداً.',
          );
        }
      } on SocketException catch (e) {
        if (attempt >= maxRetries) {
          throw NetworkException(
            message: 'تعذر الوصول إلى الخادم عبر الشبكة ($uri): $e',
          );
        }
      } on HandshakeException catch (e) {
        if (attempt >= maxRetries) {
          throw NetworkException(
            message: 'تعذر تأمين اتصال TLS مع الخادم ($uri): $e',
          );
        }
      } on http.ClientException catch (e) {
        if (attempt >= maxRetries) {
          throw NetworkException(
            message: 'انقطع الاتصال مؤقتاً أثناء تحميل البيانات من $uri ($e)',
          );
        }
      }

      await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
    }
    throw const NetworkException(
      message: 'تعذر الاتصال بخدمات Pindo Future، يرجى المحاولة مجدداً.',
    );
  }

  Future<dynamic> get(String endpoint, {String? token}) async {
    final uri = Uri.parse('$baseUrl$endpoint');

    try {
      final response = await _executeWithCellularRetry(
        () => client.get(uri, headers: _headers(token)),
        uri,
      );

      return _handleResponse(response, uri);
    } on FormatException catch (e) {
      throw ServerException(
        message: 'Failed to decode API JSON response: ${e.message}',
      );
    } catch (e) {
      if (e is ServerException || e is NetworkException) rethrow;
      throw NetworkException(
        message: 'Network error connecting to $uri ($e)',
      );
    }
  }

  Future<dynamic> post(
    String endpoint, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl$endpoint');

    try {
      final response = await client
          .post(
            uri,
            headers: _headers(token),
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(ApiConstants.receiveTimeout);

      return _handleResponse(response, uri);
    } on SocketException catch (e) {
      throw NetworkException(
        message: 'Could not connect to $uri. Ensure backend is running ($e)',
      );
    } on TimeoutException {
      throw const NetworkException(
        message: 'Connection timed out while reaching Pindo Future API.',
      );
    } on FormatException catch (e) {
      throw ServerException(
        message: 'Failed to decode API JSON response: ${e.message}',
      );
    } catch (e) {
      if (e is ServerException || e is NetworkException) rethrow;
      throw NetworkException(
        message: 'Network error connecting to $uri ($e)',
      );
    }
  }

  Future<dynamic> put(
    String endpoint, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl$endpoint');

    try {
      final response = await client
          .put(
            uri,
            headers: _headers(token),
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(ApiConstants.receiveTimeout);

      return _handleResponse(response, uri);
    } on SocketException catch (e) {
      throw NetworkException(
        message: 'Could not connect to $uri. Ensure backend is running ($e)',
      );
    } on TimeoutException {
      throw const NetworkException(
        message: 'Connection timed out while reaching Pindo Future API.',
      );
    } catch (e) {
      if (e is ServerException || e is NetworkException) rethrow;
      throw NetworkException(
        message: 'Network error connecting to $uri ($e)',
      );
    }
  }

  Future<dynamic> delete(
    String endpoint, {
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl$endpoint');

    try {
      final response = await client
          .delete(uri, headers: _headers(token))
          .timeout(ApiConstants.receiveTimeout);

      return _handleResponse(response, uri);
    } on SocketException catch (e) {
      throw NetworkException(
        message: 'Could not connect to $uri. Ensure backend is running ($e)',
      );
    } on TimeoutException {
      throw const NetworkException(
        message: 'Connection timed out while reaching Pindo Future API.',
      );
    } catch (e) {
      if (e is ServerException || e is NetworkException) rethrow;
      throw NetworkException(
        message: 'Network error connecting to $uri ($e)',
      );
    }
  }

  Future<dynamic> postMultipartBytes(
    String endpoint, {
    required String fileField,
    required List<int> bytes,
    required String filename,
    Map<String, String>? fields,
    String? token,
    Duration timeout = const Duration(minutes: 5),
  }) async {
    final uri = Uri.parse('$baseUrl$endpoint');

    try {
      final request = http.MultipartRequest('POST', uri);
      request.headers['Accept'] = 'application/json';
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      if (fields != null) {
        request.fields.addAll(fields);
      }
      request.files.add(
        http.MultipartFile.fromBytes(fileField, bytes, filename: filename),
      );

      final streamed = await request.send().timeout(timeout);
      final response = await http.Response.fromStream(streamed);
      return _handleResponse(response, uri);
    } on TimeoutException {
      throw const NetworkException(
        message: 'انتهت مهلة رفع ملف الفيديو، يرجى المحاولة مرة أخرى.',
      );
    } catch (e) {
      if (e is ServerException || e is NetworkException) rethrow;
      throw NetworkException(
        message: 'تعذر الاتصال بالخادم أثناء رفع التسجيل ($e)',
      );
    }
  }

  /// Resumable multi-GB chunked upload for 4-5+ hour live recordings (streams <= 4 MB per chunk with x4 retry for cellular stability).
  Future<dynamic> uploadChunkedRecording({
    required String sessionId,
    required String filename,
    required String mimeType,
    required int totalSizeBytes,
    required Future<Uint8List> Function(int start, int end) readChunk,
    required String title,
    String? description,
    int? cohortId,
    int durationSeconds = 0,
    String saveMode = 'live_capture',
    bool isPublished = true,
    String? token,
    int chunkSizeBytes = 4 * 1024 * 1024,
    void Function(double progress, int uploadedBytes, int totalBytes)? onProgress,
  }) async {
    final safeTotal = math.max(1, totalSizeBytes);
    final totalChunks = math.max(1, (safeTotal + chunkSizeBytes - 1) ~/ chunkSizeBytes);

    final initRes = await post(
      '/teacher/recordings/uploads/init',
      body: {
        'session_id': sessionId,
        if (cohortId != null) 'cohort_id': cohortId,
        'title': title,
        if (description != null && description.isNotEmpty) 'description': description,
        'filename': filename,
        'mime_type': mimeType,
        'total_size_bytes': safeTotal,
        'total_chunks': totalChunks,
        'duration_seconds': durationSeconds,
        'save_mode': saveMode,
        'is_published': isPublished,
      },
      token: token,
    );

    final uploadId = initRes['upload_id']?.toString() ?? '';
    final serverChunkSize = (initRes['chunk_size_bytes'] as num?)?.toInt() ?? chunkSizeBytes;
    if (uploadId.isEmpty) {
      throw const ServerException(message: 'تعذر تهيئة جلسة الرفع المتقطع على الخادم.', statusCode: 500);
    }

    final effectiveChunks = math.max(1, (safeTotal + serverChunkSize - 1) ~/ serverChunkSize);
    for (int idx = 0; idx < effectiveChunks; idx++) {
      final start = idx * serverChunkSize;
      final end = math.min(safeTotal, start + serverChunkSize);
      final slice = await readChunk(start, end);

      Object? lastError;
      bool chunkSucceeded = false;
      for (int attempt = 0; attempt < 4; attempt++) {
        try {
          await postMultipartBytes(
            '/teacher/recordings/uploads/$uploadId/chunk',
            fileField: 'chunk_file',
            bytes: slice,
            filename: 'part_$idx.bin',
            fields: {'chunk_index': idx.toString()},
            token: token,
            timeout: const Duration(minutes: 4),
          );
          chunkSucceeded = true;
          break;
        } catch (e) {
          lastError = e;
          if (attempt < 3) {
            await Future<void>.delayed(Duration(milliseconds: 600 * (attempt + 1)));
          }
        }
      }
      if (!chunkSucceeded) {
        if (lastError is Exception) throw lastError;
        throw ServerException(message: 'فشل إرسال الجزء ${idx + 1} من التسجيل: $lastError');
      }

      onProgress?.call((end / safeTotal).clamp(0.0, 1.0), end, safeTotal);
    }

    return await post(
      '/teacher/recordings/uploads/$uploadId/complete',
      body: {},
      token: token,
    );
  }

  /// Stream-based multi-GB upload for picked local files (keeps RAM usage <= chunkSizeBytes).
  Future<dynamic> uploadChunkedFileStream({
    required String sessionId,
    required String filename,
    required String mimeType,
    required int totalSizeBytes,
    required Stream<List<int>> stream,
    required String title,
    String? description,
    int? cohortId,
    int durationSeconds = 0,
    String saveMode = 'uploaded_file',
    bool isPublished = true,
    String? token,
    int chunkSizeBytes = 4 * 1024 * 1024,
    void Function(double progress, int uploadedBytes, int totalBytes)? onProgress,
  }) async {
    final safeTotal = math.max(1, totalSizeBytes);
    final totalChunks = math.max(1, (safeTotal + chunkSizeBytes - 1) ~/ chunkSizeBytes);

    final initRes = await post(
      '/teacher/recordings/uploads/init',
      body: {
        'session_id': sessionId,
        if (cohortId != null) 'cohort_id': cohortId,
        'title': title,
        if (description != null && description.isNotEmpty) 'description': description,
        'filename': filename,
        'mime_type': mimeType,
        'total_size_bytes': safeTotal,
        'total_chunks': totalChunks,
        'duration_seconds': durationSeconds,
        'save_mode': saveMode,
        'is_published': isPublished,
      },
      token: token,
    );

    final uploadId = initRes['upload_id']?.toString() ?? '';
    final serverChunkSize = (initRes['chunk_size_bytes'] as num?)?.toInt() ?? chunkSizeBytes;
    if (uploadId.isEmpty) {
      throw const ServerException(message: 'تعذر تهيئة جلسة الرفع المتقطع على الخادم.', statusCode: 500);
    }

    final buffer = BytesBuilder(copy: false);
    int chunkIndex = 0;
    int uploadedBytes = 0;

    Future<void> flushChunk(Uint8List bytes) async {
      Object? lastError;
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          await postMultipartBytes(
            '/teacher/recordings/uploads/$uploadId/chunk',
            fileField: 'chunk_file',
            bytes: bytes,
            filename: 'part_$chunkIndex.bin',
            fields: {'chunk_index': chunkIndex.toString()},
            token: token,
            timeout: const Duration(minutes: 4),
          );
          chunkIndex++;
          uploadedBytes += bytes.length;
          onProgress?.call((uploadedBytes / safeTotal).clamp(0.0, 1.0), uploadedBytes, safeTotal);
          return;
        } catch (e) {
          lastError = e;
          if (attempt < 2) {
            await Future<void>.delayed(Duration(milliseconds: 600 * (attempt + 1)));
          }
        }
      }
      throw lastError ?? const NetworkException(message: 'تعذر إرسال جزء من الملف.');
    }

    await for (final part in stream) {
      buffer.add(part);
      while (buffer.length >= serverChunkSize) {
        final full = buffer.takeBytes();
        final toSend = full.sublist(0, serverChunkSize);
        if (full.length > serverChunkSize) {
          buffer.add(full.sublist(serverChunkSize));
        }
        await flushChunk(toSend);
      }
    }

    if (buffer.length > 0) {
      await flushChunk(buffer.takeBytes());
    }

    return await post(
      '/teacher/recordings/uploads/$uploadId/complete',
      body: {},
      token: token,
    );
  }

  dynamic _handleResponse(http.Response response, Uri uri) {
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      decoded = null;
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    String message = 'Received HTTP ${response.statusCode}';
    if (decoded is Map<String, dynamic>) {
      if (decoded.containsKey('message')) {
        message = decoded['message'].toString();
      }
      if (decoded.containsKey('errors') && decoded['errors'] is Map) {
        final errors = decoded['errors'] as Map;
        final firstError = errors.values.first;
        if (firstError is List && firstError.isNotEmpty) {
          message = firstError.first.toString();
        }
      }
    }

    throw ServerException(
      message: message,
      statusCode: response.statusCode,
    );
  }
}
