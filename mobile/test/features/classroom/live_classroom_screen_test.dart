import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/classroom_chat_message.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/classroom_stage_mode.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/room_connection_details.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/whiteboard_stroke_entity.dart';
import 'package:pindo_future_mobile/features/classroom/domain/repositories/classroom_repository.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/get_room_token_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/controllers/classroom_controller.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/screens/live_classroom_screen.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/classroom_controls_bar.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/interactive_whiteboard_canvas.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/whiteboard/whiteboard_painters.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';

class _NoRepository implements ClassroomRepository {
  @override
  Future<RoomConnectionDetails> getRoomToken({required String sessionId, String? participantName}) =>
      throw UnimplementedError();
}

/// A class that is already joined, without a media server behind it.
class _JoinedRoom extends ClassroomController {
  _JoinedRoom({required this.teacher})
      : super(getRoomTokenUseCase: GetRoomTokenUseCase(_NoRepository()), roomService: LiveKitRoomService());

  final bool teacher;
  final List<ClassroomChatMessage> said = [];
  ClassroomStageMode stage = ClassroomStageMode.camera;
  bool pen = false;
  bool mic = true;

  void changed() => notifyListeners();

  void say(String text) {
    said.add(ClassroomChatMessage.fromJson({
      'id': 'm${said.length}',
      'sender_name': 'أمين',
      'sender_role': 'student',
      'message': text,
      'timestamp': DateTime.now().toIso8601String(),
    }));
    changed();
  }

  @override
  Future<bool> joinClassroom({required String sessionId, String? participantName}) async => true;
  @override
  ClassroomUiState get state => ClassroomUiState.connected;
  @override
  bool get isConnected => true;
  @override
  bool get isReconnecting => false;
  @override
  bool get canPublish => teacher;
  @override
  bool get isMicrophoneEnabled => mic;
  @override
  List<ClassroomChatMessage> get messages => said;
  @override
  ClassroomStageMode get currentStageMode => stage;
  @override
  Future<void> setStageMode(ClassroomStageMode mode) async {
    stage = mode;
    changed();
  }

  @override
  bool get isScreenAnnotationEnabled => pen;
  @override
  Future<void> toggleScreenAnnotation({bool? enabled}) async {
    pen = enabled ?? !pen;
    changed();
  }

  @override
  Future<void> toggleMicrophone() async {
    mic = !mic;
    changed();
  }
}

Map<String, dynamic> _live(String id, String tool, double x, {bool replace = false}) => {
      'type': 'whiteboard_live',
      'id': id,
      'tool': tool,
      'color_value': 0xFF0F172A,
      'stroke_width': 4,
      'page': 0,
      'replace': replace,
      'points': [
        {'x': x, 'y': 0.4},
        {'x': x + 0.01, 'y': 0.41},
      ],
    };

