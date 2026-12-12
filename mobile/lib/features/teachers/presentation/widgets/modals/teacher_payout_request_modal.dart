import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';

const List<String> kAlgerianBanks = [
  'البنك الوطني الجزائري (BNA)',
  'القرض الشعبي الجزائري (CPA)',
  'بنك التنمية المحلية (BDL)',
  'بنك الجزائر الخارجي (BEA)',
  'بنك الفلاحة والتنمية الريفية (BADR)',
  'الصندوق الوطني للتوفير والاحتياط (CNEP-Banque)',
  'بنك الخليج الجزائر (AGB)',
  'مصرف السلام الجزائر (Al Salam Bank)',
  'بنك البركة الجزائري (Al Baraka Bank)',
  'سوسيتي جنرال الجزائر (Société Générale)',
  'بي إن بي باريبا الجزائر (BNP Paribas El Djazaïr)',
  'تراست بنك الجزائر (Trust Bank Algeria)',
  'بنك الإسكان للتجارة والتمويل (Housing Bank)',
  'بنك ناتيكسيس الجزائر (Natixis Algérie)',
  'فرنسبنك الجزائر (Fransabank)',
  'بنك المؤسسة العربية المصرفية (ABC Bank)',
  'بنك آخر (إدخال الاسم يدوياً)',
];

class TeacherPayoutRequestModal extends StatefulWidget {
  final double availableBalance;
  final TeacherPayoutAccounts initialAccounts;
  final String defaultHolderName;
  final bool setupAccountsOnly;
  final Future<void> Function(Map<String, dynamic> payload) onSubmit;

  const TeacherPayoutRequestModal({
    super.key,
    required this.availableBalance,
    this.initialAccounts = const TeacherPayoutAccounts(),
    this.defaultHolderName = '',
    this.setupAccountsOnly = false,
    required this.onSubmit,
  });

  static Future<void> show(
    BuildContext context, {
    required double availableBalance,
    TeacherPayoutAccounts initialAccounts = const TeacherPayoutAccounts(),
    String defaultHolderName = '',
    bool setupAccountsOnly = false,
    required Future<void> Function(Map<String, dynamic> payload) onSubmit,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TeacherPayoutRequestModal(
        availableBalance: availableBalance,
        initialAccounts: initialAccounts,
        defaultHolderName: defaultHolderName,
        setupAccountsOnly: setupAccountsOnly,
        onSubmit: onSubmit,
      ),
    );
  }

  @override
  State<TeacherPayoutRequestModal> createState() => _TeacherPayoutRequestModalState();
}

