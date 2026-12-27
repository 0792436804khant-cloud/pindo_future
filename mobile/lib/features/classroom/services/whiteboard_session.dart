import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../domain/entities/whiteboard_stroke_entity.dart';

/// Paper style of the whiteboard; chosen by the teacher and mirrored on every student screen.
enum WhiteboardBackground { grid, plain, lines, dots, dark, chalk }

extension WhiteboardBackgroundX on WhiteboardBackground {
  bool get isDark => this == WhiteboardBackground.dark || this == WhiteboardBackground.chalk;

  int get paperColor => switch (this) {
        WhiteboardBackground.dark => 0xFF1E293B,
        WhiteboardBackground.chalk => 0xFF1F3B2D,
        _ => 0xFFFDFDFB,
      };

  String get label => switch (this) {
        WhiteboardBackground.grid => 'مربعات',
        WhiteboardBackground.plain => 'أبيض',
        WhiteboardBackground.lines => 'سطور',
        WhiteboardBackground.dots => 'نقاط',
        WhiteboardBackground.dark => 'داكن',
        WhiteboardBackground.chalk => 'سبورة خضراء',
      };

  static WhiteboardBackground fromName(String? name) {
    for (final b in WhiteboardBackground.values) {
      if (b.name == name) return b;
    }
    return WhiteboardBackground.grid;
  }
}

/// Sends one whiteboard message to the room. [to] limits it to some participants (late joiners).
typedef WhiteboardSender = Future<void> Function(
  Map<String, dynamic> payload, {
  required bool reliable,
  List<String>? to,
});

/// A stroke the teacher is still drawing, streamed to students before the pen is lifted.
class WhiteboardLiveStroke {
  WhiteboardLiveStroke({
    required this.id,
    required this.tool,
    required this.colorValue,
    required this.strokeWidth,
    required this.page,
    required this.filled,
    required this.points,
    required this.updatedAt,
  });

  final String id;
  final WhiteboardTool tool;
  final int colorValue;
  final double strokeWidth;
  final int page;
  final bool filled;
  final List<WhiteboardPoint> points;
  DateTime updatedAt;
}

