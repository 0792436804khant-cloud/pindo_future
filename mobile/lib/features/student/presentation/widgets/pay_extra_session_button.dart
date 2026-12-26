import 'package:flutter/material.dart';

import '../../../cohorts/domain/entities/cohort_offers.dart';
import '../../../monetization/web_handoff/web_handoff_service.dart';
import '../../data/models/student_dashboard_model.dart';
import 'modals/algerian_payment_sheet_modal.dart';

/// An extra session is paid alone: the student sends its receipt, then enters once it is approved.
class PayExtraSessionButton extends StatefulWidget {
  final StudentNextSession session;
  final StudentProfile student;

  const PayExtraSessionButton({super.key, required this.session, required this.student});

  @override
  State<PayExtraSessionButton> createState() => _PayExtraSessionButtonState();
}

class _PayExtraSessionButtonState extends State<PayExtraSessionButton> {
  bool _sent = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    if (!s.isPaidExtra || s.isCovered) return const SizedBox.shrink();
    final waiting = _sent || s.isPaymentPending;

    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        key: Key('pay_extra_${s.sessionId}'),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFF59E0B),
          foregroundColor: Colors.black,
          disabledBackgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.15),
          disabledForegroundColor: const Color(0xFFFCD34D),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: waiting
            ? null
            : () => AlgerianPaymentSheetModal.show(
                  context,
                  cohortId: s.cohortId,
                  sessionId: s.sessionId,
                  cohortName: s.cohortName,
                  teacherName: s.teacherName,
                  subject: s.subject,
                  packageName: '${CohortOffers.nameOf('extra_session')}: ${s.title}',
                  packageType: 'extra_session',
                  priceDzd: s.extraPriceDzd,
                  studentName: widget.student.name,
                  studentEmail: widget.student.email,
                  onReceiptSubmitted: () {
                    if (mounted) setState(() => _sent = true);
                  },
                ),
        icon: Icon(waiting ? Icons.hourglass_top_rounded : Icons.payments_outlined, size: 17),
        label: Text(
          waiting
              ? 'وصل الحصة الإضافية قيد المراجعة'
              : WebHandoffService.ctaLabel('ادفع الحصة الإضافية (${s.extraPriceDzd} دج)'),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
