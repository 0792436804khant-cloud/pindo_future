import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/teachers/data/teacher_verification_api.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/controllers/teacher_verification_controller.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/verification/teacher_verification_card.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/verification/verification_task_sheet.dart';

/// The server's side of the tasks, with the same rule: phone and identity card make the file complete.
class _Server {
  String status = 'unverified';
  String? reason;
  String? phone;
  String? kind;
  String? idType;
  String? proofType;
  String? refusal;
  final calls = <String>[];

  Map<String, dynamic> _task(String key, String title, bool done, [bool required = false]) =>
      {'key': key, 'title': title, 'hint': 'شرح $title', 'done': done, 'required': required};

  List<Map<String, String>> _options(Map<String, String> m) => [for (final e in m.entries) {'key': e.key, 'label': e.value}];

  http.Response _answer() => http.Response(
      jsonEncode({
        'data': {
          'status': status, 'rejection_reason': reason, 'phone': phone, 'kind': kind,
          'kind_label': kind == null ? null : 'دروس خصوصية', 'id_document_type': idType, 'proof_type': proofType,
          'can_change_id': status != 'verified',
          'tasks': [
            _task('phone', 'رقم هاتفك', phone != null, true),
            _task('id_document', 'صورة بطاقة هويتك', idType != null, true),
            _task('kind', 'عرّفنا بنفسك', kind != null),
            _task('proof', 'شهادة أو وثيقة', proofType != null),
            _task('profile', 'صورتك ونبذة عنك', false),
            _task('cohort', 'أول فوج لك', false),
          ],
          'options': {
            'kinds': _options({'state_teacher': 'أستاذ مرسّم في التعليم العمومي', 'private_tutor': 'دروس خصوصية', 'skills_trainer': 'مدرّب مهارات (برمجة، تصميم، موسيقى...)', 'other': 'شيء آخر'}),
            'id_types': _options({'national_id': 'بطاقة التعريف الوطنية', 'passport': 'جواز السفر'}),
            'proof_types': _options({'diploma': 'شهادة جامعية'}),
          },
        },
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'});

  late final controller = TeacherVerificationController(
    api: TeacherVerificationApi(
      tokenProvider: () async => 't',
      apiClient: ApiClient(client: MockClient((r) async {
        final path = r.url.path.replaceFirst(RegExp('^.*/teacher/verification'), '');
        calls.add('${r.method} $path');
        if (refusal != null && r.method != 'GET') {
          return http.Response(jsonEncode({'message': refusal, 'errors': {'x': [refusal]}}), 422,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (r.method == 'PATCH') {
          final body = jsonDecode(r.body) as Map;
          phone = body['phone']?.toString() ?? phone;
          kind = body['kind']?.toString() ?? kind;
        }
        final sent = utf8.decode(r.bodyBytes, allowMalformed: true);
        if (path == '/documents/id') idType = sent.contains('passport') ? 'passport' : 'national_id';
        if (path == '/documents/proof') proofType = 'diploma';
        if (phone != null && idType != null && status != 'verified') status = 'pending';
        return _answer();
      })),
    ),
  );
}

void main() {
  late _Server server;
  setUp(() => server = _Server());

  Future<void> pump(WidgetTester tester, {VoidCallback? onProfile, VoidCallback? onCohorts, VoidCallback? onReminder}) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [
              TeacherVerificationReminder(controller: server.controller, onOpen: onReminder ?? () {}),
              TeacherVerificationCard(
                controller: server.controller,
                onOpenProfile: onProfile ?? () {},
                onOpenCohorts: onCohorts ?? () {},
                picker: (_) async => PickedDocument(Uint8List.fromList([1, 2, 3]), 'card.jpg'),
              ),
            ]),
          ),
        ),
      ),
    ));
    await server.controller.load();
    await tester.pumpAndSettle();
  }

  Finder task(String key) => find.byKey(Key('verification_task_$key'));
  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('the phone and the identity card complete the file', (tester) async {
    await pump(tester);
    expect(find.text('0 من 6'), findsOneWidget);
    expect(find.textContaining('استعمل التطبيق عادياً الآن'), findsOneWidget);
    expect(find.text('بقي: رقم هاتفك وصورة بطاقة هويتك'), findsOneWidget);

    await tap(tester, 'verification_task_phone');
    await tap(tester, 'verification_send');
    expect(find.text('اكتب رقم هاتفك.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('verification_text')), '0550123456');
    await tap(tester, 'verification_send');
    expect(find.textContaining('0550123456'), findsOneWidget);
    expect(find.text('حُفظ رقمك.'), findsOneWidget);

    await tap(tester, 'verification_task_id_document');
    await tap(tester, 'verification_send');
    expect(find.text('أضف صورة الوثيقة أولاً.'), findsOneWidget);
    await tap(tester, 'verification_choice_passport');
    await tap(tester, 'verification_camera');
    expect(find.byKey(const Key('verification_preview')), findsOneWidget);
    await tap(tester, 'verification_send');

    expect(server.calls.last, 'POST /documents/id');
    expect(find.text('أُرسلت: جواز السفر'), findsOneWidget);
    expect(find.textContaining('استلمنا رقمك وبطاقتك'), findsOneWidget);
    expect(find.byKey(const Key('verification_reminder')), findsNothing);
  });

  testWidgets('every kind of teacher finds a choice, and «other» asks for words', (tester) async {
    await pump(tester);
    await tap(tester, 'verification_task_kind');
    expect(find.textContaining('لا يُشترط أن تكون أستاذاً مرسّماً'), findsOneWidget);
    await tap(tester, 'verification_choice_other');
    await tap(tester, 'verification_send');
    expect(find.text('اكتب لنا من أنت في جملة قصيرة.'), findsOneWidget);
    await tap(tester, 'verification_choice_private_tutor');
    await tap(tester, 'verification_send');
    expect(server.kind, 'private_tutor');
    expect(find.descendant(of: task('kind'), matching: find.text('دروس خصوصية')), findsOneWidget);
    expect(server.status, 'unverified');
  });

  testWidgets('a refusal stays on the sheet with what was written', (tester) async {
    await pump(tester);
    server.refusal = 'اكتب رقم هاتف صحيحاً، مثل 0550123456.';
    await tap(tester, 'verification_task_phone');
    await tester.enterText(find.byKey(const Key('verification_text')), '12');
    await tap(tester, 'verification_send');
    expect(find.text(server.refusal!), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('a correction asked by the administration is shown; a verified card is not replaced', (tester) async {
    server
      ..status = 'rejected'
      ..reason = 'صورة البطاقة غير واضحة.'
      ..idType = 'national_id';
    var opened = 0;
    await pump(tester, onReminder: () => opened++);
    expect(find.textContaining('صورة البطاقة غير واضحة.'), findsOneWidget);
    await tap(tester, 'verification_reminder');
    expect(opened, 1);

    server.status = 'verified';
    await server.controller.load();
    await tester.pumpAndSettle();
    expect(find.text('حسابك موثّق'), findsOneWidget);
    expect(tester.widget<InkWell>(task('id_document')).onTap, isNull);
    expect(find.byKey(const Key('verification_reminder')), findsNothing);
  });

  testWidgets('the last steps lead to the profile and to the cohorts', (tester) async {
    final opened = <String>[];
    await pump(tester, onProfile: () => opened.add('profile'), onCohorts: () => opened.add('cohorts'));
    await tap(tester, 'verification_task_profile');
    await tap(tester, 'verification_task_cohort');
    expect(opened, ['profile', 'cohorts']);
  });
}
