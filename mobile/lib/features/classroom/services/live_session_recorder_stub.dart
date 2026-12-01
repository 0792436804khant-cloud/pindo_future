import 'dart:io';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'live_session_recorder_types.dart';

class LiveSessionRecorder {
  rtc.MediaRecorder? _nativeRecorder;
  String? _outputFilePath;
  DateTime? _startedAt;

  bool get isSupported => true;
  bool get isRecording => _nativeRecorder != null && _startedAt != null;

  int get elapsedSeconds =>
      _startedAt == null ? 0 : DateTime.now().difference(_startedAt!).inSeconds;

  Future<void> start({
    bool preferScreenCapture = true,
    bool includeMicAudio = true,
    dynamic activeVideoTrack,
    dynamic activeAudioTrack,
  }) async {
    if (isRecording) return;

    rtc.MediaStreamTrack? videoTrack;
    try {
      videoTrack = activeVideoTrack?.mediaStreamTrack as rtc.MediaStreamTrack?;
    } catch (_) {}

    if (videoTrack == null) {
      throw UnsupportedError(
        'يرجى تفعيل الكاميرا أولاً لبدء تسجيل البث على الهاتف، أو رفع ملف فيديو مسجل إلى المكتبة.',
      );
    }

    final tempDir = Directory.systemTemp;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    _outputFilePath = '${tempDir.path}/pindo_rec_$stamp.mp4';

    final recorder = rtc.MediaRecorder();
    await recorder.start(
      _outputFilePath!,
      videoTrack: videoTrack,
      audioChannel: includeMicAudio ? rtc.RecorderAudioChannel.INPUT : null,
    );
    _nativeRecorder = recorder;
    _startedAt = DateTime.now();
  }

  Future<LiveRecordingResult?> stop({String sessionId = 'session'}) async {
    final recorder = _nativeRecorder;
    final path = _outputFilePath;
    final duration = elapsedSeconds;
    _nativeRecorder = null;
    _startedAt = null;
    _outputFilePath = null;

    if (recorder == null || path == null) return null;

    try {
      await recorder.stop();
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      try {
        await file.delete();
      } catch (_) {}
      if (bytes.isEmpty) return null;

      final stamp = DateTime.now().millisecondsSinceEpoch;
      return LiveRecordingResult(
        bytes: bytes,
        mimeType: 'video/mp4',
        filename: '${sessionId}_$stamp.mp4',
        durationSeconds: duration,
      );
    } catch (_) {
      return null;
    }
  }

  void triggerLocalDownload(LiveRecordingResult result) {}

  void dispose() {
    if (isRecording) {
      try {
        _nativeRecorder?.stop();
      } catch (_) {}
    }
    _nativeRecorder = null;
    _startedAt = null;
  }
}
