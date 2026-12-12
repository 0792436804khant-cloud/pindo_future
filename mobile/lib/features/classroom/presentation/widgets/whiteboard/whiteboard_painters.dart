import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/entities/whiteboard_stroke_entity.dart';
import '../../../services/whiteboard_session.dart';

/// Board aspect ratio shared by every screen, so a circle drawn by the teacher stays a circle
/// on a phone, a tablet or a wide monitor.
const double kWhiteboardAspectRatio = 16 / 9;

/// Stroke widths and font sizes are stored for a board this wide and scaled to the real width.
const double kWhiteboardReferenceWidth = 1000;

bool _containsArabic(String text) => RegExp(r'[؀-ۿݐ-ݿ]').hasMatch(text);

/// Draws one stroke. Shared by the committed ink, the live layer and tests.
class WhiteboardStrokeRenderer {
  const WhiteboardStrokeRenderer._();

  static double scaleFor(Size size) => size.width / kWhiteboardReferenceWidth;

  static Offset toOffset(WhiteboardPoint p, Size size) => Offset(p.x * size.width, p.y * size.height);

  static void paint(
    Canvas canvas,
    Size size, {
    required WhiteboardTool tool,
    required Color color,
    required double width,
    required List<WhiteboardPoint> points,
    bool filled = false,
    String? text,
  }) {
    if (points.isEmpty) return;
    final scale = scaleFor(size);
    final offsets = points.map((p) => toOffset(p, size)).toList(growable: false);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true
      ..color = color
      ..strokeWidth = math.max(0.8, width * scale);

    switch (tool) {
      case WhiteboardTool.pen:
        _freehand(canvas, offsets, stroke);
      case WhiteboardTool.highlighter:
        stroke
          ..color = color.withValues(alpha: 0.32)
          ..strokeWidth = math.max(6, width * 3.2 * scale)
          ..strokeCap = StrokeCap.square;
        _freehand(canvas, offsets, stroke);
      case WhiteboardTool.eraser:
        stroke
          ..blendMode = BlendMode.clear
          ..color = const Color(0xFF000000)
          ..strokeWidth = math.max(14, width * 6 * scale);
        _freehand(canvas, offsets, stroke);
      case WhiteboardTool.line:
        if (offsets.length >= 2) canvas.drawLine(offsets.first, offsets.last, stroke);
      case WhiteboardTool.arrow:
        if (offsets.length >= 2) _arrow(canvas, offsets.first, offsets.last, stroke, scale);
      case WhiteboardTool.rectangle:
        if (offsets.length >= 2) {
          final rect = Rect.fromPoints(offsets.first, offsets.last);
          if (filled) canvas.drawRect(rect, _fill(color));
          canvas.drawRect(rect, stroke);
        }
      case WhiteboardTool.circle:
        if (offsets.length >= 2) {
          final rect = Rect.fromPoints(offsets.first, offsets.last);
          if (filled) canvas.drawOval(rect, _fill(color));
          canvas.drawOval(rect, stroke);
        }
      case WhiteboardTool.triangle:
        if (offsets.length >= 2) {
          final path = trianglePath(Rect.fromPoints(offsets.first, offsets.last));
          if (filled) canvas.drawPath(path, _fill(color));
          canvas.drawPath(path, stroke);
        }
      case WhiteboardTool.coordinateSystem:
        if (offsets.length >= 2) _axes(canvas, Rect.fromPoints(offsets.first, offsets.last), stroke, scale);
      case WhiteboardTool.laserPointer:
        _laser(canvas, offsets, color, scale);
      case WhiteboardTool.text:
        if (text != null && text.trim().isNotEmpty) {
          paintText(canvas, size, offsets.first, text, color, width);
        }
      case WhiteboardTool.strokeEraser:
      case WhiteboardTool.hand:
        break;
    }
  }

  static Paint _fill(Color color) => Paint()
    ..style = PaintingStyle.fill
    ..color = color.withValues(alpha: 0.18);

