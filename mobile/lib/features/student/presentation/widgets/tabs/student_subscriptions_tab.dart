import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/support/data/support_api.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_screens.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_widgets.dart';
import 'package:pindo_future_mobile/features/monetization/web_handoff/web_handoff_service.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/monetization/services/subscription_payment_service.dart';
import 'package:pindo_future_mobile/features/monetization/domain/entities/subscription_payment_receipt.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import '../modals/subscription_package_modal.dart';
import '../renew_subscription_card.dart';
import '../modals/algerian_payment_sheet_modal.dart';

class StudentSubscriptionsTab extends StatefulWidget {
  final StudentDashboardData dashboardData;
  final VoidCallback onOpenCohortsExplorer;

  /// Replaces the server in tests; null means the payments could not be loaded.
  final Future<List<Map<String, dynamic>>?> Function()? loadOrders;

  /// Replaces the server in tests.
  final SupportApi? supportApi;

  const StudentSubscriptionsTab({
    super.key,
    required this.dashboardData,
    required this.onOpenCohortsExplorer,
    this.loadOrders,
    this.supportApi,
  });

  @override
  State<StudentSubscriptionsTab> createState() => _StudentSubscriptionsTabState();
}

class _StudentSubscriptionsTabState extends State<StudentSubscriptionsTab> {
  /// Payments known by the server; null until loaded.
  List<Map<String, dynamic>>? _orders;

  StudentDashboardData get dashboardData => widget.dashboardData;
  VoidCallback get onOpenCohortsExplorer => widget.onOpenCohortsExplorer;

  @override
  void initState() {
    super.initState();
    SubscriptionPaymentService.instance.receiptsListenable.addListener(_loadOrders);
    _loadOrders();
  }