/// In-progress strokes received from the teacher. Separate from the board so the many small
/// live updates repaint only the live layer, never the whole classroom screen.
class WhiteboardLiveFeed extends ChangeNotifier {
  WhiteboardLiveFeed({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, WhiteboardLiveStroke> _strokes = {};
  Timer? _sweeper;
  bool _disposed = false;

  /// A live stroke nobody updated for this long is dropped (lost "end" packet, laser trail).
  static const Duration staleAfter = Duration(milliseconds: 1600);

  Iterable<WhiteboardLiveStroke> get strokes => _strokes.values;
  bool get isEmpty => _strokes.isEmpty;

  /// Moves only when an eraser being dragged changes: the finished ink is repainted for those
  /// alone, not each time the teacher's pen advances.
  Listenable get erasers => _erasers;
  final ValueNotifier<int> _erasers = ValueNotifier(0);
  bool _hadEraser = false;

  void apply(Map<String, dynamic> data) {
    final id = data['id'] as String?;
    if (id == null) return;
    final points = (data['points'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((p) => WhiteboardPoint.fromJson(Map<String, dynamic>.from(p)))
        .toList();
    final replace = data['replace'] == true;
    final existing = _strokes[id];
    if (existing == null || replace) {
      WhiteboardTool tool;
      try {
        tool = WhiteboardTool.values.byName(data['tool'] as String? ?? 'pen');
      } catch (_) {
        tool = WhiteboardTool.pen;
      }
      _strokes[id] = WhiteboardLiveStroke(
        id: id,
        tool: tool,
        colorValue: (data['color_value'] as num?)?.toInt() ?? 0xFF0F172A,
        strokeWidth: (data['stroke_width'] as num?)?.toDouble() ?? 4,
        page: (data['page'] as num?)?.toInt() ?? 0,
        filled: data['filled'] == true,
        points: points,
        updatedAt: _clock(),
      );
    } else {
      existing.points.addAll(points);
      existing.updatedAt = _clock();
    }
    _scheduleSweep();
    _notify();
  }

  void remove(String id) {
    if (_strokes.remove(id) != null) _notify();
  }

  void clear() {
    if (_strokes.isEmpty) return;
    _strokes.clear();
    _notify();
  }

  @visibleForTesting
  void sweep() {
    final now = _clock();
    final before = _strokes.length;
    _strokes.removeWhere((_, s) => now.difference(s.updatedAt) > staleAfter);
    if (_strokes.length != before) _notify();
    if (_strokes.isEmpty) {
      _sweeper?.cancel();
      _sweeper = null;
    }
  }

  void _scheduleSweep() {
    _sweeper ??= Timer.periodic(const Duration(milliseconds: 400), (_) => sweep());
  }

  void _notify() {
    if (_disposed) return;
    final hasEraser = _strokes.values.any((s) => s.tool == WhiteboardTool.eraser);
    // Also once more after the last one left, to take its trace away.
    if (hasEraser || _hadEraser) _erasers.value++;
    _hadEraser = hasEraser;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sweeper?.cancel();
    _erasers.dispose();
    super.dispose();
  }
}

class _BoardAction {
  _BoardAction.add(this.strokes) : isAdd = true;
  _BoardAction.remove(this.strokes) : isAdd = false;

  final bool isAdd;
  final List<WhiteboardStrokeEntity> strokes;

  bool get isAnnotation => strokes.isNotEmpty && strokes.first.page == kAnnotationLayerPage;
}

/// The live whiteboard: strokes, pages, paper style and undo/redo, plus the data-channel
/// protocol that keeps every student's board identical to the teacher's.
///
/// Wire messages (topic `whiteboard`, JSON):
/// - `whiteboard_stroke` {stroke} / `whiteboard_strokes` {strokes}: strokes added
/// - `whiteboard_remove` {ids}: strokes removed (undo, stroke eraser)
/// - `whiteboard_clear` {page?}: one page (or everything, legacy) cleared
/// - `whiteboard_board` {page, page_count, background}: page / paper changed
/// - `whiteboard_sync` {reset, strokes, page?, page_count?, background?}: full state, chunked
/// - `whiteboard_live` (lossy) {id, tool, ..., points, replace?}: stroke being drawn
/// - `whiteboard_live_end` (lossy) {id}: live stroke finished without a stroke (laser)
/// - `whiteboard_undo`: legacy, removes the last stroke
class WhiteboardSession extends ChangeNotifier {
  WhiteboardSession({this.sender, DateTime Function()? clock}) : live = WhiteboardLiveFeed(clock: clock);

  WhiteboardSender? sender;
  final WhiteboardLiveFeed live;

  /// The stroke being drawn on this device. The board widget shows it by itself; it is kept here
  /// so the class recording shows the writing as it happens, not only once the pen is lifted.
  final ValueNotifier<WhiteboardStrokeEntity?> drawing = ValueNotifier(null);

  /// Width / height of the area in which this teacher writes over the video (screen pen).
  double penAreaAspect = 16 / 9;

  /// LiveKit reliable data packets must stay small; larger states are split into chunks.
  static const int maxPayloadBytes = 12000;

  /// Freehand strokes longer than this many points are split into consecutive strokes.
  static const int maxPointsPerStroke = 400;

  final List<WhiteboardStrokeEntity> _strokes = [];
  final List<_BoardAction> _undo = [];
  final List<_BoardAction> _redo = [];
  int _page = 0;
  int _pageCount = 1;
  WhiteboardBackground _background = WhiteboardBackground.grid;
  int _revision = 0;
  bool _disposed = false;

  List<WhiteboardStrokeEntity> get strokes => List.unmodifiable(_strokes);
  int get page => _page;
  int get pageCount => _pageCount;
  WhiteboardBackground get background => _background;

  /// Bumped on every change of the committed drawing: painters repaint only when it moves.
  int get revision => _revision;

  bool canUndo({bool annotation = false}) => _undo.any((a) => a.isAnnotation == annotation);
  bool canRedo({bool annotation = false}) => _redo.any((a) => a.isAnnotation == annotation);

  Iterable<WhiteboardStrokeEntity> strokesOnPage(int page) => _strokes.where((s) => s.page == page);

  // ---------------------------------------------------------------- local edits (teacher)

  /// Adds a finished stroke drawn locally and sends it to the class.
  Future<void> commitStroke(WhiteboardStrokeEntity stroke) async {
    final parts = prepareForWire(stroke);
    if (parts.isEmpty) return;
    for (final s in parts) {
      _insert(s);
    }
    _record(_BoardAction.add(parts));
    _changed();
    live.remove(stroke.id);
    await _sendStrokes(parts);
  }

  /// Removes strokes (stroke eraser) as one undoable step.
  Future<void> removeStrokes(Iterable<String> ids) async {
    final idSet = ids.toSet();
    final removed = _strokes.where((s) => idSet.contains(s.id)).toList();
    if (removed.isEmpty) return;
    _strokes.removeWhere((s) => idSet.contains(s.id));
    _record(_BoardAction.remove(removed));
    _changed();
    await _sendRemove(removed.map((s) => s.id).toList());
  }

  /// Clears one page (default: the current one) as one undoable step.
  Future<void> clearPage({int? page}) async {
    final target = page ?? _page;
    final removed = _strokes.where((s) => s.page == target).toList();
    if (removed.isEmpty) return;
    _strokes.removeWhere((s) => s.page == target);
    _record(_BoardAction.remove(removed));
    _changed();
    await _send({'type': 'whiteboard_clear', 'page': target});
  }

  Future<void> undo({bool annotation = false}) async {
    final index = _undo.lastIndexWhere((a) => a.isAnnotation == annotation);
    if (index < 0) return;
    final action = _undo.removeAt(index);
    _redo.add(action);
    await _applyInverse(action);
  }

  Future<void> redo({bool annotation = false}) async {
    final index = _redo.lastIndexWhere((a) => a.isAnnotation == annotation);
    if (index < 0) return;
    final action = _redo.removeAt(index);
    _undo.add(action);
    await _apply(action);
  }

  Future<void> goToPage(int page) async {
    final target = page.clamp(0, _pageCount - 1);
    if (target == _page) return;
    _page = target;
    _changed();
    await _sendBoard();
  }

  /// Adds a blank page after the last one and opens it.
  Future<void> addPage() async {
    _pageCount += 1;
    _page = _pageCount - 1;
    _changed();
    await _sendBoard();
  }

  Future<void> setBackground(WhiteboardBackground background) async {
    if (background == _background) return;
    _background = background;
    _changed();
    await _sendBoard();
  }

  /// Replaces the whole board (restoring a saved snapshot); history starts over.
  Future<void> replaceAll(List<WhiteboardStrokeEntity> strokes) async {
    _strokes
      ..clear()
      ..addAll(strokes);
    _sortStrokes();
    _undo.clear();
    _redo.clear();
    _pageCount = math.max(1, _maxPage() + 1);
    _page = 0;
    _changed();
    for (final payload in buildSyncPayloads()) {
      await _send(payload);
    }
  }

  /// Streams the stroke being drawn (lossy; the final stroke always follows reliably).
  Future<void> sendLive({
    required String id,
    required WhiteboardTool tool,
    required int colorValue,
    required double strokeWidth,
    required int page,
    required bool filled,
    required List<WhiteboardPoint> points,
    required bool replace,
  }) async {
    if (points.isEmpty) return;
    await _send(
      {
        'type': 'whiteboard_live',
        'id': id,
        'tool': tool.name,
        'color_value': colorValue,
        'stroke_width': double.parse(strokeWidth.toStringAsFixed(2)),
        'page': page,
        if (filled) 'filled': true,
        if (replace) 'replace': true,
        'points': points.map((p) => p.toJson()).toList(),
      },
      reliable: false,
    );
  }

  Future<void> endLive(String id) => _send({'type': 'whiteboard_live_end', 'id': id}, reliable: false);

  /// Sends the whole board, e.g. to a student who just joined.
  Future<void> broadcastFullState({List<String>? to}) async {
    for (final payload in buildSyncPayloads()) {
      await _send(payload, to: to);
    }
  }

  /// Forgets everything (left the room).
  void reset() {
    if (_disposed) return; // Leaving finishes after the screen is gone.
    _strokes.clear();
    _undo.clear();
    _redo.clear();
    _page = 0;
    _pageCount = 1;
    _background = WhiteboardBackground.grid;
    live.clear();
    drawing.value = null;
    _changed();
  }

  // ---------------------------------------------------------------- wire format

  /// Splits the state into messages that each fit in one reliable data packet.
  @visibleForTesting
  List<Map<String, dynamic>> buildSyncPayloads({int maxBytes = maxPayloadBytes}) {
    final header = <String, dynamic>{
      'type': 'whiteboard_sync',
      'reset': true,
      'page': _page,
      'page_count': _pageCount,
      'background': _background.name,
    };
    final chunks = _chunk(_strokes.map((s) => s.toJson()).toList(), maxBytes);
    if (chunks.isEmpty) return [header..['strokes'] = const []];
    return [
      for (var i = 0; i < chunks.length; i++)
        i == 0
            ? ({...header, 'strokes': chunks[i]})
            : {'type': 'whiteboard_sync', 'reset': false, 'strokes': chunks[i]},
    ];
  }

  /// Simplifies a freehand stroke and splits very long ones so each fits in one packet.
  @visibleForTesting
  static List<WhiteboardStrokeEntity> prepareForWire(WhiteboardStrokeEntity stroke) {
    if (stroke.points.isEmpty) return const [];
    if (!stroke.tool.isFreehand) return [stroke];
    final simplified = simplifyPoints(stroke.points, epsilon: 0.0006);
    if (simplified.length <= maxPointsPerStroke) return [stroke.copyWith(points: simplified)];
    final parts = <WhiteboardStrokeEntity>[];
    var start = 0;
    var index = 0;
    while (start < simplified.length - 1 || parts.isEmpty) {
      final end = math.min(start + maxPointsPerStroke, simplified.length);
      parts.add(stroke.copyWith(
        id: index == 0 ? stroke.id : '${stroke.id}_$index',
        points: simplified.sublist(start, end),
      ));
      index++;
      if (end >= simplified.length) break;
      start = end - 1; // overlap one point so the parts join without a gap
    }
    return parts;
  }

  /// Ramer–Douglas–Peucker: drops points that do not change the visible shape.
  static List<WhiteboardPoint> simplifyPoints(List<WhiteboardPoint> points, {required double epsilon}) {
    if (points.length < 3) return List.of(points);
    final keep = List<bool>.filled(points.length, false);
    keep[0] = true;
    keep[points.length - 1] = true;
    final stack = <(int, int)>[(0, points.length - 1)];
    while (stack.isNotEmpty) {
      final (first, last) = stack.removeLast();
      var maxDist = 0.0;
      var index = -1;
      for (var i = first + 1; i < last; i++) {
        final d = _distanceToSegment(points[i], points[first], points[last]);
        if (d > maxDist) {
          maxDist = d;
          index = i;
        }
      }
      if (index != -1 && maxDist > epsilon) {
        keep[index] = true;
        stack
          ..add((first, index))
          ..add((index, last));
      }
    }
    return [
      for (var i = 0; i < points.length; i++)
        if (keep[i]) points[i],
    ];
  }

  static double _distanceToSegment(WhiteboardPoint p, WhiteboardPoint a, WhiteboardPoint b) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final lengthSq = dx * dx + dy * dy;
    if (lengthSq == 0) return math.sqrt(math.pow(p.x - a.x, 2) + math.pow(p.y - a.y, 2));
    final t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSq).clamp(0.0, 1.0);
    final projX = a.x + t * dx;
    final projY = a.y + t * dy;
    return math.sqrt(math.pow(p.x - projX, 2) + math.pow(p.y - projY, 2));
  }

  static int _byteSize(Object value) => utf8.encode(jsonEncode(value)).length;

  static List<List<T>> _chunk<T extends Object>(List<T> items, int maxBytes) {
    final chunks = <List<T>>[];
    var current = <T>[];
    var size = 0;
    for (final item in items) {
      final itemSize = _byteSize(item) + 1;
      if (current.isNotEmpty && size + itemSize > maxBytes) {
        chunks.add(current);
        current = <T>[];
        size = 0;
      }
      current.add(item);
      size += itemSize;
    }
    if (current.isNotEmpty) chunks.add(current);
    return chunks;
  }

  // ---------------------------------------------------------------- remote (students)

  /// Applies a message from the teacher. Returns false when it is not a whiteboard message.
  bool handleMessage(Map<String, dynamic> data) {
    switch (data['type']) {
      case 'whiteboard_stroke':
        final raw = data['stroke'];
        if (raw is Map) {
          final stroke = WhiteboardStrokeEntity.fromJson(Map<String, dynamic>.from(raw));
          _insert(stroke);
          live.remove(stroke.id);
          _changed();
        }
        return true;
      case 'whiteboard_strokes':
        for (final raw in (data['strokes'] as List<dynamic>? ?? const []).whereType<Map>()) {
          final stroke = WhiteboardStrokeEntity.fromJson(Map<String, dynamic>.from(raw));
          _insert(stroke);
          live.remove(stroke.id);
        }
        _changed();
        return true;
      case 'whiteboard_remove':
        final ids = (data['ids'] as List<dynamic>? ?? const []).map((e) => '$e').toSet();
        _strokes.removeWhere((s) => ids.contains(s.id));
        _changed();
        return true;
      case 'whiteboard_clear':
        final page = (data['page'] as num?)?.toInt();
        if (page == null) {
          _strokes.clear();
        } else {
          _strokes.removeWhere((s) => s.page == page);
        }
        live.clear();
        _changed();
        return true;
      case 'whiteboard_undo':
        if (_strokes.isNotEmpty) {
          _strokes.removeLast();
          _changed();
        }
        return true;
      case 'whiteboard_board':
        _applyBoard(data);
        _changed();
        return true;
      case 'whiteboard_sync':
        if (data['reset'] != false) {
          _strokes.clear();
          live.clear();
          _applyBoard(data);
        }
        for (final raw in (data['strokes'] as List<dynamic>? ?? const []).whereType<Map>()) {
          _insert(WhiteboardStrokeEntity.fromJson(Map<String, dynamic>.from(raw)));
        }
        _pageCount = math.max(_pageCount, _maxPage() + 1);
        _changed();
        return true;
      case 'whiteboard_live':
        live.apply(data);
        return true;
      case 'whiteboard_live_end':
        final id = data['id'] as String?;
        if (id != null) live.remove(id);
        return true;
    }
    return false;
  }

  void _applyBoard(Map<String, dynamic> data) {
    final count = (data['page_count'] as num?)?.toInt();
    if (count != null && count > 0) _pageCount = count;
    final page = (data['page'] as num?)?.toInt();
    if (page != null) _page = page.clamp(0, math.max(0, _pageCount - 1));
    if (data.containsKey('background')) {
      _background = WhiteboardBackgroundX.fromName(data['background'] as String?);
    }
  }

  // ---------------------------------------------------------------- internals

  void _record(_BoardAction action) {
    _undo.add(action);
    if (_undo.length > 200) _undo.removeAt(0);
    _redo.removeWhere((a) => a.isAnnotation == action.isAnnotation);
  }

  Future<void> _apply(_BoardAction action) async {
    _focusPageOf(action);
    if (action.isAdd) {
      for (final s in action.strokes) {
        _insert(s);
      }
      _changed();
      await _sendStrokes(action.strokes);
    } else {
      final ids = action.strokes.map((s) => s.id).toSet();
      _strokes.removeWhere((s) => ids.contains(s.id));
      _changed();
      await _sendRemove(ids.toList());
    }
  }

  Future<void> _applyInverse(_BoardAction action) =>
      _apply(action.isAdd ? _BoardAction.remove(action.strokes) : _BoardAction.add(action.strokes));

  /// Undoing something on another page brings that page into view, for teacher and students.
  void _focusPageOf(_BoardAction action) {
    if (action.strokes.isEmpty) return;
    final page = action.strokes.first.page;
    if (page >= 0 && page != _page && page < _pageCount) {
      _page = page;
      unawaited(_sendBoard());
    }
  }

  /// Keeps drawing order by time, so an eraser stroke stays above what it erased after undo/redo.
  void _insert(WhiteboardStrokeEntity stroke) {
    _strokes.removeWhere((s) => s.id == stroke.id);
    var index = _strokes.length;
    while (index > 0 && _strokes[index - 1].timestamp.isAfter(stroke.timestamp)) {
      index--;
    }
    _strokes.insert(index, stroke);
    if (stroke.page >= _pageCount) _pageCount = stroke.page + 1;
  }

  void _sortStrokes() => mergeSort(_strokes, compare: (a, b) => a.timestamp.compareTo(b.timestamp));

  int _maxPage() => _strokes.fold(0, (m, s) => math.max(m, s.page));

  Future<void> _sendStrokes(List<WhiteboardStrokeEntity> strokes) async {
    if (strokes.length == 1) {
      await _send({'type': 'whiteboard_stroke', 'stroke': strokes.single.toJson()});
      return;
    }
    for (final chunk in _chunk(strokes.map((s) => s.toJson()).toList(), maxPayloadBytes)) {
      await _send({'type': 'whiteboard_strokes', 'strokes': chunk});
    }
  }

  Future<void> _sendRemove(List<String> ids) async {
    for (var i = 0; i < ids.length; i += 300) {
      await _send({'type': 'whiteboard_remove', 'ids': ids.sublist(i, math.min(i + 300, ids.length))});
    }
  }

  Future<void> _sendBoard() =>
      _send({'type': 'whiteboard_board', 'page': _page, 'page_count': _pageCount, 'background': _background.name});

  Future<void> _send(Map<String, dynamic> payload, {bool reliable = true, List<String>? to}) async {
    final send = sender;
    if (send == null) return;
    try {
      await send(payload, reliable: reliable, to: to);
    } catch (e) {
      debugPrint('Whiteboard message ${payload['type']} failed: $e');
    }
  }

  void _changed() {
    _revision++;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    live.dispose();
    drawing.dispose();
    super.dispose();
  }
}
