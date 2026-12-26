import 'package:flutter/material.dart';

import '../../auth/presentation/controllers/auth_controller.dart';
import '../../student/presentation/widgets/modals/algerian_payment_sheet_modal.dart';

/// Website opened from the Google Play app: as soon as the dashboard is up, opens the payment
/// details (CCP number and receipt upload) for the subscription the student chose in the app.
class PendingSubscriptionLauncher extends StatefulWidget {
  final AuthController authController;
  final Widget child;

  const PendingSubscriptionLauncher({super.key, required this.authController, required this.child});

  @override
  State<PendingSubscriptionLauncher> createState() => _PendingSubscriptionLauncherState();
}

class _PendingSubscriptionLauncherState extends State<PendingSubscriptionLauncher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPending());
  }

  void _openPending() {
    final controller = widget.authController;
    final intent = controller.pendingWebSubscription;
    if (intent == null || !mounted) return;
    controller.clearPendingWebSubscription();

    final user = controller.currentUser;
    final cohort = intent.cohortName.trim().isEmpty ? '' : ' ${intent.cohortName.trim()}';

    AlgerianPaymentSheetModal.show(
      context,
      cohortId: intent.cohortId,
      sessionId: intent.sessionId,
      courseId: intent.courseId,
      cohortName: intent.cohortName,
      teacherName: intent.teacherName,
      subject: intent.subject,
      packageName: intent.packageName,
      priceDzd: intent.priceDzd,
      packageType: intent.packageType,
      livePriceDzd: intent.livePriceDzd,
      libraryPriceDzd: intent.libraryPriceDzd,
      includedSessionsCount: intent.includedSessionsCount,
      isQuickRenewal: intent.isQuickRenewal,
      studentName: user?.name,
      studentEmail: user?.email,
      headline: intent.sessionId != null || intent.courseId != null
          ? 'أكمل الدفع: ${intent.packageName}'
          : intent.isQuickRenewal ? 'أكمل تجديد اشتراكك في$cohort' : 'أكمل اشتراكك في فوج$cohort',
      returnToAppAfterSubmit: true,
      reviewEtaHours: controller.reviewEtaHours,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
