import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pindo_future_mobile/features/monetization/domain/entities/transfer_details.dart';
import 'package:pindo_future_mobile/features/monetization/domain/postal_account.dart';

/// Holds what the student writes about their transfer, and checks it before sending.
class TransferDetailsController extends ChangeNotifier {
  final int priceDzd;

  /// A transfer from an account (BaridiMob) needs its number; cash at the post office has none.
  bool accountRequired;

  TransferDetailsController({required this.priceDzd, this.accountRequired = true}) {
    amount.text = '$priceDzd';
    for (final field in [account, name, amount, transaction]) {
      field.addListener(notifyListeners);
    }
  }

  final account = TextEditingController();
  final name = TextEditingController();
  final amount = TextEditingController();
  final transaction = TextEditingController();
  DateTime? date;

  /// Errors appear after the first attempt to send, not while the student is still writing.
  bool showErrors = false;

  void setDate(DateTime value) {
    date = value;
    notifyListeners();
  }

  void setAccountRequired(bool value) {
    accountRequired = value;
    notifyListeners();
  }

  int get _digits => PostalAccount.digits(account.text).length;

  PostalAccount? get parsedAccount => PostalAccount.parse(account.text);

  /// The key does not fit the number: probably one wrong or swapped digit.
  bool get accountLooksMistyped => parsedAccount?.keyMatches == false;

  int? get paidAmount => int.tryParse(PostalAccount.digits(amount.text.split(RegExp('[.,٫]')).first));

  String? accountError(String? platformCcp) {
    if (account.text.trim().isEmpty) return accountRequired ? 'اكتب رقم الحساب الذي خرج منه المال.' : null;
    final parsed = parsedAccount;
    if (parsed == null) {
      return _digits > 12 && _digits < PostalAccount.ripLength
          ? 'الرقم ناقص: كتبت $_digits رقماً، و RIP فيه 20 رقماً.'
          : 'رقم غير كامل. اكتب RIP (20 رقماً) أو رقم CCP.';
    }
    if (platformCcp != null && parsed.ccp == platformCcp) return 'هذا حساب المنصة. اكتب رقم الحساب الذي دفعت منه.';
    return null;
  }

  String? get nameError => name.text.trim().length < 3 ? 'اكتب الاسم كما هو على الوصل.' : null;

  String? get amountError => (paidAmount ?? 0) <= 0 ? 'اكتب المبلغ المدفوع بالأرقام.' : null;

  String? get dateError => date == null ? 'اختر يوم التحويل.' : null;

  /// Null while something is missing or wrong; the form then shows where.
  TransferDetails? read({String? platformCcp, String? platformRip}) {
    showErrors = true;
    notifyListeners();
    if ([accountError(platformCcp), nameError, amountError, dateError].any((e) => e != null)) return null;
    final reference = transaction.text.trim();
    return TransferDetails(
      senderAccount: parsedAccount?.number,
      senderName: name.text.trim(),
      paidAmountDzd: paidAmount!,
      date: date!,
      transactionNumber: reference.isEmpty ? null : reference,
      destinationAccount: platformRip,
    );
  }

  @override
  void dispose() {
    for (final field in [account, name, amount, transaction]) {
      field.dispose();
    }
    super.dispose();
  }
}

/// «معلومات التحويل»: copied by the student from the receipt, so the reviewer finds the payment at once.
class TransferDetailsForm extends StatelessWidget {
  final TransferDetailsController controller;
  final String? platformCcp;

  const TransferDetailsForm({super.key, required this.controller, this.platformCcp});

