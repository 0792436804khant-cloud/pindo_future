import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/data/models/whiteboard_snapshot_model.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/room_connection_details.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/whiteboard_snapshot_entity.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/whiteboard_stroke_entity.dart';
import 'package:pindo_future_mobile/features/classroom/domain/repositories/classroom_repository.dart';
import 'package:pindo_future_mobile/features/classroom/domain/repositories/whiteboard_repository.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/get_room_token_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/get_whiteboard_snapshots_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/save_whiteboard_snapshot_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/controllers/classroom_controller.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/interactive_whiteboard_canvas.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';

class FakeWhiteboardRepository implements WhiteboardRepository {
  final List<WhiteboardSnapshotEntity> storedSnapshots = [];

  @override
  Future<WhiteboardSnapshotEntity> saveSnapshot({
    required String sessionId,
    required String title,
    required List<WhiteboardStrokeEntity> strokes,
    String? token,
  }) async {
    final newSnap = WhiteboardSnapshotEntity(
      id: storedSnapshots.length + 1,
      sessionId: sessionId,
      snapshotTitle: title,
      version: storedSnapshots.length + 1,
      strokeCount: strokes.length,
      authorName: 'Instructor Demo',
      vectorData: List.from(strokes),
      createdAt: DateTime.now(),
    );
    storedSnapshots.add(newSnap);
    return newSnap;
  }

  @override
  Future<WhiteboardSnapshotEntity?> getLatestSnapshot({
    required String sessionId,
    String? token,
  }) async {
    return storedSnapshots.isNotEmpty ? storedSnapshots.last : null;
  }

  @override
  Future<List<WhiteboardSnapshotEntity>> getSnapshotHistory({
    required String sessionId,
    String? token,
  }) async {
    return List.from(storedSnapshots.reversed);
  }
}

class FakeGetRoomTokenUseCase extends GetRoomTokenUseCase {
  FakeGetRoomTokenUseCase() : super(FakeClassroomRepository());
}

class FakeClassroomRepository implements ClassroomRepository {
  @override
  Future<RoomConnectionDetails> getRoomToken({
    required String sessionId,
    String? participantName,
  }) async {
    return const RoomConnectionDetails(
      serverUrl: 'wss://livekit.demo.pindo.com',
      token: 'fake_jwt_token',
      sessionId: 'ses_1',
      role: 'teacher',
      identity: 'user_1',
      canPublish: true,
      canSubscribe: true,
      expiresIn: 3600,
    );
  }
}

