import 'package:flutter/material.dart';

import '../../../domain/entities/whiteboard_stroke_entity.dart';
import '../../../services/whiteboard_session.dart';

/// The teacher's current pen settings, shared by the canvas and the toolbar.
class WhiteboardToolState extends ChangeNotifier {
  WhiteboardToolState({required Color color}) : _color = color;

  WhiteboardTool _tool = WhiteboardTool.pen;
  WhiteboardTool _lastShape = WhiteboardTool.rectangle;
  WhiteboardTool _lastEraser = WhiteboardTool.eraser;
  Color _color;
  double _width = 4;
  double _textSize = 34;
  bool _filled = false;
  bool _collapsed = false;

  WhiteboardTool get tool => _tool;
  WhiteboardTool get lastShape => _lastShape;
  WhiteboardTool get lastEraser => _lastEraser;
  Color get color => _color;
  double get width => _width;
  double get textSize => _textSize;
  bool get filled => _filled;
  bool get collapsed => _collapsed;

  set tool(WhiteboardTool value) {
    if (value.isShape) _lastShape = value;
    if (value == WhiteboardTool.eraser || value == WhiteboardTool.strokeEraser) _lastEraser = value;
    if (_tool == value) return;
    _tool = value;
    notifyListeners();
  }

  set color(Color value) {
    if (_color == value) return;
    _color = value;
    // Picking a color means the teacher wants to write with it.
    if (_tool == WhiteboardTool.eraser || _tool == WhiteboardTool.strokeEraser || _tool == WhiteboardTool.hand) {
      _tool = WhiteboardTool.pen;
    }
    notifyListeners();
  }

  set width(double value) {
    if (_width == value) return;
    _width = value;
    notifyListeners();
  }

  set textSize(double value) {
    if (_textSize == value) return;
    _textSize = value;
    notifyListeners();
  }

  set filled(bool value) {
    if (_filled == value) return;
    _filled = value;
    notifyListeners();
  }

  set collapsed(bool value) {
    if (_collapsed == value) return;
    _collapsed = value;
    notifyListeners();
  }
}

const List<Color> kWhiteboardPalette = [
  Color(0xFF0F172A),
  Color(0xFFFFFFFF),
  Color(0xFFEF4444),
  Color(0xFFF97316),
  Color(0xFFF59E0B),
  Color(0xFFFACC15),
  Color(0xFF22C55E),
  Color(0xFF0D9488),
  Color(0xFF06B6D4),
  Color(0xFF2563EB),
  Color(0xFF7C3AED),
  Color(0xFFDB2777),
  Color(0xFF92400E),
  Color(0xFF64748B),
];

const _accent = Color(0xFF2DD4BF);
const _panel = Color(0xF20F172A);

IconData whiteboardToolIcon(WhiteboardTool tool) => switch (tool) {
      WhiteboardTool.hand => Icons.pan_tool_alt_outlined,
      WhiteboardTool.pen => Icons.edit,
      WhiteboardTool.highlighter => Icons.brush,
      WhiteboardTool.line => Icons.horizontal_rule,
      WhiteboardTool.arrow => Icons.arrow_outward,
      WhiteboardTool.rectangle => Icons.crop_square,
      WhiteboardTool.circle => Icons.circle_outlined,
      WhiteboardTool.triangle => Icons.change_history,
      WhiteboardTool.coordinateSystem => Icons.timeline,
      WhiteboardTool.text => Icons.text_fields,
      WhiteboardTool.laserPointer => Icons.flare,
      WhiteboardTool.eraser => Icons.auto_fix_normal,
      WhiteboardTool.strokeEraser => Icons.layers_clear_outlined,
    };

String whiteboardToolLabel(WhiteboardTool tool) => switch (tool) {
      WhiteboardTool.hand => 'تحريك وتكبير (V)',
      WhiteboardTool.pen => 'قلم (P)',
      WhiteboardTool.highlighter => 'قلم تحديد (H)',
      WhiteboardTool.line => 'خط مستقيم (L)',
      WhiteboardTool.arrow => 'سهم (A)',
      WhiteboardTool.rectangle => 'مستطيل (R)',
      WhiteboardTool.circle => 'دائرة / إهليلج (O)',
      WhiteboardTool.triangle => 'مثلث',
      WhiteboardTool.coordinateSystem => 'معلم متعامد (محاور)',
      WhiteboardTool.text => 'كتابة نص (T)',
      WhiteboardTool.laserPointer => 'مؤشر ليزر (K)',
      WhiteboardTool.eraser => 'ممحاة (E)',
      WhiteboardTool.strokeEraser => 'ممحاة الخطوط الكاملة',
    };

