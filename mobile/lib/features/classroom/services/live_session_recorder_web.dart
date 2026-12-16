import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'live_session_recorder_types.dart';
import 'recording_scene.dart';

/// Records the class in the browser.
///
/// The browser's MediaRecorder stops for good when a track is added to or removed from what it
/// records, so it never sees the camera or the shared screen directly. It records one canvas and one
/// mixed sound, which stay the same for the whole class; changing the stage only changes what is
/// drawn on that canvas.
class LiveSessionRecorder {
  web.MediaRecorder? _recorder;
  final List<web.Blob> _chunks = [];
  DateTime? _startedAt;
  DateTime? _endedAt;
  bool _starting = false;
  Completer<void>? _stopped;
  String _mimeType = 'video/mp4';

  Size _canvasSize = const Size(1280, 720);
  RecordingScene? _scene;

  web.HTMLCanvasElement? _canvas;
  web.CanvasRenderingContext2D? _context;
  web.HTMLCanvasElement? _overlayCanvas;
  bool _overlayReady = false;
  web.HTMLElement? _videoHost;
  final _VideoLayer _main = _VideoLayer();
  final _VideoLayer _pip = _VideoLayer();
  _FrameClock? _clock;

  web.AudioContext? _audioContext;
  web.MediaStreamAudioDestinationNode? _audioOut;
  final _AudioInput _mic = _AudioInput();
  final _AudioInput _screenAudio = _AudioInput();
  // Speaking mode: one input per student microphone, keyed by device track id.
  final Map<String, _AudioInput> _students = {};
  JSFunction? _resumeAudio;

  /// Set when the teacher chose to film a whole window/screen instead of the class stage.
  web.MediaStream? _displayStream;

  bool get isSupported => true;
  bool get isRecording => _startedAt != null && _stopped == null;
  String get activeQualityLabel => RecordingLimits.label;

  /// Size of the recorded picture, fixed for the whole recording.
  Size get canvas => _canvasSize;

  int get elapsedSeconds =>
      _startedAt == null ? 0 : (_endedAt ?? DateTime.now()).difference(_startedAt!).inSeconds;

  Future<void> start({
    required RecordingScene scene,
    required Size canvas,
    bool preferScreenCapture = false,
  }) async {
    if (_startedAt != null || _starting) return;
    _starting = true;
    _release();
    _chunks.clear();
    _endedAt = null;
    _canvasSize = canvas;

    if (preferScreenCapture) await _openDisplayCapture();

    try {
      _setUpPicture();
      _setUpSound();
      _applyScene(scene);

      final picture = _canvas!.captureStream(RecordingLimits.maxFps);
      final stream = web.MediaStream();
      for (final track in picture.getVideoTracks().toDart) {
        stream.addTrack(track);
      }
      for (final track in _audioOut?.stream.getAudioTracks().toDart ?? const <web.MediaStreamTrack>[]) {
        stream.addTrack(track);
      }

      _mimeType = _pickBestMimeType();
      final recorder = _createMediaRecorder(stream, _mimeType);
      recorder.addEventListener(
        'dataavailable',
        ((web.BlobEvent event) {
          if (event.data.size > 0) _chunks.add(event.data);
        }).toJS,
      );
      recorder.addEventListener(
        'stop',
        ((web.Event _) {
          // Normally answers stop(). If the browser stopped by itself, what was recorded is kept
          // and handed over when the class ends.
          _endedAt ??= DateTime.now();
          final stopped = _stopped;
          if (stopped != null && !stopped.isCompleted) stopped.complete();
        }).toJS,
      );
      _recorder = recorder;
      _drawFrame();
      _clock = _FrameClock(RecordingLimits.maxFps, _drawFrame)..start();
      // Saved in pieces of 4 seconds: light on memory over a class of several hours.
      recorder.start(4000);
      _startedAt = DateTime.now();
    } catch (e) {
      _release();
      rethrow;
    } finally {
      _starting = false;
    }
  }

