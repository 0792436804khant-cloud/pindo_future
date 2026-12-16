import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../domain/entities/classroom_stage_mode.dart';
import '../../domain/entities/room_connection_details.dart';
import '../../domain/repositories/classroom_repository.dart';
import '../../domain/usecases/get_room_token_usecase.dart';
import '../../services/livekit_room_service.dart';
import '../../services/recorder_timeline.dart';
import '../../domain/participant_roles.dart';
import '../controllers/classroom_controller.dart';
import '../widgets/interactive_whiteboard_canvas.dart';

/// Page opened by LiveKit's recorder (egress) in a hidden browser: it shows the class as a student
/// sees it (camera, shared screen, whiteboard and pen), without any buttons, and LiveKit films it.
///
/// Opened as `/app/?recorder=1&rtoken=…` plus LiveKit's own `url` and `token`.
class ClassRecorderApp extends StatelessWidget {
  const ClassRecorderApp({super.key, required this.serverUrl, required this.token});

  /// Reads the page address; null when it is not a recorder address.
  static ClassRecorderApp? fromAddress(Uri address) {
    final query = address.queryParameters;
    if (query['recorder'] != '1') return null;
    final url = query['url'] ?? '';
    final token = query['rtoken'] ?? query['token'] ?? '';
    if (url.isEmpty || token.isEmpty) return null;
    return ClassRecorderApp(serverUrl: url, token: token);
  }

  final String serverUrl;
  final String token;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: ClassRecorderScreen(serverUrl: serverUrl, token: token),
    );
  }
}

class ClassRecorderScreen extends StatefulWidget {
  const ClassRecorderScreen({super.key, required this.serverUrl, required this.token});

  final String serverUrl;
  final String token;

  @override
  State<ClassRecorderScreen> createState() => _ClassRecorderScreenState();
}

class _ClassRecorderScreenState extends State<ClassRecorderScreen> {
  static const Color _background = Color(0xFF0B1120);

  final LiveKitRoomService _room = LiveKitRoomService();
  final RecorderTimeline _timeline = RecorderTimeline();
  late final ClassroomController _controller;
  Timer? _tick;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    final details = RoomConnectionDetails(
      serverUrl: widget.serverUrl,
      token: widget.token,
      sessionId: _roomOf(widget.token),
      role: 'recorder',
      identity: '',
      canPublish: false,
      canSubscribe: true,
      expiresIn: 0,
    );
    _controller = ClassroomController(
      getRoomTokenUseCase: GetRoomTokenUseCase(_GivenRoom(details)),
      roomService: _room,
    );
    _controller.joinClassroom(sessionId: details.sessionId);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _onTick() {
    _seconds++;
    final connected = _room.isConnected;
    // The teacher's app sends the stage and the board when asked (the recorder is hidden).
    if (connected && !_room.hasClassState && _seconds % 3 == 0) {
      unawaited(_room.requestClassState());
    }
    final signal = _timeline.update(
      now: DateTime.now(),
      connected: connected,
      teacherPresent: _teacher() != null,
      hasClassState: _room.hasClassState,
    );
    if (signal != null) {
      // LiveKit reads these words in the browser console.
      print(signal);
    }
  }

  RemoteParticipant? _teacher() {
    for (final participant in _controller.remoteParticipants) {
      if (isHostParticipant(participant.identity, canPublish: participant.permissions.canPublish)) return participant;
    }
    return null;
  }

  @override
  void dispose() {
    _tick?.cancel();
    _room.disconnect();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => _stage(),
      ),
    );
  }

  Widget _stage() {
    final teacher = _teacher();
    VideoTrack? live(VideoTrack? track) => track != null && !track.muted ? track : null;
    final camera = live(_controller.cameraTrackFor(teacher));
    final screen = live(_controller.screenShareTrackFor(teacher));

    final Widget main;
    VideoTrack? pip;
    switch (_controller.currentStageMode) {
      case ClassroomStageMode.whiteboard:
        main = InteractiveWhiteboardCanvas(controller: _controller, isTeacher: false);
        pip = camera;
      case ClassroomStageMode.screenShare when screen != null:
        main = _video(screen);
        pip = camera;
      default:
        main = camera != null ? _video(camera) : _waiting(teacher);
    }
    final annotating =
        _controller.isScreenAnnotationEnabled && _controller.currentStageMode != ClassroomStageMode.whiteboard;

    return LayoutBuilder(builder: (context, constraints) {
      final side = constraints.biggest.shortestSide;
      final box = side * 0.32;
      final margin = side * 0.025;
      return Stack(
        fit: StackFit.expand,
        children: [
          main,
          if (annotating)
            Positioned.fill(
              child: InteractiveWhiteboardCanvas(controller: _controller, isTeacher: false, isOverlayMode: true),
            ),
          if (pip != null)
            Positioned(
              right: margin,
              bottom: margin,
              width: box,
              height: box,
              child: ClipRRect(borderRadius: BorderRadius.circular(12), child: _video(pip, cover: true)),
            ),
        ],
      );
    });
  }

  Widget _video(VideoTrack track, {bool cover = false}) => ColoredBox(
        color: _background,
        child: VideoTrackRenderer(
          track,
          key: ValueKey('recorder_${track.sid}'),
          fit: cover ? VideoViewFit.cover : VideoViewFit.contain,
        ),
      );

  Widget _waiting(RemoteParticipant? teacher) => Center(
        child: Text(
          teacher == null ? 'في انتظار الأستاذ…' : teacher.name,
          style: const TextStyle(color: Colors.white70, fontSize: 28, fontWeight: FontWeight.w600),
        ),
      );

  /// Room name inside the LiveKit token (its `video.room` claim), or '' when unreadable.
  static String _roomOf(String token) {
    try {
      final payload = token.split('.')[1];
      final json = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(payload))));
      return (json['video']?['room'] as String?) ?? '';
    } catch (_) {
      return '';
    }
  }
}

/// Hands the recorder's own address details to the classroom controller.
class _GivenRoom implements ClassroomRepository {
  const _GivenRoom(this.details);

  final RoomConnectionDetails details;

  @override
  Future<RoomConnectionDetails> getRoomToken({required String sessionId, String? participantName}) async => details;
}
