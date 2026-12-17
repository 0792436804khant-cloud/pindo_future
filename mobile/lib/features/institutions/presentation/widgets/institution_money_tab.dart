import 'package:flutter/material.dart';

import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import 'institution_ui.dart';

/// Money of the institution's cohorts and withdrawal to CCP (same payout flow as teachers).
class InstitutionMoneyTab extends StatefulWidget {
  final InstitutionRemoteDataSource api;

  const InstitutionMoneyTab({super.key, required this.api});

  @override
  State<InstitutionMoneyTab> createState() => _InstitutionMoneyTabState();
}

class _InstitutionMoneyTabState extends State<InstitutionMoneyTab> {
  static const minPayout = 1000.0;

  InstitutionEarnings? _earnings;
  bool _loading = true;
  bool _sending = false;
  String? _error;
  final _amount = TextEditingController();
  final _ccp = TextEditingController();
  final _holder = TextEditingController();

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
      setState(() {
        _earnings = e;
        if (_ccp.text.isEmpty) _ccp.text = e.ccpAccount;
        if (_holder.text.isEmpty) _holder.text = e.accountHolderName;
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
    if (_ccp.text.trim().isEmpty || _holder.text.trim().isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('اكتب رقم حساب CCP واسم صاحبه.')));
      return;
    }
    setState(() => _sending = true);
    try {
      final msg = await widget.api.requestPayout(amount: amount, ccpAccount: _ccp.text.trim(), holderName: _holder.text.trim());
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
            const SizedBox(height: 8),
            const Text(
              'كل مال أفواج المؤسسة يدخل هنا بعد عمولة المنصة. المؤسسة تتولى الدفع لأساتذتها بنفسها.',
              style: InstitutionUi.muted,
            ),
            const SizedBox(height: 16),
            InstitutionUi.box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('طلب سحب إلى CCP', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                TextField(
                    key: const Key('payout_amount'),
                    controller: _amount,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: _dec('المبلغ (دج، 1000 على الأقل)')),
                const SizedBox(height: 8),
                TextField(controller: _ccp, style: const TextStyle(color: Colors.white), decoration: _dec('رقم حساب CCP')),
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