  static const _cyan = Color(0xFF00E5FF);
  static const _green = Color(0xFF34D399);
  static const _amber = Color(0xFFFBBF24);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final c = controller;
          final errors = c.showErrors;
          final missing = c.priceDzd - (c.paidAmount ?? c.priceDzd);
          final (accountHint, accountColor) = _accountHint();
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'معلومات التحويل',
                  style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  'انقلها من الوصل كما هي. بها نجد دفعتك بسرعة ونقبلها.',
                  style: TextStyle(color: Colors.white60, fontSize: 11.5, height: 1.4),
                ),
                const SizedBox(height: 14),
                _field(
                  key: const Key('transfer_account'),
                  controller: c.account,
                  label: c.accountRequired ? 'رقم الحساب الذي دفعت منه (RIP أو CCP)' : 'رقم حسابك (إن دفعت من حساب)',
                  icon: Icons.account_balance_wallet_outlined,
                  number: true,
                  allowed: RegExp(r'[0-9٠-٩۰-۹ \-/]'),
                  maxLength: 30,
                  error: errors ? c.accountError(platformCcp) : null,
                  hint: accountHint,
                  hintColor: accountColor,
                ),
                _field(
                  key: const Key('transfer_name'),
                  controller: c.name,
                  label: c.accountRequired ? 'اسم صاحب هذا الحساب' : 'اسم من دفع',
                  icon: Icons.person_outline,
                  maxLength: 120,
                  error: errors ? c.nameError : null,
                  hint: 'قد يكون اسم الأب أو الأم، لا مشكلة.',
                ),
                _field(
                  key: const Key('transfer_amount'),
                  controller: c.amount,
                  label: 'المبلغ المدفوع (دج)',
                  icon: Icons.payments_outlined,
                  number: true,
                  allowed: RegExp(r'[0-9٠-٩۰-۹.,٫ ]'),
                  maxLength: 12,
                  error: errors ? c.amountError : null,
                  hint: missing > 0 && c.paidAmount != null
                      ? 'أقل من السعر بـ $missing دج. قد يُرفض الوصل إن لم يكن المبلغ كاملاً.'
                      : null,
                  hintColor: _amber,
                ),
                _field(
                  key: const Key('transfer_reference'),
                  controller: c.transaction,
                  label: 'رقم العملية على الوصل (إن وُجد)',
                  icon: Icons.tag,
                  number: true,
                  keyboard: TextInputType.text,
                  maxLength: 60,
                ),
                const Text('يوم التحويل', style: TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 8),
                _dateChoices(context),
                if (errors && c.dateError != null) ...[
                  const SizedBox(height: 6),
                  Text(c.dateError!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 11.5)),
                ],
              ],
            ),
          );
        },
      );

  (String?, Color) _accountHint() {
    final parsed = controller.parsedAccount;
    final typed = PostalAccount.digits(controller.account.text).length;
    if (parsed == null) {
      return typed > 12 ? ('كتبت $typed رقماً من 20', Colors.white60) : (null, Colors.white60);
    }
    if (parsed.keyMatches == false) return ('راجع الرقم: يبدو أن فيه رقماً خاطئاً.', _amber);
    if (parsed.keyMatches == true) return ('الرقم صحيح ✓', _green);
    return (null, Colors.white60);
  }

  Widget _dateChoices(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final date = controller.date;
    final other = date != null && date != today && date != yesterday;

    Widget chip(Key key, String label, bool selected, VoidCallback onTap) => ChoiceChip(
          key: key,
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          showCheckmark: false,
          backgroundColor: const Color(0xFF1E293B),
          selectedColor: _cyan,
          side: BorderSide(color: selected ? _cyan : Colors.white24),
          labelStyle: TextStyle(color: selected ? const Color(0xFF070B14) : Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
        );

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        chip(const Key('transfer_today'), 'اليوم', date == today, () => controller.setDate(today)),
        chip(const Key('transfer_yesterday'), 'أمس', date == yesterday, () => controller.setDate(yesterday)),
        chip(const Key('transfer_other_day'), other ? TransferDetails.formatDate(date) : 'يوم آخر', other, () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: date ?? today,
            firstDate: today.subtract(const Duration(days: 180)),
            lastDate: today,
            initialEntryMode: DatePickerEntryMode.calendarOnly,
            helpText: 'يوم التحويل كما هو على الوصل',
            cancelText: 'إلغاء',
            confirmText: 'تأكيد',
          );
          if (picked != null) controller.setDate(picked);
        }),
      ],
    );
  }

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool number = false,
    TextInputType? keyboard,
    RegExp? allowed,
    required int maxLength,
    String? error,
    String? hint,
    Color hintColor = Colors.white60,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: key,
          controller: controller,
          keyboardType: keyboard ?? (number ? TextInputType.number : TextInputType.name),
          textDirection: number ? TextDirection.ltr : null,
          textAlign: number ? TextAlign.right : TextAlign.start,
          inputFormatters: [
            if (allowed != null) FilteringTextInputFormatter.allow(allowed),
            LengthLimitingTextInputFormatter(maxLength),
          ],
          style: const TextStyle(color: Colors.white, fontSize: 14),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: const TextStyle(color: Colors.white70, fontSize: 12.5),
            helperText: hint,
            helperMaxLines: 2,
            helperStyle: TextStyle(color: hintColor, fontSize: 11.5),
            errorText: error,
            errorMaxLines: 2,
            prefixIcon: Icon(icon, color: _cyan, size: 18),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.05),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
            ),
          ),
        ),
      );
}