  /// Switches what is being recorded (camera, shared screen, whiteboard, microphone).
  void updateScene(RecordingScene scene) {
    if (!isRecording) return;
    _applyScene(scene);
  }

  /// New picture of the layer drawn by the app; null removes it.
  Future<void> updateOverlay(RecordingOverlayFrame? frame) async {
    final overlay = _overlayCanvas;
    if (!isRecording || overlay == null) return;
    if (frame == null) {
      _overlayReady = false;
      return;
    }
    if (overlay.width != frame.width || overlay.height != frame.height) {
      overlay.width = frame.width;
      overlay.height = frame.height;
    }
    final pixels = frame.rgba.buffer.asUint8ClampedList(frame.rgba.offsetInBytes, frame.rgba.lengthInBytes);
    final context = overlay.getContext('2d') as web.CanvasRenderingContext2D?;
    if (context == null) return;
    context.putImageData(web.ImageData(pixels.toJS, frame.width, frame.height.toJS), 0, 0);
    _overlayReady = true;
  }

  // ------------------------------------------------------------------ picture

  void _setUpPicture() {
    final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
      ..width = _canvasSize.width.round()
      ..height = _canvasSize.height.round();
    _canvas = canvas;
    _context = canvas.getContext('2d', {'alpha': false}.jsify()) as web.CanvasRenderingContext2D?;
    if (_context == null) throw UnsupportedError('هذا المتصفح لا يدعم تسجيل الحصة.');
    _overlayCanvas = web.document.createElement('canvas') as web.HTMLCanvasElement;
    _overlayReady = false;

    // Videos must be part of the page, or Safari stops refreshing them. They stay out of sight.
    final host = web.document.createElement('div') as web.HTMLElement;
    host.setAttribute('aria-hidden', 'true');
    host.style
      ..position = 'fixed'
      ..left = '0'
      ..top = '0'
      ..width = '2px'
      ..height = '2px'
      ..overflow = 'hidden'
      ..opacity = '0.01'
      ..pointerEvents = 'none'
      ..zIndex = '-1';
    web.document.body?.append(host);
    _videoHost = host;
    _main.attach(host);
    _pip.attach(host);
  }

  void _applyScene(RecordingScene scene) {
    final previous = _scene;
    if (previous == null || previous.overlay != scene.overlay) _overlayReady = false;
    _scene = scene;

    final display = _displayStream?.getVideoTracks().toDart.firstOrNull;
    _main.show(display ?? _jsTrack(scene.mainTrack));
    _pip.show(display != null ? null : _jsTrack(scene.pipTrack));

    final context = _audioContext;
    final out = _audioOut;
    if (context != null && out != null) {
      _mic.connect(context, out, _jsTrack(scene.micTrack), scene.micEnabled ? 1 : 0);
      final displayAudio = _displayStream?.getAudioTracks().toDart.firstOrNull;
      _screenAudio.connect(context, out, displayAudio ?? _jsTrack(scene.screenAudioTrack), 1);
      _connectStudents(context, out, scene.studentAudioTracks);
    }
  }

  void _connectStudents(web.AudioContext context, web.AudioNode out, List<dynamic> tracks) {
    final wanted = <String, web.MediaStreamTrack>{};
    for (final track in tracks) {
      final js = _jsTrack(track);
      if (js != null) wanted[js.id] = js;
    }
    _students.removeWhere((id, input) {
      if (wanted.containsKey(id)) return false;
      input.release();
      return true;
    });
    for (final entry in wanted.entries) {
      _students.putIfAbsent(entry.key, _AudioInput.new).connect(context, out, entry.value, 1);
    }
  }

