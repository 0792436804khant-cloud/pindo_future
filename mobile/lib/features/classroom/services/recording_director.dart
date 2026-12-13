import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'live_session_recorder.dart';
import 'recording_scene.dart';
import 'whiteboard_session.dart';

/// Draws the app's own layer for [kind] on a canvas of [size].
typedef RecordingOverlayPainter = void Function(ui.Canvas canvas, ui.Size size, RecordingOverlayKind kind);

/// Keeps the recording in step with the class: every change of camera, shared screen, whiteboard
/// or microphone is passed to the recorder, and the whiteboard is redrawn for it as it changes.
class RecordingDirector {
  RecordingDirector({
    required this.recorder,
    required this.whiteboard,
    required this.resolveScene,
    required this.paintOverlay,
    this.minFrameGap = const Duration(milliseconds: 100),
  }) {
    whiteboard.addListener(_onBoardChanged);
    whiteboard.live.addListener(_onBoardChanged);
    whiteboard.drawing.addListener(_onBoardChanged);
  }

  final LiveSessionRecorder recorder;
  final WhiteboardSession whiteboard;

  /// Reads the current state of the class for a recording of the given picture size.
  final RecordingScene Function(ui.Size canvas) resolveScene;
  final RecordingOverlayPainter paintOverlay;

  /// The whiteboard is sent at most this often (10 pictures a second): smooth, and light on phones.
  final Duration minFrameGap;

  RecordingScene? _scene;
  Timer? _frameTimer;
  DateTime _lastFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _rendering = false;
  bool _renderAgain = false;
  bool _disposed = false;

  Future<void> start({
    required bool portrait,
    bool preferScreenCapture = false,
  }) async {
    if (recorder.isRecording) return;
    final canvas = RecordingLayout.canvasFor(portrait: portrait);
    final scene = resolveScene(canvas);
    await recorder.start(scene: scene, canvas: canvas, preferScreenCapture: preferScreenCapture);
    _scene = scene;
    _requestFrame();
    // Something may have changed while the recorder was getting ready.
    sync();
  }

  /// Call whenever something may have changed; does nothing when the picture stays the same.
  void sync() {
    if (_disposed || !recorder.isRecording) return;
    final scene = resolveScene(recorder.canvas);
    final previous = _scene;
    if (previous != null && previous.signature == scene.signature) return;
    _scene = scene;
    recorder.updateScene(scene);
    if (previous == null || previous.overlay != scene.overlay || previous.layout.overlay != scene.layout.overlay) {
      _requestFrame();
    }
  }

  void _onBoardChanged() {
    final overlay = _scene?.overlay;
    if (overlay != RecordingOverlayKind.board && overlay != RecordingOverlayKind.annotation) return;
    // The area the screen pen writes on is only known once it is on screen.
    if (overlay == RecordingOverlayKind.annotation) sync();
    _requestFrame();
  }

  void _requestFrame() {
    if (_disposed || !recorder.isRecording || _frameTimer != null) return;
    final wait = minFrameGap - DateTime.now().difference(_lastFrameAt);
    _frameTimer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _frameTimer = null;
      unawaited(_renderFrame());
    });
  }

  Future<void> _renderFrame() async {
    if (_rendering) {
      _renderAgain = true;
      return;
    }
    final scene = _scene;
    if (_disposed || scene == null || !recorder.isRecording) return;
    _lastFrameAt = DateTime.now();
    if (scene.overlay == RecordingOverlayKind.none) {
      await recorder.updateOverlay(null);
      return;
    }
    _rendering = true;
    try {
      final frame = await renderOverlay(scene.layout.overlay.size, scene.overlay, paintOverlay);
      // The teacher may have left the whiteboard while it was being drawn.
      if (frame != null && !_disposed && recorder.isRecording && _scene?.overlay == scene.overlay) {
        await recorder.updateOverlay(frame);
      }
    } catch (e) {
      debugPrint('Recording: whiteboard picture failed: $e');
    } finally {
      _rendering = false;
      if (_renderAgain) {
        _renderAgain = false;
        _requestFrame();
      }
    }
  }

  @visibleForTesting
  static Future<RecordingOverlayFrame?> renderOverlay(
    ui.Size size,
    RecordingOverlayKind kind,
    RecordingOverlayPainter paint,
  ) async {
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder), size, kind);
    final picture = recorder.endRecording();
    final width = size.width.round();
    final height = size.height.round();
    try {
      final image = await picture.toImage(width, height);
      try {
        final data = await image.toByteData(
          // Browser canvases take straight alpha, the Android recorder premultiplied alpha.
          format: kIsWeb ? ui.ImageByteFormat.rawStraightRgba : ui.ImageByteFormat.rawRgba,
        );
        if (data == null) return null;
        return RecordingOverlayFrame(
          rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          width: width,
          height: height,
        );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  void dispose() {
    _disposed = true;
    _frameTimer?.cancel();
    whiteboard.removeListener(_onBoardChanged);
    whiteboard.live.removeListener(_onBoardChanged);
    whiteboard.drawing.removeListener(_onBoardChanged);
  }
}
