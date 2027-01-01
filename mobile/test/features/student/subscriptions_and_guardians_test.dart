import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/config/platform_payment_config.dart';
import 'package:pindo_future_mobile/features/cohorts/data/models/study_cohort_model.dart';
import 'package:pindo_future_mobile/features/cohorts/domain/entities/cohort_offers.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/guardians_card.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/modals/algerian_payment_sheet_modal.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/modals/subscription_package_modal.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/pay_extra_session_button.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_subscriptions_tab.dart';

Map<String, dynamic> _cohort(int id, String name, String package, Map<String, dynamic>? renewal) => {
      'cohort_id': id,
      'cohort_name': name,
      'subject': 'رياضيات',
      'teacher_name': 'أستاذ $id',
      'sessions_quota': 8,
      'sessions_attended': 3,
      'remaining_sessions': 5,
      'live_access': package != 'library_only',
      'library_access': package != 'live_only',
      'package_type': package,
      'ends_at': '2027-01-20',
      'renewal': renewal,
    };

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1000, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: child)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  final dashboard = StudentDashboardData.fromJson({
    'student': {'id': 1, 'name': 'أمين', 'email': 'a@example.com'},
    'subscriptions': <String, dynamic>{},
    'enrolled_cohorts': [
      _cohort(11, 'فوج الجبر', 'live_only', {
        'live_price': 2200, 'library_price': 900, 'bundle_price': 2900, 'include_library': true, 'included_sessions_count': 6,
      }),
      _cohort(12, 'مكتبة الفيزياء', 'library_only', {
        'live_price': 0, 'library_price': 1000, 'bundle_price': 1000, 'include_library': true, 'included_sessions_count': 8,
      }),
      _cohort(13, 'فوج مجاني', 'full_bundle', {'live_price': 0, 'library_price': 0, 'bundle_price': 0, 'include_library': true}),
    ],
  });

  testWidgets('each cohort is renewed with its own id, package and price', (tester) async {
    await _pump(tester, StudentSubscriptionsTab(dashboardData: dashboard, onOpenCohortsExplorer: () {}, loadOrders: () async => []));

    expect(find.text('فوج الجبر'), findsOneWidget);
    expect(find.textContaining('5 / 8'), findsNWidgets(2));
    // The free cohort has nothing to renew.
    expect(find.textContaining('تجديد الاشتراك ⚡'), findsNWidgets(2));

    await tester.tap(find.textContaining('تجديد الاشتراك ⚡').first);
    await tester.pumpAndSettle();
    final live = tester.widget<AlgerianPaymentSheetModal>(find.byType(AlgerianPaymentSheetModal));
    expect([live.cohortId, live.packageType, live.priceDzd], [11, PlatformPaymentConfig.packageLiveOnly, 2200]);
  });

  testWidgets('an ended subscription asks for the renewal, not for a complaint', (tester) async {
    final ended = StudentDashboardData.fromJson({
      'student': {'id': 1, 'name': 'أمين', 'email': 'a@example.com'},
      'subscriptions': <String, dynamic>{},
      'ended_cohorts': [
        for (final id in [21, 22])
          {
            'cohort_id': id, 'cohort_name': 'فوج $id', 'subject': 'الرياضيات', 'teacher_name': 'الأستاذ', 'package_type': 'full_bundle',
            'ends_at': '2026-12-29', 'receipt_pending': id == 22,
            'renewal': {'sells_live': false, 'sells_library': false, 'sells_bundle': true, 'bundle_price': 3500, 'included_sessions_count': 8},
          },
      ],
    });
    expect(ended.toRenew.length, 2);
    await _pump(
      tester,
      StudentSubscriptionsTab(
        dashboardData: ended,
        onOpenCohortsExplorer: () {},
        loadOrders: () async => [
          {
            'id': 5, 'cohort_id': 21, 'order_number': 'ORD_1', 'amount': '3500.00', 'status': 'completed', 'package_type': 'full_bundle',
            'subscription_over': true, 'complaint_reasons': <dynamic>[], 'course': {'title': 'فوج 21'},
          },
        ],
      ),
    );
    expect(find.textContaining('انتهى اشتراكك يوم 2026-12-29'), findsOneWidget);
    expect(find.textContaining('وصلك قيد المراجعة'), findsOneWidget);
    expect(find.text('انتهى الاشتراك'), findsOneWidget);
    expect(find.textContaining('مقبول ومفعل'), findsNothing);
    expect(find.textContaining('مشكلة'), findsNothing);
    expect(find.text('لا توجد اشتراكات نشطة حالياً'), findsNothing);
    expect(find.byKey(const Key('renew_button_22')), findsNothing);

    await tester.tap(find.byKey(const Key('renew_button_21')));
    await tester.pumpAndSettle();
    final modal = tester.widget<SubscriptionPackageModal>(find.byType(SubscriptionPackageModal));
    expect([modal.cohortId, modal.currentPackageType, modal.offers.bundle], [21, 'full_bundle', 3500]);
  });

  testWidgets('a library-only cohort does not offer live sessions alone', (tester) async {
    await _pump(tester, StudentSubscriptionsTab(dashboardData: dashboard, onOpenCohortsExplorer: () {}, loadOrders: () async => []));

    await tester.tap(find.textContaining('تغيير الباقة').last);
    await tester.pumpAndSettle();
    final modal = tester.widget<SubscriptionPackageModal>(find.byType(SubscriptionPackageModal));
    expect([modal.cohortId, modal.offers.library], [12, 1000]);
    expect(find.byKey(const Key('package_live_only')), findsNothing);
    expect(find.byKey(const Key('package_full_bundle')), findsNothing);
    expect(find.byKey(const Key('package_library_only')), findsOneWidget);
    expect(find.textContaining('1000 دج) 💳'), findsOneWidget);
  });

  testWidgets('the payment history comes from the server, never invented', (tester) async {
    await _pump(tester, StudentSubscriptionsTab(dashboardData: dashboard, onOpenCohortsExplorer: () {}, loadOrders: () async => []));
    expect(find.text('لا توجد عمليات دفع بعد.'), findsOneWidget);
    expect(find.textContaining('REF-ALG'), findsNothing);

    await _pump(
      tester,
      StudentSubscriptionsTab(
        key: UniqueKey(),
        dashboardData: dashboard,
        onOpenCohortsExplorer: () {},
        loadOrders: () async => [
          {
            'order_number': 'ORD_77', 'amount': '2200.00', 'status': 'pending', 'payment_method': 'CCP',
            'package_type': 'live_only', 'submitted_at': '2026-12-26T10:00:00+00:00', 'course': {'title': 'فوج الجبر'},
          },
        ],
      ),
    );
    expect(find.textContaining('المرجع: ORD_77'), findsOneWidget);
    expect(find.text('2200 دج'), findsOneWidget);
    expect(find.textContaining('طلب اشتراك قيد المراجعة'), findsOneWidget);
  });

  testWidgets('a student removes an unknown guardian and sees the new code', (tester) async {
    final calls = <String>[];
    await _pump(
      tester,
      GuardiansCard(
        initialCode: 'PINDO-STU-AAAA-AAAA-AAAA',
        request: (method, id) async {
          calls.add('$method $id');
          return method == 'GET'
              ? {
                  'guardian_link_code': 'PINDO-STU-AAAA-AAAA-AAAA',
                  'guardians': [
                    {'id': 9, 'name': 'شخص غريب', 'relationship': 'الأب'},
                  ],
                }
              : {'guardian_link_code': 'PINDO-STU-BBBB-BBBB-BBBB', 'guardians': <dynamic>[]};
        },
      ),
    );
    expect(find.text('شخص غريب • الأب'), findsOneWidget);

    await tester.tap(find.text('حذف'));
    await tester.pumpAndSettle();
    expect(calls, ['GET null']);
    await tester.tap(find.text('حذف الولي'));
    await tester.pumpAndSettle();

    expect(calls, ['GET null', 'DELETE 9']);
    expect(find.text('PINDO-STU-BBBB-BBBB-BBBB'), findsOneWidget);
    expect(find.textContaining('شخص غريب'), findsNothing);
  });

  test('cohort offers follow the same rules as the server', () {
    CohortOffers offers(num live, num library, num bundle, num monthly, {bool hasLibrary = true}) => StudyCohortModel.fromJson({
          'id': 1, 'name': 'c', 'subject': 's', 'live_sessions_price': live, 'library_price': library,
          'bundle_price': bundle, 'monthly_price': monthly, 'include_library': hasLibrary,
        }).offers;
    List<int?> prices(CohortOffers o) => [o.live, o.library, o.bundle];

    // Servers and saved data from before separate offers.
    expect(prices(offers(2500, 1500, 3500, 3500)), [2500, 1500, 3500]);
    expect(prices(offers(0, 1000, 1000, 1000)), [null, 1000, null]);
    expect(prices(offers(0, 0, 0, 2000)), [2000, null, 2000]);
    expect(prices(offers(2000, 0, 2000, 2000, hasLibrary: false)), [2000, null, null]);
    expect(offers(0, 0, 0, 0).isFree, isTrue);

    final now = CohortOffers.fromJson({
      'sells_live': true, 'live_sessions_price': 0, 'sells_library': true, 'library_price': '800.00',
      'sells_bundle': false, 'bundle_price': 0, 'monthly_price': 0,
    });
    expect(prices(now), [0, 800, null]);
    expect(now.priceLabel, 'يبدأ مجاناً');
    expect(const CohortOffers(live: 2000, bundle: 2000).choices, ['full_bundle']);
    expect(const CohortOffers(live: 2500, library: 1000, bundle: 3000).priceLabel, 'من 1000 دج');
  });

  StudentNextSession extra(String? payment) => StudentNextSession.fromJson({
        'id': 5, 'session_id': 'SES_5', 'cohort_id': 11, 'title': 'مراجعة', 'cohort_name': 'فوج الجبر', 'scheduled_at': '2027-01-20T18:00:00Z',
        'session_category': 'extra_paid', 'extra_price_dzd': 600.0, 'extra_payment_status': payment, 'has_remaining_sessions': true,
      });

  testWidgets('an extra session is paid alone, with its own price', (tester) async {
    await _pump(tester, PayExtraSessionButton(session: extra(null), student: dashboard.student));
    await tester.tap(find.textContaining('ادفع الحصة الإضافية (600 دج)'));
    await tester.pumpAndSettle();
    final sheet = tester.widget<AlgerianPaymentSheetModal>(find.byType(AlgerianPaymentSheetModal));
    expect([sheet.sessionId, sheet.priceDzd, sheet.packageType], ['SES_5', 600, 'extra_session']);
    expect(find.textContaining('دفع حصة إضافية'), findsOneWidget);

    await _pump(tester, PayExtraSessionButton(key: UniqueKey(), session: extra('pending'), student: dashboard.student));
    expect(find.text('وصل الحصة الإضافية قيد المراجعة'), findsOneWidget);
    await _pump(tester, PayExtraSessionButton(key: UniqueKey(), session: extra('completed'), student: dashboard.student));
    expect(find.byType(FilledButton), findsNothing);
    expect([extra(null).isCovered, extra('pending').isCovered, extra('completed').isCovered], [false, false, true]);
  });
}