  /// Smooth curve through the midpoints of the sampled points (no jagged polyline).
  static void _freehand(Canvas canvas, List<Offset> pts, Paint paint) {
    if (pts.length == 1) {
      canvas.drawCircle(pts.first, paint.strokeWidth / 2, Paint()
        ..color = paint.color
        ..blendMode = paint.blendMode);
      return;
    }
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 2) {
      path.lineTo(pts.last.dx, pts.last.dy);
    } else {
      for (var i = 1; i < pts.length - 1; i++) {
        final mid = Offset((pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
        path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(pts.last.dx, pts.last.dy);
    }
    canvas.drawPath(path, paint);
  }

  static Path trianglePath(Rect r) => Path()
    ..moveTo(r.center.dx, r.top)
    ..lineTo(r.right, r.bottom)
    ..lineTo(r.left, r.bottom)
    ..close();

  static void _arrow(Canvas canvas, Offset start, Offset end, Paint paint, double scale) {
    canvas.drawLine(start, end, paint);
    final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
    final head = math.max(10.0, paint.strokeWidth * 3.2);
    final p1 = Offset(end.dx - head * math.cos(angle - math.pi / 7), end.dy - head * math.sin(angle - math.pi / 7));
    final p2 = Offset(end.dx - head * math.cos(angle + math.pi / 7), end.dy - head * math.sin(angle + math.pi / 7));
    canvas.drawPath(
      Path()
        ..moveTo(end.dx, end.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close(),
      Paint()
        ..style = PaintingStyle.fill
        ..color = paint.color,
    );
  }

  static void _axes(Canvas canvas, Rect r, Paint paint, double scale) {
    final origin = Offset(r.left + r.width * 0.3, r.bottom - r.height * 0.3);
    final head = math.max(7.0, 9 * scale);
    canvas.drawLine(Offset(r.left, origin.dy), Offset(r.right, origin.dy), paint);
    canvas.drawLine(Offset(r.right, origin.dy), Offset(r.right - head, origin.dy - head * 0.6), paint);
    canvas.drawLine(Offset(r.right, origin.dy), Offset(r.right - head, origin.dy + head * 0.6), paint);
    canvas.drawLine(Offset(origin.dx, r.bottom), Offset(origin.dx, r.top), paint);
    canvas.drawLine(Offset(origin.dx, r.top), Offset(origin.dx - head * 0.6, r.top + head), paint);
    canvas.drawLine(Offset(origin.dx, r.top), Offset(origin.dx + head * 0.6, r.top + head), paint);

    // Unit ticks every ~1/8 of the axis length.
    final tick = math.max(3.0, 4 * scale);
    final tickPaint = Paint()
      ..color = paint.color
      ..strokeWidth = math.max(1, paint.strokeWidth * 0.6);
    final stepX = r.width / 8;
    final stepY = r.height / 8;
    if (stepX > 8) {
      for (var x = origin.dx + stepX; x < r.right - head; x += stepX) {
        canvas.drawLine(Offset(x, origin.dy - tick), Offset(x, origin.dy + tick), tickPaint);
      }
      for (var x = origin.dx - stepX; x > r.left; x -= stepX) {
        canvas.drawLine(Offset(x, origin.dy - tick), Offset(x, origin.dy + tick), tickPaint);
      }
    }
    if (stepY > 8) {
      for (var y = origin.dy - stepY; y > r.top + head; y -= stepY) {
        canvas.drawLine(Offset(origin.dx - tick, y), Offset(origin.dx + tick, y), tickPaint);
      }
      for (var y = origin.dy + stepY; y < r.bottom; y += stepY) {
        canvas.drawLine(Offset(origin.dx - tick, y), Offset(origin.dx + tick, y), tickPaint);
      }
    }
    canvas.drawCircle(origin, math.max(2.5, paint.strokeWidth * 0.9), Paint()..color = paint.color);
  }

  static void _laser(Canvas canvas, List<Offset> pts, Color color, double scale) {
    final trail = pts.length > 14 ? pts.sublist(pts.length - 14) : pts;
    for (var i = 0; i < trail.length - 1; i++) {
      final t = (i + 1) / trail.length;
      canvas.drawLine(
        trail[i],
        trail[i + 1],
        Paint()
          ..color = color.withValues(alpha: 0.55 * t)
          ..strokeWidth = math.max(2, 6 * scale * t)
          ..strokeCap = StrokeCap.round,
      );
    }
    final target = trail.last;
    final radius = math.max(12.0, 22 * scale);
    canvas.drawCircle(
      target,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: 0.9), color.withValues(alpha: 0.35), color.withValues(alpha: 0)],
          stops: const [0, 0.4, 1],
        ).createShader(Rect.fromCircle(center: target, radius: radius)),
    );
    canvas.drawCircle(target, math.max(2.5, 3.5 * scale), Paint()..color = Colors.white);
  }

