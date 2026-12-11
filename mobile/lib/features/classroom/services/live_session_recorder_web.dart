import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'package:web/web.dart' as web;
import 'live_session_recorder_types.dart';

class LiveSessionRecorder {
  web.MediaRecorder? _recorder;
  final List<web.MediaStream> _ownedStreams = [];
  final List<web.MediaStreamTrack> _clonedTracks = [];
  final List<web.Blob> _chunks = [];
  DateTime? _startedAt;
  Completer<LiveRecordingResult?>? _stopCompleter;
  String _activeMimeType = 'video/mp4';
  String _pendingSessionId = 'session';
  String _activeQualityLabel = 'HD 720p';
  int _activeVideoBps = 2500000;
  web.MediaStream? _combinedStream;
  web.MediaStreamTrack? _currentStreamVideoTrack;
  String? _lastAttachedSourceTrackId;

  bool get isSupported => true;
  bool get isRecording => _recorder != null && _recorder!.state == 'recording';
  String get activeQualityLabel => _activeQualityLabel;

  int get elapsedSeconds =>
      _startedAt == null ? 0 : DateTime.now().difference(_startedAt!).inSeconds;

  String _pickBestMimeType() {
    // Prefer MP4/H264 when supported so recordings play seamlessly on both iPhone Safari and Chrome/Android
    const candidates = [
      'video/mp4;codecs=avc1,mp4a.40.2',
      'video/mp4',
      'video/webm;codecs=h264,opus',
      'video/webm;codecs=vp8,opus',
      'video/webm',
    ];
    for (final candidate in candidates) {
      try {
        if (web.MediaRecorder.isTypeSupported(candidate)) {
          return candidate;
        }
      } catch (_) {}
    }
    return 'video/webm';
  }

  bool _canUseDisplayCapture() {
    try {
      final ua = web.window.navigator.userAgent.toLowerCase();
      final isMobile = ua.contains('iphone') || ua.contains('ipad') || ua.contains('android');
      if (isMobile) return false;
      final mediaDevices = web.window.navigator.mediaDevices;
      return (mediaDevices as JSObject).hasProperty('getDisplayMedia'.toJS).toDart;
    } catch (_) {
      return false;
    }
  }

  /// Downscales a cloned live track (which may be a 1080p or 4K screen share) to 720p for the recording.
  ///
  /// Only the recorder's own copy is resized; the live stream keeps its full quality. Safari can
  /// resize the shared camera/screen source for every copy, so there only the bitrate cap applies.
  Future<void> _capTo720p(web.MediaStreamTrack track) async {
    if (_isWebKitSafari()) return;
    try {
      final constraints = <String, Object>{
        'width': {'max': RecordingLimits.maxWidth},
        'height': {'max': RecordingLimits.maxHeight},
        'frameRate': {'max': RecordingLimits.maxFps},
      }.jsify() as web.MediaTrackConstraints;
      await track.applyConstraints(constraints).toDart;
    } catch (_) {
      // Some sources cannot be rescaled; the bitrate cap still keeps the file small.
    }
  }

  bool _isWebKitSafari() {
    final ua = web.window.navigator.userAgent;
    return ua.contains('Safari') && !ua.contains('Chrome') && !ua.contains('Chromium') && !ua.contains('Edg') && !ua.contains('Android');
  }

  web.MediaStreamTrack? _cloneJsTrack(dynamic livekitTrack) {
    if (livekitTrack == null) return null;
    try {
      final webrtcTrack = livekitTrack.mediaStreamTrack;
      if (webrtcTrack == null) return null;
      final rawJsTrack = (webrtcTrack as dynamic).jsTrack;
      if (rawJsTrack != null) {
        final trackObj = rawJsTrack as web.MediaStreamTrack;
        final cloned = trackObj.clone();
        _clonedTracks.add(cloned);
        return cloned;
      }
    } catch (_) {}
    return null;
  }

