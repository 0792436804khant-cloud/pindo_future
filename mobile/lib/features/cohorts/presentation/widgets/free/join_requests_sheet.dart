import 'package:flutter/material.dart';

import '../../../../../core/constants/algerian_education_constants.dart';
import '../../../data/free_cohort_api.dart';
import '../../../domain/entities/cohort_offers.dart';
import '../../../domain/entities/free_cohort.dart';
import 'free_ui.dart';

/// Students who ask to enter: who they are, and one tap to let them in or refuse.
class JoinRequestsSheet extends StatefulWidget {
  final FreeCohortApi api;

  /// Only this cohort; null shows every cohort the person teaches or manages.
  final int? cohortId;

  const JoinRequestsSheet({super.key, required this.api, this.cohortId});

  /// True when at least one request was answered.
  static Future<bool> show(BuildContext context, {FreeCohortApi? api, int? cohortId}) async {
    var answered = false;
    await FreeUi.sheet<void>(
      context,
      NotificationListener<_Answered>(
        onNotification: (_) => answered = true,
        child: JoinRequestsSheet(api: api ?? FreeCohortApi(), cohortId: cohortId),
      ),
    );
    return answered;
  }

  @override
  State<JoinRequestsSheet> createState() => _JoinRequestsSheetState();
}

class _Answered extends Notification {}

class _JoinRequestsSheetState extends State<JoinRequestsSheet> {
  List<CohortJoinRequest> _requests = const [];
  final Set<int> _busy = {};
  bool _loading = true;
  String? _error;
  String? _done;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.api.waiting(cohortId: widget.cohortId);
      if (mounted) setState(() => _requests = rows);
    } catch (e) {
      if (mounted) setState(() => _error = FreeCohortApi.errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _answer(CohortJoinRequest r, Future<String> Function() action) async {
    setState(() {
      _busy.add(r.id);
      _error = _done = null;
    });
    try {
      final done = await action();
      if (!mounted) return;
      _Answered().dispatch(context);
      setState(() {
        _requests = _requests.where((x) => x.id != r.id).toList();
        _done = '${r.studentName}: $done';
      });
      await _load(); // places left, and requests that arrived meanwhile
    } catch (e) {
      final text = FreeCohortApi.errorText(e);
      await _load(); // the student may have withdrawn, or a colleague answered
      if (mounted) setState(() => _error = text);
    } finally {
      if (mounted) setState(() => _busy.remove(r.id));
    }
  }

  Future<void> _reject(CohortJoinRequest r) async {
    final reason = await FreeUi.askText(context,
        title: 'رفض طلب ${r.studentName}', hint: 'السبب (اختياري، يصل إلى التلميذ)', action: 'رفض الطلب');
    if (reason != null && mounted) await _answer(r, () => widget.api.reject(r.id, reason: reason));
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FreeUi.title(context, 'طلبات الدخول', subtitle: 'أفواج مجانية: لا يدخل أحد إلا بقبولك'),
          const SizedBox(height: 12),
          if (_error != null) ...[
            FreeUi.note(_error!, FreeUi.red, icon: Icons.error_outline_rounded, key: const Key('join_requests_error')),
            const SizedBox(height: 10),
          ],
          if (_done != null) ...[
            FreeUi.note(_done!, FreeUi.green, icon: Icons.check_circle_outline_rounded),
            const SizedBox(height: 10),
          ],
          if (_loading)
            const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()))
          else if (_requests.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 20, 12, 36),
              child: Text('لا طلبات تنتظر الآن. تصلك رسالة عند كل طلب جديد.',
                  textAlign: TextAlign.center, style: FreeUi.body),
            )
          else
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 20),
                itemCount: _requests.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => _card(_requests[i]),
              ),
            ),
        ]),
      );

  Widget _card(CohortJoinRequest r) {
    final busy = _busy.contains(r.id);
    final full = r.freePlaces == 0;
    final who = [
      if (r.wilaya != null) AlgerianEducationConstants.getWilayaName(r.wilaya).split(' - ').last.split(' (').first,
      if (r.academicLevel != null) r.academicLevel!,
      if (r.stream != null) r.stream!,
    ].join(' • ');
    final account = [
      if (r.studentNumber != null) 'رقم التلميذ: ${r.studentNumber}',
      if (r.registeredAt != null) 'حسابه منذ ${r.registeredAt}',
    ].join(' • ');
    return Container(
      key: Key('join_request_${r.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(
            backgroundColor: FreeUi.green.withValues(alpha: 0.18),
            child: Text(r.studentName.characters.first,
                style: const TextStyle(color: FreeUi.green, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.studentName,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
              if (who.isNotEmpty) Text(who, style: FreeUi.body),
              if (account.isNotEmpty) Text(account, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Text(
          [r.cohortName, if (r.institutionName != null) r.institutionName!, CohortOffers.nameOf(r.packageType)]
              .join(' • '),
          style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.5),
        ),
        if (r.message != null) ...[
          const SizedBox(height: 8),
          Text('«${r.message}»', style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.5)),
        ],
        if (full) ...[
          const SizedBox(height: 8),
          const Text('الفوج ممتلئ. زد عدد المقاعد لتقبل الطلب.', style: TextStyle(color: FreeUi.amber, fontSize: 12.5)),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              key: Key('join_request_accept_${r.id}'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
              onPressed: busy || full ? null : () => _answer(r, () => widget.api.accept(r.id)),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(busy ? 'لحظة...' : 'قبول'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              key: Key('join_request_reject_${r.id}'),
              style: OutlinedButton.styleFrom(foregroundColor: FreeUi.red, side: const BorderSide(color: FreeUi.red)),
              onPressed: busy ? null : () => _reject(r),
              icon: const Icon(Icons.close_rounded, size: 18),
              label: const Text('رفض'),
            ),
          ),
        ]),
      ]),
    );
  }
}
