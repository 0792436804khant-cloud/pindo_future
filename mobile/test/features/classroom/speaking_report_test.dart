import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/errors/exceptions.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/classroom/data/datasources/speaking_mode_remote_datasource.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/speaking_report.dart';
import 'package:pindo_future_mobile/features/classroom/domain/speaking_time_tracker.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/controllers/speaking_mode_controller.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/speaking_report_dialog.dart';

import 'speaking_mode_test.dart' show FakeSpeakingDataSource;

void main() {
  final t0 = DateTime(2026, 12, 16, 10);
  DateTime at(double seconds) => t0.add(Duration(milliseconds: (seconds * 1000).round()));

  group('SpeakingTimeTracker', () {
    test('counts only the time between readings, keeping fractions', () {
      final tracker = SpeakingTimeTracker();
      tracker.tick(at(0), const ['student_1']); // first reading only starts the clock
      tracker.tick(at(1), const ['student_1']);
      tracker.tick(at(2.5), const ['student_1', 'student_2']);

      expect(tracker.takeWholeSeconds(), {'student_1': 2, 'student_2': 1});
      tracker.tick(at(3), const ['student_1', 'student_2']);
      // 0.5 left over + 0.5 now = 1 for each.
      expect(tracker.takeWholeSeconds(), {'student_1': 1, 'student_2': 1});
      expect(tracker.takeWholeSeconds(), isEmpty);
    });

    test('a long pause (app in the background) counts as two seconds at most', () {
      final tracker = SpeakingTimeTracker();
      tracker.tick(at(0), const []);
      tracker.tick(at(60), const ['student_1']);
      expect(tracker.takeWholeSeconds(), {'student_1': 2});
    });

    test('after a pause nothing is counted until the next reading', () {
      final tracker = SpeakingTimeTracker();
      tracker.tick(at(0), const []);
      tracker.pause();
      tracker.tick(at(1), const ['student_1']);
      expect(tracker.takeWholeSeconds(), isEmpty);
    });

    test('failed uploads are put back', () {
      final tracker = SpeakingTimeTracker();
      tracker.restore({'student_1': 4});
      expect(tracker.hasPending, isTrue);
      expect(tracker.takeWholeSeconds(), {'student_1': 4});
    });
  });

  group('measuring in the class', () {
    late FakeSpeakingDataSource server;
    late SpeakingModeController speaking;

    setUp(() async {
      server = FakeSpeakingDataSource();
      speaking = SpeakingModeController(dataSource: server, sessionId: 'SES');
      await speaking.grant(1);
    });

    tearDown(() => speaking.dispose());

    Future<void> readings(int count, List<String> speakingNow, {double start = 0}) async {
      for (var i = 0; i <= count; i++) {
        speaking.measureOnce(speakingNow, at(start + i));
      }
      await Future<void>.delayed(Duration.zero);
    }

    test('only students with an open microphone are counted, uploaded every 30 s', () async {
      await readings(SpeakingModeController.uploadEvery - 1, ['student_1', 'student_2']);
      expect(server.activity, [
        {1: SpeakingModeController.uploadEvery - 1},
      ]);
    });

    test('a failed upload is retried with the next batch', () async {
      server.failActivityWith = const NetworkException(message: 'offline');
      await readings(SpeakingModeController.uploadEvery - 1, ['student_1']);
      expect(server.activity, isEmpty);

      server.failActivityWith = null;
      await speaking.uploadSpeakingTime();
      expect(server.activity, [
        {1: SpeakingModeController.uploadEvery - 1},
      ]);
    });

    test('leaving the class sends what is left', () async {
      await readings(5, ['student_1']);
      await speaking.stopMeasuring();
      expect(server.activity, [
        {1: 5},
      ]);
    });
  });

  test('the report API paths and parsing', () async {
    final seen = <String>[];
    final api = SpeakingModeRemoteDataSourceImpl(
      apiClient: ApiClient(
        client: MockClient((request) async {
          seen.add('${request.method} ${request.url.path} ${request.body}');
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'status': 'success',
              'report': {
                'title': 'حصة',
                'name': 'فوج',
                'sessions_count': 3,
                'students': [
                  {'student_id': 4, 'name': 'Amina', 'grants_count': 2, 'allowed_seconds': 180, 'spoken_seconds': 95, 'sessions_with_mic': 2},
                ],
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        baseUrl: 'https://x.test/api/v1',
      ),
      tokenProvider: () async => 'T',
    );

    await api.recordActivity('SES', {4: 12});
    await api.recordActivity('SES', {});
    final session = await api.fetchSessionReport('SES');
    final cohort = await api.fetchCohortReport(9);

    expect(seen, [
      'POST /api/v1/teacher/sessions/SES/speaking/activity {"items":[{"student_id":4,"seconds":12}]}',
      'GET /api/v1/teacher/sessions/SES/speaking/report ',
      'GET /api/v1/teacher/cohorts/9/speaking-report ',
    ]);
    expect(session.lines.single.spokenSeconds, 95);
    expect(cohort.sessionsCount, 3);
    expect(cohort.lines.single.sessionsWithMic, 2);
  });

  test('durations read naturally in Arabic', () {
    expect(formatSpeakingDuration(45), '45 ث');
    expect(formatSpeakingDuration(125), '2 د 05 ث');
    expect(formatSpeakingDuration(3780), '1 سا 03 د');
  });

  group('report dialog', () {
    Future<void> pump(WidgetTester tester, Future<SpeakingReport> Function() load) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SpeakingReportDialog(heading: 'المشاركة', load: load)),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows who spoke, for how long, and who did not', (tester) async {
      await pump(
        tester,
        () async => const SpeakingReport(title: 'فوج', sessionsCount: 4, lines: [
          SpeakingReportLine(studentId: 1, name: 'Amina', grantsCount: 3, allowedSeconds: 300, spokenSeconds: 125, sessionsWithMic: 2),
          SpeakingReportLine(studentId: 2, name: 'Sara'),
        ]),
      );

      expect(find.text('4 حصة • تكلّم 1 من 2 تلميذ • المجموع 2 د 05 ث'), findsOneWidget);
      expect(find.text('2 د 05 ث'), findsOneWidget);
      expect(find.text('فُتح المايك 3 مرة • في 2 حصة • مسموح 5 د 00 ث'), findsOneWidget);
      expect(find.text('لم يتكلم'), findsOneWidget);
      expect(find.text('لم يُفتح له المايك'), findsOneWidget);
    });

    testWidgets('an empty report says so', (tester) async {
      await pump(tester, () async => const SpeakingReport(title: 'حصة'));
      expect(find.text('لم يُفتح المايك لأي تلميذ بعد.'), findsOneWidget);
    });

    testWidgets('a refused report explains it', (tester) async {
      await pump(tester, () async => throw const ServerException(message: 'Forbidden', statusCode: 403));
      expect(find.text('لا تملك صلاحية رؤية هذا التقرير.'), findsOneWidget);
    });
  });
}
