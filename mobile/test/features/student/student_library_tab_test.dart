import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_library_tab.dart';

void main() {
  testWidgets('every cohort of the student has its library, with or without videos', (tester) async {
    Map<String, dynamic> cohort(int id, String name, {bool library = true}) =>
        {'cohort_id': id, 'cohort_name': name, 'subject': 'فيزياء', 'teacher_name': 'أستاذ', 'library_access': library};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StudentLibraryTab(
          onOpenRecording: (_) {},
          dashboardData: StudentDashboardData.fromJson({
            'student': {'id': 1, 'name': 'تلميذ'},
            'enrolled_cohorts': [cohort(1, 'فوج فيه فيديو'), cohort(2, 'فوج فيه ملخصات فقط'), cohort(3, 'فوج دون مكتبة', library: false)],
            'recent_recordings': [
              {'id': 9, 'cohort_id': 1, 'cohort_name': 'فوج فيه فيديو', 'title': 'الحصة 1', 'subject': 'فيزياء', 'is_accessible': true},
            ],
          }),
        ),
      ),
    ));
    for (final id in [1, 2, 3]) {
      expect(find.byKey(Key('cohort_library_$id')), findsOneWidget);
    }
    Finder icon(int id, IconData i) => find.descendant(of: find.byKey(Key('cohort_library_$id')), matching: find.byIcon(i));
    expect(icon(2, Icons.folder_special_rounded), findsOneWidget);
    expect(icon(3, Icons.lock_rounded), findsOneWidget);
    expect(find.text('الحصة 1'), findsOneWidget);
  });
}
