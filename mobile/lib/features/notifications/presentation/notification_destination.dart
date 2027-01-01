import '../../auth/domain/entities/user.dart';

/// The places a notification can open.
enum NotificationTarget {
  live,
  supportCase,
  teacherPage,
  myCohort,
  recording,
  joinRequests,
  cohortStudents,
  teacherLibrary,
  teacherInstitutions,

  /// A section of the dashboard of this account.
  tab,

  /// A page of the control center, in the browser.
  controlCenter,

  /// Nothing to open: the whole message is shown.
  message,
}

/// Where a tapped notification leads, from its type, its data and who received it. Every type the
/// server sends has an answer here; an unknown one shows its message, so a tap always does something.
class NotificationDestination {
  final NotificationTarget target;
  final int? id;
  final int? tab;
  final String? teacherId;
  final String? page;

  const NotificationDestination(this.target, {this.id, this.tab, this.teacherId, this.page});

  const NotificationDestination.message() : this(NotificationTarget.message);

  const NotificationDestination.section(int index) : this(NotificationTarget.tab, tab: index);

  // The sections of each dashboard, in their order on screen.
  static const int studentClasses = 1, studentSubscriptions = 2, studentLibrary = 3, studentAccount = 4;
  static const int teacherCohorts = 1, teacherSchedule = 2, teacherMoney = 3, teacherAccount = 4;
  static const int parentHome = 0, parentAttendance = 1, parentSchedule = 2;
  static const int institutionHome = 0, institutionTeachers = 1, institutionCohorts = 2, institutionMoney = 3;
  static const int adminTeachers = 1, adminReceipts = 2, adminPayouts = 3, adminInstitutions = 5;

  factory NotificationDestination.of(Map<String, dynamic> data, UserRole role) {
    final type = '${data['type'] ?? ''}';
    if (type == 'support_case') {
      final id = _int(data['case_id']);
      if (id != null) {
        return NotificationDestination(NotificationTarget.supportCase, id: id, page: data['case_type'] == 'report' ? 'reports' : 'cases');
      }
    }
    return switch (role) {
      UserRole.student => _student(type, data),
      UserRole.teacher => _teacher(type, data),
      UserRole.parent => _parent(type, data),
      UserRole.institution => _institution(type, data),
      UserRole.admin => _admin(type, data),
    };
  }

  static NotificationDestination _student(String type, Map<String, dynamic> data) {
    final cohortId = _int(data['cohort_id']);
    final teacherId = _text(data['teacher_id']);
    final cohort = cohortId == null ? null : NotificationDestination(NotificationTarget.myCohort, id: cohortId, teacherId: teacherId);
    final offers = teacherId == null ? null : NotificationDestination(NotificationTarget.teacherPage, id: cohortId, teacherId: teacherId);

    if (_isLive(type, data) && _text(data['session_id']) != null) return const NotificationDestination(NotificationTarget.live);
    if (data['action'] == 'renew') return cohort ?? const NotificationDestination.section(studentSubscriptions);
    switch (type) {
      case 'recording_ready':
        final recording = _int(data['recording_id']);
        return recording == null
            ? const NotificationDestination.section(studentLibrary)
            : NotificationDestination(NotificationTarget.recording, id: recording);
      case 'subscription_pending' || 'subscription_rejected':
        return const NotificationDestination.section(studentSubscriptions);
      case 'subscription_approved' || 'payment_confirmed' || 'course_enrolled':
        return cohort ?? const NotificationDestination.section(studentSubscriptions);
      case 'cohort_added' || 'cohort_join_accepted' || 'cohort_no_longer_free':
        return cohort ?? const NotificationDestination.section(studentClasses);
      case 'teacher_new_cohort' || 'cohort_invitation' || 'cohort_join_rejected':
        return offers ?? const NotificationDestination.message();
      case 'guardian_linked':
        return const NotificationDestination.section(studentAccount);
    }
    if (_isClass(type)) return cohort ?? const NotificationDestination.section(studentClasses);
    return const NotificationDestination.message();
  }