void main() {
  late int boardBuilds;
  late int inkPaints;
  late int livePaints;

  void watch() {
    boardBuilds = inkPaints = livePaints = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is InteractiveWhiteboardCanvas) boardBuilds++;
    };
    debugOnProfilePaint = (object) {
      if (object is! RenderCustomPaint) return;
      if (object.painter is WhiteboardInkPainter) inkPaints++;
      if (object.painter is WhiteboardLivePainter) livePaints++;
    };
  }

  void unwatch() {
    debugOnRebuildDirtyWidget = null;
    debugOnProfilePaint = null;
  }

  Future<_JoinedRoom> open(WidgetTester tester, {required bool teacher, ClassroomStageMode? stage}) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final room = _JoinedRoom(teacher: teacher);
    if (stage != null) room.stage = stage;
    await tester.pumpWidget(MaterialApp(home: LiveClassroomScreen(sessionId: 'SES_1', controller: room)));
    await tester.pump(const Duration(milliseconds: 100));
    return room;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('messages and arrivals update the screen without going through the board', (tester) async {
    final room = await open(tester, teacher: false, stage: ClassroomStageMode.whiteboard);
    expect(find.byType(InteractiveWhiteboardCanvas), findsOneWidget);

    watch();
    for (var i = 0; i < 20; i++) {
      room.say('سؤال $i');
      await tester.pump(const Duration(milliseconds: 20));
    }
    unwatch();

    expect(tester.widget<ClassroomControlsBar>(find.byType(ClassroomControlsBar)).unreadChatCount, 20);
    expect(boardBuilds, 0);
    await close(tester);
  });

  testWidgets('messages appear in the open chat at once', (tester) async {
    final room = await open(tester, teacher: false, stage: ClassroomStageMode.whiteboard);
    tester.widget<ClassroomControlsBar>(find.byType(ClassroomControlsBar)).onToggleChat();
    await tester.pump();
    room.say('هل يمكن الإعادة؟');
    await tester.pump();
    expect(find.text('هل يمكن الإعادة؟'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the pen of the teacher repaints only the stroke being written', (tester) async {
    final room = await open(tester, teacher: false, stage: ClassroomStageMode.whiteboard);
    watch();
    for (var i = 0; i < 20; i++) {
      room.whiteboard.handleMessage(_live('a', 'pen', i / 40, replace: i == 0));
      await tester.pump(const Duration(milliseconds: 20));
    }
    unwatch();
    expect(livePaints, 20);
    expect(inkPaints, 0);
    room.whiteboard.handleMessage({'type': 'whiteboard_live_end', 'id': 'a'});
    await close(tester);
  });

  testWidgets('the eraser of the teacher is followed live and leaves no trace when it is lost', (tester) async {
    final room = await open(tester, teacher: false, stage: ClassroomStageMode.whiteboard);
    watch();
    for (var i = 0; i < 10; i++) {
      room.whiteboard.handleMessage(_live('e', 'eraser', i / 40, replace: i == 0));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(inkPaints, 10);
    room.whiteboard.handleMessage({'type': 'whiteboard_live_end', 'id': 'e'});
    await tester.pump();
    expect(inkPaints, 11);
    unwatch();
    await close(tester);
  });

  testWidgets('a finished stroke, a page change and a clear still reach the student', (tester) async {
    final room = await open(tester, teacher: false, stage: ClassroomStageMode.whiteboard);
    final stroke = WhiteboardStrokeEntity(
      id: 's1',
      tool: WhiteboardTool.pen,
      colorValue: 0xFF000000,
      strokeWidth: 4,
      points: const [WhiteboardPoint(x: 0.1, y: 0.1), WhiteboardPoint(x: 0.3, y: 0.3)],
      authorIdentity: 't',
      authorName: 't',
      timestamp: DateTime(2026),
    );
    watch();
    room.whiteboard.handleMessage({'type': 'whiteboard_stroke', 'stroke': stroke.toJson()});
    await tester.pump();
    expect(inkPaints, 1);
    room.whiteboard.handleMessage({'type': 'whiteboard_board', 'page': 1, 'page_count': 2, 'background': 'dark'});
    await tester.pump();
    expect(find.text('صفحة 2 من 2'), findsOneWidget);
    room.whiteboard.handleMessage({'type': 'whiteboard_clear'});
    await tester.pump();
    expect(inkPaints, 3);
    unwatch();
    await close(tester);
  });

  testWidgets('the teacher moves between camera, board and screen pen', (tester) async {
    final room = await open(tester, teacher: true);
    InteractiveWhiteboardCanvas board() => tester.widget(find.byType(InteractiveWhiteboardCanvas));
    ClassroomControlsBar bar() => tester.widget(find.byType(ClassroomControlsBar));
    expect(find.byType(InteractiveWhiteboardCanvas), findsNothing);

    bar().onToggleWhiteboard!();
    await tester.pump();
    expect(board().isOverlayMode, isFalse);
    expect(board().isTeacher, isTrue);
    expect(find.byKey(const ValueKey('whiteboard_toolbar_strip')), findsOneWidget);

    // Writing goes on while messages arrive.
    final center = tester.getCenter(find.byKey(const ValueKey('whiteboard_board')));
    final pen = await tester.startGesture(center);
    for (var i = 1; i <= 10; i++) {
      await pen.moveTo(center + Offset(i * 10, i * 4));
      room.say('$i');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await pen.up();
    await tester.pump();
    expect(room.whiteboard.strokes, hasLength(1));

    bar().onToggleWhiteboard!();
    await tester.pump();
    expect(find.byType(InteractiveWhiteboardCanvas), findsNothing);

    bar().onToggleScreenAnnotation!();
    await tester.pump();
    expect(board().isOverlayMode, isTrue);
    board().onCloseOverlay!();
    await tester.pump();
    expect(find.byType(InteractiveWhiteboardCanvas), findsNothing);

    // Back on the board, the writing is still there.
    bar().onToggleWhiteboard!();
    await tester.pump();
    expect(board().isOverlayMode, isFalse);
    expect(room.whiteboard.strokes, hasLength(1));

    expect(bar().isMicEnabled, isTrue);
    bar().onToggleMic();
    await tester.pump();
    expect(bar().isMicEnabled, isFalse);
    await close(tester);
  });

  testWidgets('leaving the screen releases what it gave to the room', (tester) async {
    final room = await open(tester, teacher: true);
    expect(room.roomService.isRecordingProbe, isNotNull);
    await close(tester);
    expect(room.roomService.isRecordingProbe, isNull);
    room.roomService.dispose();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
