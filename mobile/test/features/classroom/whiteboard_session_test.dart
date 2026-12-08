import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/whiteboard_stroke_entity.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';
import 'package:pindo_future_mobile/features/classroom/services/whiteboard_session.dart';

WhiteboardStrokeEntity stroke(
  String id, {
  int page = 0,
  WhiteboardTool tool = WhiteboardTool.pen,
  int points = 2,
  DateTime? at,
}) {
  return WhiteboardStrokeEntity(
    id: id,
    tool: tool,
    colorValue: 0xFF0F172A,
    strokeWidth: 4,
    points: [
      for (var i = 0; i < points; i++)
        // A wavy line so simplification keeps most points.
        WhiteboardPoint(x: (i / (points + 1)).clamp(0, 1).toDouble(), y: i.isEven ? 0.2 : 0.8),
    ],
    authorIdentity: 'teacher_1',
    authorName: 'Teacher',
    timestamp: at ?? DateTime(2026, 12, 8, 10, 0, 0).add(Duration(milliseconds: id.hashCode & 0xffff)),
    page: page,
  );
}

/// Teacher board wired to a student board through the same messages the data channel carries.
class _Pair {
  _Pair() {
    teacher.sender = (payload, {required reliable, to}) async {
      final wire = jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;
      sent.add(wire);
      bytes.add(utf8.encode(jsonEncode(payload)).length);
      student.handleMessage(wire);
    };
  }

  final teacher = WhiteboardSession();
  final student = WhiteboardSession();
  final sent = <Map<String, dynamic>>[];
  final bytes = <int>[];

  List<String> ids(WhiteboardSession s) => s.strokes.map((e) => e.id).toList();
}