  void _drawFrame() {
    final context = _context;
    final scene = _scene;
    if (context == null || scene == null) return;
    try {
      context.fillStyle = '#0B1120'.toJS;
      context.fillRect(0, 0, _canvasSize.width, _canvasSize.height);

      final layout = scene.layout;
      var video = _main.draw(context, layout.main);
      if (_displayStream != null) return;
      // The shared screen has not sent its first picture yet: keep showing the teacher.
      final waitingForMain = video == null && scene.mainTrack != null;
      if (waitingForMain) video = _pip.draw(context, layout.main);

      final overlay = _overlayCanvas;
      if (_overlayReady && overlay != null) {
        final pen = layout.penAspect;
        final area = pen != null && video != null ? RecordingLayout.penAreaAround(video, pen) : layout.overlay;
        context.drawImage(overlay, area.left, area.top, area.width, area.height);
      }
      final pip = layout.pip;
      if (pip != null && !waitingForMain) _pip.draw(context, pip);
    } catch (e) {
      debugPrint('Recording: frame skipped: $e');
    }
  }

  // ------------------------------------------------------------------ sound

  void _setUpSound() {
    try {
      final context = web.AudioContext();
      _audioContext = context;
      _audioOut = context.createMediaStreamDestination();
      // Browsers may hold the sound back until the next touch, or after a phone call (iPhone).
      final resume = ((web.Event _) {
        if (context.state != 'running' && context.state != 'closed') {
          context.resume().toDart.ignore();
        }
      }).toJS;
      _resumeAudio = resume;
      web.document.addEventListener('pointerdown', resume);
      web.document.addEventListener('visibilitychange', resume);
      context.resume().toDart.ignore();
    } catch (e) {
      debugPrint('Recording: sound mixer unavailable: $e');
      _audioContext = null;
      _audioOut = null;
    }
  }

  // ------------------------------------------------------------------ sources

  web.MediaStreamTrack? _jsTrack(dynamic livekitTrack) {
    if (livekitTrack == null) return null;
    try {
      return (livekitTrack.mediaStreamTrack as dynamic).jsTrack as web.MediaStreamTrack?;
    } catch (_) {
      return null;
    }
  }

  static bool _canUseDisplayCapture() {
    try {
      final ua = web.window.navigator.userAgent.toLowerCase();
      if (ua.contains('iphone') || ua.contains('ipad') || ua.contains('android')) return false;
      return (web.window.navigator.mediaDevices as JSObject).hasProperty('getDisplayMedia'.toJS).toDart;
    } catch (_) {
      return false;
    }
  }

  Future<void> _openDisplayCapture() async {
    if (!_canUseDisplayCapture()) return;
    try {
      final stream = await web.window.navigator.mediaDevices
          .getDisplayMedia(web.DisplayMediaStreamOptions(
            video: {
              'width': {'ideal': RecordingLimits.maxWidth},
              'height': {'ideal': RecordingLimits.maxHeight},
              'frameRate': {'max': RecordingLimits.maxFps},
            }.jsify()!,
            audio: true.toJS,
          ))
          .toDart;
      _displayStream = stream;
      // "Stop sharing" in the browser bar: carry on with the class stage.
      stream.getVideoTracks().toDart.firstOrNull?.addEventListener(
            'ended',
            ((web.Event _) {
              _displayStream = null;
              final scene = _scene;
              if (isRecording && scene != null) _applyScene(scene);
            }).toJS,
          );
    } catch (_) {
      // The teacher closed the picker: record the class stage.
    }
  }

  // ------------------------------------------------------------------ file

  static String _pickBestMimeType() {
    // Prefer MP4/H264 when supported so recordings play on both iPhone Safari and Chrome/Android.
    const candidates = [
      'video/mp4;codecs=avc1,mp4a.40.2',
      'video/mp4;codecs=avc1.42E01F,mp4a.40.2',
      'video/mp4',
      'video/webm;codecs=h264,opus',
      'video/webm;codecs=vp8,opus',
      'video/webm',
    ];
    for (final candidate in candidates) {
      try {
        if (web.MediaRecorder.isTypeSupported(candidate)) return candidate;
      } catch (_) {}
    }
    return 'video/webm';
  }

