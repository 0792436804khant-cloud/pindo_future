import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import '../modals/teacher_payout_request_modal.dart';

class TeacherFinanceTab extends StatelessWidget {
  final TeacherDashboardModel dashboard;
  final VoidCallback onOpenDetailedEarnings;
  final Future<void> Function(Map<String, dynamic> payload)? onRequestPayout;
  final Future<void> Function(Map<String, dynamic> payload)? onSavePayoutAccounts;

  const TeacherFinanceTab({
    super.key,
    required this.dashboard,
    required this.onOpenDetailedEarnings,
    this.onRequestPayout,
    this.onSavePayoutAccounts,
  });

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);

  Widget _buildInstitutionIncome(List<TeacherInstitutionIncome> items) {
    return Container(
      key: const Key('teacher_institution_income'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF2DD4BF).withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.apartment_rounded, color: Color(0xFF2DD4BF), size: 20),
          SizedBox(width: 8),
          Expanded(
            child: Text('مداخيل أفواج المؤسسات',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
          ),
        ]),
        const SizedBox(height: 6),
        const Text(
          'هذه المبالغ لا تدخل في رصيدك: تدفعها المنصة للمؤسسة، والمؤسسة هي التي تعطيك نصيبك.',
          style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.5),
        ),
        const SizedBox(height: 10),
        for (final i in items)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.institutionName,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5)),
                  Text('${i.cohortsCount} فوج • ${i.paymentsCount} اشتراك',
                      style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${i.grossAmount.toStringAsFixed(0)} دج',
                    style: const TextStyle(color: Color(0xFF2DD4BF), fontWeight: FontWeight.bold)),
                const Text('للمؤسسة', style: TextStyle(color: Colors.white38, fontSize: 11)),
              ]),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stats = dashboard.stats;
    final transactions = dashboard.recentTransactions;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '💰 إدارة المداخيل والاشتراكات',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'متابعة أرباحك الصافية، والمدفوعات المؤكدة بالدينار الجزائري',
                    style: TextStyle(fontSize: 12, color: Colors.white60),
                  ),
                ],
              ),
              IconButton(
                onPressed: onOpenDetailedEarnings,
                tooltip: 'تقرير تفصيلي',
                icon: const Icon(Icons.analytics_rounded, color: _brightCyan),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Central Admin Verification Info Notice (Read-only for Teacher)
          _buildCentralVerificationNotice(),

          // Total Net Earnings Hero Card
          _buildEarningsHeroCard(context, stats),

          const SizedBox(height: 16),

          // Institutions' cohorts: their money is the institution's, shown apart.
          if (dashboard.institutionIncome.isNotEmpty) ...[
            _buildInstitutionIncome(dashboard.institutionIncome),
            const SizedBox(height: 16),
          ],

          // Payout Accounts Card (CCP & Bank RIB)
          _buildPayoutAccountsCard(context),

          const SizedBox(height: 20),

          // Payout Requests History (sent to Control Center)
          if (dashboard.payoutRequests.isNotEmpty) ...[
            _buildPayoutHistorySection(dashboard.payoutRequests),
            const SizedBox(height: 20),
          ],

          // Subscription Packages Section (Section 8 in specifications)
          _buildSubscriptionPackagesSection(context),

          const SizedBox(height: 24),

          // Recent Sales & Transactions (Section 9 in specifications)
          _buildRecentTransactionsSection(context, transactions),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _miniSplitBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildEarningsHeroCard(BuildContext context, TeacherStats stats) {
    final bool hasPayoutActivity = stats.paidOutEarnings > 0 ||
        stats.heldEarnings > 0 ||
        dashboard.recentTransactions.any((t) => t.isRefund) ||
        dashboard.payoutRequests.any((r) => r.status == 'requested' || r.status == 'processing' || r.status == 'completed');
    final double availableForPayout = stats.availableBalance > 0
        ? stats.availableBalance
        : (hasPayoutActivity ? stats.availableBalance : stats.totalEarnings);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.amber.shade900.withValues(alpha: 0.5),
            const Color(0xFF0F172A),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.4), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.amber.withValues(alpha: 0.15),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'صافي المستحقات المتاحة',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
                ),
                child: const Text(
                  'رصيد أرباح معتمد ✓',
                  style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${availableForPayout.toStringAsFixed(0)} دج',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              letterSpacing: 0.5,
            ),
          ),
          if (stats.paidOutEarnings > 0) ...[
            const SizedBox(height: 4),
            Text(
              'إجمالي الأرباح: ${stats.totalEarnings.toStringAsFixed(0)} دج • تم تحويله: ${stats.paidOutEarnings.toStringAsFixed(0)} دج',
              style: const TextStyle(color: Colors.white60, fontSize: 11.5),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.hourglass_top_rounded, color: Colors.orangeAccent, size: 14),
              const SizedBox(width: 4),
              Text(
                'مبالغ تنتظر التأكيد: ${stats.pendingEarnings.toStringAsFixed(0)} دج',
                style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
              ),
            ],
          ),
          if (stats.heldEarnings > 0) ...[
            const SizedBox(height: 4),
            Row(
              key: const Key('teacher_held_earnings'),
              children: [
                const Icon(Icons.lock_clock_outlined, color: Color(0xFFFCA5A5), size: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'معلّق حتى تُحل شكوى تلميذ: ${stats.heldEarnings.toStringAsFixed(0)} دج',
                    style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _miniSplitBadge('مداخيل الحصص (85%): ${stats.liveGrossSales.toStringAsFixed(0)} دج', _brightCyan),
              _miniSplitBadge('مداخيل المكتبة (90%): ${stats.libraryGrossSales.toStringAsFixed(0)} دج', _electricPurple),
              _miniSplitBadge('عمولة المنصة: ${stats.totalPlatformFees.toStringAsFixed(0)} دج', Colors.white54),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: () {
                _openPayoutRequestSheet(context, availableForPayout);
              },
              icon: const Icon(Icons.account_balance_rounded, size: 18),
              label: const Text('طلب سحب الأرباح (CCP / حساب بنكي)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                backgroundColor: Colors.amber.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionPackagesSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '📦 باقات الاشتراك المتاحة للطلاب',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildPackageCard(
                title: 'باقة الحصص فقط',
                subtitle: 'الحصص المباشرة / الحضورية',
                price: '85% للأستاذ • 15% منصة',
                color: _brightCyan,
                features: ['حضور الحصص التفاعلية', 'المحادثة والسبورة'],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildPackageCard(
                title: 'المكتبة الرقمية فقط',
                subtitle: 'التسجيلات والملفات المحمية',
                price: '90% للأستاذ • 10% منصة',
                color: const Color(0xFF10B981),
                features: ['مراجعة كل الدروس المسجلة', 'الملخصات وحلول المواضيع'],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildPackageCard(
                title: 'الباقة المتكاملة',
                subtitle: 'حصص + مكتبة شاملة',
                price: 'تسعير مخصص حسب الفوج',
                color: _electricPurple,
                features: ['حصص مباشرة كاملة', 'وصول كامل للمكتبة الرقمية'],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPackageCard({
    required String title,
    required String subtitle,
    required String price,
    required Color color,
    required List<String> features,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13.5)),
          const SizedBox(height: 2),
          Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          const SizedBox(height: 8),
          Text(price, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          ...features.map((f) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  children: [
                    Icon(Icons.check, size: 12, color: color),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(f, style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildCentralVerificationNotice() {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _brightCyan.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _brightCyan.withValues(alpha: 0.3)),
      ),
      child: const Row(
        children: [
          Icon(Icons.admin_panel_settings_outlined, color: _brightCyan, size: 22),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مراجعة الوصولات وتفعيل الاشتراكات مسؤولية الإدارة',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
                SizedBox(height: 2),
                Text(
                  'تقوم إدارة المنصة بفحص وتأكيد وصولات دفع التلاميذ مركزياً، وتُضاف مستحقاتك الصافية هنا تلقائياً فور التفعيل.',
                  style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentTransactionsSection(BuildContext context, List<TeacherTransactionItem> list) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '📜 سجل العمليات والمدفوعات الأخيرة',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 12),
        if (list.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Center(
              child: Text('لا توجد عمليات دفع مسجلة مؤخراً.', style: TextStyle(color: Colors.white54, fontSize: 13)),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, idx) {
              final tx = list[idx];
              final isConfirmed = tx.isConfirmed && !tx.isRefund;

              return InkWell(
                onTap: () => _showReadOnlyTransactionSheet(context, tx, isConfirmed),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (isConfirmed ? const Color(0xFF10B981) : Colors.orangeAccent).withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isConfirmed ? Icons.verified_rounded : Icons.pending_rounded,
                          color: isConfirmed ? const Color(0xFF10B981) : Colors.orangeAccent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tx.studentName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                            const SizedBox(height: 2),
                            Text(tx.title, style: const TextStyle(color: Colors.white60, fontSize: 11.5)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            tx.signedAmount,
                            style: TextStyle(color: isConfirmed ? const Color(0xFF10B981) : Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tx.statusLabel,
                            style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.info_outline_rounded, color: Colors.white38, size: 16),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  void _showReadOnlyTransactionSheet(BuildContext context, TeacherTransactionItem tx, bool isConfirmed) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: _brightCyan.withValues(alpha: 0.4)),
        ),
        title: const Row(
          children: [
            Icon(Icons.receipt_long_rounded, color: _brightCyan, size: 20),
            SizedBox(width: 8),
            Text('تفاصيل المستحقات (للعرض فقط)', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _txDetailRow('التلميذ', tx.studentName),
            const Divider(color: Colors.white12, height: 16),
            _txDetailRow('البيان / الفوج', tx.title),
            const Divider(color: Colors.white12, height: 16),
            _txDetailRow('صافي مستحقاتك', tx.signedAmount, color: isConfirmed ? const Color(0xFF10B981) : Colors.orangeAccent),
            const Divider(color: Colors.white12, height: 16),
            _txDetailRow('الحالة', tx.statusLabel,
                color: isConfirmed ? const Color(0xFF10B981) : Colors.orangeAccent),
            const Divider(color: Colors.white12, height: 16),
            _txDetailRow('التاريخ', tx.date),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إغلاق', style: TextStyle(color: _brightCyan, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _txDetailRow(String label, String value, {Color color = Colors.white}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.bold),
            textAlign: TextAlign.end,
          ),
        ),
      ],
    );
  }

  Widget _buildPayoutAccountsCard(BuildContext context) {
    final accounts = dashboard.teacherProfile.payoutAccounts;
    final hasAny = accounts.hasAnyAccount;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: hasAny
              ? _brightCyan.withValues(alpha: 0.35)
              : Colors.amber.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_wallet_outlined, color: _brightCyan, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'حسابات استلام الأرباح (CCP / البنك)',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              TextButton.icon(
                onPressed: () => _openSaveAccountsSheet(context),
                icon: Icon(hasAny ? Icons.edit_outlined : Icons.add_circle_outline, size: 16, color: _brightCyan),
                label: Text(
                  hasAny ? 'تعديل الحسابات' : 'إضافة حساب CCP / بنكي',
                  style: const TextStyle(color: _brightCyan, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (!hasAny)
            const Text(
              'لم يتم تسجيل حساب CCP أو حساب بنكي بعد. أضف حسابك البريدي الجاري (CCP + Clé) أو حسابك البنكي (RIB + اسم البنك) لتصلك التحويلات من الإدارة بسرعة.',
              style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.45),
            )
          else ...[
            if (accounts.accountHolderName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'الاسم الكامل لصاحب الحساب: ${accounts.accountHolderName}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            if (accounts.ccpAccount.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    const Icon(Icons.mark_email_read_outlined, color: Color(0xFF10B981), size: 15),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'حساب CCP / بريدي موب: ${accounts.ccpAccount}',
                        style: const TextStyle(color: Color(0xFF10B981), fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            if (accounts.bankAccountRib.isNotEmpty || accounts.bankName.isNotEmpty)
              Row(
                children: [
                  const Icon(Icons.account_balance_outlined, color: Color(0xFF38BDF8), size: 15),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'الحساب البنكي (${accounts.bankName.isNotEmpty ? accounts.bankName : "بنك جزائري"}): ${accounts.bankAccountRib}',
                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildPayoutHistorySection(List<TeacherPayoutRequestItem> payouts) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '🏦 سجل طلبات السحب المرسلة لمركز التحكم',
          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 10),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: payouts.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, idx) {
            final p = payouts[idx];
            final isCompleted = p.status == 'completed';
            final isRejected = p.status == 'rejected';
            final Color badgeColor = isCompleted
                ? const Color(0xFF10B981)
                : (isRejected ? const Color(0xFFEF4444) : Colors.amber);
            final String statusLabel = isCompleted
                ? 'تم التحويل ✓'
                : (isRejected ? 'مرفوض' : 'بانتظار الإدارة ⏳');

            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${p.amount.toStringAsFixed(0)} دج',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          statusLabel,
                          style: TextStyle(color: badgeColor, fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'الوسيلة: ${p.payoutMethodLabel} • ${p.destinationAccount}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  if (p.bankName != null && p.bankName!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'البنك: ${p.bankName} • RIB: ${p.bankAccountRib ?? "-"}',
                        style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11.5),
                      ),
                    ),
                  if (isRejected && p.rejectionReason != null && p.rejectionReason!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'السبب: ${p.rejectionReason}',
                        style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 11.5),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    'المرجع: ${p.reference} • ${p.requestedAt}',
                    style: const TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  void _openSaveAccountsSheet(BuildContext context) {
    TeacherPayoutRequestModal.show(
      context,
      availableBalance: dashboard.stats.availableBalance,
      initialAccounts: dashboard.teacherProfile.payoutAccounts,
      defaultHolderName: dashboard.teacherProfile.name,
      setupAccountsOnly: true,
      onSubmit: (payload) async {
        if (onSavePayoutAccounts != null) {
          await onSavePayoutAccounts!(payload);
        }
      },
    );
  }

  void _openPayoutRequestSheet(BuildContext context, double availableAmount) {
    TeacherPayoutRequestModal.show(
      context,
      availableBalance: availableAmount,
      initialAccounts: dashboard.teacherProfile.payoutAccounts,
      defaultHolderName: dashboard.teacherProfile.name,
      setupAccountsOnly: false,
      onSubmit: (payload) async {
        if (onRequestPayout != null) {
          await onRequestPayout!(payload);
        }
      },
    );
  }
}
