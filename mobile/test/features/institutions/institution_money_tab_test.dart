import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/institutions/data/institution_remote_datasource.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/widgets/institution_money_tab.dart';

void main() {
  testWidgets('the school withdraws to its bank account, prefilled from the saved details', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Map<String, dynamic>? sent;
    final api = InstitutionRemoteDataSource(
      apiClient: ApiClient(
        baseUrl: 'http://test/api/v1',
        client: MockClient((req) async {
          if (req.method == 'POST') sent = jsonDecode(req.body) as Map<String, dynamic>;
          final body = req.method == 'POST'
              ? {'status': 'success', 'message': 'أُرسل طلب السحب.'}
              : {
                  'summary': {'available_balance': 5000},
                  'payout_accounts': {
                    'account_holder_name': 'Lingua',
                    'bank_name': 'البنك الوطني الجزائري (BNA)',
                    'bank_account_rib': '00100123456789012345',
                    'preferred_method': 'bank_transfer',
                  },
                };
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      ),
      tokenProvider: () async => 't',
    );

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: InstitutionMoneyTab(api: api))));
    await tester.pump(const Duration(milliseconds: 300));

    // The bank was used last time: its fields show, filled in.
    expect(find.byKey(const Key('payout_rib')), findsOneWidget);
    expect(find.text('00100123456789012345'), findsOneWidget);
    expect(find.byKey(const Key('payout_ccp')), findsNothing);
    expect(find.text('البنك الوطني الجزائري (BNA)'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('payout_amount')), '2000');
    await tester.tap(find.byKey(const Key('payout_request')));
    await tester.pump(const Duration(milliseconds: 300));

    expect(sent?['payout_method'], 'bank_transfer');
    expect(sent?['bank_name'], 'البنك الوطني الجزائري (BNA)');
    expect(sent?['bank_account_rib'], '00100123456789012345');
    expect(sent?.containsKey('ccp_account'), isFalse);

    // Switching back to CCP shows the CCP field instead.
    await tester.tap(find.text('حساب CCP'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('payout_ccp')), findsOneWidget);
    expect(find.byKey(const Key('payout_rib')), findsNothing);

    await tester.pump(const Duration(seconds: 5));
  });
}