  static TextPainter layoutText(String text, Color color, double fontSize, double maxWidth) {
    final rtl = _containsArabic(text);
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          height: 1.25,
          fontWeight: FontWeight.w600,
          fontFamilyFallback: AppTheme.arabicFontFallback,
        ),
      ),
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      textAlign: rtl ? TextAlign.right : TextAlign.left,
    )..layout(maxWidth: math.max(40, maxWidth));
  }

  /// Text is anchored at the tap: it grows to the right (Latin) or to the left (Arabic).
  static void paintText(Canvas canvas, Size size, Offset anchor, String text, Color color, double width) {
    final fontSize = math.max(8.0, width * scaleFor(size));
    final rtl = _containsArabic(text);
    final maxWidth = rtl ? anchor.dx : size.width - anchor.dx;
    final painter = layoutText(text, color, fontSize, maxWidth);
    painter.paint(canvas, Offset(rtl ? anchor.dx - painter.width : anchor.dx, anchor.dy));
  }

  /// Screen-space bounds of a text stroke, for the stroke eraser.
  static Rect textBounds(WhiteboardStrokeEntity s, Size size) {
    final anchor = toOffset(s.points.first, size);
    final text = s.text ?? '';
    final fontSize = math.max(8.0, s.strokeWidth * scaleFor(size));
    final rtl = _containsArabic(text);
    final painter = layoutText(text, Color(s.colorValue), fontSize, rtl ? anchor.dx : size.width - anchor.dx);
    final left = rtl ? anchor.dx - painter.width : anchor.dx;
    return Rect.fromLTWH(left, anchor.dy, painter.width, painter.height);
  }
}

/// Holds the recorded picture of the committed ink, rebuilt only when the board changes.
class WhiteboardInkCache {
  int _revision = -1;
  Size _size = Size.zero;
  int _page = -999;
  Set<String> _hidden = const {};
  ui.Picture? _picture;

  ui.Picture pictureFor({
    required Iterable<WhiteboardStrokeEntity> strokes,
    required int revision,
    required Size size,
    required int page,
    required Set<String> hidden,
  }) {
    final cached = _picture;
    if (cached != null && revision == _revision && size == _size && page == _page && identical(hidden, _hidden)) {
      return cached;
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final s in strokes) {
      if (hidden.contains(s.id)) continue;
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
    _picture?.dispose();
    _picture = recorder.endRecording();
    _revision = revision;
    _size = size;
    _page = page;
    _hidden = hidden;
    return _picture!;
  }

  void dispose() {
    _picture?.dispose();
    _picture = null;
  }
}

/// The committed ink of one page, on its own layer so the erasers only clear ink (never the
/// paper or the shared screen underneath). Also draws erasers that are still being dragged.
class WhiteboardInkPainter extends CustomPainter {
  WhiteboardInkPainter({
    required this.session,
    required this.page,
    required this.cache,
    required this.hidden,
    required this.localEraser,
    required Listenable repaint,
  })  : revision = session.revision,
        super(repaint: repaint);

  final WhiteboardSession session;
  final int revision;
  final int page;
  final WhiteboardInkCache cache;
  final Set<String> hidden;
  final ValueNotifier<WhiteboardStrokeEntity?> localEraser;

