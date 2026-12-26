import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/monetization/web_handoff/web_handoff_service.dart';
import '../../../../../core/errors/exceptions.dart';
import '../../../../cohorts/domain/entities/cohort_offers.dart';
import '../../../../monetization/services/subscription_payment_service.dart';
import 'algerian_payment_sheet_modal.dart';

class SubscriptionPackageModal extends StatefulWidget {
  final int? cohortId;
  final String cohortName;
  final String teacherName;
  final String subject;
  final CohortOffers offers;

  /// The package the student has now, chosen first when it is still sold.
  final String? currentPackageType;
  final int includedSessionsCount;
  final int extraSessionsCount;
  final bool extraSessionsIsPaid;
  final int extraSessionPriceDzd;
  final String? studentToken;
  final String? studentName;
  final String? studentEmail;
  final String? studentCode;
  final VoidCallback? onReceiptSubmitted;
  final Future<void> Function(String packageType, String packageName, int priceDzd)? onPackageConfirmed;

  const SubscriptionPackageModal({
    super.key,
    this.cohortId,
    required this.cohortName,
    required this.teacherName,
    required this.subject,
    required this.offers,
    this.currentPackageType,
    this.includedSessionsCount = 8,
    this.extraSessionsCount = 0,
    this.extraSessionsIsPaid = false,
    this.extraSessionPriceDzd = 0,
    this.studentToken,
    this.studentName,
    this.studentEmail,
    this.studentCode,
    this.onReceiptSubmitted,
    this.onPackageConfirmed,
  });

  static Future<void> show(
    BuildContext context, {
    int? cohortId,
    required String cohortName,
    required String teacherName,
    required String subject,
    required CohortOffers offers,
    String? currentPackageType,
    int includedSessionsCount = 8,
    int extraSessionsCount = 0,
    bool extraSessionsIsPaid = false,
    int extraSessionPriceDzd = 0,
    String? studentToken,
    String? studentName,
    String? studentEmail,
    String? studentCode,
    VoidCallback? onReceiptSubmitted,
    Future<void> Function(String packageType, String packageName, int priceDzd)? onPackageConfirmed,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SubscriptionPackageModal(
        cohortId: cohortId,
        cohortName: cohortName,
        teacherName: teacherName,
        subject: subject,
        offers: offers,
        currentPackageType: currentPackageType,
        includedSessionsCount: includedSessionsCount,
        extraSessionsCount: extraSessionsCount,
        extraSessionsIsPaid: extraSessionsIsPaid,
        extraSessionPriceDzd: extraSessionPriceDzd,
        studentToken: studentToken,
        studentName: studentName,
        studentEmail: studentEmail,
        studentCode: studentCode,
        onReceiptSubmitted: onReceiptSubmitted,
        onPackageConfirmed: onPackageConfirmed,
      ),
    );
  }

  @override
  State<SubscriptionPackageModal> createState() => _SubscriptionPackageModalState();
}

class _SubscriptionPackageModalState extends State<SubscriptionPackageModal> {
  late String _selected;
  bool _joining = false;

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _deepIndigo = Color(0xFF0F172A);

  @override
  void initState() {
    super.initState();
    final choices = widget.offers.choices;
    _selected = choices.contains(widget.currentPackageType)
        ? widget.currentPackageType!
        : (choices.contains(CohortOffers.fullBundle)
            ? CohortOffers.fullBundle
            : (choices.firstOrNull ?? CohortOffers.liveOnly));
  }

  int get _selectedPrice => widget.offers.priceOf(_selected) ?? 0;

