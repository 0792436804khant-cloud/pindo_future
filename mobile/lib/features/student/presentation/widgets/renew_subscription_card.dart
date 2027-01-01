import 'package:flutter/material.dart';

import '../../../monetization/web_handoff/web_handoff_service.dart';
import '../../data/models/student_dashboard_model.dart';
import 'modals/subscription_package_modal.dart';

/// The packages and the payment for coming back to [cohort], or for staying in it.
Future<void> openRenewal(
  BuildContext context,
  StudentEnrolledCohortItem cohort,
  StudentProfile student, {
  String? token,
  VoidCallback? onReceiptSubmitted,
}) async {
  final offer = cohort.renewal;
  if (offer == null) return;
  await SubscriptionPackageModal.show(
    context,
    cohortId: cohort.cohortId,
    cohortName: cohort.cohortName,
    teacherName: cohort.teacherName,
    subject: cohort.subject,
    offers: offer.offers,
    currentPackageType: cohort.packageType,
    includedSessionsCount: offer.includedSessionsCount,
    extraSessionsCount: offer.extraSessionsCount,
    extraSessionsIsPaid: offer.extraSessionsIsPaid,
    extraSessionPriceDzd: offer.extraSessionPrice,
    studentToken: token,
    studentName: student.name,
    studentEmail: student.email,
    onReceiptSubmitted: onReceiptSubmitted,
  );
}

/// Says that a subscription ended, or is about to, with the button that renews it.
class RenewSubscriptionCard extends StatelessWidget {
  final StudentEnrolledCohortItem cohort;
  final StudentProfile student;
  final String? token;

  /// A receipt was sent: nothing to pay until it is answered.
  final bool receiptPending;
  final VoidCallback? onReceiptSubmitted;

  const RenewSubscriptionCard({
    super.key,
    required this.cohort,
    required this.student,
    this.token,
    this.receiptPending = false,
    this.onReceiptSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final pending = receiptPending || cohort.receiptPending;
    final color = pending
        ? const Color(0xFFFBBF24)
        : cohort.hasEnded
            ? const Color(0xFFF87171)
            : const Color(0xFFFBBF24);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: Key('renew_card_${cohort.cohortId}'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(pending ? Icons.hourglass_top_rounded : Icons.event_busy_rounded, color: color, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cohort.cohortName,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold, height: 1.3)),
                const SizedBox(height: 2),
                Text('${cohort.subject} • ${cohort.teacherName}', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            pending ? 'وصلك قيد المراجعة. يُفتح اشتراكك فور قبوله.' : cohort.renewalReason ?? '',
            style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.45),
          ),
          if (!pending) ...[
            const SizedBox(height: 12),
            ElevatedButton.icon(
              key: Key('renew_button_${cohort.cohortId}'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.autorenew_rounded, size: 20),
              label: Text(WebHandoffService.joinsOnWeb ? 'واصل معنا' : 'جدد اشتراكك الآن',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
              onPressed: () => openRenewal(context, cohort, student, token: token, onReceiptSubmitted: onReceiptSubmitted),
            ),
          ],
        ]),
      ),
    );
  }
}
