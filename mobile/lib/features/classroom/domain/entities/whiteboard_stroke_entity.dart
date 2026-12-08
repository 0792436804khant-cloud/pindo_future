/// Drawing tools of the live whiteboard. Names are sent over the wire and stored in snapshots,
/// so existing names must never be renamed (unknown names fall back to [pen]).
enum WhiteboardTool {
  pen,
  highlighter,
  eraser,
  rectangle,
  circle,
  line,
  arrow,
  coordinateSystem,
  laserPointer,
  text,
  triangle,

  /// Local-only tools: they never produce a stroke.
  strokeEraser,
  hand,
}

extension WhiteboardToolX on WhiteboardTool {
  bool get isFreehand =>
      this == WhiteboardTool.pen || this == WhiteboardTool.highlighter || this == WhiteboardTool.eraser;

  bool get isShape => const {
        WhiteboardTool.rectangle,
        WhiteboardTool.circle,
        WhiteboardTool.line,
        WhiteboardTool.arrow,
        WhiteboardTool.coordinateSystem,
        WhiteboardTool.triangle,
      }.contains(this);

  bool get canFill =>
      this == WhiteboardTool.rectangle || this == WhiteboardTool.circle || this == WhiteboardTool.triangle;
}

/// Page index of the annotation layer drawn over the camera / shared screen.
/// It is kept apart from the whiteboard pages so the two never mix.
const int kAnnotationLayerPage = -1;

class WhiteboardPoint {
  final double x; // Normalized 0.0 to 1.0
  final double y; // Normalized 0.0 to 1.0

  const WhiteboardPoint({required this.x, required this.y});

  Map<String, dynamic> toJson() => {
        'x': double.parse(x.toStringAsFixed(4)),
        'y': double.parse(y.toStringAsFixed(4)),
      };

  factory WhiteboardPoint.fromJson(Map<String, dynamic> json) {
    return WhiteboardPoint(
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      y: (json['y'] as num?)?.toDouble() ?? 0.0,
    );
  }

  @override
  bool operator ==(Object other) => other is WhiteboardPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

class WhiteboardStrokeEntity {
  final String id;
  final WhiteboardTool tool;
  final int colorValue;

  /// Line width (or font size for [WhiteboardTool.text]) for a board 1000 logical pixels wide;
  /// painters scale it to the real board width so every screen shows the same drawing.
  final double strokeWidth;
  final List<WhiteboardPoint> points;
  final String? text;
  final String authorIdentity;
  final String authorName;
  final DateTime timestamp;

  /// Whiteboard page (0-based), or [kAnnotationLayerPage] for the screen annotation layer.
  final int page;

  /// Shapes only: fill the inside with a light tint of the color.
  final bool filled;

  const WhiteboardStrokeEntity({
    required this.id,
    required this.tool,
    required this.colorValue,
    required this.strokeWidth,
    required this.points,
    this.text,
    required this.authorIdentity,
    required this.authorName,
    required this.timestamp,
    this.page = 0,
    this.filled = false,
  });

  WhiteboardStrokeEntity copyWith({
    String? id,
    List<WhiteboardPoint>? points,
    int? page,
    String? text,
  }) {
    return WhiteboardStrokeEntity(
      id: id ?? this.id,
      tool: tool,
      colorValue: colorValue,
      strokeWidth: strokeWidth,
      points: points ?? this.points,
      text: text ?? this.text,
      authorIdentity: authorIdentity,
      authorName: authorName,
      timestamp: timestamp,
      page: page ?? this.page,
      filled: filled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool.name,
        'color_value': colorValue,
        'stroke_width': double.parse(strokeWidth.toStringAsFixed(2)),
        'points': points.map((p) => p.toJson()).toList(),
        if (text != null) 'text': text,
        'author_identity': authorIdentity,
        'author_name': authorName,
        'timestamp': timestamp.toIso8601String(),
        if (page != 0) 'page': page,
        if (filled) 'filled': true,
      };

  factory WhiteboardStrokeEntity.fromJson(Map<String, dynamic> json) {
    final toolStr = json['tool'] as String? ?? 'pen';
    WhiteboardTool resolvedTool;
    try {
      resolvedTool = WhiteboardTool.values.byName(toolStr);
    } catch (_) {
      resolvedTool = WhiteboardTool.pen;
    }

    final rawPoints = json['points'] as List<dynamic>? ?? [];
    final points = rawPoints
        .whereType<Map>()
        .map((p) => WhiteboardPoint.fromJson(Map<String, dynamic>.from(p)))
        .toList();

    DateTime ts;
    try {
      ts = DateTime.parse(json['timestamp'] as String? ?? '');
    } catch (_) {
      ts = DateTime.now();
    }

    return WhiteboardStrokeEntity(
      id: json['id'] as String? ?? DateTime.now().millisecondsSinceEpoch.toString(),
      tool: resolvedTool,
      colorValue: (json['color_value'] as num?)?.toInt() ?? 0xFF0D9488,
      strokeWidth: (json['stroke_width'] as num?)?.toDouble() ?? 4.0,
      points: points,
      text: json['text'] as String?,
      authorIdentity: json['author_identity'] as String? ?? '',
      authorName: json['author_name'] as String? ?? 'Participant',
      timestamp: ts,
      page: (json['page'] as num?)?.toInt() ?? 0,
      filled: json['filled'] == true,
    );
  }
}