  @override
  void didUpdateWidget(StudentSubscriptionsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dashboardData != widget.dashboardData) _loadOrders();
  }

  @override
  void dispose() {
    SubscriptionPaymentService.instance.receiptsListenable.removeListener(_loadOrders);
    super.dispose();
  }

  Future<void> _loadOrders() async {
    try {
      final orders = await (widget.loadOrders ?? _fetchOrders)();
      if (mounted && orders != null) setState(() => _orders = orders);
    } catch (_) {
      // The list stays as it was; it is loaded again with the next refresh.
    }
  }

  static Future<List<Map<String, dynamic>>?> _fetchOrders() async {
    final token = await AuthLocalDataSourceImpl().getToken();
    if (token == null || token.isEmpty) return null;
    final response = await ApiClient().get('/student/orders', token: token);
    return (response['data'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();
  }

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _deepIndigo = Color(0xFF311B92);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<SubscriptionPaymentReceipt>>(
      valueListenable: SubscriptionPaymentService.instance.receiptsListenable,
      builder: (context, receipts, _) {
        final history = _history(receipts);
        final pending = history.where((h) => h.isPending).toList();

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 90),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              const Text(
                'اشتراكاتي وباقات الدفع 💳',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'إدارة انخراطاتك مع الأساتذة، تجديد الباقات، ودفع الاشتراكات بالدينار الجزائري.',
                style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 16),

              // Pending Subscriptions Banner (Live Reactive Sync)
              if (pending.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFFD97706).withValues(alpha: 0.30),
                        const Color(0xFFB45309).withValues(alpha: 0.20),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFF59E0B)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.hourglass_top_rounded, color: Color(0xFFFBBF24), size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'طلب اشتراك قيد المراجعة ⏱️ (${pending.length})',
                              style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'تم استلام وصل الدفع بنجاح (${pending.first.reference} - ${pending.first.cohort}). سيتم تفعيل الحصص تلقائياً فور مراجعة ومصادقة الإدارة على التحويل.',
                        style: const TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.4),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Ended subscriptions come first: this is what the student has to do
              if (dashboardData.endedCohorts.isNotEmpty) ...[
                const Text('اشتراكات انتهت:', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                for (final c in dashboardData.endedCohorts) ...[
                  RenewSubscriptionCard(
                    cohort: c,
                    student: dashboardData.student,
                    receiptPending: pending.any((p) => p.cohortId == c.cohortId),
                  ),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 6),
              ],

              // Informational Tip
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _deepIndigo.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _brightCyan.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lightbulb_outline, color: _brightCyan, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        WebHandoffService.joinsOnWeb
                            ? '«واصل معنا» يجدد باقتك الحالية. لتغيير نوع الباقة (من حصص فقط إلى حصص ومكتبة)، اضغط على «انضم معنا / غيّر باقتك».'
                            : 'تجديد الاشتراك يقوم بتجديد باقتك الحالية مباشرة. لتغيير نوع الباقة (من حصص فقط إلى حصص ومكتبة)، اضغط على "دفع الاشتراك / تغيير الباقة".',
                        style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Enrolled Subscriptions
              if (dashboardData.enrolledCohorts.isNotEmpty || dashboardData.endedCohorts.isEmpty) ...[
                const Text(
                  'الأفواج والاشتراكات المنخرط بها:',
                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
              ],

              if (dashboardData.enrolledCohorts.isEmpty && dashboardData.endedCohorts.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.credit_card_off_rounded, color: Colors.white.withValues(alpha: 0.35), size: 36),
                      const SizedBox(height: 12),
                      const Text(
                        'لا توجد اشتراكات نشطة حالياً',
                        style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'تصفح قائمة الأساتذة والأفواج النموذجية المعتمدة للاشتراك في باقات الحصص المباشرة والمكتبة التعليمية.',
                        style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 18),
                      ElevatedButton.icon(
                        onPressed: onOpenCohortsExplorer,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brightCyan,
                          foregroundColor: const Color(0xFF070B14),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.explore_outlined, size: 16),
                        label: const Text('استكشاف الأفواج والاشتراك الآن', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                      ),
                    ],
                  ),
                )
              else
                for (final cohort in dashboardData.enrolledCohorts) ...[
                  _subscriptionCard(context, cohort),
                  const SizedBox(height: 12),
                ],
              const SizedBox(height: 20),

              // Explore Additional Cohorts
              Center(
                child: OutlinedButton.icon(
                  onPressed: onOpenCohortsExplorer,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _brightCyan,
                    side: const BorderSide(color: _brightCyan),
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                  label: const Text('الانخراط والاشتراك مع أستاذ جديد'),
                ),
              ),
              const SizedBox(height: 24),

              // Payment History
              const Text(
                'سجل عمليات الدفع والاشتراك السابقة:',
                style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),

              if (history.isEmpty)
                Text(
                  _orders == null ? 'تعذر تحميل سجل الدفع. حدّث الصفحة بعد الاتصال بالإنترنت.' : 'لا توجد عمليات دفع بعد.',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                )
              else
                for (final h in history) _paymentHistoryItem(h),
            ],
          ),
        );
      },
    );
  }

  /// What the server knows, or what was sent from this phone while it cannot be reached.
  List<_PaymentLine> _history(List<SubscriptionPaymentReceipt> receipts) {
    final orders = _orders;
    if (orders == null) return receipts.map(_PaymentLine.fromReceipt).toList();
    return orders.map(_PaymentLine.fromOrder).toList();
  }

  Widget _subscriptionCard(BuildContext context, StudentEnrolledCohortItem cohort) {
    const statusColor = Color(0xFF10B981);
    final offer = cohort.renewal;
    final renewalPrice = offer?.priceOf(cohort.packageType) ?? 0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Status & Credits
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: statusColor),
                ),
                child: Text(
                  cohort.isFree ? 'فوج مجاني ✓' : 'فعال ومفعل ✓',
                  style: const TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                cohort.unlimitedSessions
                    ? 'الحصص: دون حد'
                    : cohort.liveAccess
                    ? 'الرصيد المتبقي: ${cohort.remainingSessions} / ${cohort.sessionsQuota} حصص'
                    : 'المكتبة فقط',
                style: const TextStyle(color: _brightCyan, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Cohort Title & Details
          Text(
            cohort.cohortName,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 3),
          Text(
            'المادة: ${cohort.subject} • الأستاذ: ${cohort.teacherName}',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 8),

          // Current Package Info Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.inventory_2_outlined, color: Color(0xFFFBBF24), size: 14),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'الباقة الحالية: ${cohort.packageName}${renewalPrice > 0 ? ' ($renewalPrice دج)' : ''}',
                    style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 11.5, fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            cohort.isFree && cohort.endsAt == null
                ? 'لا يوجد ما تدفعه أو تجدده في هذا الفوج'
                : 'تاريخ انتهاء الصلاحية: ${cohort.endsAt ?? 'بدون تاريخ محدد'}',
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
          if (offer != null && offer.isPaid) ...[
          const SizedBox(height: 14),

          // The Two Essential Action Buttons
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // Action 1: دفع الاشتراك / تغيير الباقة
              SizedBox(
                width: 175,
                child: OutlinedButton.icon(
                  onPressed: () => SubscriptionPackageModal.show(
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
                    studentName: dashboardData.student.name,
                    studentEmail: dashboardData.student.email,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: _brightCyan, width: 1.2),
                    backgroundColor: _brightCyan.withValues(alpha: 0.08),
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.credit_card_outlined, size: 15, color: _brightCyan),
                  label: Text(
                    WebHandoffService.joinsOnWeb ? 'انضم معنا / غيّر باقتك' : 'دفع الاشتراك / تغيير الباقة',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ),

              // Action 2: تجديد الاشتراك (only while this package is still sold)
              if (renewalPrice > 0)
              SizedBox(
                width: 140,
                child: ElevatedButton.icon(
                  onPressed: () => AlgerianPaymentSheetModal.show(
                    context,
                    cohortId: cohort.cohortId,
                    cohortName: cohort.cohortName,
                    teacherName: cohort.teacherName,
                    subject: cohort.subject,
                    packageName: cohort.packageName,
                    packageType: cohort.packageType,
                    priceDzd: renewalPrice,
                    livePriceDzd: offer.offers.live,
                    libraryPriceDzd: offer.offers.library,
                    includedSessionsCount: offer.includedSessionsCount,
                    isQuickRenewal: true,
                    studentName: dashboardData.student.name,
                    studentEmail: dashboardData.student.email,
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _electricPurple,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 3,
                  ),
                  icon: const Icon(Icons.bolt, size: 16),
                  label: Text(
                    WebHandoffService.joinsOnWeb ? 'واصل معنا ⚡' : 'تجديد الاشتراك ⚡',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
          ],
        ],
      ),
    );
  }

  Widget _paymentHistoryItem(_PaymentLine line) {
    final statusColor = line.statusColor;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.cohort, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text([line.package, line.method, line.date].where((v) => v.isNotEmpty).join(' • '), style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
                Text('المرجع: ${line.reference}', style: const TextStyle(color: Colors.white38, fontSize: 9.5)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${line.amount} دج', style: const TextStyle(color: _brightCyan, fontSize: 12.5, fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  line.statusLabel,
                  style: TextStyle(
                    color: statusColor == const Color(0xFF10B981) ? const Color(0xFF34D399) : statusColor,
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      ..._paymentNotes(line),
      ]),
    );
  }

  /// Lost time, refunds, the open complaint, and the way to complain.
  List<Widget> _paymentNotes(_PaymentLine line) {
    final complaint = line.complaint;
    final notes = [
      if (line.isLate) 'تأخرنا في مراجعة وصلك. لن يضيع حقك: يُضاف وقت التأخير إلى اشتراكك عند القبول.',
      if (line.rejectionReason.isNotEmpty) 'سبب الرفض: ${line.rejectionReason}',
      if (line.creditedDays > 0) 'أُضيف ${line.creditedDays} يوم إلى اشتراكك تعويضاً عن التأخير.',
      if (line.refunded > 0) 'أُرجع إليك ${line.refunded.toStringAsFixed(0)} دج.',
    ];
    return [
      for (final note in notes)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(note, style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 12, height: 1.4)),
        ),
      if (complaint != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: Key('payment_case_${line.id}'),
            onPressed: () => _openComplaint(complaint),
            icon: const Icon(Icons.forum_outlined, size: 18, color: _brightCyan),
            label: Text('شكواك: ${complaint.statusLabel}', style: const TextStyle(color: _brightCyan, fontSize: 12.5)),
          ),
        ),
      if (line.complaintReasons.isNotEmpty && !(complaint?.isOpen ?? false))
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: Key('payment_problem_${line.id}'),
            onPressed: () => _complain(line),
            icon: const Icon(Icons.help_outline_rounded, size: 16, color: Colors.white54),
            label: const Text('مشكلة في هذا الدفع؟', style: TextStyle(color: Colors.white54, fontSize: 12)),
          ),
        ),
    ];
  }

  Future<void> _openComplaint(SupportConversation c, {bool loaded = false}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SupportConversationScreen(type: c.type, id: c.id, initial: loaded ? c : null, api: widget.supportApi),
    ));
    _loadOrders();
  }

  Future<void> _complain(_PaymentLine line) async {
    final created = await SupportFormSheet<SupportConversation>(
      title: 'مشكلة في هذا الدفع',
      intro: 'تصل شكواك إلى الإدارة، وتُعلَّق أرباح هذا الوصل حتى تُحل.',
      messageHint: 'اشرح ما حدث. إن كان لديك دليل، أرفق صورته.',
      sendLabel: 'إرسال الشكوى',
      reasons: line.complaintReasons,
      header: Text('${line.cohort} • ${line.amount} دج • ${line.reference}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
      onSend: (reason, message, picture) =>
          (widget.supportApi ?? SupportApi()).complain(line.id, reason, message, picture: picture),
    ).show(context);
    if (created == null || !mounted) return;
    await _openComplaint(created, loaded: true);
  }
}