  static NotificationDestination _teacher(String type, Map<String, dynamic> data) {
    final cohortId = _int(data['cohort_id']);
    if (type == 'cohort_join_requested') return NotificationDestination(NotificationTarget.joinRequests, id: cohortId);
    if (type == 'cohort_receipt_submitted' || type == 'new_enrollment') {
      return cohortId == null
          ? const NotificationDestination.section(teacherMoney)
          : NotificationDestination(NotificationTarget.cohortStudents, id: cohortId);
    }
    if (type == 'recordings_expiring') return const NotificationDestination(NotificationTarget.teacherLibrary);
    if (type == 'institution_cohort_assigned') return const NotificationDestination.section(teacherCohorts);
    if (type.startsWith('institution')) return const NotificationDestination(NotificationTarget.teacherInstitutions);
    if (type.startsWith('teacher_verif')) return const NotificationDestination.section(teacherAccount);
    if (_isMoney(type)) return const NotificationDestination.section(teacherMoney);
    if (type.startsWith('cohort_')) return const NotificationDestination.section(teacherCohorts);
    if (_isClass(type) || _isLive(type, data)) return const NotificationDestination.section(teacherSchedule);
    return const NotificationDestination.message();
  }

  static NotificationDestination _parent(String type, Map<String, dynamic> data) {
    if (type == 'guardian_removed') return const NotificationDestination.message();
    if (_isLive(type, data)) return const NotificationDestination.section(parentAttendance);
    if (type == 'guardian_alert' || _isClass(type)) return const NotificationDestination.section(parentSchedule);
    return const NotificationDestination.message();
  }

  static NotificationDestination _institution(String type, Map<String, dynamic> data) {
    if (type == 'cohort_join_requested') return NotificationDestination(NotificationTarget.joinRequests, id: _int(data['cohort_id']));
    if (type == 'institution_invitation_declined' || type.startsWith('institution_member')) {
      return const NotificationDestination.section(institutionTeachers);
    }
    if (type.startsWith('institution')) return const NotificationDestination.section(institutionHome);
    if (type == 'new_enrollment' || _isMoney(type)) return const NotificationDestination.section(institutionMoney);
    if (type.startsWith('cohort_')) return const NotificationDestination.section(institutionCohorts);
    return const NotificationDestination.message();
  }

  static NotificationDestination _admin(String type, Map<String, dynamic> data) => switch (type) {
        'receipts_due' => const NotificationDestination.section(adminReceipts),
        'teacher_payout_requested' => const NotificationDestination.section(adminPayouts),
        'teacher_review_requested' => const NotificationDestination.section(adminTeachers),
        'institution_review_requested' => const NotificationDestination.section(adminInstitutions),
        'cohort_free_review_requested' ||
        'cohort_free_terms_accepted' =>
          const NotificationDestination(NotificationTarget.controlCenter, page: 'cohorts'),
        'support_case_staff' => NotificationDestination(NotificationTarget.controlCenter, page: data['report_id'] != null ? 'reports' : 'cases'),
        'payment_account_changed' => const NotificationDestination(NotificationTarget.controlCenter, page: 'settings'),
        _ => const NotificationDestination.message(),
      };

  static bool _isLive(String type, Map<String, dynamic> data) =>
      type == 'live_session_started' || data['channel'] == 'live' || data['channel'] == 'pindo_live';

  static bool _isClass(String type) => type == 'live_session_starting' || type == 'reminder' || type.startsWith('session');

  static bool _isMoney(String type) => type.startsWith('payout_') || type.startsWith('earning_');

  static int? _int(Object? value) {
    final n = int.tryParse('$value');
    return n == null || n <= 0 ? null : n;
  }

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty || text == 'null' ? null : text;
  }
}
