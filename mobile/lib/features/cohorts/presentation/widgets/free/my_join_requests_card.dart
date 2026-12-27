import 'package:flutter/material.dart';

import '../../../data/free_cohort_api.dart';
import '../../../domain/entities/free_cohort.dart';
import 'free_ui.dart';

/// The student's requests that wait for an answer (or were just refused). Takes no room otherwise.
class MyJoinRequestsCard extends StatefulWidget {
  final FreeCohortApi? api;

  /// A new value asks the server again, e.g. after the page was refreshed.
  final Object? refreshKey;

  const MyJoinRequestsCard({super.key, this.api, this.refreshKey});

  @override
  State<MyJoinRequestsCard> createState() => _MyJoinRequestsCardState();
}

class _MyJoinRequestsCardState extends State<MyJoinRequestsCard> {
  late final FreeCohortApi _api = widget.api ?? FreeCohortApi();
  List<MyJoinRequest> _requests = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MyJoinRequestsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshKey != widget.refreshKey) _load();
  }

  Future<void> _load() async {
    try {
      final all = await _api.mine();
      if (mounted) setState(() => _requests = all.where((r) => r.isNews).toList());
    } catch (_) {
      // Nothing to show is better than an error about something the student may not have.
    }
  }

  Future<void> _withdraw(MyJoinRequest r) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _api.withdraw(r.cohortId);
      FreeUi.toast(messenger, 'سحبت طلبك.');
    } catch (e) {
      FreeUi.toast(messenger, FreeCohortApi.errorText(e), failed: true);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_requests.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (final r in _requests)
        Container(
          key: Key('my_join_request_${r.cohortId}'),
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xE60F172A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: (r.isWaiting ? FreeUi.amber : FreeUi.red).withValues(alpha: 0.5)),
          ),
          child: Row(children: [
            Icon(r.isWaiting ? Icons.hourglass_top_rounded : Icons.block_rounded,
                color: r.isWaiting ? FreeUi.amber : FreeUi.red, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.cohortName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                Text(
                  r.isWaiting
                      ? 'طلب الدخول ينتظر رد ${r.teacherName ?? 'الأستاذ'}'
                      : 'لم يُقبل طلبك${r.reason == null ? '' : ': ${r.reason}'}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.5),
                ),
              ]),
            ),
            if (r.isWaiting) TextButton(onPressed: () => _withdraw(r), child: const Text('سحب الطلب')),
          ]),
        ),
    ]);
  }
}
