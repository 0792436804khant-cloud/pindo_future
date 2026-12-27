import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/cohorts/data/free_cohort_api.dart';
import 'package:pindo_future_mobile/features/cohorts/domain/entities/cohort_offers.dart';
import 'package:pindo_future_mobile/features/cohorts/domain/entities/free_cohort.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/cohort_offers_editor.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/free/free_join_sheet.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/free/free_review_box.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/free/join_requests_sheet.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/free/my_join_requests_card.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/modals/subscription_package_modal.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';

/// A small server: remembers what was sent and answers from [answers] ("GET /path" → body).
class _Server {
  final Map<String, Object?> answers;
  final List<(String, Map<String, dynamic>)> calls = [];
  _Server(this.answers);

  late final http.Client client = MockClient((r) async {
    final path = r.url.path.replaceFirst(RegExp('^.*/api/v1'), '') + (r.url.hasQuery ? '?${r.url.query}' : '');
    final key = '${r.method} $path';
    calls.add((key, r.body.isEmpty ? {} : jsonDecode(r.body) as Map<String, dynamic>));
    final answer = answers[key];
    if (answer is int) return _json({'status': 'error', 'message': 'الفوج ممتلئ حالياً'}, answer);
    return _json(answer ?? {'status': 'success', 'message': 'تم'}, 200);
  });

  static http.Response _json(Object body, int status) => http.Response.bytes(utf8.encode(jsonEncode(body)), status,
      headers: {'content-type': 'application/json; charset=utf-8'});

  late final FreeCohortApi api =
      FreeCohortApi(apiClient: ApiClient(client: client), tokenProvider: () async => 'token');

  List<String> get sent => [for (final c in calls) if (!c.$1.startsWith('GET')) c.$1];
  Map<String, dynamic> bodyOf(String key) => calls.lastWhere((c) => c.$1 == key).$2;
}

Map<String, dynamic> _request(int id, String name, {int places = 5}) => {
      'id': id,
      'cohort_id': 7,
      'cohort_name': 'فوج مجاني',
      'free_places': places,
      'package_type': 'full_bundle',
      'message': 'أدرس في ثانوية ابن باديس',
      'requested_at': '2026-12-27T10:00:00Z',
      'student': {
        'id': 90 + id, 'name': name, 'student_id': 'STU-$id', 'wilaya': 25, 'academic_level': '3AS',
        'stream': 'علوم تجريبية', 'registered_at': '2026-11-02',
      },
    };

Future<void> _pump(WidgetTester tester, Widget Function(BuildContext) button) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: SingleChildScrollView(child: Builder(builder: button))),
    ),
  ));
}

Widget _open(void Function(BuildContext) open) =>
    Builder(builder: (context) => TextButton(onPressed: () => open(context), child: const Text('open')));

