import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/entities/whiteboard_stroke_entity.dart';
import '../../../services/recording_scene.dart';
import '../../../services/whiteboard_session.dart';
import 'whiteboard_painters.dart';

/// Draws the whiteboard into the class recording with the same painters as the live board, so the
/// video shows exactly what the students saw, including the stroke being drawn.
class RecordingBoardPainter {
  RecordingBoardPainter({required this.session, required this.title});

  final WhiteboardSession session;
  final String title;
  final WhiteboardInkCache _inkCache = WhiteboardInkCache();
  final ValueNotifier<WhiteboardStrokeEntity?> _stroke = ValueNotifier(null);
  final ValueNotifier<WhiteboardStrokeEntity?> _eraser = ValueNotifier(null);

  void paint(Canvas canvas, Size size, RecordingOverlayKind kind) {
    switch (kind) {
      case RecordingOverlayKind.none:
        break;
      case RecordingOverlayKind.board:
        WhiteboardPaperPainter(session.background).paint(canvas, size);
        _ink(canvas, size, session.page);
      case RecordingOverlayKind.annotation:
        _ink(canvas, size, kAnnotationLayerPage);
      case RecordingOverlayKind.placeholder:
        _placeholder(canvas, size);
    }
  }

  void _ink(Canvas canvas, Size size, int page) {
    final drawing = session.drawing.value;
    final here = drawing != null && drawing.page == page ? drawing : null;
    _eraser.value = here?.tool == WhiteboardTool.eraser ? here : null;
    _stroke.value = here?.tool == WhiteboardTool.eraser ? null : here;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    WhiteboardInkPainter(
      session: session,
      page: page,
      cache: _inkCache,
      hidden: const {},
      localEraser: _eraser,
      repaint: session,
    ).paint(canvas, size);
    WhiteboardLivePainter(session: session, page: page, localStroke: _stroke, repaint: session).paint(canvas, size);
    canvas.restore();
  }

  void _placeholder(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(
      area,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F172A), Color(0xFF1E1B4B)],
        ).createShader(area),
    );
    final unit = math.min(size.width, size.height);
    final heading = _text(title, unit * 0.065, Colors.white, FontWeight.w700, size.width * 0.86);
    final note = _text('الكاميرا متوقفة مؤقتاً', unit * 0.04, const Color(0xFF94A3B8), FontWeight.w500, size.width * 0.86);
    final gap = unit * 0.03;
    final top = (size.height - heading.height - gap - note.height) / 2;
    heading.paint(canvas, Offset((size.width - heading.width) / 2, top));
    note.paint(canvas, Offset((size.width - note.width) / 2, top + heading.height + gap));
    heading.dispose();
    note.dispose();
  }

  TextPainter _text(String text, double fontSize, Color color, FontWeight weight, double maxWidth) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontWeight: weight,
            height: 1.4,
            fontFamilyFallback: AppTheme.arabicFontFallback,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
        maxLines: 3,
        ellipsis: '…',
      )..layout(maxWidth: maxWidth);

  void dispose() {
    _inkCache.dispose();
    _stroke.dispose();
    _eraser.dispose();
  }
}
