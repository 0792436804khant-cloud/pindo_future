import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/errors/exceptions.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_subscriptions_tab.dart';
import 'package:pindo_future_mobile/features/support/data/support_api.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_screens.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_widgets.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';

SupportConversation _case({bool open = true, List<SupportMessage> messages = const [], int days = 0, double? refund}) => SupportConversation(
      type: 'cases',
      id: 5,
      title: 'رُفض وصلي بالخطأ',
      isOpen: open,
      statusLabel: open ? 'قيد المراجعة' : 'قُبلت الشكوى',
      orderNumber: 'ORD-9',
      canWithdraw: open,
      messages: messages,
      addedDays: days,
      refundAmount: refund,
    );

class _FakeSupport extends SupportApi {
  _FakeSupport() : super(tokenProvider: () async => 't');

  final calls = <String>[];
  Object? error;
  SupportConversation current = _case(messages: const [SupportMessage(id: 1, fromStaff: false, body: 'أرسلت المبلغ كاملاً')]);

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (error != null) throw error!;
    return value;
  }

  @override
  Future<List<SupportConversation>> list() => _answer('list', [current]);
  @override
  Future<SupportConversation> show(String type, int id) => _answer('show $type $id', current);
  @override
  Future<SupportConversation> ask(String category, String message, {PickedPicture? picture}) => _answer('ask $category $message', current);
  @override
  Future<SupportConversation> complain(int orderId, String reason, String message, {PickedPicture? picture}) =>
      _answer('complain $orderId $reason $message', current);
  @override
  Future<SupportConversation> reply(String type, int id, String message, {PickedPicture? picture}) => _answer(
      'reply $type $id $message', _case(messages: [...current.messages, SupportMessage(id: 2, fromStaff: false, body: message)]));
  @override
  Future<SupportConversation> withdraw(int id) => _answer('withdraw $id', _case(open: false));
  @override
  Future<String> report({required String reason, String details = '', int? cohortChatMessageId, int? reportedUserId}) =>
      _answer('report $reason $cohortChatMessageId $details', 'وصلنا بلاغك.');
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _order(Map<String, dynamic> extra) => {
      'id': 9,
      'order_number': 'ORD-9',
      'amount': 2500,
      'status': 'failed',
      'package_type': 'full_bundle',
      'course': {'title': 'الفوج الرابع'},
      ...extra,
    };

