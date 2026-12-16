import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// What the class is looking at, and therefore what the recording must show.
enum RecordingStage { camera, screen, whiteboard }

/// What the layer drawn by the app itself (not a video track) contains.
enum RecordingOverlayKind {
  none,

  /// The whiteboard: paper and ink. Opaque.
  board,

  /// The teacher's pen over the camera or the shared screen. Transparent.
  annotation,

  /// Shown while there is nothing to film, so the video never goes black or freezes.
  placeholder,
}

/// Where each layer sits inside the recorded picture.
///
/// The recording keeps one picture size from start to end: only what is inside it changes when the
/// teacher moves between the camera, the shared screen and the whiteboard.
class RecordingLayout {
  const RecordingLayout({required this.main, required this.overlay, required this.pip, this.penAspect});

  /// Area in which the main video is fitted without cropping.
  final Rect main;

  /// Exact area of the layer drawn by the app.
  final Rect overlay;

  /// Area in which the teacher's camera is fitted; null when it is not shown apart.
  final Rect? pip;

  /// Shape of the area the teacher writes on (pen over the video), or null for the other layers.
  /// The video sits inside that area in the app, so the writing must be placed around the video.
  final double? penAspect;

  /// Where the pen layer goes once the real place [video] of the main video is known.
  static Rect penAreaAround(Rect video, double penAspect) {
    final videoAspect = video.width / video.height;
    final size = penAspect > videoAspect
        ? Size(video.height * penAspect, video.height)
        : Size(video.width, video.width / penAspect);
    return Rect.fromCenter(center: video.center, width: size.width, height: size.height);
  }

  static const double boardAspectRatio = 16 / 9;

  /// 720p, upright when the teacher teaches with an upright phone.
  static Size canvasFor({required bool portrait}) => portrait ? const Size(720, 1280) : const Size(1280, 720);

  static RecordingLayout compute({
    required Size canvas,
    required RecordingStage stage,
    required RecordingOverlayKind overlay,
    required bool hasCamera,
    double penAspect = boardAspectRatio,
  }) {
    final full = Offset.zero & canvas;
    final portrait = canvas.height > canvas.width;

    if (stage == RecordingStage.whiteboard && portrait && hasCamera) {
      // Upright picture: the board takes the full width on top and the teacher stands below it.
      final boardHeight = _even(canvas.width / boardAspectRatio);
      const gap = 16.0;
      return RecordingLayout(
        main: full,
        overlay: Rect.fromLTWH(0, 0, canvas.width, boardHeight),
        pip: Rect.fromLTRB(gap, boardHeight + gap, canvas.width - gap, canvas.height - gap),
      );
    }

    return RecordingLayout(
      main: full,
      overlay: switch (overlay) {
        RecordingOverlayKind.placeholder => full,
        RecordingOverlayKind.annotation => fit(penAspect, full),
        _ => fit(boardAspectRatio, full),
      },
      pip: stage != RecordingStage.camera && hasCamera ? _corner(canvas) : null,
      penAspect: overlay == RecordingOverlayKind.annotation ? penAspect : null,
    );
  }

  /// Bottom-right corner, where the app shows the teacher's thumbnail by default.
  static Rect _corner(Size canvas) {
    final side = math.min(canvas.width, canvas.height);
    final box = side * 0.32;
    final margin = side * 0.025;
    return Rect.fromLTWH(canvas.width - box - margin, canvas.height - box - margin, box, box);
  }

  /// Largest rectangle of [aspectRatio] inside [area], centered, with even sides.
  static Rect fit(double aspectRatio, Rect area) {
    var width = area.width;
    var height = width / aspectRatio;
    if (height > area.height) {
      height = area.height;
      width = height * aspectRatio;
    }
    width = _even(width);
    height = _even(height);
    return Rect.fromLTWH(
      (area.left + (area.width - width) / 2).roundToDouble(),
      (area.top + (area.height - height) / 2).roundToDouble(),
      width,
      height,
    );
  }

