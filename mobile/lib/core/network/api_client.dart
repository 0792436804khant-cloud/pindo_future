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

  /// Called when the server says the signed-in account was frozen by the administration.
  static void Function(String message)? onAccountSuspended;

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

  Future<dynamic> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl$endpoint');

    try {
      final response = await client
          .patch(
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

      final streamed = await client.send(request).timeout(timeout);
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

  /// Sends several files in one multipart request (for example `photos[]`), with text fields.
  Future<dynamic> postMultipartFiles(
    String endpoint, {
    required List<({String field, List<int> bytes, String filename})> files,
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
      if (fields != null) request.fields.addAll(fields);
      for (final f in files) {
        request.files.add(http.MultipartFile.fromBytes(f.field, f.bytes, filename: f.filename));
      }
      final streamed = await client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(streamed);
      return _handleResponse(response, uri);
    } on TimeoutException {
      throw const NetworkException(message: 'انتهت مهلة رفع الصور، يرجى المحاولة مرة أخرى.');
    } catch (e) {
      if (e is ServerException || e is NetworkException) rethrow;
      throw NetworkException(message: 'تعذر الاتصال بالخادم أثناء رفع الصور ($e)');
    }
  }

  /// Opens a chunked upload. The app names its chunk size and the server answers with the size
  /// and count it will expect, so both sides always agree on how many parts "complete" waits for.
  Future<({String uploadId, int chunkSize, int totalChunks})> _initChunkedUpload({
    required String sessionId,
    required String filename,
    required String mimeType,
    required int totalSizeBytes,
    required int chunkSizeBytes,
    required String title,
    String? description,
    int? cohortId,
    required int durationSeconds,
    required String saveMode,
    required bool isPublished,
    String? token,
  }) async {
    final plannedChunks = math.max(1, (totalSizeBytes + chunkSizeBytes - 1) ~/ chunkSizeBytes);
    final initRes = await post(
      '/teacher/recordings/uploads/init',
      body: {
        'session_id': sessionId,
        if (cohortId != null) 'cohort_id': cohortId,
        'title': title,
        if (description != null && description.isNotEmpty) 'description': description,
        'filename': filename,
        'mime_type': mimeType,
        'total_size_bytes': totalSizeBytes,
        'total_chunks': plannedChunks,
        'chunk_size_bytes': chunkSizeBytes,
        'duration_seconds': durationSeconds,
        'save_mode': saveMode,
        'is_published': isPublished,
      },
      token: token,
    );

    final uploadId = initRes is Map ? initRes['upload_id']?.toString() ?? '' : '';
    if (uploadId.isEmpty) {
      throw const ServerException(message: 'تعذر تهيئة جلسة الرفع المتقطع على الخادم.', statusCode: 500);
    }
    final chunkSize = math.max(1, (initRes['chunk_size_bytes'] as num?)?.toInt() ?? chunkSizeBytes);
    final totalChunks = (initRes['total_chunks'] as num?)?.toInt() ??
        math.max(1, (totalSizeBytes + chunkSize - 1) ~/ chunkSize);
    return (uploadId: uploadId, chunkSize: chunkSize, totalChunks: totalChunks);
  }

  /// Sends one part, retrying network drops (mobile data hand-offs) with a growing pause.
  /// A refusal from the server (4xx other than 408/429) is not retried.
  Future<void> _sendChunk(String uploadId, int index, Uint8List bytes, String? token) async {
    const attempts = 6;
    for (int attempt = 0; attempt < attempts; attempt++) {
      try {
        await postMultipartBytes(
          '/teacher/recordings/uploads/$uploadId/chunk',
          fileField: 'chunk_file',
          bytes: bytes,
          filename: 'part_$index.bin',
          fields: {'chunk_index': index.toString()},
          token: token,
          timeout: const Duration(minutes: 4),
        );
        return;
      } on ServerException catch (e) {
        final code = e.statusCode ?? 500;
        final retryable = code >= 500 || code == 408 || code == 429;
        if (!retryable || attempt == attempts - 1) rethrow;
      } on NetworkException {
        if (attempt == attempts - 1) rethrow;
      }
      await Future<void>.delayed(chunkRetryDelay * math.pow(2, attempt).toInt());
    }
  }

  /// Pause before the first chunk retry (doubles on each further attempt). Zero in tests.
  static Duration chunkRetryDelay = const Duration(seconds: 1);

  /// Parts the server says it still lacks after "complete", or null for any other failure.
  static List<int>? _missingChunks(ServerException e) {
    final data = e.data;
    if (e.statusCode != 422 || data is! Map || data['missing_chunks'] is! List) return null;
    return (data['missing_chunks'] as List).map((v) => (v as num).toInt()).toList();
  }

  /// Resumable multi-GB chunked upload for 4-5+ hour live recordings. Parts the server reports
  /// missing at the end are sent again before giving up.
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
    final upload = await _initChunkedUpload(
      sessionId: sessionId,
      filename: filename,
      mimeType: mimeType,
      totalSizeBytes: safeTotal,
      chunkSizeBytes: chunkSizeBytes,
      title: title,
      description: description,
      cohortId: cohortId,
      durationSeconds: durationSeconds,
      saveMode: saveMode,
      isPublished: isPublished,
      token: token,
    );

    Future<void> send(int idx) async {
      final start = idx * upload.chunkSize;
      final end = math.min(safeTotal, start + upload.chunkSize);
      await _sendChunk(upload.uploadId, idx, await readChunk(start, end), token);
    }

    for (int idx = 0; idx < upload.totalChunks; idx++) {
      await send(idx);
      final sent = math.min(safeTotal, (idx + 1) * upload.chunkSize);
      onProgress?.call((sent / safeTotal).clamp(0.0, 1.0), sent, safeTotal);
    }

    for (int round = 0;; round++) {
      try {
        return await post('/teacher/recordings/uploads/${upload.uploadId}/complete', body: {}, token: token);
      } on ServerException catch (e) {
        final missing = _missingChunks(e);
        if (missing == null || missing.isEmpty || round >= 2) rethrow;
        for (final idx in missing) {
          if (idx >= 0 && idx < upload.totalChunks) await send(idx);
        }
      }
    }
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
    final upload = await _initChunkedUpload(
      sessionId: sessionId,
      filename: filename,
      mimeType: mimeType,
      totalSizeBytes: safeTotal,
      chunkSizeBytes: chunkSizeBytes,
      title: title,
      description: description,
      cohortId: cohortId,
      durationSeconds: durationSeconds,
      saveMode: saveMode,
      isPublished: isPublished,
      token: token,
    );

    final buffer = BytesBuilder(copy: false);
    int chunkIndex = 0;
    int uploadedBytes = 0;

    Future<void> flushChunk(Uint8List bytes) async {
      await _sendChunk(upload.uploadId, chunkIndex, bytes, token);
      chunkIndex++;
      uploadedBytes += bytes.length;
      onProgress?.call((uploadedBytes / safeTotal).clamp(0.0, 1.0), uploadedBytes, safeTotal);
    }

    await for (final part in stream) {
      buffer.add(part);
      while (buffer.length >= upload.chunkSize) {
        final full = buffer.takeBytes();
        final toSend = Uint8List.sublistView(full, 0, upload.chunkSize);
        if (full.length > upload.chunkSize) {
          buffer.add(Uint8List.sublistView(full, upload.chunkSize));
        }
        await flushChunk(toSend);
      }
    }

    if (buffer.length > 0) {
      await flushChunk(buffer.takeBytes());
    }

    return await post(
      '/teacher/recordings/uploads/${upload.uploadId}/complete',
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

    if (response.statusCode == 403 && decoded is Map && decoded['account_suspended'] == true) {
      final hook = onAccountSuspended;
      final isLogin = uri.path.endsWith(ApiConstants.loginEndpoint);
      if (hook != null && !isLogin) {
        scheduleMicrotask(() => hook(message));
      }
    }

    throw ServerException(
      message: message,
      statusCode: response.statusCode,
      data: decoded,
    );
  }
}
