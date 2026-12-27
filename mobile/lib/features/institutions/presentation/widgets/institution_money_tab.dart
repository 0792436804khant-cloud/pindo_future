import 'package:flutter/material.dart';

import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import 'institution_ui.dart';

/// Money of the institution's cohorts and withdrawal to CCP or a bank account (same payout flow
/// as teachers).
class InstitutionMoneyTab extends StatefulWidget {
  final InstitutionRemoteDataSource api;

  const InstitutionMoneyTab({super.key, required this.api});

  @override
  State<InstitutionMoneyTab> createState() => _InstitutionMoneyTabState();
}

/// Banks operating in Algeria. The school picks one; the label is what the payout carries.
const algerianBanks = [
  'البنك الوطني الجزائري (BNA)',
  'القرض الشعبي الجزائري (CPA)',
  'البنك الخارجي الجزائري (BEA)',
  'بنك الفلاحة والتنمية الريفية (BADR)',
  'بنك التنمية المحلية (BDL)',
  'الصندوق الوطني للتوفير والاحتياط (CNEP-Banque)',
  'بنك البركة الجزائر (Al Baraka)',
  'مصرف السلام الجزائر (Al Salam Bank)',
  'بنك الخليج الجزائر (AGB)',
  'سوسيتي جنرال الجزائر (Société Générale)',
  'بي إن بي باريبا الجزائر (BNP Paribas)',
  'ناتيكسيس الجزائر (Natixis)',
  'ترست بنك الجزائر (Trust Bank)',
  'بنك الإسكان للتجارة والتمويل (Housing Bank)',
  'بنك ABC الجزائر (Arab Banking Corporation)',
  'فرنسابنك الجزائر (Fransabank)',
  'البنك العربي الجزائر (Arab Bank)',
  'سيتي بنك الجزائر (Citibank)',
];

class _InstitutionMoneyTabState extends State<InstitutionMoneyTab> {
  static const minPayout = 1000.0;

