import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/widgets/glassmorphism.dart';
import '../../domain/entities/whiteboard_stroke_entity.dart';
import '../../services/whiteboard_session.dart';
import '../controllers/classroom_controller.dart';
import 'whiteboard/whiteboard_painters.dart';
import 'whiteboard/whiteboard_toolbar.dart';

export 'whiteboard/whiteboard_painters.dart' show WhiteboardStrokeRenderer;

/// The live whiteboard of the classroom, and (with [isOverlayMode]) the pen layer drawn over the
/// camera or the shared screen.
///
/// - The board keeps a fixed 16:9 shape, so the drawing is identical on every screen.
/// - The teacher's strokes appear on student screens while they are being drawn.
/// - Pages, zoom/pan, shapes, text, laser pointer, two erasers, undo/redo and paper styles.
class InteractiveWhiteboardCanvas extends StatefulWidget {
  final ClassroomController controller;
  final bool isTeacher;
  final String? sessionId;
  final bool isOverlayMode;
  final VoidCallback? onCloseOverlay;

  const InteractiveWhiteboardCanvas({
    super.key,
    required this.controller,
    required this.isTeacher,
    this.sessionId,
    this.isOverlayMode = false,
    this.onCloseOverlay,
  });

  @override
  State<InteractiveWhiteboardCanvas> createState() => _InteractiveWhiteboardCanvasState();
}

class _InteractiveWhiteboardCanvasState extends State<InteractiveWhiteboardCanvas> {
  static const Color _ink = Color(0xFF0F172A);
  static const Color _chalk = Color(0xFFFFFFFF);
  static const Duration _liveInterval = Duration(milliseconds: 70);

  late final WhiteboardToolState _tools;
  final TransformationController _zoom = TransformationController();
  final ValueNotifier<WhiteboardStrokeEntity?> _active = ValueNotifier(null);
  final ValueNotifier<WhiteboardStrokeEntity?> _activeEraser = ValueNotifier(null);
  final WhiteboardInkCache _inkCache = WhiteboardInkCache();
  final FocusNode _focus = FocusNode(debugLabel: 'whiteboard');
  final math.Random _random = math.Random();

  /// Strokes the stroke eraser is passing over (hidden now, removed when the finger lifts).
  Set<String> _hidden = const {};
  final Set<int> _pointersDown = {};
  int? _drawPointer;
  String? _strokeId;
  final List<WhiteboardPoint> _points = [];
  Offset? _downPosition;
  int _liveSent = 0;
  bool _liveDirty = false;
  Timer? _liveTimer;
  Timer? _laserFade;
  Size _boardSize = Size.zero;
  bool _isSavingSnapshot = false;

  /// Notifies only when the toolbar is collapsed or expanded (the layout depends on it).
  final ValueNotifier<bool> _toolsLayout = ValueNotifier(false);

  /// Where the teacher dragged the collapsed tools; null = default corner.
  Offset? _floatingToolsAt;
  WhiteboardBackground? _lastBackground;

  WhiteboardSession get _board => widget.controller.whiteboard;
  bool get _overlay => widget.isOverlayMode;
  int get _page => _overlay ? kAnnotationLayerPage : _board.page;

  @override
  void initState() {
    super.initState();
    _tools = WhiteboardToolState(
      color: _overlay ? const Color(0xFF00E5FF) : (_board.background.isDark ? _chalk : _ink),
    );
    _lastBackground = _board.background;
    _board.addListener(_onBoardChanged);
    _tools.addListener(_syncToolsLayout);
  }

  void _syncToolsLayout() => _toolsLayout.value = _tools.collapsed;

