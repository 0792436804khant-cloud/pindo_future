/// One student's line in a speaking report (one session or a whole cohort).
class SpeakingReportLine {
  final int studentId;
  final String name;
  final int grantsCount;
  final int allowedSeconds;
  final int spokenSeconds;

  /// Cohort reports only: sessions in which the teacher opened this student's microphone.
  final int? sessionsWithMic;

  const SpeakingReportLine({
    required this.studentId,
    required this.name,
    this.grantsCount = 0,
    this.allowedSeconds = 0,
    this.spokenSeconds = 0,
    this.sessionsWithMic,
  });

  factory SpeakingReportLine.fromJson(Map<String, dynamic> json) => SpeakingReportLine(
        studentId: (json['student_id'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? 'تلميذ',
        grantsCount: (json['grants_count'] as num?)?.toInt() ?? 0,
        allowedSeconds: (json['allowed_seconds'] as num?)?.toInt() ?? 0,
        spokenSeconds: (json['spoken_seconds'] as num?)?.toInt() ?? 0,
        sessionsWithMic: (json['sessions_with_mic'] as num?)?.toInt(),
      );
}

class SpeakingReport {
  final String title;
  final List<SpeakingReportLine> lines;

  /// Cohort reports only.
  final int? sessionsCount;

  const SpeakingReport({required this.title, this.lines = const [], this.sessionsCount});

  int get spokenSeconds => lines.fold(0, (sum, l) => sum + l.spokenSeconds);
  int get studentsWhoSpoke => lines.where((l) => l.spokenSeconds > 0).length;

  factory SpeakingReport.fromJson(Map<String, dynamic> json) => SpeakingReport(
        title: (json['title'] ?? json['name']) as String? ?? '',
        sessionsCount: (json['sessions_count'] as num?)?.toInt(),
        lines: (json['students'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SpeakingReportLine.fromJson)
            .toList(),
      );
}

/// "2 د 05 ث", "45 ث", "1 سا 03 د".
String formatSpeakingDuration(int seconds) {
  if (seconds < 60) return '$seconds ث';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes د ${(seconds % 60).toString().padLeft(2, '0')} ث';
  return '${minutes ~/ 60} سا ${(minutes % 60).toString().padLeft(2, '0')} د';
}