void main() {
  group('Whiteboard Domain & Data Tests', () {
    test('WhiteboardStrokeEntity serializes and parses coordinateSystem and laserPointer', () {
      final stroke = WhiteboardStrokeEntity(
        id: 'stk_axes_1',
        tool: WhiteboardTool.coordinateSystem,
        colorValue: 0xFF2563EB,
        strokeWidth: 3.0,
        points: const [
          WhiteboardPoint(x: 0.2, y: 0.2),
          WhiteboardPoint(x: 0.8, y: 0.8),
        ],
        authorIdentity: 'TEA_01',
        authorName: 'Prof. Karim',
        timestamp: DateTime(2026, 10, 24, 12, 0, 0),
      );

      final json = stroke.toJson();
      expect(json['tool'], 'coordinateSystem');
      expect(json['color_value'], 0xFF2563EB);
      expect(json['points'], hasLength(2));

      final parsed = WhiteboardStrokeEntity.fromJson(json);
      expect(parsed.tool, WhiteboardTool.coordinateSystem);
      expect(parsed.id, 'stk_axes_1');
      expect(parsed.authorName, 'Prof. Karim');

      // Test laserPointer tool
      final laserJson = {
        'id': 'stk_laser_1',
        'tool': 'laserPointer',
        'color_value': 0xFFEF4444,
        'stroke_width': 5.0,
        'points': [{'x': 0.5, 'y': 0.5}],
        'author_identity': 'TEA_01',
        'author_name': 'Prof. Karim',
        'timestamp': '2026-10-24T12:00:00.000Z',
      };
      final laserStroke = WhiteboardStrokeEntity.fromJson(laserJson);
      expect(laserStroke.tool, WhiteboardTool.laserPointer);
    });

    test('WhiteboardSnapshotModel parses backend JSON payload correctly', () {
      final jsonPayload = {
        'id': 42,
        'session_id': 'SES_BAC_MATH_01',
        'snapshot_title': 'Derivatives & Polynomials Slide 1',
        'version': 3,
        'stroke_count': 12,
        'thumbnail_url': 'https://storage.pindofuture.com/thumb42.jpg',
        'author': {
          'id': 5,
          'name': 'Maitre Ahmed',
          'role': 'teacher',
        },
        'vector_data': [
          {
            'id': 'stk_1',
            'tool': 'pen',
            'color_value': 0xFF0D9488,
            'stroke_width': 4.0,
            'points': [{'x': 0.1, 'y': 0.1}],
            'author_identity': 'TEA_05',
            'author_name': 'Maitre Ahmed',
            'timestamp': '2026-10-24T12:00:00.000Z',
          }
        ],
        'created_at': '2026-10-24T12:15:00.000Z',
      };

      final model = WhiteboardSnapshotModel.fromJson(jsonPayload);
      expect(model.id, 42);
      expect(model.snapshotTitle, 'Derivatives & Polynomials Slide 1');
      expect(model.version, 3);
      expect(model.strokeCount, 12);
      expect(model.authorName, 'Maitre Ahmed');
      expect(model.vectorData, hasLength(1));
      expect(model.vectorData.first.tool, WhiteboardTool.pen);
    });
  });

  group('InteractiveWhiteboardCanvas Widget Tests', () {
    late FakeWhiteboardRepository fakeRepo;
    late ClassroomController controller;

    setUp(() {
      fakeRepo = FakeWhiteboardRepository();
      controller = ClassroomController(
        getRoomTokenUseCase: FakeGetRoomTokenUseCase(),
        roomService: LiveKitRoomService(),
        saveWhiteboardSnapshotUseCase: SaveWhiteboardSnapshotUseCase(fakeRepo),
        getWhiteboardSnapshotsUseCase: GetWhiteboardSnapshotsUseCase(fakeRepo),
      );
    });

    Widget host({required bool teacher, String? sessionId}) => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1000,
              height: 640,
              child: InteractiveWhiteboardCanvas(
                controller: controller,
                isTeacher: teacher,
                sessionId: sessionId,
              ),
            ),
          ),
        );

    testWidgets('Teacher sees the full toolbar, pages, zoom and notes controls', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(teacher: true));
      await tester.pumpAndSettle();

      expect(find.byType(CustomPaint), findsWidgets);
      for (final icon in [
        Icons.pan_tool_alt_outlined, // hand / pan
        Icons.edit, // pen
        Icons.brush, // highlighter
        Icons.crop_square, // shapes (last used)
        Icons.text_fields, // text
        Icons.flare, // laser
        Icons.auto_fix_normal, // eraser
        Icons.undo_rounded,
        Icons.redo_rounded,
        Icons.note_add_outlined, // new page
        Icons.collections_bookmark_outlined,
        Icons.bookmark_add,
      ]) {
        expect(find.byIcon(icon), findsOneWidget, reason: '$icon');
      }
      expect(find.text('صفحة 1 من 1'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets('Toolbar and page controls sit in strips around the board, never on it', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(teacher: true));
      await tester.pumpAndSettle();

      final board = tester.getRect(find.byKey(const ValueKey('whiteboard_board')));
      final toolbar = tester.getRect(find.byKey(const ValueKey('whiteboard_toolbar_strip')));
      final bottom = tester.getRect(find.byKey(const ValueKey('whiteboard_bottom_strip')));
      expect(toolbar.bottom, lessThanOrEqualTo(board.top));
      expect(bottom.top, greaterThanOrEqualTo(board.bottom));
    });

    testWidgets('Hiding the tools gives the board the whole stage and leaves a draggable handle', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(teacher: true));
      await tester.pumpAndSettle();
      final before = tester.getRect(find.byKey(const ValueKey('whiteboard_board')));

      await tester.tap(find.byIcon(Icons.unfold_less_rounded));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('whiteboard_toolbar_strip')), findsNothing);
      expect(find.byKey(const ValueKey('whiteboard_bottom_strip')), findsNothing);
      final after = tester.getRect(find.byKey(const ValueKey('whiteboard_board')));
      expect(after.height, greaterThan(before.height));

      final handle = find.byKey(const ValueKey('whiteboard_floating_tools'));
      final start = tester.getTopLeft(handle);
      await tester.drag(find.byIcon(Icons.drag_indicator_rounded), const Offset(300, 200));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(handle), isNot(start));

      // One tap brings the tools back.
      await tester.tap(find.byIcon(Icons.unfold_more_rounded));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('whiteboard_toolbar_strip')), findsOneWidget);
    });

    testWidgets('Drawing on the board commits one normalized stroke on the current page', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(teacher: true));
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(InteractiveWhiteboardCanvas));
      final gesture = await tester.startGesture(center);
      for (var i = 1; i <= 10; i++) {
        await gesture.moveTo(center + Offset(i * 12.0, i * 6.0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();

      final strokes = controller.whiteboard.strokes;
      expect(strokes, hasLength(1));
      expect(strokes.single.tool, WhiteboardTool.pen);
      expect(strokes.single.page, 0);
      expect(strokes.single.points.length, greaterThanOrEqualTo(2));
      for (final p in strokes.single.points) {
        expect(p.x, inInclusiveRange(0, 1));
        expect(p.y, inInclusiveRange(0, 1));
      }
      expect(controller.whiteboard.canUndo(), isTrue);

      // Undo and redo from the toolbar.
      await tester.tap(find.byIcon(Icons.undo_rounded));
      await tester.pump();
      expect(controller.whiteboard.strokes, isEmpty);
      await tester.tap(find.byIcon(Icons.redo_rounded));
      await tester.pump();
      expect(controller.whiteboard.strokes, hasLength(1));
    });

    testWidgets('New page button opens a blank page and the stroke stays on page 1', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(teacher: true));
      await tester.pumpAndSettle();
      await controller.whiteboard.commitStroke(WhiteboardStrokeEntity(
        id: 's1',
        tool: WhiteboardTool.pen,
        colorValue: 0xFF000000,
        strokeWidth: 4,
        points: const [WhiteboardPoint(x: 0.1, y: 0.1), WhiteboardPoint(x: 0.3, y: 0.3)],
        authorIdentity: 't',
        authorName: 't',
        timestamp: DateTime(2026),
      ));

      await tester.tap(find.byIcon(Icons.note_add_outlined));
      await tester.pumpAndSettle();
      expect(find.text('صفحة 2 من 2'), findsOneWidget);
      expect(controller.whiteboard.strokesOnPage(1), isEmpty);
      expect(controller.whiteboard.strokesOnPage(0), hasLength(1));
    });

    testWidgets('Tapping saved boards opens the history sheet', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fakeRepo.storedSnapshots.add(
        WhiteboardSnapshotEntity(
          id: 1,
          sessionId: 'SES_DEMO',
          snapshotTitle: 'BAC Math Functions Intro',
          version: 1,
          strokeCount: 8,
          authorName: 'Prof. Amine',
          vectorData: const [],
          createdAt: DateTime.now(),
        ),
      );

      await tester.pumpWidget(host(teacher: true, sessionId: 'SES_DEMO'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.collections_bookmark_outlined));
      await tester.pumpAndSettle();

      expect(find.text('السبورات المحفوظة'), findsOneWidget);
      expect(find.text('BAC Math Functions Intro'), findsOneWidget);
      expect(find.text('v1'), findsOneWidget);
    });

    testWidgets('Student view is read-only with the live badge and page indicator', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(teacher: false));
      await tester.pumpAndSettle();

      expect(find.text('السبورة مباشرة • الأستاذ يكتب'), findsOneWidget);
      expect(find.text('صفحة 1 من 1'), findsOneWidget);
      expect(find.byIcon(Icons.crop_square), findsNothing);
      expect(find.byIcon(Icons.bookmark_add), findsNothing);
      expect(find.byIcon(Icons.note_add_outlined), findsNothing);
      expect(find.byIcon(Icons.collections_bookmark_outlined), findsOneWidget);

      // Teacher moved to page 2: the student follows.
      controller.whiteboard.handleMessage({'type': 'whiteboard_board', 'page': 1, 'page_count': 2, 'background': 'dark'});
      await tester.pump();
      expect(find.text('صفحة 2 من 2'), findsOneWidget);
    });

    testWidgets('Renderer paints every tool without throwing', (tester) async {
      final strokes = [
        for (final tool in WhiteboardTool.values)
          WhiteboardStrokeEntity(
            id: 'stk_${tool.name}',
            tool: tool,
            colorValue: 0xFF2563EB,
            strokeWidth: tool == WhiteboardTool.text ? 32 : 4,
            points: const [
              WhiteboardPoint(x: 0.1, y: 0.1),
              WhiteboardPoint(x: 0.5, y: 0.3),
              WhiteboardPoint(x: 0.9, y: 0.9),
            ],
            text: tool == WhiteboardTool.text ? 'دالة f(x)' : null,
            filled: tool.canFill,
            authorIdentity: 'TEA_01',
            authorName: 'Teacher',
            timestamp: DateTime.now(),
          ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomPaint(
              size: const Size(800, 450),
              painter: _AllStrokesPainter(strokes),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}

class _AllStrokesPainter extends CustomPainter {
  _AllStrokesPainter(this.strokes);

  final List<WhiteboardStrokeEntity> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(Offset.zero & size, Paint());
    for (final s in strokes) {
      WhiteboardStrokeRenderer.paint(
        canvas,
        size,
        tool: s.tool,
        color: Color(s.colorValue),
        width: s.strokeWidth,
        points: s.points,
        filled: s.filled,
        text: s.text,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
