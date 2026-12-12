import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/whiteboard_stroke_entity.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/whiteboard/recording_overlay_painter.dart';
import 'package:pindo_future_mobile/features/classroom/services/live_session_recorder.dart';
import 'package:pindo_future_mobile/features/classroom/services/recording_director.dart';
import 'package:pindo_future_mobile/features/classroom/services/recording_scene.dart';
import 'package:pindo_future_mobile/features/classroom/services/whiteboard_session.dart';

class _FakeRecorder implements LiveSessionRecorder {
  bool recording = false;
  Size size = const Size(1280, 720);
  final List<RecordingScene> scenes = [];
  final List<RecordingOverlayFrame?> overlays = [];

  @override
  bool get isRecording => recording;
  @override
  Size get canvas => size;
  @override
  Future<void> start({required RecordingScene scene, required Size canvas, bool preferScreenCapture = false}) async {
    recording = true;
    size = canvas;
    scenes.add(scene);
  }

  @override
  void updateScene(RecordingScene scene) => scenes.add(scene);
  @override
  Future<void> updateOverlay(RecordingOverlayFrame? frame) async => overlays.add(frame);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Track {
  _Track(this.id);
  final String id;
  _Track get mediaStreamTrack => this;
}

void main() {
  testWidgets('a class going camera, screen, whiteboard, camera is followed without stopping', (tester) async {
    final recorder = _FakeRecorder();
    final board = WhiteboardSession();
    final painter = RecordingBoardPainter(session: board, title: 'درس');
    var stage = RecordingStage.camera;
    final camera = _Track('cam');
    final screen = _Track('screen');
    final director = RecordingDirector(
      recorder: recorder,
      whiteboard: board,
      paintOverlay: painter.paint,
      minFrameGap: Duration.zero,
      resolveScene: (canvas) => RecordingScene.resolve(
        canvas: canvas,
        stage: stage,
        annotating: false,
        cameraTrack: camera,
        screenTrack: stage == RecordingStage.screen ? screen : null,
      ),
    );

    Future<void> settle() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    }

    await director.start(portrait: false);
    await settle();
    expect(recorder.scenes.single.mainTrack, camera);

    director.sync();
    expect(recorder.scenes, hasLength(1), reason: 'nothing changed');

    stage = RecordingStage.screen;
    director.sync();
    expect(recorder.scenes.last.mainTrack, screen);
    expect(recorder.scenes.last.pipTrack, camera);

    stage = RecordingStage.whiteboard;
    director.sync();
    await settle();
    expect(recorder.scenes.last.overlay, RecordingOverlayKind.board);
    final blank = recorder.overlays.last!;
    expect((blank.width, blank.height), (1280, 720));
    expect(blank.rgba.length, 1280 * 720 * 4);

    // The stroke being drawn reaches the video before the pen is lifted.
    board.drawing.value = WhiteboardStrokeEntity(
      id: 's1',
      tool: WhiteboardTool.pen,
      colorValue: 0xFFFF0000,
      strokeWidth: 30,
      points: const [
        WhiteboardPoint(x: 0.1, y: 0.5),
        WhiteboardPoint(x: 0.5, y: 0.5),
        WhiteboardPoint(x: 0.9, y: 0.5),
      ],
      authorIdentity: 'teacher_1',
      authorName: 'أستاذ',
      timestamp: DateTime(2026),
    );
    await settle();
    final drawn = recorder.overlays.last!;
    const at = (360 * 1280 + 640) * 4;
    expect(drawn.rgba.sublist(at, at + 3), [255, 0, 0]);
    expect(blank.rgba.sublist(at, at + 3), isNot([255, 0, 0]));

    stage = RecordingStage.camera;
    director.sync();
    await settle();
    expect(recorder.scenes.last.mainTrack, camera);
    expect(recorder.overlays.last, isNull);
    expect(recorder.recording, isTrue);

    director.dispose();
    painter.dispose();
    board.dispose();
  });
}
