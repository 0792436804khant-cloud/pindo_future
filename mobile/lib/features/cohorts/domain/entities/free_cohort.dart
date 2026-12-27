/// Free cohorts: the administration agrees first, then students ask to enter and the teacher or
/// the institution answers. Nothing here is ever paid.
library;

Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
String? _text(Object? v) {
  final s = v?.toString().trim();
  return s == null || s.isEmpty ? null : s;
}

/// Where the agreement with the administration stands, as the cohort's owner sees it.
class FreeReview {
  static const pending = 'pending';
  static const terms = 'terms';
  static const approved = 'approved';
  static const rejected = 'rejected';
  static const ended = 'ended';

  final String status;
  final String label;
  final String? conditions;
  final String? reviewNote;
  final String? ownerNote;

  const FreeReview({required this.status, required this.label, this.conditions, this.reviewNote, this.ownerNote});

  /// Null when the cohort sells everything it offers.
  static FreeReview? fromJson(Object? json) {
    final map = _map(json);
    final status = _text(map['status']);
    if (status == null) return null;
    return FreeReview(
      status: status,
      label: _text(map['label']) ?? 'فوج مجاني',
      conditions: _text(map['conditions']),
      reviewNote: _text(map['review_note']),
      ownerNote: _text(map['owner_note']),
    );
  }
}

/// A student waiting to enter a free cohort, as the teacher or the institution reads it.
class CohortJoinRequest {
  final int id;
  final int cohortId;
  final String cohortName;
  final String? institutionName;
  final int? freePlaces;
  final String packageType;
  final String? message;
  final DateTime? requestedAt;
  final String studentName;
  final String? studentNumber;
  final int? wilaya;
  final String? academicLevel;
  final String? stream;
  final String? registeredAt;

  const CohortJoinRequest({
    required this.id,
    required this.cohortId,
    required this.cohortName,
    this.institutionName,
    this.freePlaces,
    this.packageType = 'full_bundle',
    this.message,
    this.requestedAt,
    required this.studentName,
    this.studentNumber,
    this.wilaya,
    this.academicLevel,
    this.stream,
    this.registeredAt,
  });

  factory CohortJoinRequest.fromJson(Map<String, dynamic> json) {
    final student = _map(json['student']);
    return CohortJoinRequest(
      id: _int(json['id']),
      cohortId: _int(json['cohort_id']),
      cohortName: _text(json['cohort_name']) ?? 'فوج',
      institutionName: _text(json['institution_name']),
      freePlaces: json['free_places'] == null ? null : _int(json['free_places']),
      packageType: _text(json['package_type']) ?? 'full_bundle',
      message: _text(json['message']),
      requestedAt: DateTime.tryParse('${json['requested_at']}')?.toLocal(),
      studentName: _text(student['name']) ?? 'تلميذ',
      studentNumber: _text(student['student_id']),
      wilaya: student['wilaya'] == null ? null : _int(student['wilaya']),
      academicLevel: _text(student['academic_level']),
      stream: _text(student['stream']),
      registeredAt: _text(student['registered_at']),
    );
  }
}

/// The student's own last request to one free cohort.
class MyJoinRequest {
  final int cohortId;
  final String cohortName;
  final String? teacherName;
  final String status;
  final String? reason;
  final DateTime? decidedAt;

  const MyJoinRequest({
    required this.cohortId,
    required this.cohortName,
    this.teacherName,
    required this.status,
    this.reason,
    this.decidedAt,
  });

  bool get isWaiting => status == 'pending';
  bool get isRefused => status == 'rejected';

  /// Worth showing in «حصصي»: waiting, or refused in the last few days.
  bool get isNews => isWaiting || (isRefused && decidedAt != null && DateTime.now().difference(decidedAt!).inDays < 3);

  factory MyJoinRequest.fromJson(Map<String, dynamic> json) => MyJoinRequest(
        cohortId: _int(json['cohort_id']),
        cohortName: _text(json['cohort_name']) ?? 'فوج',
        teacherName: _text(json['teacher_name']),
        status: _text(json['status']) ?? 'pending',
        reason: _text(json['reason']),
        decidedAt: DateTime.tryParse('${json['decided_at']}')?.toLocal(),
      );
}
