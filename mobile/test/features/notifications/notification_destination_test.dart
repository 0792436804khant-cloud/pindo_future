import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/live_class_route.dart';
import 'package:pindo_future_mobile/features/notifications/data/models/app_notification_model.dart';
import 'package:pindo_future_mobile/features/notifications/presentation/notification_destination.dart';
import 'package:pindo_future_mobile/features/notifications/presentation/widgets/notification_center_sheet.dart';
import 'package:pindo_future_mobile/features/notifications/presentation/widgets/notification_scope.dart';

import 'notification_center_test.dart' show FakeNotificationDataSource;
import '../../support/fake_auth.dart';

String _to(UserRole role, String type, [Map<String, dynamic> data = const {}]) {
  final d = NotificationDestination.of({'type': type, ...data}, role);
  return [d.target.name, d.tab, d.id, d.teacherId, d.page].where((v) => v != null).join(' ');
}

AppNotificationModel _item(int id, String type, Map<String, dynamic> data) => AppNotificationModel(
      id: id, type: type, title: 'عنوان $id', body: 'نص الرسالة $id كاملاً', data: data, isRead: false, createdAt: DateTime.now(), timeAgo: 'الآن');

void main() {
  const cohort = {'cohort_id': 7, 'teacher_id': 'TCH_A'};

  test('a student lands on what the notification is about', () {
    String to(String type, [Map<String, dynamic> data = cohort]) => _to(UserRole.student, type, data);
    expect(to('live_session_started', {'session_id': 'SES_1', 'cohort_id': 7}), 'live');
    for (final type in ['live_session_starting', 'session', 'session_rescheduled', 'session_cancelled', 'subscription_approved', 'cohort_added', 'cohort_join_accepted', 'cohort_no_longer_free']) {
      expect(to(type), 'myCohort 7 TCH_A', reason: type);
    }
    for (final type in ['subscription_sessions_low', 'subscription_quota_reached', 'subscription_sessions_used', 'subscription_ending', 'subscription_ended', 'subscription_library_ended']) {
      expect(to(type, {...cohort, 'action': 'renew'}), 'myCohort 7 TCH_A', reason: type);
    }
    for (final type in ['teacher_new_cohort', 'cohort_invitation', 'cohort_join_rejected']) {
      expect(to(type), 'teacherPage 7 TCH_A', reason: type);
    }
    expect(to('recording_ready', {'recording_id': '45', 'cohort_id': '7'}), 'recording 45');
    expect(to('subscription_pending'), 'tab 2');
    expect(to('subscription_rejected'), 'tab 2');
    expect(to('subscription_approved', {'cohort_id': null, 'course_id': 3}), 'tab 2');
    expect(to('guardian_linked', {'guardian_id': 4}), 'tab 4');
    expect(to('support_case', {'case_type': 'report', 'case_id': '5'}), 'supportCase 5 reports');
  });

  test('a teacher lands on what the notification is about', () {
    String to(String type, [Map<String, dynamic> data = cohort]) => _to(UserRole.teacher, type, data);
    expect(to('session'), 'tab 2');
    expect(to('cohort_join_requested'), 'joinRequests 7');
    expect(to('cohort_receipt_submitted'), 'cohortStudents 7');
    expect(to('new_enrollment'), 'cohortStudents 7');
    expect(to('new_enrollment', {'course_id': 3}), 'tab 3');
    for (final type in ['payout_submitted', 'payout_completed', 'payout_rejected', 'earning_held', 'earning_released', 'earning_refunded']) {
      expect(to(type), 'tab 3', reason: type);
    }
    expect(to('teacher_verified'), 'tab 4');
    expect(to('teacher_verification_rejected'), 'tab 4');
    for (final type in ['cohort_free_approved', 'cohort_free_terms', 'cohort_free_rejected', 'institution_cohort_assigned']) {
      expect(to(type), 'tab 1', reason: type);
    }
    expect(to('institution_invitation'), 'teacherInstitutions');
    expect(to('institution_membership_ended'), 'teacherInstitutions');
    expect(to('recordings_expiring', {}), 'teacherLibrary');
  });

  test('parents, institutions and the administration too', () {
    expect(_to(UserRole.parent, 'guardian_alert', {'session_id': 'S', 'channel': 'live'}), 'tab 1');
    expect(_to(UserRole.parent, 'guardian_alert', {'session_id': 'S'}), 'tab 2');
    expect(_to(UserRole.parent, 'session_rescheduled'), 'tab 2');
    expect(_to(UserRole.parent, 'session_cancelled'), 'tab 2');
    expect(_to(UserRole.institution, 'institution_member_joined'), 'tab 1');
    expect(_to(UserRole.institution, 'institution_invitation_declined'), 'tab 1');
    expect(_to(UserRole.institution, 'institution.approved'), 'tab 0');
    expect(_to(UserRole.institution, 'new_enrollment', cohort), 'tab 3');
    expect(_to(UserRole.institution, 'payout_completed'), 'tab 3');
    expect(_to(UserRole.institution, 'cohort_receipt_submitted', cohort), 'tab 2');
    expect(_to(UserRole.admin, 'receipts_due'), 'tab 2');
    expect(_to(UserRole.admin, 'teacher_payout_requested'), 'tab 3');
    expect(_to(UserRole.admin, 'teacher_review_requested'), 'tab 1');
    expect(_to(UserRole.admin, 'institution_review_requested'), 'tab 5');
    expect(_to(UserRole.admin, 'cohort_free_review_requested', cohort), 'controlCenter cohorts');
    expect(_to(UserRole.admin, 'support_case_staff', {'report_id': 3}), 'controlCenter reports');
    expect(_to(UserRole.admin, 'support_case_staff', {'case_id': 3}), 'controlCenter cases');
    expect(_to(UserRole.admin, 'payment_account_changed'), 'controlCenter settings');
  });

  test('with nothing to open, and for a type of a later server, the message itself is shown', () {
    for (final role in UserRole.values) {
      for (final type in ['admin_announcement', 'moderation_warning', 'account_reactivated', 'something_new']) {
        expect(_to(role, type), 'message', reason: '$role $type');
      }
    }
  });

  group('in the app', () {
    late FakeNotificationDataSource ds;
    final opened = <String>[];

    Future<NotificationCenter> open(WidgetTester tester, UserRole role, {bool dashboard = true}) async {
      opened.clear();
      await tester.pumpWidget(MaterialApp(
        home: NotificationScope(
          user: User(id: 1, name: 'سارة', email: 's@x.dz', role: role),
          authController: fakeAuthController(),
          dataSource: ds,
          enablePush: false,
          child: const Scaffold(body: Text('اللوحة')),
        ),
      ));
      await tester.pump();
      final center = NotificationCenter.instance!;
      if (dashboard) center.dashboard = _actions(opened);
      return center;
    }

    setUp(() => ds = FakeNotificationDataSource());

    testWidgets('a tap in the list opens the section, and an announcement shows its text', (tester) async {
      ds.server.addAll([_item(1, 'subscription_rejected', cohort), _item(2, 'admin_announcement', {})]);
      final center = await open(tester, UserRole.student);

      NotificationCenterSheet.show(tester.element(find.text('اللوحة')), center);
      await tester.pumpAndSettle();
      await tester.tap(find.text('عنوان 1'));
      await tester.pumpAndSettle();
      expect(opened, ['tab 2']);
      expect(find.byType(NotificationCenterSheet), findsNothing);

      NotificationCenterSheet.show(tester.element(find.text('اللوحة')), center);
      await tester.pumpAndSettle();
      await tester.tap(find.text('عنوان 2'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notification_message')), findsOneWidget);
      expect(find.text('نص الرسالة 2 كاملاً'), findsOneWidget);
      expect(ds.calls, containsAll(['read:1', 'read:2']));
    });

    testWidgets('a tap that starts the app waits for the dashboard', (tester) async {
      ds.server.add(_item(3, 'recording_ready', {'recording_id': 45, 'cohort_id': 7}));
      final center = await open(tester, UserRole.student, dashboard: false);
      // As pushed to a whole cohort: every value is text, and it has no number of its own.
      center.handleOpen({'type': 'recording_ready', 'recording_id': '45', 'cohort_id': '7', 'channel': 'pindo_general'});
      await tester.pump();
      expect(opened, isEmpty);
      center.dashboard = _actions(opened);
      await tester.pump();
      expect(opened, ['recording 45']);
      expect(ds.calls, contains('read:3'));
    });

    testWidgets('a tap never takes someone out of a live class', (tester) async {
      ds.server.add(_item(4, 'payout_completed', {}));
      final center = await open(tester, UserRole.teacher);
      Navigator.of(tester.element(find.text('اللوحة'))).push(LiveClassRoute<void>(builder: (_) => const Scaffold(body: Text('الحصة'))));
      await tester.pumpAndSettle();
      center.handleOpen({'type': 'payout_completed', 'notification_id': '4'});
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text('الحصة'), findsOneWidget);
      expect(find.text('نص الرسالة 4 كاملاً'), findsOneWidget);

      await tester.tap(find.text('حسناً'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('الحصة'))).pop();
      await tester.pumpAndSettle();
      expect(LiveClassRoute.isOpen, isFalse);
      center.handleOpen({'type': 'payout_completed', 'notification_id': '4'});
      await tester.pumpAndSettle();
      expect(opened, ['tab 3']);
    });
  });
}

DashboardActions _actions(List<String> opened) => DashboardActions(
      openTab: (i) => opened.add('tab $i'),
      openRecording: (id) => opened.add('recording $id'),
      openCohort: (id) => opened.add('cohort $id'),
    );
