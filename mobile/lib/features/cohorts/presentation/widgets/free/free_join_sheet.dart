import 'package:flutter/material.dart';

import '../../../data/free_cohort_api.dart';
import '../../../domain/entities/cohort_offers.dart';
import '../../../domain/entities/free_cohort.dart';
import 'free_ui.dart';

/// The student asks to enter a free cohort, and later sees the answer. No price, no payment.
class FreeJoinSheet extends StatefulWidget {
  final FreeCohortApi api;
  final int cohortId;
  final String cohortName;
  final String ownerName;

  /// The free offers to choose from; one is enough most of the time.
  final List<String> packages;

  const FreeJoinSheet({
    super.key,
    required this.api,
    required this.cohortId,
    required this.cohortName,
    required this.ownerName,
    required this.packages,
  });

  /// The free offers worth asking for: everything together when that is free.
  static List<String> packagesOf(CohortOffers offers) => offers.bundle == 0
      ? const [CohortOffers.fullBundle]
      : [
          for (final p in offers.choices)
            if (offers.priceOf(p) == 0) p
        ];

  /// True when something changed (a request was sent or withdrawn).
  static Future<bool> show(
    BuildContext context, {
    FreeCohortApi? api,
    required int cohortId,
    required String cohortName,
    required String ownerName,
    required List<String> packages,
  }) async =>
      await FreeUi.sheet<bool>(
        context,
        FreeJoinSheet(
          api: api ?? FreeCohortApi(),
          cohortId: cohortId,
          cohortName: cohortName,
          ownerName: ownerName,
          packages: packages,
        ),
      ) ??
      false;

  @override
  State<FreeJoinSheet> createState() => _FreeJoinSheetState();
}

class _FreeJoinSheetState extends State<FreeJoinSheet> {
  final _message = TextEditingController();
  late String _package = widget.packages.last;
  MyJoinRequest? _mine;
  bool _loading = true;
  bool _busy = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // Without the earlier answer the student can still ask; the server checks everything again.
    final all = await widget.api.mine().catchError((_) => <MyJoinRequest>[]);
    if (!mounted) return;
    setState(() {
      _mine = all.where((r) => r.cohortId == widget.cohortId).firstOrNull;
      _loading = false;
    });
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await action();
      if (!mounted) return;
      navigator.pop(true);
      FreeUi.toast(messenger, success);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = FreeCohortApi.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _mine?.isWaiting ?? false;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FreeUi.title(context, 'فوج مجاني', subtitle: widget.cohortName),
        const SizedBox(height: 14),
        if (_loading)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (waiting)
          ..._waiting()
        else
          ..._form(),
        if (_failure != null) ...[
          const SizedBox(height: 12),
          FreeUi.note(_failure!, FreeUi.red, icon: Icons.error_outline_rounded, key: const Key('free_join_error')),
        ],
      ]),
    );
  }

  List<Widget> _waiting() => [
        FreeUi.note('وصل طلبك إلى ${widget.ownerName} وينتظر الرد. تصلك رسالة عند القبول.', FreeUi.amber,
            icon: Icons.hourglass_top_rounded),
        const SizedBox(height: 14),
        OutlinedButton(
          key: const Key('free_join_withdraw'),
          onPressed: _busy ? null : () => _run(() => widget.api.withdraw(widget.cohortId), 'سحبت طلبك.'),
          child: const Text('سحب الطلب'),
        ),
      ];

  List<Widget> _form() => [
        if (_mine?.isRefused ?? false) ...[
          FreeUi.note('لم يُقبل طلبك السابق${_mine!.reason == null ? '.' : ': ${_mine!.reason}'}', FreeUi.red),
          const SizedBox(height: 12),
        ],
        Text(
          'الدخول مجاني تماماً ولا يُطلب منك أي دفع. يقرأ ${widget.ownerName} طلبك ثم يقبله، وعندها يظهر الفوج في «حصصي».',
          style: FreeUi.body,
        ),
        const SizedBox(height: 14),
        if (widget.packages.length > 1) ...[
          Wrap(spacing: 8, children: [
            for (final p in widget.packages)
              ChoiceChip(
                key: Key('free_package_$p'),
                label: Text(CohortOffers.nameOf(p)),
                selected: _package == p,
                onSelected: (_) => setState(() => _package = p),
              ),
          ]),
          const SizedBox(height: 12),
        ],
        TextField(
          key: const Key('free_join_message'),
          controller: _message,
          maxLines: 3,
          maxLength: 300,
          style: const TextStyle(color: Colors.white, fontSize: 14),
          decoration: FreeUi.field('عرّف بنفسك في جملة (اختياري): قسمك، ثانويتك، ماذا تريد أن تتعلم'),
        ),
        const Text('يرى صاحب الفوج اسمك وولايتك ومستواك ورقمك في المنصة، ولا يرى هاتفك ولا بريدك.',
            style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.5)),
        const SizedBox(height: 14),
        FilledButton.icon(
          key: const Key('free_join_send'),
          style: FilledButton.styleFrom(
            backgroundColor: FreeUi.green,
            foregroundColor: const Color(0xFF052E1F),
            padding: const EdgeInsets.symmetric(vertical: 13),
          ),
          onPressed: _busy
              ? null
              : () => _run(
                    () => widget.api.ask(widget.cohortId, packageType: _package, message: _message.text),
                    'أُرسل طلبك. تصلك رسالة عند الرد.',
                  ),
          icon: const Icon(Icons.send_rounded, size: 18),
          label:
              Text(_busy ? 'جارٍ الإرسال...' : 'أرسل طلب الدخول', style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ];
}
