import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pindo_future_mobile/core/utils/session_window_helper.dart';
import 'package:pindo_future_mobile/features/cohorts/domain/entities/cohort_offers.dart';

/// Today's offers of a cohort, for renewing or changing the package.
class CohortRenewalOffer {
  final CohortOffers offers;
  final int includedSessionsCount;
  final int extraSessionsCount;
  final bool extraSessionsIsPaid;
  final int extraSessionPrice;

  const CohortRenewalOffer({
    required this.offers,
    this.includedSessionsCount = 8,
    this.extraSessionsCount = 0,
    this.extraSessionsIsPaid = false,
    this.extraSessionPrice = 0,
  });

  factory CohortRenewalOffer.fromJson(Map<String, dynamic> json) {
    int number(String key) => (json[key] as num?)?.round() ?? 0;
    return CohortRenewalOffer(
      offers: CohortOffers.fromJson(json),
      includedSessionsCount: number('included_sessions_count'),
      extraSessionsCount: number('extra_sessions_count'),
      extraSessionsIsPaid: json['extra_sessions_is_paid'] == true,
      extraSessionPrice: number('extra_session_price'),
    );
  }

  bool get isPaid => !offers.isFree;

  /// Price of [packageType] today; 0 when it is free or no longer sold.
  int priceOf(String packageType) => offers.priceOf(packageType) ?? 0;
}

class StudentEnrolledCohortItem {
  final int cohortId;
  final String cohortName;
  final String subject;
  final String teacherName;
  final int sessionsQuota;

  /// Classes used up, also those the student missed ([sessionsAbsent]).
  final int sessionsAttended;
  final int sessionsAbsent;
  final int remainingSessions;
  final bool hasRemainingSessions;
  final bool liveAccess;
  final bool libraryAccess;
  final String packageType;
  final String? endsAt;
  final CohortRenewalOffer? renewal;

  /// Nothing is paid here: entered by a request, with nothing to renew.
  final bool isFree;

  /// Classes are not counted down.
  final bool unlimitedSessions;

  /// The paid time is over: the student is outside until it is renewed.
  final bool hasEnded;

  /// A payment receipt for this cohort waits for an answer.
  final bool receiptPending;
  final StudentNextSession? nextSession;
  final List<StudentNextSession> upcomingSessions;

  const StudentEnrolledCohortItem({
    required this.cohortId,
    required this.cohortName,
    required this.subject,
    required this.teacherName,
    required this.sessionsQuota,
    required this.sessionsAttended,
    this.sessionsAbsent = 0,
    required this.remainingSessions,
    required this.hasRemainingSessions,
    required this.liveAccess,
    required this.libraryAccess,
    this.packageType = 'full_bundle',
    this.endsAt,
    this.renewal,
    this.isFree = false,
    this.unlimitedSessions = false,
    this.hasEnded = false,
    this.receiptPending = false,
    this.nextSession,
    this.upcomingSessions = const [],
  });

  String get packageName => CohortOffers.nameOf(packageType);

  /// Why this subscription should be renewed now; null when there is no hurry or nothing to pay.
  String? get renewalReason {
    if (!(renewal?.isPaid ?? false)) return null;
    if (hasEnded) return 'انتهى اشتراكك يوم $endsAt. جدده لتعود إلى الحصص والمكتبة.';
    if (liveAccess && !unlimitedSessions && remainingSessions == 0) {
      return 'نفدت حصص اشتراكك. جدده لتدخل الحصة القادمة.';
    }
    final end = DateTime.tryParse(endsAt ?? '');
    if (end != null && end.difference(DateTime.now()).inDays < 3) {
      return 'ينتهي اشتراكك يوم $endsAt. جدده لتواصل دون انقطاع.';
    }
    if (liveAccess && !unlimitedSessions && remainingSessions == 1) {
      return 'بقيت لك حصة واحدة. جدد اشتراكك لتواصل دون انقطاع.';
    }
    return null;
  }