  web.MediaRecorder _createMediaRecorder(web.MediaStream stream, String mimeType) {
    try {
      return web.MediaRecorder(
        stream,
        web.MediaRecorderOptions(
          mimeType: mimeType,
          videoBitsPerSecond: RecordingLimits.videoBitsPerSecond,
          audioBitsPerSecond: RecordingLimits.audioBitsPerSecond,
        ),
      );
    } catch (_) {
      return web.MediaRecorder(stream, web.MediaRecorderOptions(mimeType: mimeType));
    }
  }

  Future<LiveRecordingResult?> stop({String sessionId = 'session'}) async {
    final recorder = _recorder;
    if (recorder == null || !isRecording) return null;

    final stopped = _stopped = Completer<void>();
    if (recorder.state != 'inactive') {
      recorder.stop();
      // Even if the browser never answers, the pieces already received make a usable video.
      await stopped.future.timeout(const Duration(seconds: 10), onTimeout: () {});
    }
    _endedAt ??= DateTime.now();

    LiveRecordingResult? result;
    if (_chunks.isNotEmpty) {
      final baseMime = _mimeType.split(';').first;
      // One Blob over the browser's own pieces: nothing is copied into Dart memory.
      final blob = web.Blob(_chunks.toJS, web.BlobPropertyBag(type: baseMime));
      final stamp = DateTime.now().millisecondsSinceEpoch;
      result = LiveRecordingResult(
        sizeBytes: blob.size,
        webBlob: blob,
        mimeType: baseMime,
        filename: '${sessionId}_$stamp.${baseMime.contains('mp4') ? 'mp4' : 'webm'}',
        durationSeconds: elapsedSeconds,
        qualityLabel: RecordingLimits.label,
        videoBitsPerSecond: RecordingLimits.videoBitsPerSecond,
      );
    }
    _chunks.clear();
    _release();
    return result;
  }

  /// Read only a small byte range [start, end) from the recorded Blob for chunked upload.
  Future<Uint8List> readSlice(LiveRecordingResult result, int start, int end) async {
    final safeEnd = end.clamp(start, result.sizeBytes);
    final blob = result.webBlob as web.Blob?;
    if (blob != null) {
      final buffer = await blob.slice(start, safeEnd, result.mimeType).arrayBuffer().toDart;
      return buffer.toDart.asUint8List();
    }
    return result.bytes?.sublist(start, safeEnd) ?? Uint8List(0);
  }

  Future<void> discardLocalRecording(LiveRecordingResult result) async {}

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

  /// Frees everything used while recording. LiveKit's own tracks are left running.
  void _release() {
    _clock?.stop();
    _clock = null;
    _main.release();
    _pip.release();
    _videoHost?.remove();
    _videoHost = null;
    _canvas = null;
    _context = null;
    _overlayCanvas = null;
    _overlayReady = false;

    final resume = _resumeAudio;
    if (resume != null) {
      web.document.removeEventListener('pointerdown', resume);
      web.document.removeEventListener('visibilitychange', resume);
      _resumeAudio = null;
    }
    _mic.release();
    _screenAudio.release();
    for (final input in _students.values) {
      input.release();
    }
    _students.clear();
    final context = _audioContext;
    if (context != null && context.state != 'closed') context.close().toDart.ignore();
    _audioContext = null;
    _audioOut = null;

    for (final track in _displayStream?.getTracks().toDart ?? const <web.MediaStreamTrack>[]) {
      track.stop();
    }
    _displayStream = null;
    _scene = null;
    _recorder = null;
    _startedAt = null;
    _stopped = null;
  }

  void dispose() {
    final recorder = _recorder;
    if (recorder != null && recorder.state != 'inactive') {
      try {
        recorder.stop();
      } catch (_) {}
    }
    _chunks.clear();
    _release();
  }
}

