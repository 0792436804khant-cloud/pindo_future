/// Speaking mode: the teacher opens students' microphones, the server enforces it on LiveKit.
/// Every student joins listen-only; these are the limits the server applies.
class SpeakingSettings {
  final bool enabled;
  final int maxOpenMics;

  /// Above this many students in the room "open all" is refused; one microphone at a time still works.
  final int openAllMaxStudents;

  const SpeakingSettings({
    this.enabled = true,
    this.maxOpenMics = 6,
    this.openAllMaxStudents = 30,
  });

  factory SpeakingSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const SpeakingSettings();
    return SpeakingSettings(
      enabled: json['enabled'] != false,
      maxOpenMics: (json['max_open_mics'] as num?)?.toInt() ?? 6,
      openAllMaxStudents: (json['open_all_max_students'] as num?)?.toInt() ?? 30,
    );
  }
}

/// A student whose microphone the teacher opened.
class SpeakingGrant {
  final int studentId;
  final String identity;
  final String name;
  final DateTime? grantedAt;

  const SpeakingGrant({
    required this.studentId,
    required this.identity,
    required this.name,
    this.grantedAt,
  });

  factory SpeakingGrant.fromJson(Map<String, dynamic> json) {
    final id = (json['student_id'] as num?)?.toInt() ?? 0;
    return SpeakingGrant(
      studentId: id,
      identity: json['identity'] as String? ?? 'student_$id',
      name: json['name'] as String? ?? 'تلميذ',
      grantedAt: DateTime.tryParse(json['granted_at'] as String? ?? ''),
    );
  }
}

class SpeakingModeState {
  final SpeakingSettings settings;
  final List<SpeakingGrant> grants;

  const SpeakingModeState({
    this.settings = const SpeakingSettings(),
    this.grants = const [],
  });

  int get openCount => grants.length;
  bool get isFull => openCount >= settings.maxOpenMics;

  bool isGranted(String identity) => grants.any((g) => g.identity == identity);

  factory SpeakingModeState.fromJson(Map<String, dynamic> json) {
    return SpeakingModeState(
      settings: SpeakingSettings.fromJson(json),
      grants: (json['grants'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SpeakingGrant.fromJson)
          .toList(),
    );
  }
}

/// The student's numeric id from their LiveKit identity (`student_42` → 42).
int? studentIdFromIdentity(String identity) {
  if (!identity.startsWith('student_')) return null;
  return int.tryParse(identity.substring('student_'.length));
}