  factory StudentEnrolledCohortItem.fromJson(Map<String, dynamic> json, {bool ended = false}) {
    final rawNext = json['next_session'] is Map<String, dynamic>
        ? StudentNextSession.fromJson(json['next_session'] as Map<String, dynamic>)
        : null;
    final parsedUpcoming = (json['upcoming_sessions'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(StudentNextSession.fromJson)
        .where((s) =>
            SessionWindowHelper.evaluateFromRaw(
              s.scheduledAt,
              durationMinutes: s.durationMinutes,
            ) !=
            BroadcastWindowState.expired)
        .toList()
      ..sort((a, b) {
        final da = SessionWindowHelper.parseScheduledAt(a.scheduledAt) ?? DateTime(2099);
        final db = SessionWindowHelper.parseScheduledAt(b.scheduledAt) ?? DateTime(2099);
        return da.compareTo(db);
      });

    final validNext = (rawNext != null &&
            SessionWindowHelper.evaluateFromRaw(
              rawNext.scheduledAt,
              durationMinutes: rawNext.durationMinutes,
            ) !=
            BroadcastWindowState.expired)
        ? rawNext
        : (parsedUpcoming.isNotEmpty ? parsedUpcoming.first : null);

    final effectiveUpcoming = parsedUpcoming.isNotEmpty
        ? parsedUpcoming
        : (validNext != null ? [validNext] : const <StudentNextSession>[]);

    return StudentEnrolledCohortItem(
      cohortId: json['cohort_id'] is num ? (json['cohort_id'] as num).toInt() : 0,
      cohortName: json['cohort_name']?.toString() ?? 'فوج دراسي',
      subject: json['subject']?.toString() ?? 'مادة دراسية',
      teacherName: json['teacher_name']?.toString() ?? 'الأستاذ',
      sessionsQuota: json['sessions_quota'] is num ? (json['sessions_quota'] as num).toInt() : 8,
      sessionsAttended: json['sessions_attended'] is num ? (json['sessions_attended'] as num).toInt() : 0,
      sessionsAbsent: json['sessions_absent'] is num ? (json['sessions_absent'] as num).toInt() : 0,
      remainingSessions: json['remaining_sessions'] is num ? (json['remaining_sessions'] as num).toInt() : 0,
      hasRemainingSessions: json['has_remaining_sessions'] != false,
      liveAccess: json['live_access'] != false,
      libraryAccess: json['library_access'] == true,
      packageType: json['package_type']?.toString() ?? 'full_bundle',
      endsAt: json['ends_at']?.toString(),
      renewal: json['renewal'] is Map<String, dynamic>
          ? CohortRenewalOffer.fromJson(json['renewal'] as Map<String, dynamic>)
          : null,
      isFree: json['is_free'] == true,
      unlimitedSessions: json['unlimited_sessions'] == true,
      hasEnded: ended,
      receiptPending: json['receipt_pending'] == true,
      nextSession: validNext,
      upcomingSessions: effectiveUpcoming,
    );
  }
}

class StudentDashboardData {
  final StudentProfile student;
  final StudentNextSession? nextSession;
  final StudentSubscriptionSummary subscriptions;
  final List<TodayScheduleItem> todaySchedule;
  final List<StudentEnrolledCohortItem> enrolledCohorts;

  /// Paid subscriptions that are over and can be renewed.
  final List<StudentEnrolledCohortItem> endedCohorts;
  final List<RecentRecordingItem> recentRecordings;
  final StudentAttendanceSummary attendance;
  final List<StudentNotificationItem> notifications;

  /// What to renew now, the ended ones first.
  List<StudentEnrolledCohortItem> get toRenew =>
      [...endedCohorts, ...enrolledCohorts].where((c) => c.renewalReason != null).toList();

  const StudentDashboardData({
    required this.student,
    this.nextSession,
    required this.subscriptions,
    required this.todaySchedule,
    this.enrolledCohorts = const [],
    this.endedCohorts = const [],
    required this.recentRecordings,
    required this.attendance,
    required this.notifications,
  });

  factory StudentDashboardData.fromJson(Map<String, dynamic> json) {
    final rawNext = json['next_session'] != null
        ? StudentNextSession.fromJson(json['next_session'] as Map<String, dynamic>)
        : null;
    final validNext = (rawNext != null &&
            SessionWindowHelper.evaluateFromRaw(
                  rawNext.scheduledAt,
                  durationMinutes: rawNext.durationMinutes,
                ) !=
                BroadcastWindowState.expired)
        ? rawNext
        : null;

    final scheduleItems = (json['today_schedule'] as List<dynamic>? ?? [])
        .map((e) => TodayScheduleItem.fromJson(e as Map<String, dynamic>))
        .where((item) =>
            SessionWindowHelper.evaluateWindow(
              item.scheduledAt,
              durationMinutes: item.durationMinutes,
            ) !=
            BroadcastWindowState.expired)
        .toList();

    return StudentDashboardData(
      student: StudentProfile.fromJson(json['student'] as Map<String, dynamic>? ?? {}),
      nextSession: validNext,
      subscriptions: StudentSubscriptionSummary.fromJson(json['subscriptions'] as Map<String, dynamic>? ?? {}),
      todaySchedule: scheduleItems,
      enrolledCohorts: (json['enrolled_cohorts'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(StudentEnrolledCohortItem.fromJson)
          .toList(),
      endedCohorts: (json['ended_cohorts'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map((c) => StudentEnrolledCohortItem.fromJson(c, ended: true))
          .toList(),
      recentRecordings: (json['recent_recordings'] as List<dynamic>? ?? [])
          .map((e) => RecentRecordingItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      attendance: StudentAttendanceSummary.fromJson(json['attendance'] as Map<String, dynamic>? ?? {}),
      notifications: (json['notifications'] as List<dynamic>? ?? [])
          .map((e) => StudentNotificationItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  factory StudentDashboardData.empty(String studentName, String studentEmail) {
    return StudentDashboardData(
      student: StudentProfile(
        id: 1,
        name: studentName.isNotEmpty ? studentName : 'تلميذ جديد',
        email: studentEmail.isNotEmpty ? studentEmail : '',
        role: 'student',
      ),
      nextSession: null,
      subscriptions: const StudentSubscriptionSummary(
        packageName: 'لا يوجد اشتراك نشط حالياً',
        remainingCredits: 0,
        activeCohortsCount: 0,
        libraryAccess: false,
        status: 'inactive',
        expiresAt: '-',
      ),
      todaySchedule: const [],
      recentRecordings: const [],
      attendance: const StudentAttendanceSummary(
        attendanceRate: 0,
        attendedSessions: 0,
        totalSessions: 0,
      ),
      notifications: const [],
    );
  }

  /// Demo fixture for widget tests only. Never show it to a real user: it contains an invented
  /// subscription, sessions and attendance. Screens start from [StudentDashboardData.empty].
  @visibleForTesting
  factory StudentDashboardData.fallback(String studentName, String studentEmail) {
    return StudentDashboardData(
      student: StudentProfile(
        id: 1,
        name: studentName.isNotEmpty ? studentName : 'أحمد أمين قادري',
        email: studentEmail.isNotEmpty ? studentEmail : 'student.amine@pindofuture.com',
        role: 'student',
      ),
      nextSession: const StudentNextSession(
        id: 1,
        sessionId: 'SES_8PP4LVG1',
        title: 'المتتاليات والبرهان بالتراجع',
        subject: 'الرياضيات',
        teacherName: 'الأستاذ بن عيسى',
        cohortName: 'فوج النخبة للبكالوريا',
        scheduledAt: 'اليوم، 18:00',
        status: 'scheduled',
        isLive: false,
        minutesRemaining: 45,
      ),
      subscriptions: const StudentSubscriptionSummary(
        packageName: 'باقة الدروس + المكتبة',
        remainingCredits: 4,
        activeCohortsCount: 1,
        libraryAccess: true,
        status: 'active',
        expiresAt: '2026-11-20',
      ),
      todaySchedule: const [
        TodayScheduleItem(
          time: '18:00',
          subject: 'الرياضيات',
          teacher: 'الأستاذ بن عيسى',
          topic: 'حلول المسائل الشاملة',
          status: 'scheduled',
        ),
        TodayScheduleItem(
          time: '20:00',
          subject: 'الفيزياء',
          teacher: 'الأستاذة بلقاسم',
          topic: 'الميكانيكا وقوانين نيوتن',
          status: 'scheduled',
        ),
      ],
      recentRecordings: const [
        RecentRecordingItem(
          id: 1,
          title: 'حلول نموذجية لتمارين الميكانيكا',
          subject: 'الفيزياء',
          teacherName: 'الأستاذة بلقاسم',
          durationMinutes: 105,
          createdAt: '2026-10-24',
          isAccessible: true,
        ),
      ],
      attendance: const StudentAttendanceSummary(
        attendanceRate: 96,
        attendedSessions: 24,
        totalSessions: 25,
      ),
      notifications: const [
        StudentNotificationItem(
          id: 1,
          title: 'حصة قادمة',
          body: 'تبدأ حصة الرياضيات بعد قليل',
          type: 'session',
          time: '17:30',
          isRead: false,
        ),
        StudentNotificationItem(
          id: 2,
          title: 'تسجيل متاح',
          body: 'تمت إضافة تسجيل حصة الفيزياء',
          type: 'library',
          time: 'أمس',
          isRead: true,
        ),
        StudentNotificationItem(
          id: 3,
          title: 'رصيد الحصص',
          body: 'تبقى في رصيدك 4 حصص',
          type: 'credit',
          time: 'منذ يومين',
          isRead: true,
        ),
      ],
    );
  }
}

class StudentProfile {
  final int id;
  final String name;
  final String email;
  final String role;
  final String? studentId;
  final String? guardianLinkCode;
  final String? familyCode;

  /// The student's own photo, and what they gave at registration (null when not given).
  final String? avatarUrl;
  final int? wilaya;
  final String? academicLevel;
  final String? stream;

  const StudentProfile({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.studentId,
    this.guardianLinkCode,
    this.familyCode,
    this.avatarUrl,
    this.wilaya,
    this.academicLevel,
    this.stream,
  });

  factory StudentProfile.fromJson(Map<String, dynamic> json) {
    return StudentProfile(
      id: json['id'] as int? ?? 1,
      name: json['name'] as String? ?? 'Student',
      email: json['email'] as String? ?? '',
      role: json['role'] as String? ?? 'student',
      studentId: json['student_id'] as String?,
      guardianLinkCode: json['guardian_link_code'] as String?,
      familyCode: json['family_code'] as String?,
      avatarUrl: json['avatar_url']?.toString(),
      wilaya: json['wilaya'] is num ? (json['wilaya'] as num).toInt() : null,
      academicLevel: json['academic_level']?.toString(),
      stream: json['stream']?.toString(),
    );
  }
}

class StudentNextSession {
  final int id;
  final String sessionId;
  final int? cohortId;
  final String title;
  final String subject;
  final String teacherName;
  final String cohortName;
  final String scheduledAt;
  final int durationMinutes;
  final String status;
  final bool isLive;
  final int minutesRemaining;
  final int sessionsAttended;
  final int sessionsQuota;
  final bool hasRemainingSessions;
  final String category;
  final int extraPriceDzd;

  /// Extra session: null (nothing sent), 'pending' (receipt under review) or 'completed' (paid).
  final String? extraPaymentStatus;

  bool get isPaidExtra => category == 'extra_paid' && extraPriceDzd > 0;
  bool get needsPayment => isPaidExtra && extraPaymentStatus == null;
  bool get isPaymentPending => isPaidExtra && extraPaymentStatus == 'pending';

  /// The student may enter: a regular session uses the subscription, an extra one its own payment.
  bool get isCovered => switch (category) {
        'extra_free' => true,
        'extra_paid' => !isPaidExtra || extraPaymentStatus == 'completed',
        _ => hasRemainingSessions,
      };

  const StudentNextSession({
    required this.id,
    required this.sessionId,
    this.cohortId,
    required this.title,
    required this.subject,
    required this.teacherName,
    required this.cohortName,
    required this.scheduledAt,
    this.durationMinutes = 120,
    required this.status,
    required this.isLive,
    required this.minutesRemaining,
    this.sessionsAttended = 0,
    this.sessionsQuota = 8,
    this.hasRemainingSessions = true,
    this.category = 'regular',
    this.extraPriceDzd = 0,
    this.extraPaymentStatus,
  });

  factory StudentNextSession.fromJson(Map<String, dynamic> json) {
    return StudentNextSession(
      id: json['id'] is num ? (json['id'] as num).toInt() : 0,
      sessionId: json['session_id']?.toString() ?? 'SES_000',
      cohortId: json['cohort_id'] is num ? (json['cohort_id'] as num).toInt() : null,
      title: json['title']?.toString() ?? 'Upcoming Session',
      subject: json['subject']?.toString() ?? 'Academics',
      teacherName: json['teacher_name']?.toString() ?? 'Teacher',
      cohortName: json['cohort_name']?.toString() ?? 'Cohort',
      scheduledAt: json['scheduled_at']?.toString() ?? '',
      durationMinutes: json['duration_minutes'] is num ? (json['duration_minutes'] as num).toInt() : 120,
      status: json['status']?.toString() ?? 'scheduled',
      isLive: json['is_live'] == true,
      minutesRemaining: json['minutes_remaining'] is num ? (json['minutes_remaining'] as num).toInt() : 0,
      sessionsAttended: json['sessions_attended'] is num ? (json['sessions_attended'] as num).toInt() : 0,
      sessionsQuota: json['sessions_quota'] is num ? (json['sessions_quota'] as num).toInt() : 8,
      hasRemainingSessions: json['has_remaining_sessions'] != false,
      category: json['session_category']?.toString() ?? 'regular',
      extraPriceDzd: json['extra_price_dzd'] is num ? (json['extra_price_dzd'] as num).round() : 0,
      extraPaymentStatus: json['extra_payment_status']?.toString(),
    );
  }
}

class StudentSubscriptionSummary {
  final String packageName;
  final int remainingCredits;
  final int remainingSessions;
  final int sessionsAttended;
  final int sessionsQuota;
  final int activeCohortsCount;
  final bool libraryAccess;
  final String status;
  final String expiresAt;

  const StudentSubscriptionSummary({
    required this.packageName,
    required this.remainingCredits,
    this.remainingSessions = 0,
    this.sessionsAttended = 0,
    this.sessionsQuota = 0,
    required this.activeCohortsCount,
    required this.libraryAccess,
    required this.status,
    required this.expiresAt,
  });

  factory StudentSubscriptionSummary.fromJson(Map<String, dynamic> json) {
    return StudentSubscriptionSummary(
      packageName: json['package_name']?.toString() ?? 'لا يوجد اشتراك نشط',
      remainingCredits: json['remaining_credits'] is num ? (json['remaining_credits'] as num).toInt() : 0,
      remainingSessions: json['remaining_sessions'] is num ? (json['remaining_sessions'] as num).toInt() : 0,
      sessionsAttended: json['sessions_attended'] is num ? (json['sessions_attended'] as num).toInt() : 0,
      sessionsQuota: json['sessions_quota'] is num ? (json['sessions_quota'] as num).toInt() : 0,
      activeCohortsCount: json['active_cohorts_count'] is num ? (json['active_cohorts_count'] as num).toInt() : 0,
      libraryAccess: json['library_access'] == true,
      status: json['status']?.toString() ?? 'inactive',
      expiresAt: json['expires_at']?.toString() ?? '',
    );
  }
}

class TodayScheduleItem {
  final String sessionId;
  final int? cohortId;
  final String cohortName;
  final DateTime? scheduledAt;
  final String time;
  final int durationMinutes;
  final String subject;
  final String teacher;
  final String topic;
  final String status;

  const TodayScheduleItem({
    this.sessionId = '',
    this.cohortId,
    this.cohortName = '',
    this.scheduledAt,
    required this.time,
    this.durationMinutes = 120,
    required this.subject,
    required this.teacher,
    required this.topic,
    required this.status,
  });

  factory TodayScheduleItem.fromJson(Map<String, dynamic> json) {
    final rawScheduledAt = json['scheduled_at']?.toString();
    final parsedDate = rawScheduledAt != null && rawScheduledAt.isNotEmpty
        ? DateTime.tryParse(rawScheduledAt)?.toLocal()
        : null;
    final localTime = parsedDate != null
        ? '${parsedDate.hour.toString().padLeft(2, '0')}:${parsedDate.minute.toString().padLeft(2, '0')}'
        : (json['time']?.toString() ?? '');
    return TodayScheduleItem(
      sessionId: json['session_id']?.toString() ?? '',
      cohortId: json['cohort_id'] is num ? (json['cohort_id'] as num).toInt() : null,
      cohortName: json['cohort_name']?.toString() ?? '',
      scheduledAt: parsedDate,
      time: localTime,
      durationMinutes: json['duration_minutes'] is num ? (json['duration_minutes'] as num).toInt() : 120,
      subject: json['subject']?.toString() ?? '',
      teacher: json['teacher']?.toString() ?? '',
      topic: json['topic']?.toString() ?? '',
      status: json['status']?.toString() ?? 'scheduled',
    );
  }
}

class RecentRecordingItem {
  final int id;
  final String recordingCode;
  final int? cohortId;
  final String cohortName;
  final String title;
  final String subject;
  final String teacherName;
  final int durationMinutes;
  final String createdAt;
  final bool isAccessible;

  const RecentRecordingItem({
    required this.id,
    this.recordingCode = '',
    this.cohortId,
    this.cohortName = 'فوجك الدراسي',
    required this.title,
    required this.subject,
    required this.teacherName,
    required this.durationMinutes,
    required this.createdAt,
    required this.isAccessible,
  });

  factory RecentRecordingItem.fromJson(Map<String, dynamic> json) {
    return RecentRecordingItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      recordingCode: json['recording_code']?.toString() ?? '',
      cohortId: (json['cohort_id'] as num?)?.toInt(),
      cohortName: json['cohort_name']?.toString() ?? 'فوجك الدراسي',
      title: json['title']?.toString() ?? '',
      subject: json['subject']?.toString() ?? '',
      teacherName: json['teacher_name']?.toString() ?? '',
      durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 0,
      createdAt: json['created_at']?.toString() ?? '',
      isAccessible: json['is_accessible'] as bool? ?? true,
    );
  }
}

class StudentAttendanceSummary {
  final int attendanceRate;
  final int attendedSessions;
  final int totalSessions;

  const StudentAttendanceSummary({
    required this.attendanceRate,
    required this.attendedSessions,
    required this.totalSessions,
  });

  factory StudentAttendanceSummary.fromJson(Map<String, dynamic> json) {
    return StudentAttendanceSummary(
      attendanceRate: json['attendance_rate'] as int? ?? 0,
      attendedSessions: json['attended_sessions'] as int? ?? 0,
      totalSessions: json['total_sessions'] as int? ?? 0,
    );
  }
}

class StudentNotificationItem {
  final int id;
  final String title;
  final String body;
  final String type;
  final String time;
  final bool isRead;

  const StudentNotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.time,
    required this.isRead,
  });

  factory StudentNotificationItem.fromJson(Map<String, dynamic> json) {
    return StudentNotificationItem(
      id: json['id'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      type: json['type'] as String? ?? 'info',
      time: json['time'] as String? ?? '',
      isRead: json['is_read'] as bool? ?? false,
    );
  }
}
