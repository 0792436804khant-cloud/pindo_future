import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/institutions/data/institution_remote_datasource.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/screens/institution_cohort_detail_screen.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/widgets/result_photos.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';

void main() {
  testWidgets('the school follows a cohort: students, the teacher\'s sessions and the money', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final api = InstitutionRemoteDataSource(
      apiClient: ApiClient(
        baseUrl: 'http://test/api/v1',
        client: MockClient((req) async {
          expect(req.url.path, '/api/v1/institution/cohorts/5');
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'data': {
                'id': 5,
                'name': 'English B1',
                'teacher': {'id': 2, 'name': 'Sara'},
                'teacher_contact': {'phone': '0555', 'email': 's@x.dz'},
                'students': [
                  {'id': 1, 'name': 'Amine', 'status': 'active', 'sessions_attended': 3, 'sessions_quota': 8, 'price_paid_dzd': 3000, 'ends_at': '2027-01-17T10:00:00Z'},
                ],
                'sessions': [
                  {'id': 9, 'title': 'Lesson 1', 'session_number': 1, 'status': 'ended', 'scheduled_at': '2026-12-16T17:00:00Z', 'duration_minutes': 60, 'attended_students': 1, 'recordings_count': 1},
                ],
                'money': {'gross_amount': 3000, 'platform_fee': 450, 'net_amount': 2550, 'payments_count': 1},
              }
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
      tokenProvider: () async => 't',
    );

    await tester.pumpWidget(MaterialApp(
      home: InstitutionCohortDetailScreen(api: api, cohortId: 5, title: 'English B1'),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('الأستاذ: Sara'), findsOneWidget);
    expect(find.byKey(const Key('cohort_student_1')), findsOneWidget);
    expect(find.textContaining('الحصص: 3/8'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cohort_detail_sessions')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('cohort_session_9')), findsOneWidget);
    expect(find.textContaining('حضر 1 تلميذ'), findsOneWidget);
    expect(find.text('انتهت'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cohort_detail_money')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2550 دج'), findsOneWidget);
  });

  test('result photos and school income are read from the server payloads', () {
    expect(ResultPhotos.of({'photos': ['a.jpg', '', 'b.jpg']}), ['a.jpg', 'b.jpg']);
    expect(ResultPhotos.of({}), isEmpty);

    final model = TeacherDashboardModel.fromJson(const {
      'data': {
        'teacher': <String, dynamic>{},
        'stats': <String, dynamic>{},
        'cohorts': [
          {'id': 1, 'name': 'B1', 'institution_id': 7, 'institution_name': 'Lingua'},
          {'id': 2, 'name': 'Own'},
        ],
        'institution_income': [
          {'institution_id': 7, 'institution_name': 'Lingua', 'cohorts_count': 1, 'gross_amount': 3000, 'net_amount': 2550, 'payments_count': 1},
        ],
      }
    });
    expect(model.cohorts.first.belongsToInstitution, isTrue);
    expect(model.cohorts.first.institutionName, 'Lingua');
    expect(model.cohorts.last.belongsToInstitution, isFalse);
    expect(model.institutionIncome.single.grossAmount, 3000);
  });
}
