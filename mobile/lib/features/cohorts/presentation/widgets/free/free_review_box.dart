import 'package:flutter/material.dart';

import '../../../data/free_cohort_api.dart';
import '../../../domain/entities/free_cohort.dart';
import 'free_ui.dart';
import 'join_requests_sheet.dart';

/// On a free cohort's card: what the administration answered, the terms to accept, and the
/// students who wait. Nothing for a cohort that is paid and has no request.
class FreeReviewBox extends StatefulWidget {
  final int cohortId;
  final FreeReview? review;
  final int waitingRequests;

  /// Whether this person sets the prices, and so speaks with the administration.
  final bool canAgree;
  final FreeCohortApi? api;
  final VoidCallback? onChanged;

  const FreeReviewBox({
    super.key,
    required this.cohortId,
    required this.review,
    this.waitingRequests = 0,
    this.canAgree = true,
    this.api,
    this.onChanged,
  });

  @override
  State<FreeReviewBox> createState() => _FreeReviewBoxState();
}

class _FreeReviewBoxState extends State<FreeReviewBox> {
  late final FreeCohortApi _api = widget.api ?? FreeCohortApi();
  bool _busy = false;

  Future<void> _run(Future<String> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      FreeUi.toast(messenger, await action());
    } catch (e) {
      FreeUi.toast(messenger, FreeCohortApi.errorText(e), failed: true);
    }
    if (mounted) setState(() => _busy = false);
    widget.onChanged?.call();
  }

  Future<void> _write(String title) async {
    final note = await FreeUi.askText(context,
        title: title, hint: 'لماذا الفوج مجاني؟ لمن؟ وإلى متى؟', action: 'إرسال', maxLength: 1000);
    if (note != null && mounted) await _run(() => _api.askAdministration(widget.cohortId, note: note));
  }

  Future<void> _openRequests() async {
    if (await JoinRequestsSheet.show(context, api: _api, cohortId: widget.cohortId)) widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final review = widget.review;
    if (review == null && widget.waitingRequests == 0) return const SizedBox.shrink();
    final (color, text) = switch (review?.status) {
      FreeReview.pending => (FreeUi.amber, 'لا يراه التلاميذ حتى توافق الإدارة. تصلك رسالة بالرد.'),
      FreeReview.terms => (FreeUi.amber, 'وافقت الإدارة بشروط: ${review!.conditions ?? ''}'),
      FreeReview.rejected => (FreeUi.red, review!.reviewNote ?? 'لم توافق الإدارة على المجانية.'),
      FreeReview.ended => (FreeUi.red, 'لا يدخل تلاميذ جدد. اطلب التمديد من الإدارة.'),
      _ => (
          FreeUi.green,
          [
            'يدخل التلاميذ بطلب تقبله أنت، دون أي دفع.',
            if (review?.conditions != null) 'الاتفاق: ${review!.conditions}'
          ].join('\n')
        ),
    };
    return Container(
      key: Key('free_review_${widget.cohortId}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (review != null) ...[
          Row(children: [
            Icon(Icons.volunteer_activism_rounded, color: color, size: 17),
            const SizedBox(width: 8),
            Expanded(
              child: Text('فوج مجاني: ${review.label}',
                  style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.5)),
        ],
        Wrap(spacing: 8, children: [
          if (widget.waitingRequests > 0 || review?.status == FreeReview.approved)
            FilledButton.icon(
              key: Key('free_requests_${widget.cohortId}'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
              onPressed: _openRequests,
              icon: const Icon(Icons.how_to_reg_rounded, size: 17),
              label: Text(widget.waitingRequests > 0 ? 'طلبات الدخول (${widget.waitingRequests})' : 'طلبات الدخول'),
            ),
          if (widget.canAgree) ...[
            if (review?.status == FreeReview.terms)
              FilledButton(
                key: Key('free_accept_terms_${widget.cohortId}'),
                onPressed: _busy ? null : () => _run(() => _api.acceptTerms(widget.cohortId)),
                child: const Text('أقبل الشروط'),
              ),
            if (review?.status == FreeReview.terms)
              TextButton(onPressed: _busy ? null : () => _write('ردّ على الإدارة'), child: const Text('أقترح غير ذلك')),
            if (review?.status == FreeReview.pending)
              TextButton(
                key: Key('free_note_${widget.cohortId}'),
                onPressed: _busy ? null : () => _write('توضيح للإدارة'),
                child: Text(review!.ownerNote == null ? 'أضف توضيحاً للإدارة' : 'عدّل التوضيح'),
              ),
            if (review?.status == FreeReview.rejected || review?.status == FreeReview.ended)
              TextButton(
                key: Key('free_ask_again_${widget.cohortId}'),
                onPressed: _busy ? null : () => _write('طلب جديد إلى الإدارة'),
                child: Text(review!.status == FreeReview.ended ? 'اطلب التمديد' : 'أعد إرسال الطلب'),
              ),
          ],
        ]),
      ]),
    );
  }
}
