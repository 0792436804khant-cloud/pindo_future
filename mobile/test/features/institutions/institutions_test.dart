import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/institutions/data/institution_remote_datasource.dart';
import 'package:pindo_future_mobile/features/institutions/domain/institution_entities.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/screens/teacher_institutions_screen.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/widgets/admin_institutions_panel.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/widgets/institution_cohorts_tab.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/create_cohort_modal.dart';

/// Fake server: records requests and answers from [routes] ("METHOD /path" → JSON).
class _FakeServer {
  final List<http.Request> requests = [];
  final Map<String, Object Function(http.Request)> routes;

  _FakeServer(this.routes);

  InstitutionRemoteDataSource api() => InstitutionRemoteDataSource(
        apiClient: ApiClient(
          baseUrl: 'http://api.test/api/v1',
          client: MockClient((req) async {
            requests.add(req);
            final key = '${req.method} ${req.url.path.replaceFirst('/api/v1', '')}';
            final handler = routes[key];
            if (handler == null) return http.Response('{"message":"not found"}', 404);
            return http.Response.bytes(utf8.encode(jsonEncode(handler(req))), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }),
        ),
        tokenProvider: () async => 'token',
      );
}

Map<String, dynamic> _institution({String status = 'pending', bool hasId = true, int id = 7}) => {
      'id': id,
      'slug': 'school-$id',
      'type': 'language_school',
      'type_label': 'مدرسة لغات',
      'track': 'languages',
      'name': 'مدرسة النجاح',
      'wilaya': 25,
      'status': status,
      'status_label': status,
      'has_id_document': hasId,
      'id_document_url': hasId ? 'http://api.test/signed' : null,
      'stats': {'teachers': 2, 'active_cohorts': 1, 'students': 14, 'available_balance': 2550},
      'owner': {'id': 3, 'name': 'أمين', 'email': 'owner@test.dz'},
    };

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

void main() {
  group('entities', () {
    test('institution profile parses status, ID card and stats', () {
      final p = InstitutionProfile.fromJson(_institution(status: 'rejected'));
      expect(p.isRejected, isTrue);
      expect(p.canSendIdDocument, isTrue);
      expect(p.isLanguageSchool, isTrue);
      expect(p.stats.students, 14);
      expect(p.stats.availableBalance, 2550);
    });

    test('admin entry exposes only the decisions the server allows', () {
      final pendingNoId = AdminInstitutionEntry.fromJson(_institution(hasId: false));
      expect(pendingNoId.canApprove, isFalse);
      expect(pendingNoId.canReject, isTrue);

      final approved = AdminInstitutionEntry.fromJson(_institution(status: 'approved'));
      expect(approved.canApprove, isFalse);
      expect(approved.canSuspend, isTrue);
      expect(approved.canReinstate, isFalse);

      final suspended = AdminInstitutionEntry.fromJson(_institution(status: 'suspended'));
      expect(suspended.canReinstate, isTrue);
      expect(suspended.ownerEmail, 'owner@test.dz');
    });

    test('catalog falls back to the built-in lists and finds labels', () {
      final c = TracksCatalog.fromJson(const {});
      expect(c.languages.map((o) => o.value), contains('fr'));
      expect(c.cefrLevels.length, 6);
      expect(c.languageLabel('en'), 'الإنجليزية');
      expect(c.fieldLabel('quran'), 'القرآن والتجويد');
    });

    test('earnings read the summary keys of the payout API', () {
      final e = InstitutionEarnings.fromJson({
        'summary': {'available_balance': 4250, 'pending_payout': 1000, 'paid_out': 500, 'total_net_earned': 5750},
        'payout_accounts': {'ccp_account': '0021', 'account_holder_name': 'أمين'},
      });
      expect(e.availableBalance, 4250);
      expect(e.pendingPayout, 1000);
      expect(e.paidOut, 500);
      expect(e.ccpAccount, '0021');
    });

    test('earnings read the saved bank account and the last method', () {
      final e = InstitutionEarnings.fromJson({
        'summary': {'available_balance': 4250},
        'payout_accounts': {
          'bank_name': 'BNA',
          'bank_account_rib': '00100123456789012345',
          'preferred_method': 'bank_transfer',
        },
      });
      expect(e.hasBankAccount, isTrue);
      expect(e.bankName, 'BNA');
      expect(e.preferredMethod, 'bank_transfer');
      expect(InstitutionEarnings.fromJson(const {}).preferredMethod, 'ccp');
    });

    test('cohort entry summarises language and level', () {
      final c = InstitutionCohortEntry.fromJson({
        'id': 1,
        'name': 'B1 مساء',
        'subject': 'محادثة',
        'track': 'languages',
        'language_label': 'الفرنسية',
        'cefr_level': 'B1',
        'teacher': {'id': 9, 'name': 'سارة'},
      });
      expect(c.levelSummary, 'الفرنسية • B1');
      expect(c.teacherId, 9);
    });
  });

  group('request bodies', () {
    test('teacher cohort form sends the track fields of each branch', () {
      final lang = trackPayload(
          track: 'languages', schoolSubject: 'x', schoolLevel: 'y', schoolStream: 'z',
          language: 'fr', cefrLevel: 'B2', field: 'design', levelLabel: '');
      expect(lang, {'track': 'languages', 'language': 'fr', 'cefr_level': 'B2', 'subject': 'الفرنسية', 'academic_level': 'B2'});

      final academy = trackPayload(
          track: 'academy', schoolSubject: 'x', schoolLevel: 'y', schoolStream: 'z',
          language: 'fr', cefrLevel: 'B2', field: 'programming', levelLabel: 'مبتدئ');
      expect(academy['field'], 'programming');
      expect(academy['academic_level'], 'مبتدئ');
      expect(academy.containsKey('language'), isFalse);

      final school = trackPayload(
          track: 'school', schoolSubject: 'الرياضيات', schoolLevel: '3AS', schoolStream: 'علوم',
          language: 'fr', cefrLevel: 'B2', field: 'design', levelLabel: '');
      expect(school, {'subject': 'الرياضيات', 'academic_level': '3AS', 'stream': 'علوم'});
    });

    test('institution cohort body keeps only its branch fields', () {
      final lang = InstitutionCohortForm.buildBody(
        isLanguageSchool: true, name: 'A1', subject: 'أساسيات', teacherId: 4,
        language: 'en', cefrLevel: 'A1', field: 'music', levelLabel: '',
        offers: const {'sells_live': true, 'live_sessions_price': 3000}, maxStudents: 20, includedSessions: 8,
      );
      expect(lang['language'], 'en');
      expect(lang['cefr_level'], 'A1');
      expect(lang['live_sessions_price'], 3000);
      expect(lang.containsKey('field'), isFalse);
      expect(lang.containsKey('level_label'), isFalse);

      final academy = InstitutionCohortForm.buildBody(
        isLanguageSchool: false, name: 'Flutter', subject: 'برمجة', teacherId: 4,
        field: 'programming', levelLabel: 'مبتدئ', offers: const {}, maxStudents: 20, includedSessions: 8,
      );
      expect(academy['field'], 'programming');
      expect(academy['level_label'], 'مبتدئ');
      expect(academy.containsKey('language'), isFalse);
    });
  });

  group('data source', () {
    test('branch cohorts query carries the filters and the institution name', () async {
      final server = _FakeServer({
        'GET /cohorts': (_) => {
              'data': [
                {
                  'id': 5, 'cohort_code': 'C5', 'teacher_id': 9, 'name': 'B1', 'subject': 'الفرنسية',
                  'academic_level': 'B1', 'track': 'languages', 'language': 'fr', 'cefr_level': 'B1',
                  'monthly_price': 3000, 'institution': {'id': 7, 'name': 'مدرسة النجاح', 'type': 'language_school'},
                }
              ]
            },
      });
      final items = await server.api().fetchTrackCohorts(track: 'languages', language: 'fr', cefrLevel: 'B1', institutionId: 7);
      final q = server.requests.single.url.queryParameters;
      expect(q, {'track': 'languages', 'language': 'fr', 'cefr_level': 'B1', 'institution_id': '7'});
      expect(items.single.institutionName, 'مدرسة النجاح');
      expect(items.single.details.cefrLevel, 'B1');
    });

    test('server validation message is shown in Arabic', () {
      final msg = institutionErrorMessage(Exception('x'));
      expect(msg, 'تعذر إتمام العملية، أعد المحاولة.');
    });
  });

  group('admin review panel', () {
    testWidgets('approves a pending institution after confirmation', (tester) async {
      var status = 'pending';
      final server = _FakeServer({
        'GET /admin/institutions': (_) => {'data': [_institution(status: status)]},
        'POST /admin/institutions/7/approve': (_) {
          status = 'approved';
          return {'message': 'تم قبول المؤسسة.'};
        },
      });
      await tester.pumpWidget(_wrap(AdminInstitutionsPanel(api: server.api())));
      await tester.pumpAndSettle();

      expect(find.text('مدرسة النجاح'), findsOneWidget);
      expect(server.requests.first.url.queryParameters['status'], 'pending');

      await tester.tap(find.byKey(const Key('admin_institution_approve_7')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_ok')));
      await tester.pumpAndSettle();

      expect(server.requests.any((r) => r.method == 'POST' && r.url.path.endsWith('/admin/institutions/7/approve')), isTrue);
      expect(find.text('تم قبول المؤسسة.'), findsOneWidget);
    });

    testWidgets('rejecting sends the written reason', (tester) async {
      final server = _FakeServer({
        'GET /admin/institutions': (_) => {'data': [_institution()]},
        'POST /admin/institutions/7/reject': (_) => {'message': 'تم رفض الملف وإشعار المؤسسة.'},
      });
      await tester.pumpWidget(_wrap(AdminInstitutionsPanel(api: server.api())));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('admin_institution_reject_7')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('reason_field')), 'الصورة غير واضحة');
      await tester.tap(find.byKey(const Key('reason_confirm')));
      await tester.pumpAndSettle();

      final post = server.requests.singleWhere((r) => r.method == 'POST');
      expect(jsonDecode(post.body), {'reason': 'الصورة غير واضحة'});
    });
  });

  group('teacher institutions', () {
    testWidgets('teacher accepts an invitation', (tester) async {
      var status = 'invited';
      Map<String, dynamic> membership() => {
            'id': 11,
            'role': 'teacher',
            'status': status,
            'active_cohorts': 0,
            'institution': {'id': 7, 'name': 'مدرسة النجاح', 'type_label': 'مدرسة لغات', 'track': 'languages'},
          };
      final server = _FakeServer({
        'GET /teacher/institutions': (_) => {'data': [membership()]},
        'POST /teacher/institutions/11/accept': (_) {
          status = 'active';
          return {'data': [membership()]};
        },
      });
      await tester.pumpWidget(MaterialApp(home: TeacherInstitutionsScreen(api: server.api())));
      await tester.pumpAndSettle();

      expect(find.text('دعوة جديدة'), findsOneWidget);
      await tester.tap(find.byKey(const Key('membership_accept_11')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('membership_leave_11')), findsOneWidget);
    });
  });

  test('institution role is read from the API', () {
    expect(UserRole.fromString('institution'), UserRole.institution);
  });
}
