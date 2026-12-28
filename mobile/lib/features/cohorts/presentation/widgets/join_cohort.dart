import 'package:flutter/material.dart';

import '../../../auth/domain/entities/user.dart';
import '../../../student/presentation/widgets/modals/subscription_package_modal.dart';
import '../../data/free_cohort_api.dart';
import '../../domain/entities/study_cohort_entity.dart';
import 'free/free_join_sheet.dart';

/// The one way into a cohort, from any screen: a free cohort is asked for, any other is paid with a
/// receipt. [onChanged] runs after the request or the receipt was sent.
Future<void> joinCohort(
  BuildContext context, {
  required StudyCohortEntity cohort,
  required User student,
  required FreeCohortApi freeApi,
  String? ownerName,
  required VoidCallback onChanged,
}) async {
  final owner = ownerName ?? cohort.teacherName;
  if (cohort.isFree) {
    await FreeJoinSheet.show(
      context,
      api: freeApi,
      cohortId: cohort.id,
      cohortName: cohort.name,
      ownerName: owner ?? 'الأستاذ',
      packages: FreeJoinSheet.packagesOf(cohort.offers),
    );
    // Also when the student withdrew the request from the sheet.
    onChanged();
    return;
  }
  await SubscriptionPackageModal.show(
    context,
    cohortId: cohort.id,
    cohortName: cohort.name,
    teacherName: owner ?? 'أستاذ المادة',
    subject: cohort.subject,
    offers: cohort.offers,
    includedSessionsCount: cohort.includedSessionsCount,
    extraSessionsCount: cohort.extraSessionsCount,
    extraSessionsIsPaid: cohort.extraSessionsIsPaid,
    extraSessionPriceDzd: cohort.extraSessionPriceDzd.toInt(),
    studentToken: student.token,
    studentName: student.name,
    studentEmail: student.email,
    onReceiptSubmitted: onChanged,
  );
}