  Future<void> start({
    bool preferScreenCapture = true,
    bool includeMicAudio = true,
    dynamic activeVideoTrack,
    dynamic activeAudioTrack,
    int? targetVideoBitsPerSecond,
    int? targetWidth,
    int? targetHeight,
    int? targetFps,
    String qualityLabel = 'HD 720p',
  }) async {
    if (isRecording) return;
    _cleanupStreams();
    _chunks.clear();

    // Recordings are always stored at 720p / ~1 Mbps, whatever the live stream quality.
    final effectiveWidth = RecordingLimits.width(targetWidth);
    final effectiveHeight = RecordingLimits.height(targetHeight);
    final effectiveFps = RecordingLimits.fps(targetFps);
    final effectiveBps = RecordingLimits.bitrate(targetVideoBitsPerSecond);
    _activeQualityLabel = RecordingLimits.label;
    _activeVideoBps = effectiveBps;

    final mediaDevices = web.window.navigator.mediaDevices;
    final web.MediaStream combinedStream = web.MediaStream();
    _combinedStream = combinedStream;

    // 1. Desktop Screen Capture if requested & supported
    if (preferScreenCapture && _canUseDisplayCapture()) {
      try {
        final videoConstraints = <String, Object>{
          'width': {'ideal': effectiveWidth},
          'height': {'ideal': effectiveHeight},
          'frameRate': {'ideal': effectiveFps, 'max': effectiveFps},
        }.jsify();

        final displayOptions = web.DisplayMediaStreamOptions(
          video: videoConstraints ?? true.toJS,
          audio: true.toJS,
        );
        final screenStream = await mediaDevices.getDisplayMedia(displayOptions).toDart;
        _ownedStreams.add(screenStream);
        for (final track in screenStream.getTracks().toDart) {
          combinedStream.addTrack(track);
        }
      } catch (_) {
        // User declined screen picker or unsupported -> fall back cleanly to active camera track
      }
    }

    // 2. Clone active LiveKit video track (safe on iPhone Safari & avoids hardware camera contention)
    if (combinedStream.getVideoTracks().toDart.isEmpty) {
      final clonedVideo = _cloneJsTrack(activeVideoTrack);
      if (clonedVideo != null) {
        await _capTo720p(clonedVideo);
        _currentStreamVideoTrack = clonedVideo;
        _lastAttachedSourceTrackId = _extractJsTrackId(activeVideoTrack);
        combinedStream.addTrack(clonedVideo);
      } else {
        try {
          final camConstraints = <String, Object>{
            'width': {'ideal': effectiveWidth},
            'height': {'ideal': effectiveHeight},
            'frameRate': {'ideal': effectiveFps},
          }.jsify();
          final camStream = await mediaDevices
              .getUserMedia(web.MediaStreamConstraints(video: camConstraints ?? true.toJS))
              .toDart;
          _ownedStreams.add(camStream);
          for (final track in camStream.getVideoTracks().toDart) {
            _currentStreamVideoTrack = track;
            combinedStream.addTrack(track);
          }
        } catch (_) {}
      }
    }

    // 3. Attach microphone audio (cloned from LiveKit mic track first, fallback to getUserMedia)
    if (includeMicAudio && combinedStream.getAudioTracks().toDart.isEmpty) {
      final clonedAudio = _cloneJsTrack(activeAudioTrack);
      if (clonedAudio != null) {
        combinedStream.addTrack(clonedAudio);
      } else {
        try {
          final micStream = await mediaDevices
              .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
              .toDart;
          _ownedStreams.add(micStream);
          for (final track in micStream.getAudioTracks().toDart) {
            combinedStream.addTrack(track);
          }
        } catch (_) {}
      }
    }

    if (combinedStream.getTracks().toDart.isEmpty) {
      _cleanupStreams();
      throw UnsupportedError('تعذر العثور على مصدر كاميرا أو صوت نشط للتسجيل.');
    }

    _activeMimeType = _pickBestMimeType();
    final recorder = _createMediaRecorder(combinedStream, _activeMimeType, effectiveBps);

    recorder.addEventListener(
      'dataavailable',
      ((web.BlobEvent event) {
        if (event.data.size > 0) {
          _chunks.add(event.data);
        }
      }).toJS,
    );

    recorder.addEventListener(
      'stop',
      ((web.Event _) {
        _finalizeStop();
      }).toJS,
    );

    _recorder = recorder;
    _startedAt = DateTime.now();
    // 4s timeslices keep chunk metadata overhead minimal over 4-5 hour classes
    recorder.start(4000);
  }

  String? _extractJsTrackId(dynamic livekitTrack) {
    if (livekitTrack == null) return null;
    try {
      final rawJs = (livekitTrack.mediaStreamTrack as dynamic).jsTrack as web.MediaStreamTrack?;
      return rawJs?.id;
    } catch (_) {
      return null;
    }
  }

  web.MediaRecorder _createMediaRecorder(
    web.MediaStream stream,
    String mimeType,
    int videoBitsPerSecond,
  ) {
    try {
      return web.MediaRecorder(
        stream,
        web.MediaRecorderOptions(
          mimeType: mimeType,
          videoBitsPerSecond: videoBitsPerSecond,
          audioBitsPerSecond: RecordingLimits.audioBitsPerSecond,
        ),
      );
    } catch (_) {
      try {
        return web.MediaRecorder(
          stream,
          web.MediaRecorderOptions(mimeType: mimeType),
        );
      } catch (_) {
        return web.MediaRecorder(stream);
      }
    }
  }

