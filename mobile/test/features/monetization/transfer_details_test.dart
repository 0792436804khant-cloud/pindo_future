import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/features/monetization/domain/entities/transfer_details.dart';
import 'package:pindo_future_mobile/features/monetization/domain/postal_account.dart';
import 'package:pindo_future_mobile/features/monetization/services/payment_account_service.dart';
import 'package:pindo_future_mobile/features/monetization/services/subscription_payment_service.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/modals/algerian_payment_sheet_modal.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/transfer_details_form.dart';

void main() {
  const ours = '0041475368';
  final father = PostalAccount.ripOf('12345678');

  test('an account number is read however it is typed, and a wrong digit is noticed', () {
    for (final typed in ['00799999004147536876', '007 99999 0041475368 76', '٠٠٧٩٩٩٩٩٠٠٤١٤٧٥٣٦٨٧٦']) {
      final account = PostalAccount.parse(typed)!;
      expect([account.number, account.ccp, account.keyMatches], ['00799999004147536876', ours, true]);
    }
    expect(PostalAccount.parse('00799999004147538676')!.keyMatches, isFalse);
    expect(PostalAccount.parse('41475368 76')!.number, ours);
    expect([PostalAccount.parse(''), PostalAccount.parse('0079999900414'), PostalAccount.parse('123')], [null, null, null]);
  });

  testWidgets('the form says what is missing, then gives the details to send', (tester) async {
    final controller = TransferDetailsController(priceDzd: 2500);
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: TransferDetailsForm(controller: controller, platformCcp: ours))),
    ));
    expect(find.text('اختر يوم التحويل.'), findsNothing);
    expect(controller.read(platformCcp: ours), isNull);
    await tester.pump();
    for (final error in ['اكتب رقم الحساب الذي خرج منه المال.', 'اكتب الاسم كما هو على الوصل.', 'اختر يوم التحويل.']) {
      expect(find.text(error), findsOneWidget);
    }

    final account = find.byKey(const Key('transfer_account'));
    await tester.enterText(account, '007999990012345');
    await tester.pump();
    expect(find.textContaining('الرقم ناقص: كتبت 15'), findsOneWidget);
    await tester.enterText(account, '00799999004147536876');
    await tester.pump();
    expect(find.textContaining('هذا حساب المنصة'), findsOneWidget);
    await tester.enterText(account, '00799999001234567800');
    await tester.pump();
    expect(find.textContaining('راجع الرقم'), findsOneWidget);
    expect(controller.accountLooksMistyped, isTrue);
    await tester.enterText(account, father);
    await tester.pump();
    expect(find.text('الرقم صحيح ✓'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('transfer_name')), 'كمال بن علي');
    await tester.enterText(find.byKey(const Key('transfer_amount')), '٢٠٠٠');
    await tester.enterText(find.byKey(const Key('transfer_reference')), 'TX-9');
    await tester.tap(find.byKey(const Key('transfer_today')));
    await tester.pump();
    expect(find.textContaining('أقل من السعر بـ 500'), findsOneWidget);

    final fields = controller.read(platformCcp: ours, platformRip: '00799999004147536876')!.toFields();
    expect(fields, {
      'sender_account': father,
      'sender_name': 'كمال بن علي',
      'paid_amount': '2000',
      'transfer_date': TransferDetails.formatDate(DateTime.now()),
      'tx_reference': 'TX-9',
      'destination_account': '00799999004147536876',
    });
  });

  test('cash paid at the post office needs no account', () {
    final controller = TransferDetailsController(priceDzd: 2500)..setAccountRequired(false);
    addTearDown(controller.dispose);
    controller.name.text = 'كمال';
    controller.setDate(DateTime(2026, 12, 20));
    expect(controller.read()!.toFields().containsKey('sender_account'), isFalse);
    controller.account.text = '12';
    expect(controller.read(), isNull);
  });

  test('the details travel with the receipt', () async {
    late http.Request sent;
    await SubscriptionPaymentService.instance.uploadCohortReceipt(
      cohortId: 7,
      receiptBytes: Uint8List.fromList([1, 2, 3]),
      receiptFilename: 'r.jpg',
      paymentMethod: 'BaridiMob',
      cohortName: 'فوج',
      teacherName: 'أستاذ',
      subject: 'رياضيات',
      packageName: 'باقة',
      priceDzd: 2500,
      token: 't',
      transfer: TransferDetails(senderAccount: father, senderName: 'Kamel', paidAmountDzd: 2500, date: DateTime(2026, 12, 26)),
      client: MockClient((request) async {
        sent = request;
        return http.Response.bytes(utf8.encode(jsonEncode({'status': 'success', 'data': {'order_number': 'O1'}})), 201);
      }),
    );
    final body = utf8.decode(sent.bodyBytes, allowMalformed: true);
    expect(body, allOf(contains(father), contains('name="transfer_date"'), contains('2026-12-26'), contains('name="shown_price"')));
  });

  testWidgets('without the server no account number is shown, and it can be asked again', (tester) async {
    final working = PaymentAccountService.fake!;
    addTearDown(() => PaymentAccountService.fake = working);
    PaymentAccountService.fake = () async => throw Exception('offline');
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: AlgerianPaymentSheetModal(cohortId: 1, cohortName: 'فوج', teacherName: 'أ', subject: 'ر', packageName: 'باقة', priceDzd: 2500),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining(ours), findsNothing);
    PaymentAccountService.fake = working;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.textContaining(ours), findsOneWidget);
  });
}
