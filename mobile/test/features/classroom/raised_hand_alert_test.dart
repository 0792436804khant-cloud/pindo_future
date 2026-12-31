import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/classroom_chat_message.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/hand_raise_request.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/room_connection_details.dart';
import 'package:pindo_future_mobile/features/classroom/domain/repositories/classroom_repository.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/get_room_token_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/controllers/classroom_controller.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/screens/live_classroom_screen.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/classroom_chat_panel.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/classroom_controls_bar.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/interactive_whiteboard_canvas.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/classroom_stage_mode.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/raised_hand_banner.dart';
import 'package:pindo_future_mobile/features/classroom/services/hand_raise/hand_raise_bell.dart';
import 'package:pindo_future_mobile/features/classroom/services/hand_raise/hand_raise_ringer.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';

class _NoRepository implements ClassroomRepository {
  @override
  Future<RoomConnectionDetails> getRoomToken({required String sessionId, String? participantName}) =>
      throw UnimplementedError();
}

class _Ringer implements HandRaiseRinger {
  int rings = 0;
  bool prepared = false;
  @override
  void prepare() => prepared = true;
  @override
  Future<void> ring() async => rings++;
  @override
  void dispose() {}
}

/// A class that is already joined, without a media server behind it.
class _Room extends ClassroomController {
  _Room({required this.teacher})
      : super(getRoomTokenUseCase: GetRoomTokenUseCase(_NoRepository()), roomService: LiveKitRoomService());

  final bool teacher;
  final List<HandRaiseRequest> hands = [];
  final StreamController<HandRaiseRequest> _raises = StreamController.broadcast(sync: true);
  final List<String> sent = [];
  ClassroomStageMode stage = ClassroomStageMode.camera;
  int videoPauses = 0;

  void raise(String id, String name) {
    final hand = HandRaiseRequest(participantIdentity: id, participantName: name, timestamp: DateTime.now());
    hands.add(hand);
    _raises.add(hand);
    notifyListeners();
  }

  @override
  Stream<HandRaiseRequest> get handRaises => _raises.stream;
  @override
  List<HandRaiseRequest> get raisedHands => hands;
  @override
  int get raisedHandsCount => hands.length;
  @override
  Future<void> lowerHand(String participantIdentity) async {
    hands.removeWhere((h) => h.participantIdentity == participantIdentity);
    notifyListeners();
  }

  @override
  Future<void> setVideoPaused(bool paused) async => videoPauses++;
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
  ClassroomStageMode get currentStageMode => stage;
  @override
  Future<void> setStageMode(ClassroomStageMode mode) async {
    stage = mode;
    notifyListeners();
  }

  @override
  List<ClassroomChatMessage> get messages => const [];
  @override
  Future<void> sendChatMessage({
    required String message,
    required String senderName,
    required String senderRole,
  }) async =>
      sent.add(message);
}

