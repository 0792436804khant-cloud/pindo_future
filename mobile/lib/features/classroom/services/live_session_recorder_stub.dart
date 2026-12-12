import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
// The WebRTC build livekit_client itself depends on.
// ignore: depend_on_referenced_packages
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'live_session_recorder_types.dart';
import 'recording_scene.dart';

/// Records the class in the phone app.
///
/// Android uses our own recorder (`ClassRecorder.kt`), which composes camera, shared screen and
/// whiteboard into one video. iOS is not distributed yet and still records a single video track.
class LiveSessionRecorder {
  static const MethodChannel _channel = MethodChannel('pindo_future/class_recorder');
  static const String _filePrefix = 'pindo_rec_';

  rtc.MediaRecorder? _iosRecorder;
  String? _path;
  DateTime? _startedAt;
  bool _busy = false;
  Size _canvasSize = const Size(1280, 720);

  static bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  bool get isSupported => true;
  bool get isRecording => _startedAt != null;
  String get activeQualityLabel => RecordingLimits.label;

  /// Size of the recorded picture, fixed for the whole recording.
  Size get canvas => _canvasSize;

  int get elapsedSeconds => _startedAt == null ? 0 : DateTime.now().difference(_startedAt!).inSeconds;

  Future<void> start({
    required RecordingScene scene,
    required Size canvas,
    bool preferScreenCapture = false,
  }) async {
    if (isRecording || _busy) return;
    _busy = true;
    try {
      await _deleteForgottenRecordings();
      _canvasSize = canvas;
      final path = '${Directory.systemTemp.path}/$_filePrefix${DateTime.now().millisecondsSinceEpoch}.mp4';
      if (_isAndroid) {
        await _channel.invokeMethod<void>('start', {
          'path': path,
          'width': canvas.width.round(),
          'height': canvas.height.round(),
          'fps': RecordingLimits.maxFps,
          'video_bitrate': RecordingLimits.videoBitsPerSecond,
          'audio_bitrate': RecordingLimits.audioBitsPerSecond,
          ..._sceneArguments(scene),
        });
      } else {
        await _startOnIos(path, scene);
      }
      _path = path;
      _startedAt = DateTime.now();
    } finally {
      _busy = false;
    }
  }

  Future<void> _startOnIos(String path, RecordingScene scene) async {
    final track = (scene.mainTrack ?? scene.pipTrack)?.mediaStreamTrack as rtc.MediaStreamTrack?;
    if (track == null) throw UnsupportedError('يرجى تفعيل الكاميرا أولاً لبدء تسجيل البث.');
    final recorder = rtc.MediaRecorder();
    await recorder.start(path, videoTrack: track, audioChannel: rtc.RecorderAudioChannel.INPUT);
    _iosRecorder = recorder;
  }

  static Map<String, Object?> _sceneArguments(RecordingScene scene) => {
        'main_track': RecordingScene.trackId(scene.mainTrack),
        'pip_track': RecordingScene.trackId(scene.pipTrack),
        'mic_track': RecordingScene.trackId(scene.micTrack),
        'mic_enabled': scene.micEnabled,
        'overlay_kind': scene.overlay.name,
        'main': _area(scene.layout.main),
        'overlay': _area(scene.layout.overlay),
        'pip': scene.layout.pip == null ? null : _area(scene.layout.pip!),
        'pen_aspect': scene.layout.penAspect,
      };

  static List<double> _area(Rect r) => [r.left, r.top, r.width, r.height];

  /// Switches what is being recorded (camera, shared screen, whiteboard, microphone).
  void updateScene(RecordingScene scene) {
    if (!isRecording || !_isAndroid) return;
    unawaited(_send('scene', _sceneArguments(scene)));
  }

  /// New picture of the layer drawn by the app; null removes it.
  Future<void> updateOverlay(RecordingOverlayFrame? frame) async {
    if (!isRecording || !_isAndroid) return;
    await _send('overlay', {
      'rgba': frame?.rgba,
      'width': frame?.width ?? 0,
      'height': frame?.height ?? 0,
    });
  }

  Future<void> _send(String method, Map<String, Object?> arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (e) {
      debugPrint('Recording: $method failed: $e');
    }
  }