  /// A free offer opens at once, without a receipt.
  Future<void> _joinFree() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _joining = true);
    try {
      await SubscriptionPaymentService.instance.joinFreeOffer(
        cohortId: widget.cohortId,
        packageType: _selected,
        token: widget.studentToken,
      );
      widget.onReceiptSubmitted?.call();
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(
        content: Text('تم الانضمام. مرحباً بك 🎉', textDirection: TextDirection.rtl),
        backgroundColor: Color(0xFF10B981),
      ));
    } catch (e) {
      if (mounted) setState(() => _joining = false);
      messenger.showSnackBar(SnackBar(
        content: Text(e is ServerException ? e.message : 'تعذر الانضمام. حاول مرة أخرى.',
            textDirection: TextDirection.rtl),
        backgroundColor: const Color(0xFFEF4444),
      ));
    }
  }

  Future<void> _proceedToPayment() async {
    final packageType = _selected;
    final chosenPackage = CohortOffers.nameOf(packageType);
    final price = _selectedPrice;
    if (price <= 0) return _joinFree();

    if (widget.onPackageConfirmed != null) {
      await widget.onPackageConfirmed!(packageType, chosenPackage, price);
    }

    if (!mounted) return;
    Navigator.of(context).pop();

    AlgerianPaymentSheetModal.show(
      context,
      cohortId: widget.cohortId,
      cohortName: widget.cohortName,
      teacherName: widget.teacherName,
      subject: widget.subject,
      packageName: chosenPackage,
      priceDzd: price,
      packageType: packageType,
      livePriceDzd: widget.offers.live,
      libraryPriceDzd: widget.offers.library,
      isQuickRenewal: false,
      studentToken: widget.studentToken,
      studentName: widget.studentName,
      studentEmail: widget.studentEmail,
      studentCode: widget.studentCode,
      includedSessionsCount: packageType == CohortOffers.libraryOnly ? null : widget.includedSessionsCount,
      onReceiptSubmitted: widget.onReceiptSubmitted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final extraLine = widget.extraSessionsCount <= 0
        ? null
        : widget.extraSessionsIsPaid
            ? 'حصص إضافية بالدفع: ${widget.extraSessionPriceDzd} دج للحصة'
            : '${widget.extraSessionsCount} حصص إضافية مجانية 🎁';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: _deepIndigo,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(color: Colors.black54, blurRadius: 25, offset: Offset(0, -6)),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle Bar
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.white30,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(height: 16),

            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: _electricPurple.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.style_rounded, color: _electricPurple, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'اختر باقة الاشتراك المناسبة 🎯',
                              style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'الفوج: ${widget.cohortName}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white60, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),

            for (final (i, type) in widget.offers.choices.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              switch (type) {
                CohortOffers.liveOnly => _packageCard(
                    type: type,
                    badge: '${widget.includedSessionsCount} حصص',
                    badgeColor: _brightCyan,
                    features: [
                      '${widget.includedSessionsCount} حصص مباشرة في كل اشتراك',
                      'السبورة التفاعلية ومحادثة الفوج 💬',
                      'لا تشمل مكتبة التسجيلات',
                      if (extraLine != null) extraLine,
                    ],
                  ),
                CohortOffers.libraryOnly => _packageCard(
                    type: type,
                    badge: 'التسجيلات والملفات',
                    badgeColor: const Color(0xFF10B981),
                    features: const [
                      'تسجيلات الحصص والملخصات والحلول 🎬📚',
                      'مراجعة في أي وقت، بدون مواعيد',
                      'لا تشمل دخول الحصص المباشرة',
                    ],
                  ),
                _ => _packageCard(
                    type: type,
                    badge: 'الكل معاً ⭐',
                    badgeColor: const Color(0xFFF59E0B),
                    features: [
                      '${widget.includedSessionsCount} حصص مباشرة في كل اشتراك',
                      'مكتبة التسجيلات والملخصات كاملة 🎬📚',
                      if (extraLine != null) extraLine,
                    ],
                  ),
              },
            ],
            const SizedBox(height: 20),

            // Continue Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _joining || widget.offers.choices.isEmpty ? null : _proceedToPayment,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: _brightCyan,
                  foregroundColor: const Color(0xFF070B14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 4,
                ),
                icon: Icon(WebHandoffService.joinsOnWeb ? Icons.group_add_rounded : Icons.payment, size: 18),
                label: Text(
                  _selectedPrice <= 0
                      ? 'انضم مجاناً'
                      : WebHandoffService.ctaLabel('المتابعة إلى الدفع ($_selectedPrice دج) 💳'),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _packageCard({
    required String type,
    required String badge,
    required Color badgeColor,
    required List<String> features,
  }) {
    final isSelected = _selected == type;
    final title = CohortOffers.nameOf(type);
    final amount = widget.offers.priceOf(type) ?? 0;
    final price = amount <= 0 ? 'مجاني' : '$amount دج / اشتراك';

    return InkWell(
      key: Key('package_$type'),
      onTap: () => setState(() => _selected = type),
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected ? _electricPurple.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? _brightCyan : Colors.white.withValues(alpha: 0.12),
            width: isSelected ? 1.8 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(color: _brightCyan.withValues(alpha: 0.20), blurRadius: 12, offset: const Offset(0, 3)),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: isSelected ? _brightCyan : Colors.white54,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.white70,
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: badgeColor, width: 0.8),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(color: badgeColor, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              price,
              style: TextStyle(
                color: isSelected ? _brightCyan : Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            ...features.map((f) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.check, color: Color(0xFF34D399), size: 14),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          f,
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                )),
          ],
        ),
      ),
    );
  }
}
