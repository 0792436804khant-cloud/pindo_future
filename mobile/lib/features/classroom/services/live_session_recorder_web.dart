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

  bool get isSupported => true;
  bool get isRecording => _recorder != null && _recorder!.state == 'recording';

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
  }) async {
    if (isRecording) return;
    _cleanupStreams();
    _chunks.clear();

    final mediaDevices = web.window.navigator.mediaDevices;
    final web.MediaStream combinedStream = web.MediaStream();

    // 1. Desktop Screen Capture if requested & supported
    if (preferScreenCapture && _canUseDisplayCapture()) {
      try {
        final videoConstraints = <String, Object>{
          'width': {'ideal': 1280},
          'height': {'ideal': 720},
          'frameRate': {'ideal': 30, 'max': 30},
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
        combinedStream.addTrack(clonedVideo);
      } else {
        try {
          final camConstraints = <String, Object>{
            'width': {'ideal': 1280},
            'height': {'ideal': 720},
            'frameRate': {'ideal': 30},
          }.jsify();
          final camStream = await mediaDevices
              .getUserMedia(web.MediaStreamConstraints(video: camConstraints ?? true.toJS))
              .toDart;
          _ownedStreams.add(camStream);
          for (final track in camStream.getVideoTracks().toDart) {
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
      throw UnsupportedError('تعذر العثور على مصدر كاميرا أو صوت نشط للتسجيل.');
    }

    _activeMimeType = _pickBestMimeType();
    final recorder = web.MediaRecorder(
      combinedStream,
      web.MediaRecorderOptions(
        mimeType: _activeMimeType,
        videoBitsPerSecond: 2200000,
        audioBitsPerSecond: 128000,
      ),
    );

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
    recorder.start(1000);
  }

  Future<void> _finalizeStop() async {
    try {
      if (_chunks.isEmpty) {
        _stopCompleter?.complete(null);
      } else {
        final baseMime = _activeMimeType.split(';').first;
        final blob = web.Blob(
          _chunks.toJS,
          web.BlobPropertyBag(type: baseMime),
        );
        final buffer = await blob.arrayBuffer().toDart;
        final Uint8List bytes = buffer.toDart.asUint8List();
        final ext = baseMime.contains('mp4') ? 'mp4' : 'webm';
        final stamp = DateTime.now().millisecondsSinceEpoch;
        _stopCompleter?.complete(
          LiveRecordingResult(
            bytes: bytes,
            mimeType: baseMime,
            filename: '${_pendingSessionId}_$stamp.$ext',
            durationSeconds: elapsedSeconds,
          ),
        );
      }
    } catch (e) {
      _stopCompleter?.completeError(e);
    } finally {
      _cleanupStreams();
      _recorder = null;
      _startedAt = null;
    }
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
    return _stopCompleter!.future;
  }

  void triggerLocalDownload(LiveRecordingResult result) {
    final blob = web.Blob(
      [result.bytes.toJS].toJS,
      web.BlobPropertyBag(type: result.mimeType),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
    anchor.href = url;
    anchor.download = result.filename;
    anchor.style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(url);
  }

  void _cleanupStreams() {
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