void main() {
  void openJoin(BuildContext context, _Server s, {List<String> packages = const ['full_bundle']}) => FreeJoinSheet.show(
      context, api: s.api, cohortId: 7, cohortName: 'فوج مجاني', ownerName: 'أ. سمير', packages: packages);

  testWidgets('the student asks with a message and never sees a payment', (tester) async {
    final server = _Server({'GET /student/join-requests': {'data': []}});
    await _pump(tester, (_) => _open((c) => openJoin(c, server)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('لا يُطلب منك أي دفع'), findsOneWidget);
    expect(find.textContaining('دج'), findsNothing);
    await tester.enterText(find.byKey(const Key('free_join_message')), 'أنا في السنة الثالثة');
    await tester.tap(find.byKey(const Key('free_join_send')));
    await tester.pumpAndSettle();

    expect(server.bodyOf('POST /student/cohorts/7/join'),
        {'package_type': 'full_bundle', 'by_request': true, 'message': 'أنا في السنة الثالثة'});
    expect(find.byKey(const Key('free_join_send')), findsNothing, reason: 'the sheet closes');
    expect(find.textContaining('أُرسل طلبك'), findsOneWidget);
  });

  testWidgets('a waiting request can be withdrawn, a refused one shows why', (tester) async {
    final waiting = _Server({
      'GET /student/join-requests': {'data': [{'cohort_id': 7, 'cohort_name': 'فوج', 'status': 'pending'}]},
    });
    await _pump(tester, (_) => _open((c) => openJoin(c, waiting)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('free_join_send')), findsNothing);
    await tester.tap(find.byKey(const Key('free_join_withdraw')));
    await tester.pumpAndSettle();
    expect(waiting.sent, ['DELETE /student/cohorts/7/join-request']);

    final refused = _Server({
      'GET /student/join-requests': {
        'data': [{'cohort_id': 7, 'cohort_name': 'فوج', 'status': 'rejected', 'reason': 'الفوج للسنة الثانية'}],
      },
      'POST /student/cohorts/7/join': 422,
    });
    await _pump(tester, (_) => _open((c) => openJoin(c, refused)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('الفوج للسنة الثانية'), findsOneWidget);
    await tester.tap(find.byKey(const Key('free_join_send')));
    await tester.pumpAndSettle();
    expect(find.text('الفوج ممتلئ حالياً'), findsOneWidget, reason: "the server's words, in the sheet");
  });

  testWidgets('a free choice among paid ones goes to the request, not to the payment', (tester) async {
    await _pump(
        tester,
        (_) => _open((c) => SubscriptionPackageModal.show(c,
            cohortId: 7,
            cohortName: 'فوج',
            teacherName: 'أ. سمير',
            subject: 'رياضيات',
            studentToken: 'token',
            currentPackageType: CohortOffers.libraryOnly,
            offers: const CohortOffers(live: 2500, library: 0, bundle: 2600))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('طلب الدخول المجاني'), findsOneWidget);
    await tester.ensureVisible(find.text('طلب الدخول المجاني'));
    await tester.tap(find.text('طلب الدخول المجاني'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('free_join_send')), findsOneWidget);
    expect(find.textContaining('وصل'), findsNothing);
  });

  testWidgets('the owner reads who asks, accepts one and refuses the other with a reason', (tester) async {
    final server = _Server({
      'GET /cohort-join-requests?cohort_id=7': {'data': [_request(1, 'أمين'), _request(2, 'سارة')]},
    });
    bool? changed;
    await _pump(tester,
        (_) => _open((c) async => changed = await JoinRequestsSheet.show(c, api: server.api, cohortId: 7)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('أمين'), findsOneWidget);
    expect(find.textContaining('قسنطينة'), findsWidgets);
    expect(find.textContaining('STU-1'), findsOneWidget);
    expect(find.textContaining('ثانوية ابن باديس'), findsWidgets);

    server.answers['GET /cohort-join-requests?cohort_id=7'] = {'data': [_request(2, 'سارة')]};
    await tester.tap(find.byKey(const Key('join_request_accept_1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('join_request_1')), findsNothing);

    server.answers['GET /cohort-join-requests?cohort_id=7'] = {'data': []};
    await tester.tap(find.byKey(const Key('join_request_reject_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('free_dialog_text')), 'المستوى مختلف');
    await tester.tap(find.byKey(const Key('free_dialog_ok')));
    await tester.pumpAndSettle();
    expect(server.sent, ['POST /cohort-join-requests/1/accept', 'POST /cohort-join-requests/2/reject']);
    expect(server.bodyOf('POST /cohort-join-requests/2/reject'), {'reason': 'المستوى مختلف'});
    expect(find.textContaining('لا طلبات تنتظر'), findsOneWidget);

    await tester.tap(find.byTooltip('إغلاق'));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
  });

  testWidgets('a full cohort cannot accept, and a failed answer keeps the request', (tester) async {
    final server = _Server({
      'GET /cohort-join-requests': {'data': [_request(1, 'أمين', places: 0), _request(2, 'سارة')]},
      'POST /cohort-join-requests/2/accept': 422,
    });
    await _pump(tester, (_) => _open((c) => JoinRequestsSheet.show(c, api: server.api)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('join_request_accept_1'))).onPressed, isNull);
    await tester.ensureVisible(find.byKey(const Key('join_request_accept_2')));
    await tester.tap(find.byKey(const Key('join_request_accept_2')));
    await tester.pumpAndSettle();
    expect(find.text('الفوج ممتلئ حالياً'), findsOneWidget);
    expect(find.byKey(const Key('join_request_2')), findsOneWidget);
  });

  testWidgets('the owner sees each answer of the administration and can reply', (tester) async {
    Future<_Server> show(Map<String, dynamic>? review, {int waiting = 0, bool canAgree = true}) async {
      final server = _Server({});
      await _pump(
          tester,
          (_) => FreeReviewBox(
              key: UniqueKey(), cohortId: 7, api: server.api, waitingRequests: waiting, canAgree: canAgree,
              review: FreeReview.fromJson(review)));
      return server;
    }

    await show(null);
    expect(find.byKey(const Key('free_review_7')), findsNothing, reason: 'nothing on a paid cohort');

    var server = await show({'status': 'pending', 'label': 'ينتظر موافقة الإدارة'});
    await tester.tap(find.byKey(const Key('free_note_7')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('free_dialog_text')), 'للأيتام');
    await tester.tap(find.byKey(const Key('free_dialog_ok')));
    await tester.pumpAndSettle();
    expect(server.bodyOf('POST /cohorts/7/free-review'), {'note': 'للأيتام'});

    server = await show({'status': 'terms', 'label': 'شروط', 'conditions': 'أقصى عدد للتلاميذ: 40'});
    expect(find.textContaining('أقصى عدد للتلاميذ: 40'), findsOneWidget);
    await tester.tap(find.byKey(const Key('free_accept_terms_7')));
    await tester.pumpAndSettle();
    expect(server.sent, ['POST /cohorts/7/free-review/accept-terms']);

    await show({'status': 'terms', 'label': 'شروط', 'conditions': 'حصة أسبوعياً'}, canAgree: false);
    expect(find.byKey(const Key('free_accept_terms_7')), findsNothing, reason: "the institution's prices");

    await show({'status': 'rejected', 'label': 'مرفوض', 'review_note': 'الاسم غير واضح'});
    expect(find.text('الاسم غير واضح'), findsOneWidget);
    expect(find.byKey(const Key('free_ask_again_7')), findsOneWidget);

    await show({'status': 'approved', 'label': 'مفتوح'}, waiting: 3);
    expect(find.text('طلبات الدخول (3)'), findsOneWidget);
  });

  testWidgets('«حصصي» shows what waits and stays silent otherwise', (tester) async {
    final server = _Server({
      'GET /student/join-requests': {
        'data': [
          {'cohort_id': 7, 'cohort_name': 'فوج الرياضيات', 'teacher_name': 'سمير', 'status': 'pending'},
          {'cohort_id': 8, 'cohort_name': 'فوج قديم', 'status': 'accepted'},
          {'cohort_id': 9, 'cohort_name': 'مرفوض قديم', 'status': 'rejected', 'decided_at': '2020-01-01T00:00:00Z'},
        ],
      },
    });
    await _pump(tester, (_) => MyJoinRequestsCard(api: server.api));
    await tester.pumpAndSettle();
    expect(find.text('فوج الرياضيات'), findsOneWidget);
    expect(find.text('فوج قديم'), findsNothing);
    expect(find.text('مرفوض قديم'), findsNothing);

    await _pump(tester, (_) => MyJoinRequestsCard(key: UniqueKey(), api: _Server({'GET /student/join-requests': 500}).api));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.hourglass_top_rounded), findsNothing);
  });

  testWidgets('price 0 explains the agreement and leaves no paid extra class', (tester) async {
    final offers = CohortOffersController(offers: const CohortOffers(live: 2500, library: 1000), extraIsPaid: true, extraPriceDzd: 400);
    addTearDown(offers.dispose);
    await _pump(tester, (_) => CohortOffersEditor(controller: offers, withExtraSessions: true));
    expect(find.byKey(const Key('offers_free_note')), findsNothing);
    expect(offers.extraPayload()['extra_sessions_is_paid'], true);

    await tester.enterText(find.byKey(const Key('offer_price_library_only')), '0');
    await tester.pump();
    expect(find.byKey(const Key('offers_free_note')), findsOneWidget, reason: 'one free offer is enough');
    expect(find.byKey(const Key('offer_switch_extra')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('offer_price_live_only')), '0');
    await tester.pump();
    expect(find.byKey(const Key('offer_switch_extra')), findsNothing);
    expect(offers.extraPayload(), {'extra_sessions_is_paid': false, 'extra_session_price_dzd': 0.0});
  });

  test('what the servers send is read, and older answers stay fine', () {
    final teacher = TeacherCohortItem.fromJson(const {
      'id': 1, 'name': 'x', 'free_review': {'status': 'approved', 'label': 'مفتوح'}, 'waiting_requests': 2,
    });
    expect((teacher.freeReview?.status, teacher.waitingRequests), ('approved', 2));
    final old = TeacherCohortItem.fromJson(const {'id': 1, 'name': 'x'});
    expect((old.freeReview, old.waitingRequests), (null, 0));

    final free = StudentEnrolledCohortItem.fromJson(const {'cohort_id': 1, 'is_free': true, 'unlimited_sessions': true});
    expect((free.isFree, free.unlimitedSessions, free.renewal), (true, true, null));
    expect(StudentEnrolledCohortItem.fromJson(const {'cohort_id': 1}).isFree, false);

    expect(FreeJoinSheet.packagesOf(const CohortOffers(live: 0, library: 0, bundle: 0)), ['full_bundle']);
    expect(FreeJoinSheet.packagesOf(const CohortOffers(live: 0, library: 0)), ['live_only', 'library_only']);
    expect(FreeJoinSheet.packagesOf(const CohortOffers(live: 2000, library: 0, bundle: 2000)), ['library_only']);
  });
}
