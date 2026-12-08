import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A small video thumbnail over the stage (the teacher's camera over the whiteboard or the shared
/// screen) that can be dragged out of the way, and shrunk to a dot with a tap on its corner button.
/// Fill a Stack with it: it lets touches through everywhere except on the thumbnail itself.
class DraggableStageThumbnail extends StatefulWidget {
  const DraggableStageThumbnail({
    super.key,
    required this.child,
    this.size = const Size(140, 98),
    this.margin = 14,
    this.borderColor = const Color(0xFF0D9488),
  });

  final Widget child;
  final Size size;
  final double margin;
  final Color borderColor;

  @override
  State<DraggableStageThumbnail> createState() => _DraggableStageThumbnailState();
}

class _DraggableStageThumbnailState extends State<DraggableStageThumbnail> {
  /// Top-left corner; null = bottom-right corner (the default).
  Offset? _at;
  bool _minimized = false;

  static const double _dot = 40;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final box = _minimized ? const Size(_dot, _dot) : widget.size;
      final maxX = math.max(0.0, constraints.maxWidth - box.width);
      final maxY = math.max(0.0, constraints.maxHeight - box.height);
      final at = _at ?? Offset(maxX - widget.margin, maxY - widget.margin);
      final pos = Offset(at.dx.clamp(0.0, maxX), at.dy.clamp(0.0, maxY));

      return Stack(
        children: [
          Positioned(
            left: pos.dx,
            top: pos.dy,
            width: box.width,
            height: box.height,
            child: GestureDetector(
              key: const ValueKey('stage_thumbnail'),
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) => setState(() {
                final next = pos + d.delta;
                _at = Offset(next.dx.clamp(0.0, maxX), next.dy.clamp(0.0, maxY));
              }),
              onTap: _minimized ? () => setState(() => _minimized = false) : null,
              child: _minimized ? _dotView() : _fullView(),
            ),
          ),
        ],
      );
    });
  }

  Widget _fullView() {
    return Stack(
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: widget.borderColor, width: 2),
              ),
              child: widget.child,
            ),
          ),
        ),
        Positioned(
          top: 4,
          left: 4,
          child: Tooltip(
            message: 'تصغير الكاميرا',
            child: InkWell(
              key: const ValueKey('stage_thumbnail_minimize'),
              onTap: () => setState(() => _minimized = true),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                child: const Icon(Icons.remove_rounded, size: 16, color: Colors.white),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _dotView() {
    return Tooltip(
      message: 'إظهار الكاميرا',
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xE60F172A),
          shape: BoxShape.circle,
          border: Border.all(color: widget.borderColor, width: 2),
        ),
        child: const Icon(Icons.videocam_rounded, size: 20, color: Colors.white),
      ),
    );
  }
}