  @override
  void paint(Canvas canvas, Size size) {
    final picture = cache.pictureFor(
      strokes: session.strokesOnPage(page),
      revision: session.revision,
      size: size,
      page: page,
      hidden: hidden,
    );
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawPicture(picture);
    for (final live in session.live.strokes) {
      if (live.page != page || live.tool != WhiteboardTool.eraser) continue;
      WhiteboardStrokeRenderer.paint(canvas, size,
          tool: live.tool, color: Color(live.colorValue), width: live.strokeWidth, points: live.points);
    }
    final eraser = localEraser.value;
    if (eraser != null) {
      WhiteboardStrokeRenderer.paint(canvas, size,
          tool: eraser.tool, color: Color(eraser.colorValue), width: eraser.strokeWidth, points: eraser.points);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant WhiteboardInkPainter old) =>
      old.session != session ||
      old.revision != revision ||
      old.page != page ||
      !identical(old.hidden, hidden) ||
      old.cache != cache;
}

/// Strokes still being drawn: the local one and the teacher's live strokes on student screens.
class WhiteboardLivePainter extends CustomPainter {
  WhiteboardLivePainter({
    required this.session,
    required this.page,
    required this.localStroke,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final WhiteboardSession session;
  final int page;
  final ValueNotifier<WhiteboardStrokeEntity?> localStroke;

  @override
  void paint(Canvas canvas, Size size) {
    for (final live in session.live.strokes) {
      if (live.page != page || live.tool == WhiteboardTool.eraser) continue;
      WhiteboardStrokeRenderer.paint(canvas, size,
          tool: live.tool,
          color: Color(live.colorValue),
          width: live.strokeWidth,
          points: live.points,
          filled: live.filled);
    }
    final s = localStroke.value;
    if (s != null && s.tool != WhiteboardTool.eraser) {
      WhiteboardStrokeRenderer.paint(canvas, size,
          tool: s.tool, color: Color(s.colorValue), width: s.strokeWidth, points: s.points, filled: s.filled, text: s.text);
    }
  }

  @override
  bool shouldRepaint(covariant WhiteboardLivePainter old) => old.session != session || old.page != page;
}

/// Paper color and ruling (grid, lines or dots).
class WhiteboardPaperPainter extends CustomPainter {
  WhiteboardPaperPainter(this.background);

  final WhiteboardBackground background;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Color(background.paperColor));
    final ink = (background.isDark ? Colors.white : const Color(0xFF0F172A));
    final spacing = size.width / 32;
    if (spacing < 4) return;
    switch (background) {
      case WhiteboardBackground.grid:
        final minor = Paint()
          ..color = ink.withValues(alpha: 0.05)
          ..strokeWidth = 1;
        final major = Paint()
          ..color = ink.withValues(alpha: 0.10)
          ..strokeWidth = 1;
        var i = 0;
        for (double x = 0; x <= size.width; x += spacing, i++) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), i % 4 == 0 ? major : minor);
        }
        i = 0;
        for (double y = 0; y <= size.height; y += spacing, i++) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), i % 4 == 0 ? major : minor);
        }
      case WhiteboardBackground.lines:
        final line = Paint()
          ..color = const Color(0xFF2563EB).withValues(alpha: 0.16)
          ..strokeWidth = 1;
        for (double y = spacing * 1.5; y <= size.height; y += spacing * 1.2) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
        }
        canvas.drawLine(
          Offset(size.width - spacing * 2, 0),
          Offset(size.width - spacing * 2, size.height),
          Paint()
            ..color = const Color(0xFFEF4444).withValues(alpha: 0.25)
            ..strokeWidth = 1.2,
        );
      case WhiteboardBackground.dots:
        final dot = Paint()..color = ink.withValues(alpha: 0.18);
        for (double x = spacing; x < size.width; x += spacing) {
          for (double y = spacing; y < size.height; y += spacing) {
            canvas.drawCircle(Offset(x, y), 1.2, dot);
          }
        }
      case WhiteboardBackground.chalk:
      case WhiteboardBackground.dark:
        final faint = Paint()
          ..color = Colors.white.withValues(alpha: 0.035)
          ..strokeWidth = 1;
        for (double x = 0; x <= size.width; x += spacing * 2) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), faint);
        }
        for (double y = 0; y <= size.height; y += spacing * 2) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), faint);
        }
      case WhiteboardBackground.plain:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant WhiteboardPaperPainter old) => old.background != background;
}