  InstitutionEarnings? _earnings;
  bool _loading = true;
  bool _sending = false;
  String? _error;
  final _amount = TextEditingController();
  final _ccp = TextEditingController();
  final _holder = TextEditingController();
  String? _bank;
  final _rib = TextEditingController();
  String _method = 'ccp';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _ccp.dispose();
    _holder.dispose();
    _rib.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final e = await widget.api.fetchEarnings();
      if (!mounted) return;
      final firstLoad = _earnings == null;
      setState(() {
        _earnings = e;
        if (_ccp.text.isEmpty) _ccp.text = e.ccpAccount;
        if (_holder.text.isEmpty) _holder.text = e.accountHolderName;
        // A bank saved earlier is picked again only if it is one of the list.
        if (_bank == null && algerianBanks.contains(e.bankName)) _bank = e.bankName;
        if (_rib.text.isEmpty) _rib.text = e.bankAccountRib;
        // Start on the method the school used last time (CCP unless it chose its bank).
        if (firstLoad) _method = e.preferredMethod;
      });
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _request() async {
    final messenger = ScaffoldMessenger.of(context);
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    final available = _earnings?.availableBalance ?? 0;
    if (amount < minPayout || amount > available) {
      messenger.showSnackBar(SnackBar(
          content: Text('المبلغ بين ${minPayout.toStringAsFixed(0)} دج ورصيدك المتاح ${available.toStringAsFixed(0)} دج.')));
      return;
    }
    final bank = _method == 'bank_transfer';
    if (_holder.text.trim().isEmpty ||
        (bank ? (_bank == null || _rib.text.trim().isEmpty) : _ccp.text.trim().isEmpty)) {
      messenger.showSnackBar(SnackBar(
          content: Text(bank ? 'اختر البنك واكتب رقم الحساب البنكي (RIB) واسم صاحبه.' : 'اكتب رقم حساب CCP واسم صاحبه.')));
      return;
    }
    setState(() => _sending = true);
    try {
      final msg = await widget.api.requestPayout(
        amount: amount,
        ccpAccount: _ccp.text.trim(),
        holderName: _holder.text.trim(),
        bankName: bank ? _bank : null,
        bankRib: bank ? _rib.text.trim() : null,
      );
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      _amount.clear();
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _figure(String label, double value, Color color) => Expanded(
        child: InstitutionUi.box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: InstitutionUi.muted),
            const SizedBox(height: 4),
            Text('${value.toStringAsFixed(0)} دج', style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.bold)),
          ]),
        ),
      );

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60),
        enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
        border: const OutlineInputBorder(),
        isDense: true,
      );

  @override
  Widget build(BuildContext context) {
    final e = _earnings;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else if (_error != null)
            InstitutionUi.empty(_error!)
          else if (e != null) ...[
            Row(children: [
              _figure('الرصيد المتاح', e.availableBalance, const Color(0xFF22C55E)),
              const SizedBox(width: 8),
              _figure('قيد التحويل', e.pendingPayout, Colors.amber),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              _figure('صافي الأرباح', e.totalNet, Colors.white),
              const SizedBox(width: 8),
              _figure('حُوّل إليك', e.paidOut, Colors.lightBlueAccent),
            ]),
            if (e.held > 0) ...[
              const SizedBox(height: 8),
              Row(children: [_figure('معلّق حتى تُحل شكوى تلميذ', e.held, const Color(0xFFFCA5A5))]),
            ],
            const SizedBox(height: 8),
            const Text(
              'كل مال أفواج المؤسسة يدخل هنا بعد عمولة المنصة. المؤسسة تتولى الدفع لأساتذتها بنفسها.',
              style: InstitutionUi.muted,
            ),
            const SizedBox(height: 16),
            InstitutionUi.box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('طلب سحب', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  key: const Key('payout_method'),
                  segments: const [
                    ButtonSegment(value: 'ccp', label: Text('حساب CCP'), icon: Icon(Icons.local_post_office_outlined)),
                    ButtonSegment(
                        value: 'bank_transfer', label: Text('حساب بنكي'), icon: Icon(Icons.account_balance_outlined)),
                  ],
                  selected: {_method},
                  onSelectionChanged: (s) => setState(() => _method = s.first),
                ),
                const SizedBox(height: 10),
                TextField(
                    key: const Key('payout_amount'),
                    controller: _amount,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: _dec('المبلغ (دج، 1000 على الأقل)')),
                const SizedBox(height: 8),
                if (_method == 'ccp')
                  TextField(
                      key: const Key('payout_ccp'),
                      // Account numbers read left to right, even in the Arabic layout.
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      controller: _ccp,
                      style: const TextStyle(color: Colors.white),
                      decoration: _dec('رقم حساب CCP والمفتاح'))
                else ...[
                  DropdownButtonFormField<String>(
                    key: const Key('payout_bank_name'),
                    initialValue: _bank,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF111827),
                    style: const TextStyle(color: Colors.white),
                    decoration: _dec('البنك'),
                    hint: const Text('اختر البنك', style: TextStyle(color: Colors.white38)),
                    items: [
                      for (final b in algerianBanks)
                        DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _bank = v),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                      key: const Key('payout_rib'),
                      // Account numbers read left to right, even in the Arabic layout.
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      controller: _rib,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(color: Colors.white),
                      decoration: _dec('رقم الحساب البنكي (RIB، 20 رقماً)')),
                ],
                const SizedBox(height: 8),
                TextField(controller: _holder, style: const TextStyle(color: Colors.white), decoration: _dec('اسم صاحب الحساب')),
                const SizedBox(height: 10),
                FilledButton(
                  key: const Key('payout_request'),
                  onPressed: _sending ? null : _request,
                  child: Text(_sending ? 'جارٍ الإرسال...' : 'إرسال الطلب'),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}
