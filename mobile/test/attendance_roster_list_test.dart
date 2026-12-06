import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/attendance_excel_sheet_modal.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/teacher_notifications_sheet.dart';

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

  testWidgets('TeacherNotificationsSheet handles long reminder titles in RTL without overflow', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TeacherNotificationsSheet(
            notifications: [
              TeacherNotificationItem(
                id: '1',
                title: '⏰ تذكير بحصة مجدولة طويلة جداً للتأكد من عدم خروج النص عن الحواف: درس 5 في الفيزياء',
                body: 'حصتك مع فوج 1 تبدأ غداً 18:00.',
                type: 'session',
                time: 'الآن',
                isRead: false,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.textContaining('تذكير بحصة مجدولة'), findsOneWidget);
  });
}