void main() {
  group('WhiteboardSession', () {
    test('strokes, removals and clears reach students; undo/redo stay in sync', () async {
      final pair = _Pair();
      await pair.teacher.commitStroke(stroke('a'));
      await pair.teacher.commitStroke(stroke('b'));
      expect(pair.ids(pair.student), pair.ids(pair.teacher));

      await pair.teacher.undo();
      expect(pair.ids(pair.teacher), ['a']);
      expect(pair.ids(pair.student), ['a']);

      await pair.teacher.redo();
      expect(pair.student.strokes, hasLength(2));

      await pair.teacher.clearPage();
      expect(pair.student.strokes, isEmpty);
      await pair.teacher.undo(); // undo the clear
      expect(pair.ids(pair.student)..sort(), ['a', 'b']);
    });

    test('a new stroke drops the redo stack', () async {
      final pair = _Pair();
      await pair.teacher.commitStroke(stroke('a'));
      await pair.teacher.undo();
      expect(pair.teacher.canRedo(), isTrue);
      await pair.teacher.commitStroke(stroke('b'));
      expect(pair.teacher.canRedo(), isFalse);
    });

    test('annotation layer has its own undo history and never mixes with pages', () async {
      final pair = _Pair();
      await pair.teacher.commitStroke(stroke('board'));
      await pair.teacher.commitStroke(stroke('ink', page: kAnnotationLayerPage));

      await pair.teacher.undo(); // whiteboard undo skips the annotation stroke
      expect(pair.ids(pair.teacher), ['ink']);
      expect(pair.teacher.canUndo(annotation: true), isTrue);
      await pair.teacher.undo(annotation: true);
      expect(pair.teacher.strokes, isEmpty);
      expect(pair.student.strokes, isEmpty);
    });

    test('pages and paper style follow the teacher', () async {
      final pair = _Pair();
      await pair.teacher.addPage();
      await pair.teacher.setBackground(WhiteboardBackground.chalk);
      await pair.teacher.commitStroke(stroke('p2', page: 1));

      expect(pair.student.page, 1);
      expect(pair.student.pageCount, 2);
      expect(pair.student.background, WhiteboardBackground.chalk);
      expect(pair.student.strokesOnPage(1).single.id, 'p2');

      await pair.teacher.goToPage(0);
      expect(pair.student.page, 0);
    });

    test('a late joiner gets the full board in packets that each fit the data channel', () async {
      final teacher = WhiteboardSession();
      for (var i = 0; i < 120; i++) {
        await teacher.commitStroke(stroke('s$i', points: 120, page: i % 3));
      }
      await teacher.setBackground(WhiteboardBackground.lines);

      final payloads = teacher.buildSyncPayloads();
      expect(payloads.length, greaterThan(1), reason: 'a full board must be split');
      for (final p in payloads) {
        expect(utf8.encode(jsonEncode(p)).length, lessThanOrEqualTo(WhiteboardSession.maxPayloadBytes + 64));
      }

      final student = WhiteboardSession();
      student.handleMessage({'type': 'whiteboard_stroke', 'stroke': stroke('stale').toJson()});
      for (final p in payloads) {
        student.handleMessage(jsonDecode(jsonEncode(p)) as Map<String, dynamic>);
      }
      expect(student.strokes.map((s) => s.id).toSet(), teacher.strokes.map((s) => s.id).toSet());
      expect(student.pageCount, 3);
      expect(student.background, WhiteboardBackground.lines);
    });

    test('long freehand strokes are simplified and split so no packet is too big', () {
      final straight = stroke('line', points: 2).copyWith(points: [
        for (var i = 0; i <= 500; i++) WhiteboardPoint(x: i / 500, y: 0.5),
      ]);
      final simplified = WhiteboardSession.prepareForWire(straight);
      expect(simplified.single.points, hasLength(2), reason: 'a straight line needs only its ends');

      final wavy = stroke('wave', points: 1500);
      final parts = WhiteboardSession.prepareForWire(wavy);
      expect(parts.length, greaterThan(1));
      expect(parts.first.id, 'wave');
      for (var i = 0; i < parts.length; i++) {
        expect(parts[i].points.length, lessThanOrEqualTo(WhiteboardSession.maxPointsPerStroke));
        if (i > 0) expect(parts[i].points.first, parts[i - 1].points.last, reason: 'parts join without a gap');
        expect(utf8.encode(jsonEncode({'type': 'whiteboard_stroke', 'stroke': parts[i].toJson()})).length,
            lessThan(WhiteboardSession.maxPayloadBytes));
      }
    });

    test('stroke eraser removal is one undoable step', () async {
      final pair = _Pair();
      await pair.teacher.commitStroke(stroke('a'));
      await pair.teacher.commitStroke(stroke('b'));
      await pair.teacher.removeStrokes(['a', 'b']);
      expect(pair.student.strokes, isEmpty);
      await pair.teacher.undo();
      expect(pair.student.strokes, hasLength(2));
    });

    test('live strokes stream to students and are replaced by the final stroke', () async {
      final pair = _Pair();
      await pair.teacher.sendLive(
        id: 'live1',
        tool: WhiteboardTool.pen,
        colorValue: 0xFF000000,
        strokeWidth: 4,
        page: 0,
        filled: false,
        points: const [WhiteboardPoint(x: 0.1, y: 0.1)],
        replace: true,
      );
      await pair.teacher.sendLive(
        id: 'live1',
        tool: WhiteboardTool.pen,
        colorValue: 0xFF000000,
        strokeWidth: 4,
        page: 0,
        filled: false,
        points: const [WhiteboardPoint(x: 0.2, y: 0.2), WhiteboardPoint(x: 0.3, y: 0.2)],
        replace: false,
      );
      expect(pair.student.live.strokes.single.points, hasLength(3));
      expect(pair.sent.where((m) => m['type'] == 'whiteboard_live'), hasLength(2));

      await pair.teacher.commitStroke(stroke('live1'));
      expect(pair.student.live.isEmpty, isTrue);
      expect(pair.student.strokes.single.id, 'live1');
    });

    test('a laser trail disappears on its own when its end packet is lost', () {
      var now = DateTime(2026, 12, 8, 10);
      final feed = WhiteboardLiveFeed(clock: () => now);
      addTearDown(feed.dispose);
      feed.apply({
        'id': 'laser',
        'tool': 'laserPointer',
        'points': [
          {'x': 0.5, 'y': 0.5},
        ],
        'replace': true,
      });
      expect(feed.isEmpty, isFalse);
      now = now.add(const Duration(seconds: 3));
      feed.sweep();
      expect(feed.isEmpty, isTrue);
    });

    test('legacy messages from older apps still work', () {
      final student = WhiteboardSession();
      student.handleMessage({'type': 'whiteboard_stroke', 'stroke': stroke('x').toJson()});
      student.handleMessage({'type': 'whiteboard_undo'});
      expect(student.strokes, isEmpty);
      student.handleMessage({'type': 'whiteboard_stroke', 'stroke': stroke('y', page: 1).toJson()});
      student.handleMessage({'type': 'whiteboard_clear'});
      expect(student.strokes, isEmpty);
      expect(student.handleMessage({'type': 'chat_message'}), isFalse);
    });

    test('stroke JSON keeps old snapshots readable and carries page and fill', () {
      final s = WhiteboardStrokeEntity.fromJson({
        'id': 'old',
        'tool': 'unknownFutureTool',
        'color_value': 0xFF000000,
        'stroke_width': 3,
        'points': [
          {'x': 0.1, 'y': 0.2},
        ],
        'author_identity': 'a',
        'author_name': 'b',
        'timestamp': '2026-10-01T10:00:00Z',
      });
      expect(s.tool, WhiteboardTool.pen);
      expect(s.page, 0);
      expect(s.filled, isFalse);

      final round = WhiteboardStrokeEntity.fromJson(
          stroke('n', page: 2, tool: WhiteboardTool.triangle).copyWith().toJson()..['filled'] = true);
      expect(round.page, 2);
      expect(round.tool, WhiteboardTool.triangle);
      expect(round.filled, isTrue);
    });
  });

  group('Screen share errors', () {
    test('are classified into clear Arabic messages', () {
      expect(LiveKitRoomService.classifyScreenShareError('NotAllowedError: Permission denied'),
          ScreenShareErrorKind.cancelled);
      expect(LiveKitRoomService.classifyScreenShareError('NotAllowedError: Permission denied by system'),
          ScreenShareErrorKind.systemBlocked);
      expect(LiveKitRoomService.classifyScreenShareError('NotSupportedError'), ScreenShareErrorKind.unsupported);
      expect(LiveKitRoomService.classifyScreenShareError('TimeoutException after 0:00:25'),
          ScreenShareErrorKind.network);
      expect(LiveKitRoomService.classifyScreenShareError(StateError('boom')), ScreenShareErrorKind.unknown);
      expect(LiveKitRoomService.screenShareErrorMessage('NotAllowedError'), contains('إلغاء'));
    });
  });
}
