import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/services/recording_scene.dart';

/// Stands for a LiveKit track: only the id of its device track matters here.
class _Track {
  _Track(String id) : mediaStreamTrack = _Media(id);
  final _Media mediaStreamTrack;
}

class _Media {
  _Media(this.id);
  final String id;
}

void main() {
  const wide = Size(1280, 720);
  const upright = Size(720, 1280);
  final camera = _Track('cam');
  final screen = _Track('screen');
  final mic = _Track('mic');

  RecordingScene scene(
    RecordingStage stage, {
    Size canvas = wide,
    Object? cam,
    Object? share,
    bool annotating = false,
    bool micEnabled = true,
  }) =>
      RecordingScene.resolve(
        canvas: canvas,
        stage: stage,
        annotating: annotating,
        cameraTrack: cam,
        screenTrack: share,
        micTrack: mic,
        screenAudioTrack: share,
        micEnabled: micEnabled,
      );

  test('camera stage records the camera alone', () {
    final s = scene(RecordingStage.camera, cam: camera);
    expect(s.mainTrack, camera);
    expect(s.pipTrack, isNull);
    expect(s.layout.pip, isNull);
    expect(s.overlay, RecordingOverlayKind.none);
  });

  test('sharing the screen records the screen, with the teacher in the corner', () {
    final s = scene(RecordingStage.screen, cam: camera, share: screen);
    expect(s.mainTrack, screen);
    expect(s.pipTrack, camera);
    expect(s.layout.pip, isNotNull);
    expect((Offset.zero & wide).contains(s.layout.pip!.bottomRight), isTrue);
    expect(s.screenAudioTrack, screen);
  });

  test('the whiteboard is recorded even though it is not a video track', () {
    final s = scene(RecordingStage.whiteboard, cam: camera);
    expect(s.overlay, RecordingOverlayKind.board);
    expect(s.mainTrack, isNull);
    expect(s.pipTrack, camera);
    expect(s.layout.overlay, const Rect.fromLTWH(0, 0, 1280, 720));
  });

  test('on an upright phone the board takes the full width and the teacher stands below it', () {
    final s = scene(RecordingStage.whiteboard, canvas: upright, cam: camera);
    expect(s.layout.overlay.width, 720);
    expect(s.layout.overlay.width / s.layout.overlay.height, closeTo(16 / 9, 0.02));
    expect(s.layout.pip!.top, greaterThan(s.layout.overlay.bottom));
    // Without the camera the board is centered.
    expect(scene(RecordingStage.whiteboard, canvas: upright).layout.overlay.center, const Offset(360, 640));
  });

  test('a stage without any picture shows a title card instead of a black video', () {
    expect(scene(RecordingStage.camera).overlay, RecordingOverlayKind.placeholder);
    // "Screen" chosen before the share starts, or after it ended: stay on the teacher.
    final waiting = scene(RecordingStage.screen, cam: camera);
    expect(waiting.stage, RecordingStage.camera);
    expect(waiting.mainTrack, camera);
  });

  test('the screen pen is recorded over the shared screen', () {
    final s = scene(RecordingStage.screen, cam: camera, share: screen, annotating: true);
    expect(s.overlay, RecordingOverlayKind.annotation);
    expect(s.layout.penAspect, isNotNull);
  });

  test('writing lands on the same spot of the video whatever the shape of the teacher window', () {
    // The teacher writes on a 2:1 area showing a 16:9 video, centered and as tall as the area.
    const video = Rect.fromLTWH(0, 0, 1280, 720);
    final area = RecordingLayout.penAreaAround(video, 2);
    expect(area, const Rect.fromLTWH(-80, 0, 1440, 720));
    // Left edge of the video in the teacher's window: (2 - 16/9) / 2 / 2 of the width.
    const left = (2 - 16 / 9) / 4;
    expect(area.left + left * area.width, closeTo(video.left, 0.001));

    final tall = RecordingLayout.penAreaAround(video, 1);
    expect(tall.width, 1280);
    expect(tall.center, video.center);
  });

  test('the recorder is only disturbed when something really changed', () {
    final a = scene(RecordingStage.screen, cam: camera, share: screen);
    final same = scene(RecordingStage.screen, cam: _Track('cam'), share: screen);
    expect(a.signature, same.signature);
    expect(scene(RecordingStage.screen, cam: _Track('other'), share: screen).signature, isNot(a.signature));
    expect(scene(RecordingStage.screen, cam: camera, share: screen, micEnabled: false).signature, isNot(a.signature));
    expect(scene(RecordingStage.whiteboard, cam: camera, share: screen).signature, isNot(a.signature));
  });

  test('pictures are fitted whole, with the even sizes encoders need', () {
    final phone = RecordingLayout.fit(1080 / 2400, Offset.zero & wide);
    expect(phone.height, 720);
    expect(phone.width % 2, 0);
    expect(phone.center.dx, closeTo(640, 1));
  });
}
