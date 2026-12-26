import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/cohorts/domain/entities/cohort_offers.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/cohort_offers_editor.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_groups_tab.dart';
import 'package:pindo_future_mobile/core/config/platform_payment_config.dart';
import 'package:pindo_future_mobile/core/constants/algerian_education_constants.dart';
import 'package:pindo_future_mobile/features/courses/domain/entities/academic_curriculum.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/modals/subscription_package_modal.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/create_cohort_modal.dart';

void main() {
  test('Curriculum & Education constants include Social Studies and Islamic Sciences across cycles', () {
    expect(
      AlgerianEducationConstants.arabicSubjects.any((s) => s.contains('الاجتماعيات')),
      isTrue,
    );
    expect(
      AlgerianEducationConstants.arabicSubjects.any((s) => s.contains('العلوم الإسلامية')),
      isTrue,
    );

    final levels = AcademicCurriculumCatalog.getAllLevels();
    for (final level in levels) {
      if (level.id == 'primary' || level.id == 'middle' || level.id == 'high') {
        for (final year in level.years) {
          expect(
            year.subjects.any((s) => s.arabicTitle.contains('التاريخ والجغرافيا')),
            isTrue,
            reason: '${year.code} should include History & Geography (الاجتماعيات)',
          );
        }
      }
    }
  });

  test('Teacher registration years filter cohort year options strictly', () {
    final filtered = AlgerianEducationConstants.resolveTeacherCohortYears(['3AS (BAC)', '2AS']);
    expect(filtered, equals(['ثالثة ثانوي (BAC)', 'ثانية ثانوي (2AS)']));
    expect(filtered.any((y) => y.contains('متوسط')), isFalse);
  });

  test('PlatformPaymentConfig calculates 15% live, 10% library, and proportional bundle cuts', () {
    final liveOnly = PlatformPaymentConfig.calculateCommission(
      totalPriceDzd: 2000,
      packageName: 'باقة الحصص فقط',
      packageType: PlatformPaymentConfig.packageLiveOnly,
    );
    expect(liveOnly.platformCommissionDzd, equals(300));
    expect(liveOnly.teacherPayoutDzd, equals(1700));

    final libraryOnly = PlatformPaymentConfig.calculateCommission(
      totalPriceDzd: 1000,
      packageName: 'باقة المكتبة الرقمية فقط',
      packageType: PlatformPaymentConfig.packageLibraryOnly,
    );
    expect(libraryOnly.platformCommissionDzd, equals(100));
    expect(libraryOnly.teacherPayoutDzd, equals(900));

    final bundle = PlatformPaymentConfig.calculateCommission(
      totalPriceDzd: 3500,
      packageName: 'الباقة المتكاملة',
      packageType: PlatformPaymentConfig.packageFullBundle,
      livePriceDzd: 2500,
      libraryPriceDzd: 1500,
    );
    // 2500 * 15% (375) + 1500 * 10% (150) = 525 => teacher = 3500 - 525 = 2975
    expect(bundle.platformCommissionDzd, equals(525));
    expect(bundle.teacherPayoutDzd, equals(2975));

    // Distinct custom component formula check: 2000 * 15% (300) + 1000 * 10% (100) = 400 => 2700 - 400 = 2300
    final discountedBundle = PlatformPaymentConfig.calculateCommission(
      totalPriceDzd: 2700,
      packageName: 'الباقة المتكاملة',
      packageType: PlatformPaymentConfig.packageFullBundle,
      livePriceDzd: 2000,
      libraryPriceDzd: 1000,
    );
    expect(discountedBundle.platformCommissionDzd, equals(400));
    expect(discountedBundle.teacherPayoutDzd, equals(2300));
  });

  testWidgets('CreateCohortModal filters by teacher years and submits split pricing payload', (tester) async {
    Map<String, dynamic>? savedPayload;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => CreateCohortModal.show(
                context,
                allowedTeachingYears: const ['3AS (BAC)'],
                allowedTeachingSubjects: const ['التاريخ والجغرافيا (الاجتماعيات)'],
                onSave: (payload) async {
                  savedPayload = payload;
                },
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('ثالثة ثانوي (BAC)'), findsOneWidget);
    expect(find.text('رابعة متوسط (BEM)'), findsNothing);
    for (final offer in ['live_only', 'library_only', 'full_bundle']) {
      expect(find.byKey(Key('offer_switch_$offer')), findsOneWidget);
    }

    await tester.enterText(
      find.byType(TextFormField).first,
      'فوج الاجتماعيات للبكالوريا',
    );
    await tester.ensureVisible(find.text('حفظ وإنشاء الفوج الآن'));
    await tester.tap(find.text('حفظ وإنشاء الفوج الآن'));
    await tester.pumpAndSettle();

    expect(savedPayload, isNotNull);
    expect(savedPayload!['name'], equals('فوج الاجتماعيات للبكالوريا'));
    expect(savedPayload!['academic_level'], equals('ثالثة ثانوي (BAC)'));
    expect(savedPayload!['live_sessions_price'], equals(2500.0));
    expect(savedPayload!['library_price'], equals(1500.0));
    expect(savedPayload!['bundle_price'], equals(3500.0));
  });

  testWidgets('SubscriptionPackageModal shows Live Only, Library Only, and Integrated Bundle tiers', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => SubscriptionPackageModal.show(
                context,
                cohortName: 'فوج النخبة',
                teacherName: 'الأستاذ أمين',
                subject: 'الاجتماعيات',
                offers: const CohortOffers(live: 2200, library: 1400, bundle: 3200),
              ),
              child: const Text('Packages'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Packages'));
    await tester.pumpAndSettle();

    expect(find.textContaining('2200 دج'), findsWidgets);
    expect(find.textContaining('1400 دج'), findsWidgets);
    expect(find.textContaining('3200 دج'), findsWidgets);
  });

  TeacherCohortItem cohort({int? institutionId}) => TeacherCohortItem.fromJson({
        'id': 9, 'name': 'فوج', 'subject': 'رياضيات', 'academic_level': '3AS', 'enrolled_count': 1, 'max_students': 20,
        'sells_live': true, 'live_sessions_price': 2500, 'sells_library': false, 'library_price': 0,
        'sells_bundle': false, 'bundle_price': 0, 'monthly_price': 2500, 'institution_id': institutionId,
      });

  Future<void> openEditor(WidgetTester tester, void Function(int, Map<String, dynamic>) onSaved, {int? institutionId}) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TeacherGroupsTab(
        cohorts: [cohort(institutionId: institutionId)],
        onUpdateCohort: (id, payload) async => onSaved(id, payload),
      )),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a teacher switches an open cohort to the library only', (tester) async {
    int? savedId;
    Map<String, dynamic>? saved;
    await openEditor(tester, (id, p) {
      savedId = id;
      saved = p;
    });
    await tester.tap(find.byKey(const Key('cohort_offers_9')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('offer_switch_live_only')));
    await tester.pumpAndSettle();
    expect(find.textContaining('اختر عرضاً واحداً على الأقل'), findsOneWidget);
    await tester.tap(find.byKey(const Key('offers_save')));
    await tester.pumpAndSettle();
    expect(saved, isNull);

    await tester.tap(find.byKey(const Key('offer_switch_library_only')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('offer_price_library_only')), '1000');
    await tester.pumpAndSettle();
    expect(find.text('ربحك: 900 دج'), findsOneWidget);
    await tester.tap(find.byKey(const Key('offers_save')));
    await tester.pumpAndSettle();
    expect(savedId, 9);
    expect([saved!['sells_live'], saved!['sells_library'], saved!['library_price'], saved!['sells_bundle']], [false, true, 1000.0, false]);
  });

  testWidgets('the prices of an institution cohort are not edited by its teacher', (tester) async {
    await openEditor(tester, (_, __) {}, institutionId: 3);
    expect(find.byKey(const Key('cohort_offers_9')), findsNothing);
  });

  test('a bundle must make sense next to the single offers', () {
    String? error(CohortOffers o) => CohortOffersController(offers: o).error;
    expect(error(const CohortOffers(live: 2500, library: 1500, bundle: 3500)), isNull);
    expect(error(const CohortOffers(live: 2500, library: 1500, bundle: 2000)), contains('أقل'));
    expect(error(const CohortOffers(live: 2500, library: 1500, bundle: 4500)), contains('أكبر'));
    expect(error(const CohortOffers(live: 0)), isNull);
  });
}
