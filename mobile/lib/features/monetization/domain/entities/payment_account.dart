/// The platform account students pay into. It comes from the server each time, because the owner
/// can change it: a number kept inside the app could send money to an old account.
class PaymentAccount {
  final String rip;
  final String formattedRip;
  final String ccpNumber;
  final String ccpKey;
  final String holderName;

  const PaymentAccount({
    required this.rip,
    required this.formattedRip,
    required this.ccpNumber,
    required this.ccpKey,
    required this.holderName,
  });

  factory PaymentAccount.fromJson(Map<String, dynamic> json) => PaymentAccount(
        rip: json['rip'] as String,
        formattedRip: json['rip_formatted'] as String,
        ccpNumber: json['ccp_number'] as String,
        ccpKey: json['ccp_key'] as String,
        holderName: json['holder_name'] as String,
      );
}
