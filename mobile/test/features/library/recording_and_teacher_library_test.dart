import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/services/live_session_recorder_types.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/create_session_modal.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/teacher_cohort_library_modal.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_home_tab.dart';

void main() {
  group('Live Recording Quality & Teacher Library Workflow Tests', () {
    test('LiveRecordingResult supports multi-GB sizeBytes without copying full bytes into RAM', () {
      const fiveGbBytes = 5 * 1024 * 1024 * 1024;
      final multiGbResult = LiveRecordingResult(
        sizeBytes: fiveGbBytes,
        localFilePath: '/tmp/5h_lesson.mp4',
        mimeType: 'video/mp4',
        filename: 'SES_5H.mp4',
        durationSeconds: 18000,
        qualityLabel: LiveStreamQualityPreset.ultraMax.shortBadge,
        videoBitsPerSecond: 3200000,
      );

      expect(multiGbResult.bytes, isNull);
      expect(multiGbResult.hasMediaData, isTrue);
      expect(multiGbResult.sizeBytes, fiveGbBytes);
      expect(multiGbResult.durationSeconds, 18000);
    });

    test('LiveRecordingResult preserves teacher broadcast quality metadata', () {
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      final result = LiveRecordingResult(
        bytes: bytes,
        mimeType: 'video/mp4',
        filename: 'SES_123.mp4',
        durationSeconds: 320,
        qualityLabel: LiveStreamQualityPreset.smart4k.shortBadge,
        videoBitsPerSecond: 12000000,
      );

      expect(result.sizeBytes, 4);
      expect(result.qualityLabel, 'Smart 4K');
      expect(result.videoBitsPerSecond, 12000000);
      expect(result.durationSeconds, 320);
    });

    testWidgets('TeacherHomeTab shows Library quick tile alongside quick actions cleanly', (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final dashboard = TeacherDashboardModel.mockFallback();

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: TeacherHomeTab(
                dashboard: dashboard,
                onStartLiveSession: () {},
                onNavigateToTab: (_) {},
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('مكتبتي'), findsOneWidget);
      expect(find.text('إنشاء فوج'), findsOneWidget);
      expect(find.text('برمجة حصة'), findsOneWidget);
      expect(find.text('المداخيل'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CreateSessionModal toggles auto-record library option between Yes and No explanations', (tester) async {
      final dashboard = TeacherDashboardModel.mockFallback();

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: CreateSessionModal(cohorts: dashboard.cohorts),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      final titleFinder = find.text('تسجيل البث تلقائياً ونشره في المكتبة للتلاميذ');
      expect(titleFinder, findsOneWidget);
      expect(
        find.textContaining('عند الإغلاق تختار وضعه في مكتبتك أو حفظه في هاتفك'),
        findsOneWidget,
      );

      await tester.ensureVisible(titleFinder);
      await tester.tap(titleFinder);
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('بث مباشر تفاعلي فقط بدون تسجيل تلقائي'), findsOneWidget);
      expect(find.text('4 ساعات'), findsOneWidget);
      expect(find.text('5 ساعات'), findsOneWidget);
    });

    testWidgets('TeacherCohortLibraryModal renders global management title when opened without cohortId', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: TeacherCohortLibraryModal(),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('مكتبتي التعليمية وإدارة التسجيلات 📚'), findsOneWidget);
      expect(find.textContaining('الحصص المسجلة'), findsOneWidget);
      expect(find.textContaining('الملخصات PDF'), findsOneWidget);
    });
  });
}
