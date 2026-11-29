import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/utils/session_window_helper.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_home_tab.dart';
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
}