/// Floating, collapsible toolbar of the whiteboard (and of the pen over the shared screen).
class WhiteboardToolbar extends StatelessWidget {
  const WhiteboardToolbar({
    super.key,
    required this.tools,
    required this.session,
    required this.annotationMode,
    required this.onUndo,
    required this.onRedo,
    required this.onClearPage,
    this.onClose,
  });

  final WhiteboardToolState tools;
  final WhiteboardSession session;
  final bool annotationMode;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onClearPage;
  final VoidCallback? onClose;

  static const List<WhiteboardTool> shapes = [
    WhiteboardTool.line,
    WhiteboardTool.arrow,
    WhiteboardTool.rectangle,
    WhiteboardTool.circle,
    WhiteboardTool.triangle,
    WhiteboardTool.coordinateSystem,
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([tools, session]),
      builder: (context, _) {
        final panel = Container(
          decoration: BoxDecoration(
            color: _panel,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 6)),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: tools.collapsed ? _collapsedRow() : _fullRow(context),
        );
        return Directionality(textDirection: TextDirection.rtl, child: panel);
      },
    );
  }

  Widget _collapsedRow() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _IconBtn(
          icon: Icons.unfold_more_rounded,
          tooltip: 'إظهار الأدوات',
          onTap: () => tools.collapsed = false,
        ),
        _IconBtn(icon: whiteboardToolIcon(tools.tool), tooltip: whiteboardToolLabel(tools.tool), selected: true),
        _ColorDot(color: tools.color, size: 18),
        const SizedBox(width: 6),
        if (onClose != null) _CloseButton(onTap: onClose!),
      ],
    );
  }

  Widget _fullRow(BuildContext context) {
    final t = tools.tool;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _IconBtn(
            icon: Icons.unfold_less_rounded,
            tooltip: 'إخفاء الأدوات لتوسيع مساحة الكتابة',
            onTap: () => tools.collapsed = true,
          ),
          const _Divider(),
          if (!annotationMode) _tool(WhiteboardTool.hand),
          _tool(WhiteboardTool.pen),
          _tool(WhiteboardTool.highlighter),
          _MenuButton(
            listenable: tools,
            icon: whiteboardToolIcon(tools.lastShape),
            tooltip: 'الأشكال الهندسية',
            selected: t.isShape,
            onPrimaryTap: () => tools.tool = tools.lastShape,
            menuBuilder: (close) => [
              for (final shape in shapes)
                _MenuRow(
                  icon: whiteboardToolIcon(shape),
                  label: whiteboardToolLabel(shape),
                  selected: t == shape,
                  onTap: () {
                    tools.tool = shape;
                    close();
                  },
                ),
              const Divider(color: Colors.white12, height: 8),
              _MenuRow(
                icon: tools.filled ? Icons.check_box : Icons.check_box_outline_blank,
                label: 'تعبئة الشكل بلون خفيف',
                selected: tools.filled,
                onTap: () => tools.filled = !tools.filled,
              ),
            ],
          ),
          if (!annotationMode) _tool(WhiteboardTool.text),
          _tool(WhiteboardTool.laserPointer),
          _MenuButton(
            listenable: tools,
            icon: whiteboardToolIcon(tools.lastEraser),
            tooltip: 'الممحاة',
            selected: t == WhiteboardTool.eraser || t == WhiteboardTool.strokeEraser,
            onPrimaryTap: () => tools.tool = tools.lastEraser,
            menuBuilder: (close) => [
              _MenuRow(
                icon: whiteboardToolIcon(WhiteboardTool.eraser),
                label: 'ممحاة جزئية (تمسح ما تمر عليه)',
                selected: t == WhiteboardTool.eraser,
                onTap: () {
                  tools.tool = WhiteboardTool.eraser;
                  close();
                },
              ),
              _MenuRow(
                icon: whiteboardToolIcon(WhiteboardTool.strokeEraser),
                label: 'ممحاة الخطوط (تحذف الخط كاملاً)',
                selected: t == WhiteboardTool.strokeEraser,
                onTap: () {
                  tools.tool = WhiteboardTool.strokeEraser;
                  close();
                },
              ),
              const Divider(color: Colors.white12, height: 8),
              _MenuRow(
                icon: Icons.delete_sweep_outlined,
                label: annotationMode ? 'مسح كل الكتابة على الشاشة' : 'مسح الصفحة الحالية',
                danger: true,
                onTap: () {
                  close();
                  onClearPage();
                },
              ),
            ],
          ),
          const _Divider(),
          _MenuButton(
            listenable: tools,
            tooltip: 'اللون',
            selected: false,
            child: _ColorDot(color: tools.color, size: 22),
            menuBuilder: (close) => [_ColorPanel(tools: tools, onPicked: close)],
          ),
          _MenuButton(
            listenable: tools,
            tooltip: tools.tool == WhiteboardTool.text ? 'حجم النص' : 'سُمك الخط',
            selected: false,
            child: _WidthPreview(width: tools.width, color: tools.color),
            menuBuilder: (close) => [_WidthPanel(tools: tools)],
          ),
          const _Divider(),
          _IconBtn(
            icon: Icons.undo_rounded,
            tooltip: 'تراجع (Ctrl+Z)',
            onTap: session.canUndo(annotation: annotationMode) ? onUndo : null,
          ),
          _IconBtn(
            icon: Icons.redo_rounded,
            tooltip: 'إعادة (Ctrl+Y)',
            onTap: session.canRedo(annotation: annotationMode) ? onRedo : null,
          ),
          if (onClose != null) ...[
            const _Divider(),
            _CloseButton(onTap: onClose!),
          ],
        ],
      ),
    );
  }

  Widget _tool(WhiteboardTool tool) => _IconBtn(
        icon: whiteboardToolIcon(tool),
        tooltip: whiteboardToolLabel(tool),
        selected: tools.tool == tool,
        onTap: () => tools.tool = tool,
      );
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 24,
        margin: const EdgeInsets.symmetric(horizontal: 5),
        color: Colors.white.withValues(alpha: 0.16),
      );
}

