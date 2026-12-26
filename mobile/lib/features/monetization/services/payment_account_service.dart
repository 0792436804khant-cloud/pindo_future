import 'package:flutter/foundation.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/monetization/domain/entities/payment_account.dart';

/// Asks the server for the account to pay into, each time the payment sheet opens.
class PaymentAccountService {
  PaymentAccountService._();

  @visibleForTesting
  static Future<PaymentAccount> Function()? fake;

  static Future<PaymentAccount> load({String? token}) async {
    if (fake != null) return fake!();
    final response = await ApiClient().get(
      '/student/payment-account',
      token: (token != null && token.isNotEmpty) ? token : await AuthLocalDataSourceImpl().getToken(),
    );
    return PaymentAccount.fromJson((response as Map<String, dynamic>)['data'] as Map<String, dynamic>);
  }
}
