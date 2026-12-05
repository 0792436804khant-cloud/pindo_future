import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/constants/algerian_education_constants.dart';
import 'package:pindo_future_mobile/features/courses/domain/entities/academic_curriculum.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/create_cohort_modal.dart';

void main() {
  test('All Algerian university specialties map to complete module lists and stay within API limits', () {
    expect(AlgerianEducationConstants.universitySpecialties.length, greaterThanOrEqualTo(30));

    for (final entry in AlgerianEducationConstants.universitySpecialtyModules.entries) {
      expect(
        entry.key.length,
        lessThanOrEqualTo(180),
        reason: 'Specialty label exceeds backend validation max:180 -> ${entry.key}',
      );
      expect(
        entry.value.length,
        greaterThanOrEqualTo(5),
        reason: 'Specialty ${entry.key} must expose its full set of taught modules',
      );
      for (final mod in entry.value) {
        expect(
          mod.length,
          lessThanOrEqualTo(180),
          reason: 'Module exceeds backend validation max:180 -> $mod',
        );
      }
    }

    // Verify specific requested faculties exist with accurate Algerian MESRS modules
    final miModules = AlgerianEducationConstants.subjectsForLevelAndStream(
      'أولى جامعي ليسانس (L1)',
      stream: 'جذع مشترك رياضيات وإعلام آلي (MI)',
    );
    expect(miModules.any((m) => m.contains('الخوارزميات') || m.contains('ASD')), isTrue);
    expect(miModules.any((m) => m.contains('التحليل الرياضي')), isTrue);

    final medModules = AlgerianEducationConstants.subjectsForLevelAndStream(
      'العلوم الطبية والبيطرية (Médecine)',
      stream: 'الطب البشري (Médecine Générale)',
    );
    expect(medModules.any((m) => m.contains('التشريح') || m.contains('Anatomie')), isTrue);
    expect(medModules.any((m) => m.contains('الأدوية') || m.contains('Pharmacologie')), isTrue);

    final gcModules = AlgerianEducationConstants.subjectsForLevelAndStream(
      'مهندس دولة والأقسام التحضيرية (Ingéniorat)',
      stream: 'الهندسة المدنية والأشغال العمومية (Génie Civil)',
    );
    expect(gcModules.any((m) => m.contains('مقاومة المواد') || m.contains('RDM')), isTrue);
    expect(gcModules.any((m) => m.contains('الخرسانة المسلحة')), isTrue);
  });

  test('AcademicCurriculumCatalog university level exposes every university specialty and its modules', () {
    final levels = AcademicCurriculumCatalog.getAllLevels();
    final univ = levels.firstWhere((l) => l.id == 'university');

    expect(
      univ.years.length,
      equals(AlgerianEducationConstants.universitySpecialtyModules.length),
    );
    for (final spec in univ.years) {
      expect(spec.subjects, isNotEmpty, reason: '${spec.title} must list its modules');
    }
  });

  testWidgets('CreateCohortModal dynamically updates modules when switching university specialty', (tester) async {
    Map<String, dynamic>? savedPayload;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => CreateCohortModal.show(
                context,
                allowedTeachingYears: const ['L1', 'M1'],
                onSave: (payload) async {
                  savedPayload = payload;
                },
              ),
              child: const Text('Open Univ Modal'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Univ Modal'));
    await tester.pumpAndSettle();

    expect(find.text('أولى جامعي ليسانس (L1)'), findsOneWidget);
    expect(find.text('التخصص الجامعي (تتحدث المواد تلقائياً)'), findsOneWidget);
    expect(find.text('المقياس / المادة الجامعية'), findsOneWidget);

    // Switch University Specialty to Medicine
    final specialtyDropdown = find.text(AlgerianEducationConstants.universitySpecialties.first);
    await tester.ensureVisible(specialtyDropdown);
    await tester.tap(specialtyDropdown);
    await tester.pumpAndSettle();

    final medSpec = find.text('الطب البشري (Médecine Générale)');
    await tester.scrollUntilVisible(
      medSpec,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(medSpec.last);
    await tester.pumpAndSettle();

    // Verify default subject updated to first Anatomy module of Medicine!
    expect(find.textContaining('التشريح البشري'), findsWidgets);

    await tester.enterText(
      find.byType(TextFormField).first,
      'فوج التشريح الطبي L1',
    );
    await tester.ensureVisible(find.text('حفظ وإنشاء الفوج الآن'));
    await tester.tap(find.text('حفظ وإنشاء الفوج الآن'));
    await tester.pumpAndSettle();

    expect(savedPayload, isNotNull);
    expect(savedPayload!['academic_level'], equals('أولى جامعي ليسانس (L1)'));
    expect(savedPayload!['stream'], equals('الطب البشري (Médecine Générale)'));
    expect(savedPayload!['subject'].toString(), contains('التشريح'));
  });
}
