import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'live_session_recorder_types.dart';

class LiveSessionRecorder {
  rtc.MediaRecorder? _nativeRecorder;
  String? _outputFilePath;
  DateTime? _startedAt;
  String _activeQualityLabel = 'HD 720p';
  int _activeVideoBps = 2500000;

  bool get isSupported => true;
  bool get isRecording => _nativeRecorder != null && _startedAt != null;
  String get activeQualityLabel => _activeQualityLabel;

  int get elapsedSeconds =>
      _startedAt == null ? 0 : DateTime.now().difference(_startedAt!).inSeconds;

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

    rtc.MediaStreamTrack? videoTrack;
    try {
      videoTrack = activeVideoTrack?.mediaStreamTrack as rtc.MediaStreamTrack?;
    } catch (_) {}

    if (videoTrack == null) {
      throw UnsupportedError(
        'يرجى تفعيل الكاميرا أولاً لبدء تسجيل البث على الهاتف، أو رفع ملف فيديو مسجل إلى المكتبة.',
      );
    }

    _activeQualityLabel = qualityLabel;
    _activeVideoBps = (targetVideoBitsPerSecond ?? 2500000).clamp(600000, 14000000);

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

  void updateVideoTrack(dynamic activeVideoTrack) {
    // Native rtc.MediaRecorder remains bound to its initial track until stop.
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
        qualityLabel: _activeQualityLabel,
        videoBitsPerSecond: _activeVideoBps,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String?> triggerLocalDownload(LiveRecordingResult result) async {
    try {
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'حفظ تسجيل الحصة على الجهاز',
        fileName: result.filename,
        type: FileType.video,
        bytes: result.bytes,
      );
      if (savedPath != null && savedPath.isNotEmpty) {
        return 'تم حفظ الفيديو على جهازك في: $savedPath';
      }
    } catch (_) {}

    // Fallback: write directly to Android Download folder or system temp directory
    try {
      final androidDownloads = Directory('/storage/emulated/0/Download');
      final targetDir = await androidDownloads.exists() ? androidDownloads : Directory.systemTemp;
      final outFile = File('${targetDir.path}/${result.filename}');
      await outFile.writeAsBytes(result.bytes, flush: true);
      return 'تم حفظ الفيديو على جهازك: ${outFile.path}';
    } catch (_) {
      return null;
    }
  }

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
