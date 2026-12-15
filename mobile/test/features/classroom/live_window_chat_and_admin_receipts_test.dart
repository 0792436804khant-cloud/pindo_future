import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/utils/session_window_helper.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_home_tab.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_my_classes_tab.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_finance_tab.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_home_tab.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_schedule_tab.dart';

void main() {
  test('SessionWindowHelper strictly separates tooEarly, open, and expired windows', () {
    final now = DateTime(2026, 11, 29, 14, 0);
    expect(
      SessionWindowHelper.evaluateWindow(DateTime(2026, 11, 30, 18, 0), durationMinutes: 120, now: now),
      BroadcastWindowState.tooEarly,
    );
    expect(
      SessionWindowHelper.evaluateWindow(DateTime(2026, 11, 29, 14, 10), durationMinutes: 120, now: now),
      BroadcastWindowState.open,
    );
    expect(
      SessionWindowHelper.evaluateWindow(DateTime(2026, 11, 29, 10, 0), durationMinutes: 120, now: now),
      BroadcastWindowState.expired,
    );
  });

  testWidgets('TeacherHomeTab locks future session live button even if backend flag was stale', (tester) async {
    final tomorrow = DateTime.now().add(const Duration(days: 1)).toIso8601String();
    final empty = TeacherDashboardModel.empty(teacherName: 'أ. مهدي');
    final dashboard = empty.copyWith(
      upcomingSession: TeacherUpcomingSession(
        id: 1,
        sessionId: 'SES_TOMORROW',
        title: 'درس 5',
        cohortId: 1,
        cohortName: 'فوج 1',
        subject: 'Physics & Chemistry',
        scheduledAt: tomorrow,
        durationMinutes: 120,
        status: 'active',
        isLive: true,
        maxParticipants: 50,
        enrolledStudents: 1,
      ),
    );

    bool launched = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TeacherHomeTab(
            dashboard: dashboard,
            onStartLiveSession: () => launched = true,
            onNavigateToTab: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('الحصة مباشرة الآن'), findsNothing);
    expect(find.text('انضم إلى البث المباشر فوراً'), findsNothing);
    expect(find.textContaining('يُفتح البث في الموعد'), findsOneWidget);

    await tester.tap(find.textContaining('يُفتح البث في الموعد'));
    await tester.pump();
    expect(launched, isFalse);
  });

  testWidgets('TeacherScheduleTab locks future session launch button', (tester) async {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    bool launched = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TeacherScheduleTab(
            schedule: [
              TeacherScheduleItem(
                id: 5,
                sessionId: 'SES_5',
                cohortId: 1,
                title: 'درس 5',
                cohortName: 'فوج 1',
                subject: 'الفيزياء',
                scheduledAt: tomorrow,
                timeFormatted: '18:00',
                durationMinutes: 120,
                status: 'scheduled',
              ),
            ],
            cohorts: const [],
            onStartLiveSession: () => launched = true,
            onStartScheduledSession: (_) => launched = true,
          ),
        ),
      ),
    );

    expect(find.textContaining('يُفتح البث في الموعد (18:00)'), findsOneWidget);
    await tester.tap(find.textContaining('يُفتح البث في الموعد (18:00)'));
    await tester.pump();
    expect(launched, isFalse);
  });

  testWidgets('TeacherFinanceTab has zero receipt approval or rejection controls', (tester) async {
    final dashboard = TeacherDashboardModel.empty(teacherName: 'أ. مهدي').copyWith(
      recentTransactions: const [
        TeacherTransactionItem(
          id: 1,
          studentName: 'mehdi zennir',
          title: 'اشتراك فوج 1',
          amount: 2975,
          status: 'مؤكد',
          date: '2026-11-29 12:05',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TeacherFinanceTab(
            dashboard: dashboard,
            onOpenDetailedEarnings: () {},
          ),
        ),
      ),
    );

    expect(find.textContaining('فحص وتفعيل'), findsNothing);
    expect(find.textContaining('رفض الوصل'), findsNothing);
    expect(find.textContaining('مسؤولية الإدارة'), findsOneWidget);

    await tester.ensureVisible(find.text('mehdi zennir'));
    await tester.tap(find.text('mehdi zennir'));
    await tester.pumpAndSettle();

    expect(find.text('تفاصيل المستحقات (للعرض فقط)'), findsOneWidget);
    expect(find.textContaining('تأكيد الدفع'), findsNothing);
    expect(find.textContaining('رفض الوصل'), findsNothing);
  });

  testWidgets('StudentHomeTab blocks join when quota is exhausted even during active window', (tester) async {
    final nowIso = DateTime.now().add(const Duration(minutes: 5)).toIso8601String();
    final base = StudentDashboardData.fallback('تلميذ', 's@example.com');
    final data = StudentDashboardData(
      student: base.student,
      nextSession: StudentNextSession(
        id: 1,
        sessionId: 'SES_NOW',
        cohortId: 1,
        title: 'حصة الآن',
        subject: 'الرياضيات',
        teacherName: 'أ. بن عيسى',
        cohortName: 'فوج 1',
        scheduledAt: nowIso,
        durationMinutes: 120,
        status: 'live',
        isLive: true,
        minutesRemaining: 5,
        sessionsAttended: 8,
        sessionsQuota: 8,
        hasRemainingSessions: false,
      ),
      subscriptions: base.subscriptions,
      todaySchedule: const [],
      recentRecordings: const [],
      attendance: base.attendance,
      notifications: const [],
    );

    bool joined = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentHomeTab(
            dashboardData: data,
            onRefresh: () {},
            onJoinLiveClassroom: (_) => joined = true,
            onOpenRecording: (_) {},
            onOpenExamBank: () {},
            onOpenWeeklySchedule: () {},
            onManageSubscriptions: () {},
            onOpenAccountSettings: () {},
          ),
        ),
      ),
    );

    expect(find.text('انتهى رصيد الحصص — يرجى تجديد الاشتراك'), findsOneWidget);
    await tester.ensureVisible(find.text('انتهى رصيد الحصص — يرجى تجديد الاشتراك'));
    await tester.tap(find.text('انتهى رصيد الحصص — يرجى تجديد الاشتراك'));
    await tester.pump();
    expect(joined, isFalse);
  });

  testWidgets('TeacherHomeTab & StudentMyClassesTab hide expired sessions completely', (tester) async {
    final twoDaysAgoIso = DateTime.now().subtract(const Duration(days: 2)).toIso8601String();

    final parsedStudent = StudentDashboardData.fromJson({
      'student': {'id': 1, 'name': 'تلميذ', 'email': 's@pindo.com', 'role': 'student'},
      'next_session': {
        'id': 5,
        'session_id': 'SES_OLD',
        'cohort_id': 1,
        'title': 'درس 5',
        'subject': 'Physics & Chemistry',
        'teacher_name': 'mehdi zennir',
        'cohort_name': 'فوج 1',
        'scheduled_at': twoDaysAgoIso,
        'duration_minutes': 120,
        'status': 'scheduled',
        'is_live': false,
        'minutes_remaining': -2880,
        'has_remaining_sessions': true,
      },
      'enrolled_cohorts': [
        {
          'cohort_id': 1,
          'cohort_name': 'فوج 1',
          'subject': 'Physics & Chemistry',
          'teacher_name': 'mehdi zennir',
          'sessions_quota': 16,
          'sessions_attended': 0,
          'remaining_sessions': 16,
          'has_remaining_sessions': true,
          'live_access': true,
          'library_access': true,
          'next_session': null,
        },
      ],
      'today_schedule': [
        {
          'session_id': 'SES_OLD',
          'cohort_id': 1,
          'cohort_name': 'فوج 1',
          'scheduled_at': twoDaysAgoIso,
          'time': '19:00',
          'duration_minutes': 120,
          'subject': 'Physics',
          'teacher': 'mehdi',
          'topic': 'درس 5',
          'status': 'scheduled',
        },
      ],
      'subscriptions': {'active_cohorts_count': 1, 'remaining_sessions': 16, 'library_access': true},
    });

    expect(parsedStudent.nextSession, isNull);
    expect(parsedStudent.todaySchedule, isEmpty);
    expect(parsedStudent.enrolledCohorts.length, 1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentMyClassesTab(
            dashboardData: parsedStudent,
            onJoinLiveClassroom: (_) {},
            onOpenCohortsExplorer: () {},
          ),
        ),
      ),
    );

    expect(find.text('فوج 1'), findsOneWidget);
    expect(find.text('لا توجد حصة مجدولة قادمة حالياً'), findsOneWidget);
    expect(find.textContaining('الحصة القادمة:'), findsNothing);
    expect(find.textContaining('بانتظار الأستاذ'), findsNothing);

    final teacherEmpty = TeacherDashboardModel.empty(teacherName: 'mehdi zennir');
    final teacherWithExpired = teacherEmpty.copyWith(
      upcomingSession: TeacherUpcomingSession(
        id: 5,
        sessionId: 'SES_OLD',
        title: 'درس 5',
        cohortId: 1,
        cohortName: 'فوج 1',
        subject: 'Physics & Chemistry',
        scheduledAt: twoDaysAgoIso,
        durationMinutes: 120,
        status: 'active',
        isLive: false,
        maxParticipants: 50,
        enrolledStudents: 1,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TeacherHomeTab(
            dashboard: teacherWithExpired,
            onStartLiveSession: () {},
            onNavigateToTab: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('لا توجد حصص قادمة مبرمجة اليوم'), findsOneWidget);
    expect(find.text('انتهت الحصة'), findsNothing);
    expect(find.text('انتهى وقت الحصة'), findsNothing);
  });

  test('TeacherScheduleItem derives local HH:mm time from UTC scheduled_at rather than trusting stale timeFormatted', () {
    const utcRaw = '2026-12-03T19:30:00.000Z';
    final expectedLocal = DateTime.parse(utcRaw).toLocal();
    final expectedHhMm =
        '${expectedLocal.hour.toString().padLeft(2, '0')}:${expectedLocal.minute.toString().padLeft(2, '0')}';

    final item = TeacherScheduleItem.fromJson(const {
      'id': 10,
      'session_id': 'SES_TZ_TEST',
      'title': 'اختبار التوقيت',
      'cohort_name': 'فوج 1',
      'subject': 'Physics',
      'scheduled_at': utcRaw,
      'time_formatted': '19:30',
      'duration_minutes': 120,
      'status': 'scheduled',
    });

    expect(item.timeFormatted, expectedHhMm);
  });

  testWidgets('TeacherScheduleTab exposes edit and delete actions on session cards', (tester) async {
    final futureDt = DateTime.now().add(const Duration(hours: 2));
    final schedule = [
      TeacherScheduleItem(
        id: 22,
        sessionId: 'SES_EDIT_22',
        cohortId: 1,
        title: 'حصة مراجعة الفيزياء',
        cohortName: 'فوج 1',
        subject: 'Physics',
        scheduledAt: futureDt,
        timeFormatted: '20:35',
        durationMinutes: 120,
        status: 'scheduled',
      ),
    ];

    String? deletedSessionId;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TeacherScheduleTab(
            schedule: schedule,
            cohorts: const [
              TeacherCohortItem(
                id: 1,
                cohortCode: 'COH_001',
                name: 'فوج 1',
                subject: 'Physics',
                academicLevel: 'ثالثة ثانوي',
                enrolledCount: 5,
                maxStudents: 30,
                monthlyPrice: 2500,
                isActive: true,
                hasLibrary: true,
              ),
            ],
            onStartLiveSession: () {},
            onUpdateSession: (_, __) async {},
            onDeleteSession: (item) async => deletedSessionId = item.sessionId,
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();

    expect(find.text('تأكيد حذف الحصة'), findsOneWidget);
    await tester.tap(find.text('حذف الحصة'));
    await tester.pumpAndSettle();

    expect(deletedSessionId, 'SES_EDIT_22');
  });

  testWidgets('StudentMyClassesTab renders multiple upcoming sessions within the same cohort', (tester) async {
    final s1Iso = DateTime.now().add(const Duration(minutes: 30)).toUtc().toIso8601String();
    final s2Iso = DateTime.now().add(const Duration(minutes: 35)).toUtc().toIso8601String();

    final parsedStudent = StudentDashboardData.fromJson({
      'student': {'id': 1, 'name': 'تلميذ', 'email': 's@pindo.com', 'role': 'student'},
      'next_session': {
        'id': 1,
        'session_id': 'SES_FIRST',
        'cohort_id': 1,
        'title': 'tv2',
        'subject': 'Physics',
        'teacher_name': 'mehdi zennir',
        'cohort_name': 'فوج 1',
        'scheduled_at': s1Iso,
        'duration_minutes': 120,
        'status': 'scheduled',
        'is_live': false,
        'minutes_remaining': 30,
        'has_remaining_sessions': true,
      },
      'enrolled_cohorts': [
        {
          'cohort_id': 1,
          'cohort_name': 'فوج 1',
          'subject': 'Physics',
          'teacher_name': 'mehdi zennir',
          'sessions_quota': 16,
          'sessions_attended': 0,
          'remaining_sessions': 16,
          'has_remaining_sessions': true,
          'live_access': true,
          'library_access': true,
          'next_session': {
            'id': 1,
            'session_id': 'SES_FIRST',
            'cohort_id': 1,
            'title': 'tv2',
            'subject': 'Physics',
            'teacher_name': 'mehdi zennir',
            'cohort_name': 'فوج 1',
            'scheduled_at': s1Iso,
            'duration_minutes': 120,
            'status': 'scheduled',
            'is_live': false,
            'minutes_remaining': 30,
            'has_remaining_sessions': true,
          },
          'upcoming_sessions': [
            {
              'id': 1,
              'session_id': 'SES_FIRST',
              'cohort_id': 1,
              'title': 'tv2',
              'subject': 'Physics',
              'teacher_name': 'mehdi zennir',
              'cohort_name': 'فوج 1',
              'scheduled_at': s1Iso,
              'duration_minutes': 120,
              'status': 'scheduled',
              'is_live': false,
              'minutes_remaining': 30,
              'has_remaining_sessions': true,
            },
            {
              'id': 2,
              'session_id': 'SES_SECOND',
              'cohort_id': 1,
              'title': 'tv3_8_35',
              'subject': 'Physics',
              'teacher_name': 'mehdi zennir',
              'cohort_name': 'فوج 1',
              'scheduled_at': s2Iso,
              'duration_minutes': 120,
              'status': 'scheduled',
              'is_live': false,
              'minutes_remaining': 35,
              'has_remaining_sessions': true,
            },
          ],
        },
      ],
      'today_schedule': const [],
      'subscriptions': {'active_cohorts_count': 1, 'remaining_sessions': 16, 'library_access': true},
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentMyClassesTab(
            dashboardData: parsedStudent,
            onJoinLiveClassroom: (_) {},
            onOpenCohortsExplorer: () {},
          ),
        ),
      ),
    );

    expect(find.textContaining('tv3_8_35'), findsOneWidget);
    expect(find.text('حصص أخرى مجدولة في هذا الفوج:'), findsOneWidget);
  });
}
