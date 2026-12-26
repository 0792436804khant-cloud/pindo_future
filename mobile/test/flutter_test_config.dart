import 'dart:async';

import 'package:pindo_future_mobile/features/monetization/domain/entities/payment_account.dart';
import 'package:pindo_future_mobile/features/monetization/services/payment_account_service.dart';

/// Runs before every test file: the payment sheet has no server to ask for the platform account.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  PaymentAccountService.fake = () async => const PaymentAccount(
        rip: '00799999004147536876',
        formattedRip: '007 99999 0041475368 76',
        ccpNumber: '0041475368',
        ccpKey: '76',
        holderName: 'Pindo Future',
      );
  await testMain();
}