class _PaymentLine {
  final String cohort;
  final String package;
  final String method;
  final String date;
  final String amount;
  final String reference;
  final String status;
  final int id;
  final int cohortId;

  /// Accepted, used to its end: what is due now is a renewal.
  final bool isOver;

  /// The review took longer than promised.
  final bool isLate;
  final String rejectionReason;
  final int creditedDays;
  final double refunded;
  final SupportConversation? complaint;

  /// What can be complained about now; empty when nothing can.
  final Map<String, String> complaintReasons;

  const _PaymentLine({
    required this.cohort,
    required this.package,
    required this.method,
    required this.date,
    required this.amount,
    required this.reference,
    required this.status,
    this.id = 0,
    this.cohortId = 0,
    this.isOver = false,
    this.isLate = false,
    this.rejectionReason = '',
    this.creditedDays = 0,
    this.refunded = 0,
    this.complaint,
    this.complaintReasons = const {},
  });

  factory _PaymentLine.fromOrder(Map<String, dynamic> json) => _PaymentLine(
        cohort: (json['course'] as Map?)?['title']?.toString() ?? 'فوج أو دورة محذوفة',
        package: switch (json['package_type']) {
          'live_only' => 'باقة الحصص فقط',
          'library_only' => 'باقة المكتبة فقط',
          'full_bundle' => 'الباقة المتكاملة',
          _ => '',
        },
        method: json['payment_method']?.toString() ?? '',
        date: (json['submitted_at'] ?? json['paid_at'] ?? '').toString().split('T').first,
        amount: (num.tryParse('${json['amount']}') ?? 0).round().toString(),
        reference: json['order_number']?.toString() ?? '',
        status: json['status']?.toString() ?? '',
        id: (json['id'] as num?)?.toInt() ?? 0,
        cohortId: (json['cohort_id'] as num?)?.toInt() ?? 0,
        isOver: json['subscription_over'] == true,
        isLate: json['status'] == 'pending' &&
            (DateTime.tryParse('${json['review_due_at']}')?.isBefore(DateTime.now()) ?? false),
        rejectionReason: json['status'] == 'failed' ? json['rejection_reason']?.toString() ?? '' : '',
        creditedDays: (json['credited_days'] as num?)?.toInt() ?? 0,
        refunded: double.tryParse('${json['refunded_amount']}') ?? 0,
        complaint: json['case'] is Map<String, dynamic> ? SupportConversation.fromJson(json['case'] as Map<String, dynamic>) : null,
        complaintReasons: {
          for (final r in (json['complaint_reasons'] as List? ?? const []).whereType<Map>()) '${r['key']}': '${r['label']}',
        },
      );

  factory _PaymentLine.fromReceipt(SubscriptionPaymentReceipt r) => _PaymentLine(
        cohort: r.cohortName,
        package: r.packageName,
        method: r.paymentMethod,
        date: r.submittedAt.toIso8601String().split('T').first,
        amount: '${r.priceDzd}',
        reference: r.referenceNumber,
        status: r.isApproved ? 'completed' : (r.isRejected ? 'failed' : 'pending'),
      );

  bool get isPending => status == 'pending';

  String get statusLabel => switch (status) {
        'completed' when isOver => 'انتهى الاشتراك',
        'completed' => 'مقبول ومفعل ✓',
        'pending' => 'قيد المراجعة ⏱️',
        'refunded' => 'أُرجع المال',
        _ => 'مرفوض ❌',
      };

  Color get statusColor => switch (status) {
        'completed' when isOver => const Color(0xFF94A3B8),
        'completed' => const Color(0xFF10B981),
        'pending' => const Color(0xFFF59E0B),
        'refunded' => const Color(0xFF94A3B8),
        _ => const Color(0xFFEF4444),
      };
}