class _IconBtn extends StatelessWidget {
  const _IconBtn({required this.icon, required this.tooltip, this.onTap, this.selected = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null || selected;
    return Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1.5),
        child: Material(
          color: selected ? _accent.withValues(alpha: 0.22) : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
            side: BorderSide(color: selected ? _accent.withValues(alpha: 0.8) : Colors.transparent),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: onTap,
            child: SizedBox(
              width: 38,
              height: 38,
              child: Icon(
                icon,
                size: 20,
                color: selected ? Colors.white : (enabled ? Colors.white70 : Colors.white24),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: FilledButton.icon(
          onPressed: onTap,
          icon: const Icon(Icons.close, size: 15),
          label: const Text('إغلاق القلم', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFEF4444),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            minimumSize: const Size(0, 36),
          ),
        ),
      );
}

/// A toolbar button that opens a small panel (shapes, eraser, color, width).
class _MenuButton extends StatefulWidget {
  const _MenuButton({
    this.icon,
    this.child,
    required this.tooltip,
    required this.selected,
    required this.menuBuilder,
    required this.listenable,
    this.onPrimaryTap,
  });

  final Listenable listenable;

  final IconData? icon;
  final Widget? child;
  final String tooltip;
  final bool selected;
  final List<Widget> Function(VoidCallback close) menuBuilder;

  /// Tapping an unselected button picks its tool directly; tapping it again opens the menu.
  final VoidCallback? onPrimaryTap;

  @override
  State<_MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends State<_MenuButton> {
  final MenuController _menu = MenuController();

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      controller: _menu,
      style: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(Color(0xFA111827)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
          ),
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
      ),
      menuChildren: [
        Directionality(
          textDirection: TextDirection.rtl,
          child: ListenableBuilder(
            // Rebuild the open panel when the selection changes.
            listenable: widget.listenable,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: widget.menuBuilder(_menu.close),
            ),
          ),
        ),
      ],
      builder: (context, controller, _) {
        void onTap() {
          if (controller.isOpen) {
            controller.close();
          } else if (!widget.selected && widget.onPrimaryTap != null) {
            widget.onPrimaryTap!();
          } else {
            controller.open();
          }
        }

        return Tooltip(
          message: widget.tooltip,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.5),
            child: Material(
              color: widget.selected ? _accent.withValues(alpha: 0.22) : Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
                side: BorderSide(color: widget.selected ? _accent.withValues(alpha: 0.8) : Colors.transparent),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: onTap,
                onLongPress: controller.open,
                child: SizedBox(
                  height: 38,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        widget.child ??
                            Icon(widget.icon, size: 20, color: widget.selected ? Colors.white : Colors.white70),
                        const Icon(Icons.arrow_drop_down, size: 16, color: Colors.white38),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label, required this.onTap, this.selected = false, this.danger = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFF87171) : (selected ? _accent : Colors.white);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? _accent.withValues(alpha: 0.12) : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 10),
            Text(label, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, required this.size, this.selected = false});

  final Color color;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: selected ? _accent : Colors.white54, width: selected ? 3 : 1.4),
          boxShadow: selected ? [BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 8)] : null,
        ),
      );
}