  @override
  void didUpdateWidget(covariant InteractiveWhiteboardCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller.whiteboard != _board) {
      oldWidget.controller.whiteboard.removeListener(_onBoardChanged);
      _board.addListener(_onBoardChanged);
    }
  }

  @override
  void dispose() {
    _board.removeListener(_onBoardChanged);
    _liveTimer?.cancel();
    _laserFade?.cancel();
    _clearDrawing();
    _tools.removeListener(_syncToolsLayout);
    _tools.dispose();
    _toolsLayout.dispose();
    _zoom.dispose();
    _active.dispose();
    _activeEraser.dispose();
    _inkCache.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Dark ink on dark paper (or white on white) would be invisible: swap it with the paper.
  void _onBoardChanged() {
    final bg = _board.background;
    if (bg == _lastBackground || _overlay) return;
    _lastBackground = bg;
    final c = _tools.color.toARGB32();
    if (bg.isDark && c == _ink.toARGB32()) _tools.color = _chalk;
    if (!bg.isDark && c == _chalk.toARGB32()) _tools.color = _ink;
  }

  // ------------------------------------------------------------------ input

  WhiteboardPoint _normalize(Offset local) => WhiteboardPoint(
        x: _boardSize.width == 0 ? 0 : (local.dx / _boardSize.width).clamp(0.0, 1.0),
        y: _boardSize.height == 0 ? 0 : (local.dy / _boardSize.height).clamp(0.0, 1.0),
      );

  void _onPointerDown(PointerDownEvent e) {
    _pointersDown.add(e.pointer);
    if (_pointersDown.length > 1) {
      // A second finger means pinch-zoom, not drawing.
      _cancelStroke();
      return;
    }
    if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryMouseButton) return;
    final tool = _tools.tool;
    if (tool == WhiteboardTool.hand) return;
    _focus.requestFocus();
    _drawPointer = e.pointer;
    _downPosition = e.localPosition;

    if (tool == WhiteboardTool.text) return;
    if (tool == WhiteboardTool.strokeEraser) {
      _eraseAt(e.localPosition);
      return;
    }

    _laserFade?.cancel();
    _strokeId = 'stk_${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(1 << 20)}';
    _points
      ..clear()
      ..add(_normalize(e.localPosition));
    _liveSent = 0;
    _liveDirty = true;
    _publishActive();
    _liveTimer?.cancel();
    _liveTimer = Timer.periodic(_liveInterval, (_) => _flushLive());
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _drawPointer) return;
    final tool = _tools.tool;
    if (tool == WhiteboardTool.strokeEraser) {
      _eraseAt(e.localPosition);
      return;
    }
    if (_strokeId == null) return;
    final p = _normalize(e.localPosition);

    if (tool.isShape) {
      final start = _points.first;
      _points
        ..clear()
        ..add(start)
        ..add(_constrainShape(tool, start, p));
    } else {
      final last = _points.last;
      final dx = (p.x - last.x) * _boardSize.width;
      final dy = (p.y - last.y) * _boardSize.height;
      if (dx * dx + dy * dy < 1.2) return; // ignore sub-pixel jitter
      _points.add(p);
      if (tool == WhiteboardTool.laserPointer && _points.length > 40) _points.removeAt(0);
    }
    _liveDirty = true;
    _publishActive();
  }

  void _onPointerUp(PointerUpEvent e) {
    _pointersDown.remove(e.pointer);
    if (e.pointer != _drawPointer) return;
    _drawPointer = null;
    final tool = _tools.tool;

    if (tool == WhiteboardTool.text) {
      final at = _downPosition;
      if (at != null && (e.localPosition - at).distance < 12) _promptText(at);
      return;
    }
    if (tool == WhiteboardTool.strokeEraser) {
      final ids = _hidden;
      if (ids.isNotEmpty) {
        unawaited(_board.removeStrokes(ids));
        setState(() => _hidden = const {});
      }
      return;
    }
    _finishStroke();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _pointersDown.remove(e.pointer);
    if (e.pointer == _drawPointer) _cancelStroke();
  }

  /// Shift (on a keyboard) draws squares/circles and snaps lines to 45°.
  WhiteboardPoint _constrainShape(WhiteboardTool tool, WhiteboardPoint start, WhiteboardPoint p) {
    if (!HardwareKeyboard.instance.isShiftPressed || _boardSize.isEmpty) return p;
    final dx = (p.x - start.x) * _boardSize.width;
    final dy = (p.y - start.y) * _boardSize.height;
    if (tool == WhiteboardTool.line || tool == WhiteboardTool.arrow) {
      final angle = (math.atan2(dy, dx) / (math.pi / 4)).round() * (math.pi / 4);
      final len = math.sqrt(dx * dx + dy * dy);
      return _normalize(Offset(start.x * _boardSize.width + len * math.cos(angle),
          start.y * _boardSize.height + len * math.sin(angle)));
    }
    final side = math.max(dx.abs(), dy.abs());
    return _normalize(Offset(start.x * _boardSize.width + side * dx.sign, start.y * _boardSize.height + side * dy.sign));
  }

  WhiteboardStrokeEntity _strokeFromPoints(List<WhiteboardPoint> points) {
    final local = widget.controller.localParticipant;
    final tool = _tools.tool;
    return WhiteboardStrokeEntity(
      id: _strokeId!,
      tool: tool,
      colorValue: _tools.color.toARGB32(),
      strokeWidth: _tools.width,
      points: List.unmodifiable(points),
      authorIdentity: local?.identity ?? 'instructor',
      authorName: local?.name ?? 'الأستاذ',
      timestamp: DateTime.now(),
      page: _page,
      filled: tool.canFill && _tools.filled,
    );
  }

  void _publishActive() {
    if (_strokeId == null) return;
    final stroke = _strokeFromPoints(_points);
    if (stroke.tool == WhiteboardTool.eraser) {
      _activeEraser.value = stroke;
    } else {
      _active.value = stroke;
    }
    if (widget.isTeacher) _board.drawing.value = stroke;
  }

  void _clearDrawing() {
    if (widget.isTeacher && _board.drawing.value != null) _board.drawing.value = null;
  }

  void _flushLive() {
    final id = _strokeId;
    if (id == null || !_liveDirty || _points.isEmpty) return;
    _liveDirty = false;
    final tool = _tools.tool;
    final common = (
      tool: tool,
      color: _tools.color.toARGB32(),
      width: _tools.width,
      filled: tool.canFill && _tools.filled,
    );
    if (tool.isFreehand) {
      // Send only the new points (lossy channel: the final stroke always follows reliably).
      while (_liveSent < _points.length) {
        final end = math.min(_liveSent + 40, _points.length);
        unawaited(_board.sendLive(
          id: id,
          tool: common.tool,
          colorValue: common.color,
          strokeWidth: common.width,
          page: _page,
          filled: false,
          points: _points.sublist(_liveSent, end),
          replace: _liveSent == 0,
        ));
        _liveSent = end;
      }
    } else {
      final pts = tool == WhiteboardTool.laserPointer && _points.length > 12
          ? _points.sublist(_points.length - 12)
          : List.of(_points);
      unawaited(_board.sendLive(
        id: id,
        tool: common.tool,
        colorValue: common.color,
        strokeWidth: common.width,
        page: _page,
        filled: common.filled,
        points: pts,
        replace: true,
      ));
    }
  }

  void _finishStroke() {
    final id = _strokeId;
    _liveTimer?.cancel();
    _liveTimer = null;
    if (id == null) return;
    final tool = _tools.tool;

    if (tool == WhiteboardTool.laserPointer) {
      // The laser is never saved: it fades out on every screen.
      _flushLive();
      unawaited(_board.endLive(id));
      _strokeId = null;
      _laserFade?.cancel();
      _laserFade = Timer(const Duration(milliseconds: 450), () {
        _active.value = null;
        _clearDrawing();
      });
      return;
    }

    final points = List<WhiteboardPoint>.of(_points);
    if (tool.isShape) {
      final a = points.first;
      final b = points.length > 1 ? points.last : a;
      final dx = (a.x - b.x) * _boardSize.width;
      final dy = (a.y - b.y) * _boardSize.height;
      if (dx * dx + dy * dy < 16) {
        // A tap with a shape tool draws nothing.
        unawaited(_board.endLive(id));
        _resetStroke();
        return;
      }
    }
    final stroke = _strokeFromPoints(points);
    unawaited(_board.commitStroke(stroke));
    _resetStroke();
  }

  void _cancelStroke() {
    final id = _strokeId;
    _liveTimer?.cancel();
    _liveTimer = null;
    if (id != null) unawaited(_board.endLive(id));
    _drawPointer = null;
    if (_hidden.isNotEmpty) setState(() => _hidden = const {});
    _resetStroke();
  }

  void _resetStroke() {
    _strokeId = null;
    _points.clear();
    _active.value = null;
    _activeEraser.value = null;
    _clearDrawing();
  }

  // ------------------------------------------------------------------ stroke eraser

  void _eraseAt(Offset at) {
    if (_boardSize.isEmpty) return;
    final radius = 14 + _tools.width * 2;
    Set<String>? next;
    for (final s in _board.strokesOnPage(_page)) {
      if (_hidden.contains(s.id) || (next?.contains(s.id) ?? false)) continue;
      if (_hits(s, at, radius)) (next ??= {..._hidden}).add(s.id);
    }
    if (next != null) setState(() => _hidden = next!);
  }

  bool _hits(WhiteboardStrokeEntity s, Offset p, double radius) {
    if (s.points.isEmpty) return false;
    final size = _boardSize;
    final scale = WhiteboardStrokeRenderer.scaleFor(size);
    final pts = s.points.map((e) => WhiteboardStrokeRenderer.toOffset(e, size)).toList();
    final widthFactor = s.tool == WhiteboardTool.highlighter ? 3.2 : 1.0;
    final pad = radius + s.strokeWidth * scale * widthFactor / 2;

    bool nearPolyline(List<Offset> poly, {bool closed = false}) {
      if (poly.length == 1) return (poly.first - p).distance <= pad;
      final n = closed ? poly.length : poly.length - 1;
      for (var i = 0; i < n; i++) {
        if (_segmentDistance(p, poly[i], poly[(i + 1) % poly.length]) <= pad) return true;
      }
      return false;
    }

    switch (s.tool) {
      case WhiteboardTool.text:
        return WhiteboardStrokeRenderer.textBounds(s, size).inflate(radius).contains(p);
      case WhiteboardTool.line:
      case WhiteboardTool.arrow:
        return nearPolyline([pts.first, pts.last]);
      case WhiteboardTool.rectangle:
        final r = Rect.fromPoints(pts.first, pts.last);
        if (s.filled && r.contains(p)) return true;
        return nearPolyline([r.topLeft, r.topRight, r.bottomRight, r.bottomLeft], closed: true);
      case WhiteboardTool.triangle:
        final r = Rect.fromPoints(pts.first, pts.last);
        if (s.filled && WhiteboardStrokeRenderer.trianglePath(r).contains(p)) return true;
        return nearPolyline([Offset(r.center.dx, r.top), r.bottomRight, r.bottomLeft], closed: true);
      case WhiteboardTool.circle:
        final r = Rect.fromPoints(pts.first, pts.last);
        final rx = math.max(1.0, r.width / 2);
        final ry = math.max(1.0, r.height / 2);
        final nx = (p.dx - r.center.dx) / rx;
        final ny = (p.dy - r.center.dy) / ry;
        final d = math.sqrt(nx * nx + ny * ny);
        if (s.filled && d <= 1) return true;
        return (d - 1).abs() * math.min(rx, ry) <= pad;
      case WhiteboardTool.coordinateSystem:
        final r = Rect.fromPoints(pts.first, pts.last);
        final origin = Offset(r.left + r.width * 0.3, r.bottom - r.height * 0.3);
        return nearPolyline([Offset(r.left, origin.dy), Offset(r.right, origin.dy)]) ||
            nearPolyline([Offset(origin.dx, r.bottom), Offset(origin.dx, r.top)]);
      case WhiteboardTool.pen:
      case WhiteboardTool.highlighter:
      case WhiteboardTool.eraser:
        return nearPolyline(pts);
      case WhiteboardTool.laserPointer:
      case WhiteboardTool.strokeEraser:
      case WhiteboardTool.hand:
        return false;
    }
  }

  static double _segmentDistance(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lengthSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lengthSq == 0) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lengthSq).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  // ------------------------------------------------------------------ text

  Future<void> _promptText(Offset at) async {
    final point = _normalize(at);
    final textController = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
          ),
          title: const Text('كتابة نص على السبورة', style: TextStyle(color: Colors.white, fontSize: 17)),
          content: SizedBox(
            width: 420,
            child: TextField(
              controller: textController,
              autofocus: true,
              minLines: 1,
              maxLines: 6,
              style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.4),
              decoration: InputDecoration(
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.08),
                hintText: 'اكتب هنا… (مثال: f(x) = 2x + 1)',
                hintStyle: const TextStyle(color: Colors.white38),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء', style: TextStyle(color: Colors.white60)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0D9488)),
              onPressed: () => Navigator.pop(ctx, textController.text),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    textController.dispose();
    if (!mounted || text == null || text.trim().isEmpty) return;
    final local = widget.controller.localParticipant;
    await _board.commitStroke(WhiteboardStrokeEntity(
      id: 'txt_${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(1 << 20)}',
      tool: WhiteboardTool.text,
      colorValue: _tools.color.toARGB32(),
      strokeWidth: _tools.textSize,
      points: [point],
      text: text.trim(),
      authorIdentity: local?.identity ?? 'instructor',
      authorName: local?.name ?? 'الأستاذ',
      timestamp: DateTime.now(),
      page: _page,
    ));
  }

  // ------------------------------------------------------------------ keyboard & zoom

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final ctrl = keyboard.isControlPressed || keyboard.isMetaPressed;
    final key = event.logicalKey;
    if (ctrl) {
      if (key == LogicalKeyboardKey.keyZ) {
        keyboard.isShiftPressed ? _redo() : _undo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        _redo();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final tool = <LogicalKeyboardKey, WhiteboardTool>{
      LogicalKeyboardKey.keyP: WhiteboardTool.pen,
      LogicalKeyboardKey.keyH: WhiteboardTool.highlighter,
      LogicalKeyboardKey.keyE: WhiteboardTool.eraser,
      LogicalKeyboardKey.keyL: WhiteboardTool.line,
      LogicalKeyboardKey.keyA: WhiteboardTool.arrow,
      LogicalKeyboardKey.keyR: WhiteboardTool.rectangle,
      LogicalKeyboardKey.keyO: WhiteboardTool.circle,
      LogicalKeyboardKey.keyK: WhiteboardTool.laserPointer,
      if (!_overlay) LogicalKeyboardKey.keyT: WhiteboardTool.text,
      if (!_overlay) LogicalKeyboardKey.keyV: WhiteboardTool.hand,
    }[key];
    if (tool != null) {
      _tools.tool = tool;
      return KeyEventResult.handled;
    }
    if (_overlay) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.pageDown) {
      unawaited(_board.goToPage(_board.page + 1));
    } else if (key == LogicalKeyboardKey.pageUp) {
      unawaited(_board.goToPage(_board.page - 1));
    } else if (key == LogicalKeyboardKey.equal || key == LogicalKeyboardKey.numpadAdd) {
      _zoomBy(1.25);
    } else if (key == LogicalKeyboardKey.minus || key == LogicalKeyboardKey.numpadSubtract) {
      _zoomBy(0.8);
    } else if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      _zoom.value = Matrix4.identity();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _undo() => unawaited(_board.undo(annotation: _overlay));
  void _redo() => unawaited(_board.redo(annotation: _overlay));

  Future<void> _clearPage() async {
    final strokes = _board.strokesOnPage(_page);
    if (strokes.isEmpty) return;
    await _board.clearPage(page: _page);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(_overlay ? 'تم مسح الكتابة على الشاشة.' : 'تم مسح الصفحة.', textDirection: TextDirection.rtl),
      action: SnackBarAction(label: 'تراجع', onPressed: _undo),
      duration: const Duration(seconds: 5),
    ));
  }

  Size _viewport = Size.zero;

  void _zoomBy(double factor) {
    final current = _zoom.value.getMaxScaleOnAxis();
    final next = (current * factor).clamp(1.0, 6.0);
    if (next == 1.0) {
      _zoom.value = Matrix4.identity();
      return;
    }
    final cx = _viewport.width / 2;
    final cy = _viewport.height / 2;
    _zoom.value = Matrix4.diagonal3Values(next, next, 1)..setTranslationRaw(cx - next * cx, cy - next * cy, 0);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_board, _toolsLayout]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final viewport = Size(constraints.maxWidth, constraints.maxHeight);
          _viewport = viewport;
          if (_overlay) return _buildOverlay(viewport);
          return _buildWhiteboard(viewport);
        },
      ),
    );
  }

  Widget _buildBoardLayers(Size size) {
    _boardSize = size;
    final canDraw = widget.isTeacher;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!_overlay)
          RepaintBoundary(child: CustomPaint(painter: WhiteboardPaperPainter(_board.background))),
        RepaintBoundary(
          child: CustomPaint(
            painter: WhiteboardInkPainter(
              session: _board,
              page: _page,
              cache: _inkCache,
              hidden: _hidden,
              localEraser: _activeEraser,
              repaint: Listenable.merge([_board.live.erasers, _activeEraser]),
            ),
          ),
        ),
        RepaintBoundary(
          child: CustomPaint(
            painter: WhiteboardLivePainter(
              session: _board,
              page: _page,
              localStroke: _active,
              repaint: Listenable.merge([_board.live, _active]),
            ),
          ),
        ),
        if (canDraw)
          ListenableBuilder(
            listenable: _tools,
            builder: (context, _) => Listener(
              behavior: _tools.tool == WhiteboardTool.hand ? HitTestBehavior.translucent : HitTestBehavior.opaque,
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
              child: MouseRegion(cursor: _cursorFor(_tools.tool), child: const SizedBox.expand()),
            ),
          ),
      ],
    );
  }

  MouseCursor _cursorFor(WhiteboardTool tool) => switch (tool) {
        WhiteboardTool.hand => SystemMouseCursors.grab,
        WhiteboardTool.text => SystemMouseCursors.text,
        _ => SystemMouseCursors.precise,
      };

  Widget _withShortcuts(Widget child) {
    if (!widget.isTeacher) return child;
    return Focus(focusNode: _focus, onKeyEvent: _onKey, child: child);
  }

  Widget _toolbar() => WhiteboardToolbar(
        tools: _tools,
        session: _board,
        annotationMode: _overlay,
        onUndo: _undo,
        onRedo: _redo,
        onClearPage: _clearPage,
        onClose: _overlay ? widget.onCloseOverlay : null,
      );

  Widget _buildOverlay(Size viewport) {
    if (widget.isTeacher && !viewport.isEmpty) _board.penAreaAspect = viewport.aspectRatio;
    final layers = _buildBoardLayers(viewport);
    final collapsed = _tools.collapsed;
    return _withShortcuts(Stack(
      children: [
        Positioned.fill(child: widget.isTeacher ? layers : IgnorePointer(child: layers)),
        if (widget.isTeacher && !collapsed)
          Positioned(top: 12, left: 12, right: 12, child: Center(child: _toolbar())),
        if (widget.isTeacher && collapsed) _floatingTools(viewport),
      ],
    ));
  }

  /// Height of the strip above the board that holds the teacher's toolbar.
  static const double kToolbarStripHeight = 58;

  /// Height of the strip under the board (pages, zoom, saved boards).
  static const double kBottomStripHeight = 50;

  /// The toolbar and the page/zoom controls sit in their own strips above and below the board,
  /// never on it. Collapsing the toolbar gives the board the whole stage and leaves a small
  /// handle the teacher can drag anywhere.
  Widget _buildWhiteboard(Size viewport) {
    final teacher = widget.isTeacher;
    final focus = teacher && _tools.collapsed;
    return _withShortcuts(Stack(
      children: [
        Positioned.fill(child: Container(color: const Color(0xFF0B1220))),
        Positioned.fill(
          child: Column(
            children: [
              if (teacher && !focus)
                SizedBox(
                  key: const ValueKey('whiteboard_toolbar_strip'),
                  height: kToolbarStripHeight,
                  child: Center(
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: _toolbar()),
                  ),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) => _boardViewport(Size(c.maxWidth, c.maxHeight)),
                ),
              ),
              if (!focus)
                SizedBox(
                  key: const ValueKey('whiteboard_bottom_strip'),
                  height: kBottomStripHeight,
                  child: _bottomControls(),
                ),
            ],
          ),
        ),
        if (!teacher) Positioned(top: 12, left: 12, child: _studentBadge()),
        if (focus) _floatingTools(viewport),
      ],
    ));
  }

  Widget _boardViewport(Size viewport) {
    _viewport = viewport;
    const margin = 6.0;
    final availW = math.max(1.0, viewport.width - margin * 2);
    final availH = math.max(1.0, viewport.height - margin * 2);
    final boardSize = availW / availH > kWhiteboardAspectRatio
        ? Size(availH * kWhiteboardAspectRatio, availH)
        : Size(availW, availW / kWhiteboardAspectRatio);

    return ListenableBuilder(
      listenable: _tools,
      builder: (context, child) {
        final canPan = !widget.isTeacher || _tools.tool == WhiteboardTool.hand;
        return InteractiveViewer(
          transformationController: _zoom,
          minScale: 1,
          maxScale: 6,
          panEnabled: canPan,
          scaleEnabled: true,
          child: child!,
        );
      },
      child: SizedBox(
        width: viewport.width,
        height: viewport.height,
        child: Center(
          child: Container(
            key: const ValueKey('whiteboard_board'),
            width: boardSize.width,
            height: boardSize.height,
            decoration: BoxDecoration(
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 16)],
            ),
            child: ClipRect(child: _buildBoardLayers(boardSize)),
          ),
        ),
      ),
    );
  }

  Widget _bottomControls() {
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            _pagesPill(),
            const SizedBox(width: 8),
            _zoomPill(),
            const SizedBox(width: 8),
            _notesPill(),
          ],
        ),
      ),
    );
  }

  /// The collapsed toolbar as a small handle the teacher drags out of the way.
  Widget _floatingTools(Size viewport) {
    const approxSize = Size(200, 52);
    final maxX = math.max(0.0, viewport.width - approxSize.width);
    final maxY = math.max(0.0, viewport.height - approxSize.height);
    final at = _floatingToolsAt ?? const Offset(10, 10);
    final pos = Offset(at.dx.clamp(0.0, maxX), at.dy.clamp(0.0, maxY));
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      child: GestureDetector(
        key: const ValueKey('whiteboard_floating_tools'),
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => setState(() {
          final next = pos + d.delta;
          _floatingToolsAt = Offset(next.dx.clamp(0.0, maxX), next.dy.clamp(0.0, maxY));
        }),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MouseRegion(
              cursor: SystemMouseCursors.move,
              child: Tooltip(
                message: 'اسحب لتحريك الأدوات',
                child: Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.drag_indicator_rounded, color: Colors.white60, size: 20),
                ),
              ),
            ),
            _toolbar(),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ bottom controls

  Widget _pill({required List<Widget> children}) => Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: const Color(0xE60F172A),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      );

  Widget _pillButton(IconData icon, String tooltip, VoidCallback? onTap, {Color? color}) => Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 36,
            child: Icon(icon, size: 19, color: onTap == null ? Colors.white24 : (color ?? Colors.white70)),
          ),
        ),
      );

  Widget _pagesPill() {
    final page = _board.page;
    final count = _board.pageCount;
    final teacher = widget.isTeacher;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: _pill(children: [
        if (teacher)
          _pillButton(Icons.chevron_left_rounded, 'الصفحة السابقة (PageUp)',
              page > 0 ? () => _board.goToPage(page - 1) : null),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'صفحة ${page + 1} من $count',
            textDirection: TextDirection.rtl,
            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
          ),
        ),
        if (teacher) ...[
          _pillButton(Icons.chevron_right_rounded, 'الصفحة التالية (PageDown)',
              page < count - 1 ? () => _board.goToPage(page + 1) : null),
          _pillButton(Icons.note_add_outlined, 'صفحة جديدة', () => _board.addPage(), color: const Color(0xFF2DD4BF)),
          PopupMenuButton<WhiteboardBackground>(
            tooltip: 'نوع الورقة',
            color: const Color(0xFF111827),
            icon: const Icon(Icons.grid_on_rounded, size: 19, color: Colors.white70),
            onSelected: _board.setBackground,
            itemBuilder: (_) => [
              for (final b in WhiteboardBackground.values)
                PopupMenuItem(
                  value: b,
                  child: Row(
                    textDirection: TextDirection.rtl,
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: Color(b.paperColor),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.white38),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(b.label, style: const TextStyle(color: Colors.white)),
                      if (b == _board.background) ...[
                        const SizedBox(width: 8),
                        const Icon(Icons.check, size: 16, color: Color(0xFF2DD4BF)),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ],
      ]),
    );
  }

  Widget _zoomPill() {
    return ValueListenableBuilder<Matrix4>(
      valueListenable: _zoom,
      builder: (context, m, _) {
        final scale = m.getMaxScaleOnAxis();
        return _pill(children: [
          _pillButton(Icons.remove_rounded, 'تصغير', scale > 1.01 ? () => _zoomBy(0.8) : null),
          InkWell(
            onTap: () => _zoom.value = Matrix4.identity(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '${(scale * 100).round()}%',
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          _pillButton(Icons.add_rounded, 'تكبير', scale < 5.99 ? () => _zoomBy(1.25) : null),
        ]);
      },
    );
  }

  Widget _notesPill() {
    return _pill(children: [
      _pillButton(Icons.collections_bookmark_outlined, 'السبورات المحفوظة', _showSnapshotHistoryModal,
          color: const Color(0xFF60A5FA)),
      if (widget.isTeacher)
        _isSavingSnapshot
            ? const SizedBox(
                width: 34,
                child: Center(
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2DD4BF)),
                  ),
                ),
              )
            : _pillButton(Icons.bookmark_add, 'حفظ السبورة', _saveSnapshotToBackend, color: const Color(0xFF2DD4BF)),
    ]);
  }

  Widget _studentBadge() {
    return GlassmorphicContainer(
      borderRadius: BorderRadius.circular(14),
      blurSigma: 14.0,
      borderColor: Colors.white.withValues(alpha: 0.20),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.rtl,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(color: Color(0xFFEF4444), shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.draw, size: 15, color: Color(0xFF2DD4BF)),
          const SizedBox(width: 6),
          const Text(
            'السبورة مباشرة • الأستاذ يكتب',
            style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ snapshots

  Future<void> _saveSnapshotToBackend() async {
    final strokes = widget.controller.whiteboardStrokes.where((s) => s.page != kAnnotationLayerPage).toList();
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (strokes.isEmpty) {
      messenger?.showSnackBar(const SnackBar(
        content: Text('السبورة فارغة. اكتب شيئاً قبل الحفظ.', textDirection: TextDirection.rtl),
        backgroundColor: Color(0xFFF59E0B),
      ));
      return;
    }

    final now = DateTime.now();
    final titleController = TextEditingController(
      text: 'سبورة ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
    );
    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
          ),
          title: const Row(
            children: [
              Icon(Icons.bookmark_add, color: Color(0xFF2DD4BF)),
              SizedBox(width: 10),
              Text('حفظ السبورة', style: TextStyle(color: Colors.white, fontSize: 18)),
            ],
          ),
          content: TextField(
            controller: titleController,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.08),
              labelText: 'عنوان السبورة',
              labelStyle: const TextStyle(color: Colors.white54),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء', style: TextStyle(color: Colors.white60)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0D9488)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    final title = titleController.text.trim();
    titleController.dispose();
    if (shouldSave != true || !mounted) return;

    setState(() => _isSavingSnapshot = true);
    try {
      final saved = await widget.controller.saveWhiteboardSnapshot(
        sessionId: widget.sessionId,
        title: title.isNotEmpty ? title : 'سبورة الحصة',
      );
      messenger?.showSnackBar(SnackBar(
        content: Text(
          saved != null
              ? 'تم حفظ السبورة (النسخة ${saved.version} • ${strokes.length} عنصر • ${_board.pageCount} صفحة).'
              : 'تعذر الحفظ على الخادم. تحقق من الاتصال ثم أعد المحاولة.',
          textDirection: TextDirection.rtl,
        ),
        backgroundColor: saved != null ? const Color(0xFF0D9488) : const Color(0xFFEF4444),
      ));
    } finally {
      if (mounted) setState(() => _isSavingSnapshot = false);
    }
  }

  Future<void> _showSnapshotHistoryModal() async {
    final history = await widget.controller.loadWhiteboardHistory(sessionId: widget.sessionId);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: GlassmorphicContainer(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          blurSigma: 24.0,
          borderWidth: 1.2,
          borderColor: Colors.white.withValues(alpha: 0.22),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF1E293B).withValues(alpha: 0.95),
              const Color(0xFF0F172A).withValues(alpha: 0.98),
            ],
          ),
          padding: const EdgeInsets.all(20),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.55,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 48,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 16),
                const Row(
                  children: [
                    Icon(Icons.collections_bookmark_outlined, color: Color(0xFF2DD4BF)),
                    SizedBox(width: 10),
                    Text(
                      'السبورات المحفوظة',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (history.isEmpty)
                  const Expanded(
                    child: Center(
                      child: Text('لا توجد سبورات محفوظة في هذه الحصة بعد.', style: TextStyle(color: Colors.white60)),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      itemCount: history.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final slide = history[index];
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0D9488).withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  'v${slide.version}',
                                  style: const TextStyle(color: Color(0xFF2DD4BF), fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      slide.snapshotTitle,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      '${slide.strokeCount} عنصر • ${slide.authorName}',
                                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              if (widget.isTeacher && slide.vectorData.isNotEmpty)
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF0D9488),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  ),
                                  onPressed: () {
                                    widget.controller.restoreWhiteboardSnapshot(slide);
                                    Navigator.pop(ctx);
                                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
                                      content: Text('تمت استعادة «${slide.snapshotTitle}»',
                                          textDirection: TextDirection.rtl),
                                      backgroundColor: const Color(0xFF0D9488),
                                    ));
                                  },
                                  icon: const Icon(Icons.restore, size: 16),
                                  label: const Text('استعادة', style: TextStyle(fontSize: 12)),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
