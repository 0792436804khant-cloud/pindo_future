import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/presentation/widgets/forgot_password_sheet.dart';

void main() {
  testWidgets('the student receives a code, corrects a mistake and changes the password', (tester) async {
    final requests = <String, Map<String, dynamic>>{};
    final api = ApiClient(client: MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      requests[request.url.path.split('/').last] = body;
      final wrong = body['code'] == '111111';
      return http.Response.bytes(
        utf8.encode(jsonEncode({'status': wrong ? 'error' : 'success', 'message': wrong ? 'الرمز غير صحيح' : 'وصلك رمز'})),
        wrong ? 422 : 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }));

    String? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              builder: (_) => ForgotPasswordSheet(initialEmail: 'amine@example.test', apiClient: api),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('forgot_code')), findsNothing);

    Future<void> submit() async {
      await tester.tap(find.byKey(const Key('forgot_submit')));
      await tester.pumpAndSettle();
    }

    await submit();
    expect(requests['forgot'], {'email': 'amine@example.test'});
    expect(find.text('وصلك رمز'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('forgot_code')), '111111');
    await tester.enterText(find.byKey(const Key('forgot_password')), 'new-password-1');
    await tester.enterText(find.byKey(const Key('forgot_confirm')), 'other');
    await submit();
    expect(find.text('كلمتا السر غير متطابقتين.'), findsOneWidget);
    expect(requests.containsKey('reset'), isFalse);

    await tester.enterText(find.byKey(const Key('forgot_confirm')), 'new-password-1');
    await submit();
    expect(find.textContaining('الرمز غير صحيح'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('forgot_code')), '123456');
    await submit();
    expect(requests['reset']!['code'], '123456');
    expect(result, 'amine@example.test');
  });
}