class _ColorPanel extends StatefulWidget {
  const _ColorPanel({required this.tools, required this.onPicked});

  final WhiteboardToolState tools;
  final VoidCallback onPicked;

  @override
  State<_ColorPanel> createState() => _ColorPanelState();
}

class _ColorPanelState extends State<_ColorPanel> {
  late HSVColor _custom = HSVColor.fromColor(widget.tools.color);

  @override
  Widget build(BuildContext context) {
    final current = widget.tools.color;
    return SizedBox(
      width: 260,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('الألوان', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in kWhiteboardPalette)
                  GestureDetector(
                    onTap: () {
                      widget.tools.color = c;
                      widget.onPicked();
                    },
                    child: _ColorDot(color: c, size: 28, selected: c.toARGB32() == current.toARGB32()),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('لون مخصص', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
            _slider(
              value: _custom.hue,
              max: 360,
              gradient: [
                for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
              ],
              onChanged: (v) => _setCustom(_custom.withHue(v)),
            ),
            _slider(
              value: _custom.value,
              max: 1,
              gradient: [Colors.black, _custom.withValue(1).toColor()],
              onChanged: (v) => _setCustom(_custom.withValue(v)),
            ),
            _slider(
              value: _custom.saturation,
              max: 1,
              gradient: [Colors.white, _custom.withSaturation(1).toColor()],
              onChanged: (v) => _setCustom(_custom.withSaturation(v)),
            ),
          ],
        ),
      ),
    );
  }

  void _setCustom(HSVColor color) {
    setState(() => _custom = color);
    widget.tools.color = color.toColor();
  }

  Widget _slider({
    required double value,
    required double max,
    required List<Color> gradient,
    required ValueChanged<double> onChanged,
  }) {
    return SizedBox(
      height: 34,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            height: 10,
            margin: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: gradient),
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          SliderTheme(
            data: const SliderThemeData(
              trackHeight: 0,
              thumbColor: Colors.white,
              overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(value: value.clamp(0, max), max: max, onChanged: onChanged),
          ),
        ],
      ),
    );
  }
}

class _WidthPreview extends StatelessWidget {
  const _WidthPreview({required this.width, required this.color});

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final d = (width * 1.3).clamp(3.0, 20.0);
    return SizedBox(
      width: 24,
      height: 24,
      child: Center(
        child: Container(
          width: d,
          height: d,
          decoration: BoxDecoration(
            color: color.computeLuminance() < 0.08 ? Colors.white : color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class _WidthPanel extends StatelessWidget {
  const _WidthPanel({required this.tools});

  final WhiteboardToolState tools;

  static const presets = [2.0, 4.0, 7.0, 12.0, 20.0];
  static const textPresets = [24.0, 34.0, 46.0, 64.0];

  @override
  Widget build(BuildContext context) {
    final isText = tools.tool == WhiteboardTool.text;
    return SizedBox(
      width: 260,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isText ? 'حجم النص' : 'سُمك الخط',
              style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final w in isText ? textPresets : presets)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => isText ? tools.textSize = w : tools.width = w,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (isText ? tools.textSize : tools.width) == w ? _accent : Colors.white12,
                          width: 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: isText
                          ? Text('أ', style: TextStyle(color: Colors.white, fontSize: w * 0.42))
                          : Container(
                              width: (w * 1.2).clamp(3, 26),
                              height: (w * 1.2).clamp(3, 26),
                              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                            ),
                    ),
                  ),
              ],
            ),
            Slider(
              value: isText ? tools.textSize : tools.width,
              min: isText ? 14 : 1,
              max: isText ? 96 : 30,
              activeColor: _accent,
              label: (isText ? tools.textSize : tools.width).round().toString(),
              divisions: isText ? 82 : 29,
              onChanged: (v) => isText ? tools.textSize = v : tools.width = v,
            ),
          ],
        ),
      ),
    );
  }
}