void main() {
  // The stand-in font of the tests is far wider than real text: measure with the app's own.
  setUpAll(() async {
    for (final family in ['Roboto', 'NotoSansArabic']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf'))
            ..addFont(rootBundle.load('assets/fonts/NotoSansArabic-Bold.ttf')))
          .load();
    }
  });

  const banner = Key('raised-hand-banner');
  const input = Key('class-chat-input');

  Future<(_Room, _Ringer)> open(WidgetTester tester, {required bool teacher, Size size = const Size(430, 860)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final room = _Room(teacher: teacher);
    final ringer = _Ringer();
    await tester.pumpWidget(
        MaterialApp(home: LiveClassroomScreen(sessionId: 'SES_1', controller: room, handRinger: ringer)));
    await tester.pump(const Duration(milliseconds: 100));
    return (room, ringer);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  void toggleChat(WidgetTester tester) =>
      tester.widget<ClassroomControlsBar>(find.byType(ClassroomControlsBar)).onToggleChat();

  testWidgets('a raised hand rings and shows the name, even over the open chat', (tester) async {
    final (room, ringer) = await open(tester, teacher: true);
    toggleChat(tester);
    await tester.pump();

    room.raise('student_7', 'سارة');
    await tester.pump();
    expect(ringer.prepared, isTrue);
    expect(ringer.rings, 1);
    expect(find.byKey(banner), findsOneWidget);
    expect(find.text('سارة يطلب الكلام'), findsOneWidget);
    // Nothing covers it: the tap reaches its button.
    await tester.tap(find.byKey(const Key('raised-hand-show-all')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('الأيدي المرفوعة'), findsOneWidget);
    expect(find.byKey(banner), findsNothing);
    await tester.tap(find.byKey(const Key('hand-lower-student_7')));
    await tester.pump();
    expect(room.hands, isEmpty);
    await close(tester);
  });

  testWidgets('the banner leaves by itself, the request stays in the list', (tester) async {
    final (room, _) = await open(tester, teacher: true);
    room.raise('student_7', 'سارة');
    room.raise('student_8', 'أمين');
    await tester.pump();
    expect(find.text('أمين يطلب الكلام، ومعه 1 في الانتظار'), findsOneWidget);
    await tester.pump(const Duration(seconds: 26));
    expect(find.byKey(banner), findsNothing);
    expect(tester.widget<ClassroomControlsBar>(find.byType(ClassroomControlsBar)).raisedHandsCount, 2);
    await close(tester);
  });

  testWidgets('students neither hear nor see the hands of others', (tester) async {
    final (room, ringer) = await open(tester, teacher: false);
    room.raise('student_7', 'سارة');
    await tester.pump();
    expect(ringer.rings, 0);
    expect(find.byKey(banner), findsNothing);
    await close(tester);
  });

  testWidgets('the banner fits the narrowest phones', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: RaisedHandBanner(
            hands: [
              for (var i = 0; i < 12; i++)
                HandRaiseRequest(
                  participantIdentity: 'student_$i',
                  participantName: 'عبد الرحمن بن عبد القادر بوزيد',
                  timestamp: DateTime(2026),
                ),
            ],
            onOpenMic: () {},
            onShowAll: () {},
            onDismiss: () {},
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
  });

  test('ten hands at once or one restless student do not become an alarm', () {
    var now = DateTime(2026);
    final bell = HandRaiseBell(clock: () => now);
    expect(bell.shouldRing('a'), isTrue);
    expect(bell.shouldRing('b'), isFalse);
    now = now.add(const Duration(seconds: 4));
    expect(bell.shouldRing('a'), isFalse);
    expect(bell.shouldRing('b'), isTrue);
    now = now.add(const Duration(seconds: 16));
    expect(bell.shouldRing('a'), isTrue);
  });

  testWidgets('a long chat message stays entirely visible while it is written', (tester) async {
    final (room, _) = await open(tester, teacher: false);
    toggleChat(tester);
    await tester.pump();
    final oneLine = tester.getSize(find.byKey(input)).height;

    const long = 'أستاذ لم أفهم الجزء الأخير من الدرس هل يمكنك إعادة شرح المثال الثاني من فضلك';
    await tester.enterText(find.byKey(input), long);
    await tester.pump();
    expect(tester.getSize(find.byKey(input)).height, greaterThan(oneLine));
    final editable = tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
    expect(editable.maxScrollExtent, 0, reason: 'no part of the text is scrolled out of view');
    expect(tester.widget<TextField>(find.byKey(input)).textDirection, TextDirection.rtl);

    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(room.sent, [long]);
    expect(tester.getSize(find.byKey(input)).height, oneLine);

    await tester.enterText(find.byKey(input), 'Bonjour');
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(input)).textDirection, TextDirection.ltr);
    await close(tester);
  });

  testWidgets('the chat fits what a sideways phone leaves above the keyboard', (tester) async {
    final room = _Room(teacher: true);
    addTearDown(room.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: SizedBox(
            width: 340,
            height: 190,
            child: ClassroomChatPanel(controller: room, currentUserName: 'ليلى', currentUserRole: 'student', onClose: () {}),
          ),
        ),
      ),
    ));
    await tester.enterText(find.byKey(input), 'سؤال طويل جدا ' * 20);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('opening the chat and the keyboard keeps the same class running underneath', (tester) async {
    final (room, _) = await open(tester, teacher: true);
    room.stage = ClassroomStageMode.whiteboard;
    room.raise('student_1', 'x');
    await tester.pump();
    final board = tester.state(find.byType(InteractiveWhiteboardCanvas));

    toggleChat(tester);
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pump();
    await tester.enterText(find.byKey(input), 'مرحبا');
    await tester.pump();

    expect(tester.state(find.byType(InteractiveWhiteboardCanvas)), same(board), reason: 'the stage is not rebuilt');
    expect(room.videoPauses, 0, reason: 'the video is never paused');
    await close(tester);
  });
}
