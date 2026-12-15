import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/attendance_excel_sheet_modal.dart';

void main() {
  testWidgets('AttendanceExcelSheetModal shows list/table toggle and quick add session modal', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => AttendanceExcelSheetModal.show(
                context,
                cohortId: 1,
                cohortName: 'فوج 1',
              ),
              child: const Text('فتح السجل'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('فتح السجل'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('سجل الحضور الفعلي وتحديد الحصص'), findsOneWidget);
    expect(find.text('إضافة حصة +'), findsOneWidget);
    expect(find.text('عرض البطاقات'), findsOneWidget);

    await tester.tap(find.text('إضافة حصة +'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('إضافة حصة جديدة'), findsOneWidget);
    expect(find.text('إضافة وإشعار التلاميذ'), findsOneWidget);
  });
}