void main() {
  late _FakeSupport api;
  setUp(() => api = _FakeSupport());

  Future<void> pumpPayments(WidgetTester tester, Map<String, dynamic> order) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StudentSubscriptionsTab(
          dashboardData: StudentDashboardData.fallback('تلميذ', 's@example.com'),
          onOpenCohortsExplorer: () {},
          loadOrders: () async => [_order(order)],
          supportApi: api,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a refused receipt can be complained about, then followed', (tester) async {
    await pumpPayments(tester, {
      'rejection_reason': 'الصورة غير واضحة',
      'complaint_reasons': [
        {'key': 'rejected_wrongly', 'label': 'رُفض وصلي بالخطأ'},
        {'key': 'refund', 'label': 'أريد استرجاع المال'},
      ],
    });
    expect(find.text('سبب الرفض: الصورة غير واضحة'), findsOneWidget);
    await _tap(tester, 'payment_problem_9');

    await _tap(tester, 'support_send');
    expect(find.text('اختر السبب أولاً.'), findsOneWidget);
    await _tap(tester, 'support_reason_rejected_wrongly');
    await tester.enterText(find.byKey(const Key('support_message')), 'أرسلت المبلغ كاملاً');

    // A refusal stays on the form with the words that were written
    api.error = const ServerException(message: 'لديك شكوى مفتوحة عن هذا الوصل.', statusCode: 422);
    await _tap(tester, 'support_send');
    expect(find.text('لديك شكوى مفتوحة عن هذا الوصل.'), findsOneWidget);
    expect(find.text('أرسلت المبلغ كاملاً'), findsOneWidget);

    api.error = null;
    await _tap(tester, 'support_send');
    expect(api.calls.last, 'complain 9 rejected_wrongly أرسلت المبلغ كاملاً');
    expect(find.byType(SupportConversationScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an open complaint replaces the button, and lost time and refunds are told', (tester) async {
    await pumpPayments(tester, {
      'case': {'type': 'cases', 'id': 5, 'is_open': true, 'status_label': 'الإدارة تنتظر ردك'},
      'complaint_reasons': <dynamic>[],
      'credited_days': 3,
      'refunded_amount': 500,
    });
    expect(find.byKey(const Key('payment_problem_9')), findsNothing);
    expect(find.text('شكواك: الإدارة تنتظر ردك'), findsOneWidget);
    expect(find.textContaining('أُضيف 3 يوم'), findsOneWidget);
    expect(find.text('أُرجع إليك 500 دج.'), findsOneWidget);
  });

  testWidgets('a late review is admitted; a paid order without reasons shows no button', (tester) async {
    await pumpPayments(tester, {'status': 'pending', 'review_due_at': '2020-01-01T00:00:00Z'});
    expect(find.textContaining('تأخرنا في مراجعة وصلك'), findsOneWidget);
    expect(find.text('لدي مشكلة'), findsNothing);
  });

  testWidgets('writing to the administration, answering and closing', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SupportInboxScreen(reasons: teacherSupportReasons, api: api)));
    await tester.pumpAndSettle();
    await _tap(tester, 'support_new');
    await _tap(tester, 'support_reason_payout');
    await tester.enterText(find.byKey(const Key('support_message')), 'متى يصل المال؟');
    await _tap(tester, 'support_send');
    expect(api.calls, contains('ask payout متى يصل المال؟'));

    await tester.enterText(find.byKey(const Key('support_reply')), 'هذا رقم حسابي');
    await _tap(tester, 'support_reply_send');
    expect(api.calls.last, 'reply cases 5 هذا رقم حسابي');
    expect(find.text('هذا رقم حسابي'), findsOneWidget);

    await _tap(tester, 'support_withdraw');
    await tester.tap(find.text('نعم، حُلّت المشكلة'));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'withdraw 5');
    expect(find.byKey(const Key('support_reply')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the outcome says what was added and given back', (tester) async {
    api.current = _case(open: false, days: 4, refund: 2500);
    await tester.pumpWidget(MaterialApp(home: SupportConversationScreen(type: 'cases', id: 5, api: api)));
    await tester.pumpAndSettle();
    expect(find.textContaining('4 يوم'), findsOneWidget);
    expect(find.textContaining('2500 دج'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a report is confirmed only when the server has it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showReportSheet(context, api: api, cohortChatMessageId: 7, about: 'سمير: كلام سيئ'),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('سمير: كلام سيئ'), findsOneWidget);
    await _tap(tester, 'support_reason_harassment');
    api.error = const NetworkException(message: 'x');
    await _tap(tester, 'support_send');
    expect(find.textContaining('لا يوجد اتصال'), findsOneWidget);
    expect(find.text('وصلنا بلاغك.'), findsNothing);
    api.error = null;
    await _tap(tester, 'support_send');
    expect(api.calls.last, 'report harassment 7 ');
    expect(find.text('وصلنا بلاغك.'), findsOneWidget);
  });

  test('held and refunded money is not shown as confirmed', () {
    TeacherTransactionItem tx(num amount, String status) => TeacherTransactionItem.fromJson({'id': 1, 'amount': amount, 'status': status});
    expect(tx(2125, 'held').statusLabel, 'معلّق بسبب شكوى');
    expect(tx(-2125, 'available').signedAmount, '-2125 دج');
    expect(tx(-2125, 'available').statusLabel, 'أُرجع إلى التلميذ');
    expect(tx(2125, 'available').signedAmount, '+2125 دج');
    expect(TeacherStats.fromJson(const {'held_earnings': 300}).heldEarnings, 300);
  });
}