  Future<LiveRecordingResult?> stop({String sessionId = 'session'}) async {
    final path = _path;
    var seconds = elapsedSeconds;
    final iosRecorder = _iosRecorder;
    final wasRecording = isRecording;
    _iosRecorder = null;
    _startedAt = null;
    _path = null;
    if (!wasRecording || path == null) return null;

    try {
      if (iosRecorder != null) {
        await iosRecorder.stop();
      } else {
        final report = await _channel.invokeMapMethod<String, Object?>('stop');
        if (report?['error'] != null) debugPrint('Recording ended early: ${report!['error']}');
        final ms = report?['duration_ms'] as int?;
        if (ms == null) return null;
        seconds = (ms / 1000).round();
      }
      final file = File(path);
      if (!await file.exists()) return null;
      final sizeBytes = await file.length();
      if (sizeBytes <= 0) {
        await file.delete();
        return null;
      }
      return LiveRecordingResult(
        sizeBytes: sizeBytes,
        localFilePath: path,
        mimeType: 'video/mp4',
        filename: '${sessionId}_${DateTime.now().millisecondsSinceEpoch}.mp4',
        durationSeconds: seconds,
        qualityLabel: RecordingLimits.label,
        videoBitsPerSecond: RecordingLimits.videoBitsPerSecond,
      );
    } catch (e) {
      debugPrint('Recording could not be finished: $e');
      return null;
    }
  }

  /// A class weighs about 450 MB an hour: do not let abandoned copies fill the phone.
  static Future<void> _deleteForgottenRecordings() async {
    try {
      final limit = DateTime.now().subtract(const Duration(days: 3));
      await for (final entry in Directory.systemTemp.list()) {
        if (entry is! File || !entry.uri.pathSegments.last.startsWith(_filePrefix)) continue;
        if ((await entry.lastModified()).isBefore(limit)) await entry.delete();
      }
    } catch (_) {}
  }

  /// Read only a byte range [start, end) from disk using RandomAccessFile so multi-GB files use <= 8MB RAM.
  Future<Uint8List> readSlice(LiveRecordingResult result, int start, int end) async {
    final safeEnd = end.clamp(start, result.sizeBytes);
    final length = safeEnd - start;
    if (length <= 0) return Uint8List(0);

    if (result.localFilePath != null) {
      final raf = await File(result.localFilePath!).open(mode: FileMode.read);
      try {
        await raf.setPosition(start);
        return await raf.read(length);
      } finally {
        await raf.close();
      }
    }

    if (result.bytes != null) {
      return result.bytes!.sublist(start, safeEnd);
    }

    return Uint8List(0);
  }

  Future<void> discardLocalRecording(LiveRecordingResult result) async {
    if (result.localFilePath != null) {
      try {
        final f = File(result.localFilePath!);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    }
  }

  Future<String?> triggerLocalDownload(LiveRecordingResult result) async {
    if (result.localFilePath != null) {
      final src = File(result.localFilePath!);
      if (await src.exists()) {
        if (_isAndroid) {
          try {
            final saved = await _channel.invokeMethod<bool>('saveToDownloads', {
              'path': src.path,
              'name': result.filename,
            });
            if (saved == true) {
              return 'تم حفظ الفيديو في مجلد التنزيلات (Download) على هاتفك: ${result.filename}';
            }
          } catch (_) {}
        }

        // Before Android 10: prefer direct stream copy into Android Download folder to avoid loading multi-GB file into RAM
        try {
          final androidDownloads = Directory('/storage/emulated/0/Download');
          if (await androidDownloads.exists()) {
            final destPath = '${androidDownloads.path}/${result.filename}';
            await src.copy(destPath);
            return 'تم حفظ الفيديو على جهازك: $destPath';
          }
        } catch (_) {}

        if (result.sizeBytes <= 64 * 1024 * 1024) {
          try {
            final savedPath = await FilePicker.platform.saveFile(
              dialogTitle: 'حفظ تسجيل الحصة على الجهاز',
              fileName: result.filename,
              type: FileType.video,
              bytes: await src.readAsBytes(),
            );
            if (savedPath != null && savedPath.isNotEmpty) {
              return 'تم حفظ الفيديو على جهازك في: $savedPath';
            }
          } catch (_) {}
        }

        return 'تم الاحتفاظ بنسخة الفيديو محلياً في: ${result.localFilePath}';
      }
    }

    if (result.bytes != null) {
      try {
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: 'حفظ تسجيل الحصة على الجهاز',
          fileName: result.filename,
          type: FileType.video,
          bytes: result.bytes!,
        );
        if (savedPath != null && savedPath.isNotEmpty) {
          return 'تم حفظ الفيديو على جهازك في: $savedPath';
        }
      } catch (_) {}
    }

    return null;
  }

  void dispose() {
    if (isRecording) {
      final iosRecorder = _iosRecorder;
      if (iosRecorder != null) {
        iosRecorder.stop().ignore();
      } else {
        unawaited(_send('stop', const {}));
      }
    }
    _iosRecorder = null;
    _startedAt = null;
    _path = null;
  }
}
