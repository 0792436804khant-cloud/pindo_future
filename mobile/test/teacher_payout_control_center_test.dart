import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/auth/data/models/admin_dashboard_model.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_finance_tab.dart';

void main() {
  testWidgets('TeacherFinanceTab renders saved CCP/Bank accounts and payout requests history', (tester) async {
    final base = TeacherDashboardModel.empty(teacherName: 'أ. مهدي زنير');
    final dashboard = base.copyWith(
      teacherProfile: base.teacherProfile.copyWith(
        payoutAccounts: const TeacherPayoutAccounts(
          ccpAccount: '0041475368 Clé 76',
          bankName: 'بنك الفلاحة والتنمية الريفية (BADR)',
          bankAccountRib: '003 00605 0300123456 78',
          accountHolderName: 'مهدي زنير',
          preferredMethod: 'ccp',
        ),
      ),
      stats: const TeacherStats(
        enrolledStudentsCount: 10,
        activeCohortsCount: 1,
        scheduledSessionsCount: 2,
        completedSessionsCount: 4,
        expiredCreditsStudentsCount: 0,
        totalEarnings: 14500,
        availableBalance: 9500,
        paidOutEarnings: 5000,
        grossSales: 17000,
        pendingEarnings: 1200,
        libraryRecordingsCount: 3,
      ),
      payoutRequests: const [
        TeacherPayoutRequestItem(
          id: 91,
          reference: 'PAYOUT-20261130-ABCD',
          amount: 5000,
          payoutMethod: 'bank_transfer',
          payoutMethodLabel: 'تحويل بنكي (RIB)',
          destinationAccount: 'بنك الفلاحة والتنمية الريفية (BADR) • 003 00605 0300123456 78',
          ccpAccount: '0041475368 Clé 76',
          bankName: 'بنك الفلاحة والتنمية الريفية (BADR)',
          bankAccountRib: '003 00605 0300123456 78',
          status: 'requested',
          requestedAt: 'منذ دقيقتين',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF0A0E27),
          body: TeacherFinanceTab(
            dashboard: dashboard,
            onOpenDetailedEarnings: () {},
          ),
        ),
      ),
    );

    expect(find.textContaining('9500 دج'), findsOneWidget);
    expect(find.textContaining('0041475368 Clé 76'), findsOneWidget);
    expect(find.textContaining('003 00605 0300123456 78'), findsAtLeastNWidgets(1));
    expect(find.textContaining('PAYOUT-20261130-ABCD'), findsOneWidget);
    expect(find.textContaining('بانتظار الإدارة'), findsOneWidget);
  });

  testWidgets('TeacherFinanceTab payout modal submits bank & CCP details to Control Center callback', (tester) async {
    Map<String, dynamic>? capturedPayload;
    final base = TeacherDashboardModel.empty(teacherName: 'أ. مهدي زنير');
    final dashboard = base.copyWith(
      teacherProfile: base.teacherProfile.copyWith(
        payoutAccounts: const TeacherPayoutAccounts(
          ccpAccount: '0041475368 76',
          bankName: 'البنك الوطني الجزائري (BNA)',
          bankAccountRib: '001 00605 0300999888 12',
          accountHolderName: 'مهدي زنير',
          preferredMethod: 'bank_transfer',
        ),
      ),
      stats: const TeacherStats(
        enrolledStudentsCount: 5,
        activeCohortsCount: 1,
        scheduledSessionsCount: 1,
        completedSessionsCount: 1,
        expiredCreditsStudentsCount: 0,
        totalEarnings: 8000,
        availableBalance: 8000,
        grossSales: 9400,
        pendingEarnings: 0,
        libraryRecordingsCount: 0,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF0A0E27),
          body: TeacherFinanceTab(
            dashboard: dashboard,
            onOpenDetailedEarnings: () {},
            onRequestPayout: (payload) async {
              capturedPayload = payload;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('طلب سحب الأرباح (CCP / حساب بنكي)'));
    await tester.pumpAndSettle();

    expect(find.textContaining('طلب سحب الأرباح لمركز التحكم'), findsOneWidget);

    final submitBtn = find.text('إرسال طلب السحب إلى مركز التحكم');
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();

    expect(capturedPayload, isNotNull);
    expect(capturedPayload!['payout_method'], 'bank_transfer');
    expect(capturedPayload!['ccp_account'], '0041475368 76');
    expect(capturedPayload!['bank_name'], 'البنك الوطني الجزائري (BNA)');
    expect(capturedPayload!['bank_account_rib'], '001 00605 0300999888 12');
    expect(capturedPayload!['amount'], 8000.0);
  });

  test('AdminDashboardModel parses CCP, Algerian bank name, RIB, and teacher phone on pending_payouts', () {
    final model = AdminDashboardModel.fromJson(const {
      'kpis': {'pending_payouts_count': 1, 'pending_payouts_amount': 6500},
      'pending_payouts': [
        {
          'id': 42,
          'teacher_name': 'أ. أمين',
          'teacher_email': 'amine@pindofuture.com',
          'teacher_phone': '0550112233',
          'payout_reference': 'PAYOUT-42',
          'amount': 6500,
          'currency': 'DZD',
          'payout_method': 'ccp',
          'payout_method_label': 'حساب CCP البريدي',
          'destination_account': '0029881122 45',
          'ccp_account': '0029881122 45',
          'bank_name': 'القرض الشعبي الجزائري (CPA)',
          'bank_account_rib': '004 00123 0004567890 11',
          'account_holder_name': 'أمين بن علي',
          'requested_at': '2026-11-30 10:00',
        }
      ],
    });

    expect(model.pendingPayouts, hasLength(1));
    final p = model.pendingPayouts.first;
    expect(p.ccpAccount, '0029881122 45');
    expect(p.bankName, 'القرض الشعبي الجزائري (CPA)');
    expect(p.bankAccountRib, '004 00123 0004567890 11');
    expect(p.accountHolderName, 'أمين بن علي');
    expect(p.teacherPhone, '0550112233');
    expect(p.payoutMethodLabel, 'حساب CCP البريدي');
  });
}