  static double _even(double v) => (v / 2).round() * 2.0;

  @override
  bool operator ==(Object other) =>
      other is RecordingLayout &&
      other.main == main &&
      other.overlay == overlay &&
      other.pip == pip &&
      other.penAspect == penAspect;

  @override
  int get hashCode => Object.hash(main, overlay, pip, penAspect);
}

/// The tracks and places to record right now. Tracks are LiveKit tracks.
class RecordingScene {
  const RecordingScene({
    required this.stage,
    required this.overlay,
    required this.layout,
    this.mainTrack,
    this.pipTrack,
    this.micTrack,
    this.screenAudioTrack,
    this.micEnabled = false,
    this.studentAudioTracks = const [],
  });

  final RecordingStage stage;
  final RecordingOverlayKind overlay;
  final RecordingLayout layout;
  final dynamic mainTrack;
  final dynamic pipTrack;
  final dynamic micTrack;

  /// Sound of the shared tab or computer (browsers only).
  final dynamic screenAudioTrack;

  /// False while the teacher is muted: the recording must be silent too.
  final bool micEnabled;

  /// Speaking mode: microphones of the students the teacher let speak (they are recorded too).
  final List<dynamic> studentAudioTracks;

  /// Chooses the layers for the current state of the class.
  static RecordingScene resolve({
    required Size canvas,
    required RecordingStage stage,
    required bool annotating,
    double penAspect = RecordingLayout.boardAspectRatio,
    dynamic cameraTrack,
    dynamic screenTrack,
    dynamic micTrack,
    dynamic screenAudioTrack,
    bool micEnabled = false,
    List<dynamic> studentAudioTracks = const [],
  }) {
    // "Screen" is selected a moment before the share starts (or after it ended): stay on the camera.
    final effective = stage == RecordingStage.screen && screenTrack == null ? RecordingStage.camera : stage;
    final main = switch (effective) {
      RecordingStage.camera => cameraTrack,
      RecordingStage.screen => screenTrack,
      RecordingStage.whiteboard => null,
    };
    final overlay = switch (effective) {
      RecordingStage.whiteboard => RecordingOverlayKind.board,
      _ when annotating => RecordingOverlayKind.annotation,
      RecordingStage.camera when cameraTrack == null => RecordingOverlayKind.placeholder,
      _ => RecordingOverlayKind.none,
    };
    return RecordingScene(
      stage: effective,
      overlay: overlay,
      layout: RecordingLayout.compute(
        canvas: canvas,
        stage: effective,
        overlay: overlay,
        hasCamera: cameraTrack != null,
        penAspect: penAspect,
      ),
      mainTrack: main,
      pipTrack: effective == RecordingStage.camera ? null : cameraTrack,
      micTrack: micTrack,
      screenAudioTrack: effective == RecordingStage.screen ? screenAudioTrack : null,
      micEnabled: micEnabled,
      studentAudioTracks: studentAudioTracks,
    );
  }

  /// Id of the device track behind a LiveKit track. It changes when the track is restarted
  /// (other camera, other quality), even if the LiveKit track object stays the same.
  static String? trackId(dynamic track) {
    if (track == null) return null;
    try {
      return track.mediaStreamTrack.id as String?;
    } catch (_) {
      return null;
    }
  }

  /// Two scenes with the same signature need no change in the recorder.
  String get signature => [
        stage.name,
        overlay.name,
        trackId(mainTrack),
        trackId(pipTrack),
        trackId(micTrack),
        trackId(screenAudioTrack),
        micEnabled,
        studentAudioTracks.map(trackId).join(','),
        layout.overlay,
        layout.pip,
        layout.penAspect,
      ].join('|');
}

/// One picture of the app-drawn layer, top row first. RGBA with premultiplied alpha, except in
/// browsers where canvases expect plain (straight) alpha.
class RecordingOverlayFrame {
  const RecordingOverlayFrame({required this.rgba, required this.width, required this.height});

  final Uint8List rgba;
  final int width;
  final int height;
}
