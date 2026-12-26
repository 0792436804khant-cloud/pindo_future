/// What the student reads on their receipt, checked by the reviewer against the picture.
class TransferDetails {
  final String? senderAccount;
  final String senderName;
  final int paidAmountDzd;
  final DateTime date;
  final String? transactionNumber;

  /// The platform account shown on the screen when they paid.
  final String? destinationAccount;

  const TransferDetails({
    this.senderAccount,
    required this.senderName,
    required this.paidAmountDzd,
    required this.date,
    this.transactionNumber,
    this.destinationAccount,
  });

  Map<String, String> toFields() => {
        if (senderAccount != null) 'sender_account': senderAccount!,
        'sender_name': senderName,
        'paid_amount': '$paidAmountDzd',
        'transfer_date': formatDate(date),
        if (transactionNumber != null) 'tx_reference': transactionNumber!,
        if (destinationAccount != null) 'destination_account': destinationAccount!,
      };

  static String formatDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