  /// Dynamically switch the live recorded video track (e.g. Camera <-> Screen Share) without stopping REC.
  void updateVideoTrack(dynamic livekitVideoTrack) {
    final stream = _combinedStream;
    if (!isRecording || stream == null || livekitVideoTrack == null) return;
    final nextId = _extractJsTrackId(livekitVideoTrack);
    if (nextId != null && nextId == _lastAttachedSourceTrackId) return;

    final cloned = _cloneJsTrack(livekitVideoTrack);
    if (cloned == null) return;
    unawaited(_capTo720p(cloned));

    try {
      final prev = _currentStreamVideoTrack;
      if (prev != null) {
        stream.removeTrack(prev);
        prev.stop();
      }
      stream.addTrack(cloned);
      _currentStreamVideoTrack = cloned;
      _lastAttachedSourceTrackId = nextId;
    } catch (_) {}
  }

  Future<void> _finalizeStop() async {
    try {
      if (_chunks.isEmpty) {
        _stopCompleter?.complete(null);
      } else {
        final baseMime = _activeMimeType.split(';').first;
        // Wrap native browser chunks into a single Blob WITHOUT copying multi-GB video into Dart RAM
        final blob = web.Blob(
          _chunks.toJS,
          web.BlobPropertyBag(type: baseMime),
        );
        final int totalBytes = blob.size;
        _chunks.clear();
        final ext = baseMime.contains('mp4') ? 'mp4' : 'webm';
        final stamp = DateTime.now().millisecondsSinceEpoch;
        _stopCompleter?.complete(
          LiveRecordingResult(
            sizeBytes: totalBytes,
            webBlob: blob,
            mimeType: baseMime,
            filename: '${_pendingSessionId}_$stamp.$ext',
            durationSeconds: elapsedSeconds,
            qualityLabel: _activeQualityLabel,
            videoBitsPerSecond: _activeVideoBps,
          ),
        );
      }
    } catch (e) {
      _stopCompleter?.completeError(e);
    } finally {
      _chunks.clear();
      _cleanupStreams();
      _recorder = null;
      _startedAt = null;
    }
  }

  /// Read only a small byte range [start, end) from the recorded Blob for chunked upload.
  Future<Uint8List> readSlice(LiveRecordingResult result, int start, int end) async {
    final safeEnd = end.clamp(start, result.sizeBytes);
    final blob = result.webBlob as web.Blob?;
    if (blob != null) {
      final slice = blob.slice(start, safeEnd, result.mimeType);
      final buffer = await slice.arrayBuffer().toDart;
      return buffer.toDart.asUint8List();
    }
    final bytes = result.bytes;
    if (bytes != null) {
      return bytes.sublist(start, safeEnd);
    }
    return Uint8List(0);
  }

  Future<void> discardLocalRecording(LiveRecordingResult result) async {
    _chunks.clear();
  }

  Future<LiveRecordingResult?> stop({String sessionId = 'session'}) async {
    final recorder = _recorder;
    if (recorder == null || recorder.state == 'inactive') {
      _cleanupStreams();
      return null;
    }

    _pendingSessionId = sessionId;
    _stopCompleter = Completer<LiveRecordingResult?>();
    recorder.stop();
    return _stopCompleter!.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        _cleanupStreams();
        _recorder = null;
        _startedAt = null;
        return null;
      },
    );
  }

  Future<String?> triggerLocalDownload(LiveRecordingResult result) async {
    final blob = (result.webBlob as web.Blob?) ??
        (result.bytes != null
            ? web.Blob([result.bytes!.toJS].toJS, web.BlobPropertyBag(type: result.mimeType))
            : null);
    if (blob == null) return null;

    final url = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
    anchor.href = url;
    anchor.download = result.filename;
    anchor.style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    Future<void>.delayed(const Duration(seconds: 30), () {
      try {
        web.URL.revokeObjectURL(url);
      } catch (_) {}
    });
    return 'تم تحميل وحفظ الفيديو (${result.filename}) على جهازك بنجاح.';
  }

  void _cleanupStreams() {
    _currentStreamVideoTrack = null;
    _lastAttachedSourceTrackId = null;
    _combinedStream = null;
    for (final track in _clonedTracks) {
      try {
        track.stop();
      } catch (_) {}
    }
    _clonedTracks.clear();

    for (final stream in _ownedStreams) {
      for (final track in stream.getTracks().toDart) {
        try {
          track.stop();
        } catch (_) {}
      }
    }
    _ownedStreams.clear();
  }

  void dispose() {
    if (_recorder != null && _recorder!.state == 'recording') {
      try {
        _recorder!.stop();
      } catch (_) {}
    }
    _cleanupStreams();
  }
}