/// A hidden video element that follows one live track and is copied onto the recorded canvas.
class _VideoLayer {
  web.HTMLVideoElement? _element;
  String? _trackId;

  void attach(web.HTMLElement host) {
    final element = web.document.createElement('video') as web.HTMLVideoElement
      ..muted = true
      ..autoplay = true
      ..playsInline = true;
    element.setAttribute('playsinline', '');
    element.style
      ..width = '2px'
      ..height = '2px';
    host.append(element);
    _element = element;
  }

  void show(web.MediaStreamTrack? track) {
    final element = _element;
    if (element == null || _trackId == track?.id) return;
    _trackId = track?.id;
    if (track == null) {
      element.srcObject = null;
      return;
    }
    element.srcObject = web.MediaStream([track].toJS);
    element.play().toDart.then((_) {}, onError: (Object _) {});
  }

  /// Draws the current picture inside [area] without cropping; returns where it landed.
  Rect? draw(web.CanvasRenderingContext2D context, Rect area) {
    final element = _element;
    if (element == null || _trackId == null || element.readyState < 2) return null;
    final width = element.videoWidth;
    final height = element.videoHeight;
    if (width == 0 || height == 0) return null;
    if (element.paused) element.play().toDart.then((_) {}, onError: (Object _) {});
    final place = RecordingLayout.fit(width / height, area);
    context.drawImage(element, place.left, place.top, place.width, place.height);
    return place;
  }

  void release() {
    _element?.srcObject = null;
    _element?.remove();
    _element = null;
    _trackId = null;
  }
}

/// One sound source of the recording, replaced without interrupting it.
class _AudioInput {
  web.MediaStreamAudioSourceNode? _source;
  web.GainNode? _gain;
  String? _trackId;

  void connect(web.AudioContext context, web.AudioNode out, web.MediaStreamTrack? track, num volume) {
    if (_trackId != track?.id) {
      release();
      if (track != null) {
        try {
          final source = context.createMediaStreamSource(web.MediaStream([track].toJS));
          final gain = context.createGain();
          source.connect(gain);
          gain.connect(out);
          _source = source;
          _gain = gain;
          _trackId = track.id;
        } catch (e) {
          debugPrint('Recording: sound source skipped: $e');
        }
      }
    }
    _gain?.gain.value = volume.toDouble();
  }

  void release() {
    try {
      _source?.disconnect();
      _gain?.disconnect();
    } catch (_) {}
    _source = null;
    _gain = null;
    _trackId = null;
  }
}

/// Ticks at a steady rate even when the tab is hidden.
///
/// Page timers drop to one tick a second as soon as the teacher opens the window being shared, which
/// is exactly when the recording matters most. Timers inside a worker are not slowed down.
class _FrameClock {
  _FrameClock(this.fps, this.onTick);

  final int fps;
  final void Function() onTick;
  web.Worker? _worker;
  String? _url;
  Timer? _fallback;

  void start() {
    final interval = (1000 / fps).round();
    try {
      final code = 'setInterval(function(){postMessage(0)},$interval);';
      final blob = web.Blob([code.toJS].toJS, web.BlobPropertyBag(type: 'application/javascript'));
      final url = web.URL.createObjectURL(blob);
      _url = url;
      final worker = web.Worker(url.toJS);
      worker.onmessage = ((web.Event _) => onTick()).toJS;
      worker.onerror = ((web.Event _) => _startFallback(interval)).toJS;
      _worker = worker;
    } catch (_) {
      _startFallback(interval);
    }
  }

  void _startFallback(int interval) {
    _worker?.terminate();
    _worker = null;
    _fallback ??= Timer.periodic(Duration(milliseconds: interval), (_) => onTick());
  }

  void stop() {
    _worker?.terminate();
    _worker = null;
    _fallback?.cancel();
    _fallback = null;
    final url = _url;
    if (url != null) web.URL.revokeObjectURL(url);
    _url = null;
  }
}
