import 'package:flutter/material.dart';
import '../../../../core/widgets/pindo_brand_logo.dart';

class PrivacyPolicyModal extends StatelessWidget {
  const PrivacyPolicyModal({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const PrivacyPolicyModal(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.88,
        decoration: BoxDecoration(
          color: const Color(0xFF070B14).withValues(alpha: 0.94),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF2DD4BF).withValues(alpha: 0.18),
              blurRadius: 32,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Column(
          children: [
            // Handle bar
            const SizedBox(height: 12),
            Container(
              width: 48,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  const PindoBrandLogo(size: 28, showText: false, withGlow: true),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'الخصوصية وشروط الاستعمال',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'منصة Pindo Future التعليمية',
                          style: TextStyle(
                            color: Color(0xFF2DD4BF),
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            const Divider(color: Colors.white12, height: 24),

            // Content body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionCard(
                      icon: Icons.shield_rounded,
                      title: '1. حماية بياناتك الشخصية',
                      accentColor: const Color(0xFF2DD4BF),
                      content:
                          'تحترم Pindo Future خصوصيتك وتلتزم بالمعايير الدولية وبالقانون الجزائري 18-07 لحماية المعطيات الشخصية. نجمع فقط ما يلزم للتعليم عن بعد: الاسم، البريد، المستوى الدراسي، سجل الحضور والاشتراكات. لا نبيع بيانات التلاميذ أو الأساتذة ولا نؤجرها ولا نتبادلها مع أي طرف للإشهار أو التسويق.',
                    ),
                    const SizedBox(height: 16),

                    _buildSectionCard(
                      icon: Icons.family_restroom_rounded,
                      title: '2. سلامة الأطفال ومتابعة الأولياء',
                      accentColor: const Color(0xFF38BDF8),
                      content:
                          'للتلاميذ القاصرين فضاء خاص بالولي: يرتبط بحساب ابنه، ويتابع حضوره مباشرة، ويقرأ ملاحظات الأساتذة، ويرى تقدمه الدراسي. التواصل داخل الحصص محصور في المجموعات التعليمية المصرّح لها.',
                    ),
                    const SizedBox(height: 16),

                    _buildSectionCard(
                      icon: Icons.videocam_rounded,
                      title: '3. أمان الصوت والصورة في الحصص',
                      accentColor: const Color(0xFF818CF8),
                      content:
                          'الصوت والصورة والسبورة ومحادثة الحصة تنتقل مشفّرة (DTLS/SRTP) عبر خوادم LiveKit. ولا يدخل الحصة إلا مشارك مسجّل يحمل تصريح دخول موقّعاً باسمه.',
                    ),
                    const SizedBox(height: 16),

                    _buildSectionCard(
                      icon: Icons.policy_rounded,
                      title: '4. لا تسامح مع المحتوى المسيء',
                      accentColor: const Color(0xFFF59E0B),
                      content:
                          'لا تتسامح Pindo Future مع المحتوى غير اللائق أو التنمر أو المضايقة أو خطاب الكراهية. يمكنك الإبلاغ عن أي رسالة أو شخص من داخل التطبيق. يراجع فريقنا كل بلاغ خلال 24 ساعة، ويُوقف حساب المخالف فوراً أو يُطرد نهائياً.',
                    ),
                    const SizedBox(height: 16),

                    _buildSectionCard(
                      icon: Icons.delete_forever_rounded,
                      title: '5. حذف الحساب',
                      accentColor: const Color(0xFFF43F5E),
                      content:
                          'من حقك حذف حسابك وكل بياناته في أي وقت من داخل التطبيق (إعدادات الحساب ← حذف الحساب) أو بمراسلة support@pindofuture.com. عند الحذف تُمحى نهائياً من خوادمنا تصاريح الدخول والبيانات الشخصية والاشتراكات وسجلات المحادثة.',
                    ),
                    const SizedBox(height: 16),

                    _buildSectionCard(
                      icon: Icons.payments_rounded,
                      title: '6. الأسعار والدفع',
                      accentColor: const Color(0xFF10B981),
                      content:
                          'أسعار الدروس والاشتراكات معروضة بالدينار الجزائري. تُراجع كل عملية دفع بوصلها. يرى الأستاذ نصيبه بوضوح ويطلب تحويله حسب قواعد المنصة.',
                    ),
                    const SizedBox(height: 24),

                    // Support info
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: const Column(
                          children: [
                            Text(
                              'سؤال أو مشكلة؟',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'support@pindofuture.com • الجزائر',
                              style: TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required IconData icon,
    required String title,
    required Color accentColor,
    required String content,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(color: accentColor.withValues(alpha: 0.35)),
                ),
                child: Icon(icon, color: accentColor, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            content,
            style: const TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 12.5,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}