class _TeacherPayoutRequestModalState extends State<TeacherPayoutRequestModal> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl;
  late final TextEditingController _ccpCtrl;
  late final TextEditingController _ribCtrl;
  late final TextEditingController _customBankCtrl;
  late final TextEditingController _holderCtrl;

  late String _selectedMethod; // 'ccp' | 'baridimob' | 'bank_transfer'
  String? _selectedBank;
  bool _isSubmitting = false;

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _neonGreen = Color(0xFF10B981);

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.availableBalance >= 1000 ? widget.availableBalance.toStringAsFixed(0) : '1000',
    );
    _ccpCtrl = TextEditingController(text: widget.initialAccounts.ccpAccount);
    _ribCtrl = TextEditingController(text: widget.initialAccounts.bankAccountRib);
    _holderCtrl = TextEditingController(
      text: widget.initialAccounts.accountHolderName.isNotEmpty
          ? widget.initialAccounts.accountHolderName
          : widget.defaultHolderName,
    );

    final savedBank = widget.initialAccounts.bankName.trim();
    if (savedBank.isNotEmpty && kAlgerianBanks.contains(savedBank)) {
      _selectedBank = savedBank;
      _customBankCtrl = TextEditingController();
    } else if (savedBank.isNotEmpty) {
      _selectedBank = kAlgerianBanks.last;
      _customBankCtrl = TextEditingController(text: savedBank);
    } else {
      _selectedBank = kAlgerianBanks.first;
      _customBankCtrl = TextEditingController();
    }

    final pref = widget.initialAccounts.preferredMethod;
    _selectedMethod = (pref == 'bank_transfer' || pref == 'baridimob' || pref == 'ccp') ? pref : 'ccp';
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _ccpCtrl.dispose();
    _ribCtrl.dispose();
    _customBankCtrl.dispose();
    _holderCtrl.dispose();
    super.dispose();
  }

  String _resolvedBankName() {
    if (_selectedBank == kAlgerianBanks.last) {
      return _customBankCtrl.text.trim();
    }
    return (_selectedBank ?? '').trim();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final ccp = _ccpCtrl.text.trim();
    final rib = _ribCtrl.text.trim();
    final bankName = rib.isNotEmpty || _selectedMethod == 'bank_transfer' ? _resolvedBankName() : '';
    final holder = _holderCtrl.text.trim();

    if (widget.setupAccountsOnly) {
      if (ccp.isEmpty && rib.isEmpty) {
        _showError('يرجى إدخال رقم حساب CCP أو رقم الحساب البنكي (RIB) على الأقل.');
        return;
      }
      if (rib.isNotEmpty && bankName.isEmpty) {
        _showError('يرجى تحديد اسم البنك الذي يعمل معه حسابك البنكي.');
        return;
      }
    } else {
      if (_selectedMethod == 'bank_transfer' && (bankName.isEmpty || rib.isEmpty)) {
        _showError('للسحب البنكي، يرجى اختيار اسم البنك وإدخال رقم الحساب البنكي (RIB).');
        return;
      }
      if (_selectedMethod != 'bank_transfer' && ccp.isEmpty) {
        _showError('يرجى إدخال رقم حساب CCP والمفتاح (أو رقم RIP بريدي موب).');
        return;
      }
    }

    setState(() => _isSubmitting = true);
    try {
      final payload = <String, dynamic>{
        'payout_method': _selectedMethod,
        'ccp_account': ccp,
        'bank_name': bankName,
        'bank_account_rib': rib,
        'account_holder_name': holder,
        'preferred_method': _selectedMethod,
        if (!widget.setupAccountsOnly) ...{
          'amount': double.parse(_amountCtrl.text.trim()),
          'destination_account': _selectedMethod == 'bank_transfer' ? '$bankName • $rib' : ccp,
        },
      };

      await widget.onSubmit(payload);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _showError(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.redAccent),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.90),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(color: _brightCyan.withValues(alpha: 0.35), width: 1.2),
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
                      ),
                      child: const Icon(Icons.account_balance_rounded, color: Colors.amber, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.setupAccountsOnly
                                ? 'حسابات استلام الأرباح (CCP / البنك)'
                                : 'طلب سحب الأرباح لمركز التحكم 💸',
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            widget.setupAccountsOnly
                                ? 'أضف حسابك البريدي CCP وحسابك البنكي واسم البنك لحفظها تلقائياً'
                                : 'يصل الطلب مباشرة للإداريين في مركز التحكم لتحويل المبلغ إليك',
                            style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white54),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (!widget.setupAccountsOnly) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: _neonGreen.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _neonGreen.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('الرصيد المتاح للسحب الآن:', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        Text(
                          '${widget.availableBalance.toStringAsFixed(0)} دج',
                          style: const TextStyle(color: _neonGreen, fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  const Text('اختر قناة التحويل المطلوبة:', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _methodChip('ccp', 'حساب CCP البريدي', Icons.local_post_office_rounded),
                      const SizedBox(width: 8),
                      _methodChip('baridimob', 'بريدي موب (RIP)', Icons.phone_android_rounded),
                      const SizedBox(width: 8),
                      _methodChip('bank_transfer', 'حساب بنكي', Icons.account_balance_rounded),
                    ],
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    controller: _amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                    decoration: _inputDeco(
                      label: 'المبلغ المطلوب سحبه (دج)',
                      hint: 'الحد الأدنى 1000 دج',
                      icon: Icons.payments_outlined,
                    ),
                    validator: (v) {
                      final amt = double.tryParse((v ?? '').trim());
                      if (amt == null || amt < 1000) return 'الحد الأدنى للسحب هو 1000 دج';
                      if (amt > widget.availableBalance) {
                        return 'المبلغ يتجاوز الرصيد المتاح (${widget.availableBalance.toStringAsFixed(0)} دج)';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                ],

                TextFormField(
                  controller: _holderCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: _inputDeco(
                    label: 'الاسم الكامل لصاحب الحساب',
                    hint: 'الاسم واللقب كما يظهران في الصك البريدي أو البنكي',
                    icon: Icons.person_outline_rounded,
                  ),
                ),
                const SizedBox(height: 12),

                // CCP Account Input (Always visible & saveable)
                TextFormField(
                  controller: _ccpCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: _inputDeco(
                    label: 'حساب CCP البريدي والمفتاح Clé (أو RIP بريدي موب)',
                    hint: 'مثال: 0012345678 Clé 45 أو 00799999001234567891',
                    icon: Icons.mark_email_read_outlined,
                  ),
                ),
                const SizedBox(height: 14),

                // Bank Account Section (Optional if teacher has a bank account + Bank Name)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _selectedMethod == 'bank_transfer'
                          ? _brightCyan.withValues(alpha: 0.6)
                          : Colors.white12,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.account_balance_outlined, color: _brightCyan, size: 17),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _selectedMethod == 'bank_transfer'
                                  ? 'بيانات الحساب البنكي واسم البنك (إلزامي للتحويل البنكي)'
                                  : 'الحساب البنكي واسم البنك (اختياري إذا كان متوفراً لديك)',
                              style: const TextStyle(color: _brightCyan, fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedBank,
                        dropdownColor: const Color(0xFF0F172A),
                        isExpanded: true,
                        style: const TextStyle(color: Colors.white, fontSize: 12.5),
                        decoration: _inputDeco(
                          label: 'اسم البنك الذي تعمل معه',
                          hint: 'اختر البنك',
                          icon: Icons.business_rounded,
                        ),
                        items: kAlgerianBanks
                            .map((b) => DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis)))
                            .toList(),
                        onChanged: (val) => setState(() => _selectedBank = val),
                      ),
                      if (_selectedBank == kAlgerianBanks.last) ...[
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _customBankCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                          decoration: _inputDeco(
                            label: 'اكتب اسم البنك',
                            hint: 'اسم المؤسسة البنكية',
                            icon: Icons.edit_rounded,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _ribCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: _inputDeco(
                          label: 'رقم الحساب البنكي (RIB - 20 رقماً)',
                          hint: 'مثال: 001 00605 0300123456 78',
                          icon: Icons.credit_card_rounded,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: _isSubmitting ? null : _submit,
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Icon(widget.setupAccountsOnly ? Icons.save_rounded : Icons.send_rounded, size: 18),
                    label: Text(
                      widget.setupAccountsOnly ? 'حفظ بيانات الحسابات الآن' : 'إرسال طلب السحب إلى مركز التحكم',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: widget.setupAccountsOnly ? _electricPurple : Colors.amber.shade700,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _methodChip(String value, String label, IconData icon) {
    final selected = _selectedMethod == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedMethod = value),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? _brightCyan.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? _brightCyan : Colors.white12, width: selected ? 1.4 : 1),
          ),
          child: Column(
            children: [
              Icon(icon, size: 18, color: selected ? _brightCyan : Colors.white60),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? _brightCyan : Colors.white70,
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDeco({required String label, required String hint, required IconData icon}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: Colors.white70, fontSize: 12),
      hintStyle: const TextStyle(color: Colors.white38, fontSize: 11.5),
      prefixIcon: Icon(icon, color: _brightCyan, size: 18),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.05),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white12)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white12)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _brightCyan, width: 1.4)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    );
  }
}
