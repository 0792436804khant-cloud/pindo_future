import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_screens.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_widgets.dart';
import '../../domain/entities/user.dart';
import '../controllers/auth_controller.dart';
import 'privacy_policy_modal.dart';

class UserAccountSettingsModal extends StatefulWidget {
  final User user;
  final AuthController authController;

  const UserAccountSettingsModal({
    super.key,
    required this.user,
    required this.authController,
  });

  static void show(BuildContext context, {required User user, required AuthController authController}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => UserAccountSettingsModal(
        user: user,
        authController: authController,
      ),
    );
  }

  @override
  State<UserAccountSettingsModal> createState() => _UserAccountSettingsModalState();
}

class _UserAccountSettingsModalState extends State<UserAccountSettingsModal> {
  static String _roleLabel(String role) => switch (role) {
        'student' => 'تلميذ',
        'teacher' => 'أستاذ',
        'parent' => 'وليّ',
        'institution' => 'مؤسسة',
        'admin' => 'إدارة',
        _ => role,
      };

  bool _isDeleting = false;

  void _showDeleteAccountConfirmation() {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
        ),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444), size: 28),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'حذف الحساب؟',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'هل تريد حذف حسابك في Pindo Future نهائياً؟\n\n'
              '• تفقد كل اشتراكاتك ورصيد حصصك.\n'
              '• يُمحى سجل حضورك ورسائلك وارتباط وليّك بك.\n'
              '• تخرج من كل أجهزتك.\n\n'
              'لا يمكن التراجع بعد الحذف.',
              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.of(ctx).pop(); // Dismiss alert dialog
              Navigator.of(context).pop(); // Dismiss bottom sheet
              setState(() => _isDeleting = true);

              final success = await widget.authController.deleteAccount();

              if (success) {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('حُذف حسابك نهائياً. شكراً لاستعمالك Pindo Future.'),
                    backgroundColor: Color(0xFF10B981),
                  ),
                );
              } else {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(widget.authController.errorMessage ?? 'تعذّر حذف الحساب. أعد المحاولة.'),
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                );
              }
            },
            child: const Text('حذف نهائي', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        padding: const EdgeInsets.only(bottom: 24),
        decoration: BoxDecoration(
          color: const Color(0xFF070B14).withValues(alpha: 0.95),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF6366F1).withValues(alpha: 0.20),
              blurRadius: 32,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
            const SizedBox(height: 16),

            // Header Profile Info
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: const Color(0xFF2DD4BF).withValues(alpha: 0.2),
                    child: Text(
                      user.name.isNotEmpty ? user.name[0].toUpperCase() : 'U',
                      style: const TextStyle(color: Color(0xFF2DD4BF), fontWeight: FontWeight.bold, fontSize: 20),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.name,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          user.email,
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2DD4BF).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: const Color(0xFF2DD4BF).withValues(alpha: 0.4)),
                              ),
                              child: Text(
                                _roleLabel(user.role.name),
                                style: const TextStyle(color: Color(0xFF2DD4BF), fontSize: 10, fontWeight: FontWeight.bold),
                              ),
                            ),
                            if (user.teacherId != null) ...[
                              const SizedBox(width: 6),
                              Text(user.teacherId!, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                            ],
                            if (user.studentId != null) ...[
                              const SizedBox(width: 6),
                              Text(user.studentId!, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                            ],
                          ],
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

            const Divider(color: Colors.white12, height: 28),

            // Options List
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  // 1. Privacy Policy & Terms
                  _buildOptionTile(
                    icon: Icons.shield_outlined,
                    iconColor: const Color(0xFF2DD4BF),
                    title: 'الخصوصية وشروط الاستعمال',
                    subtitle: 'كيف نحمي بياناتك وما القواعد',
                    onTap: () {
                      Navigator.of(context).pop();
                      PrivacyPolicyModal.show(context);
                    },
                  ),

                  const SizedBox(height: 8),

                  if (user.role.name != 'admin') ...[
                    _buildOptionTile(
                      icon: Icons.support_agent_rounded,
                      iconColor: const Color(0xFF00E5FF),
                      title: 'رسائلي مع الإدارة',
                      subtitle: 'الدعم والشكاوى والبلاغات وردودها',
                      onTap: () => SupportInboxScreen.open(context, teacher: user.role.name == 'teacher'),
                    ),
                    const SizedBox(height: 8),
                  ],

                  // 2. Report Content (Apple Guideline 1.2 UGC Safety)
                  _buildOptionTile(
                    icon: Icons.flag_outlined,
                    iconColor: const Color(0xFFF59E0B),
                    title: 'إبلاغ عن شخص أو محتوى',
                    subtitle: 'إهانة، محتوى غير لائق، إزعاج أو احتيال',
                    onTap: () => showReportSheet(context),
                  ),

                  const SizedBox(height: 8),

                  // 3. Sign Out
                  _buildOptionTile(
                    icon: Icons.logout_rounded,
                    iconColor: const Color(0xFF94A3B8),
                    title: 'تسجيل الخروج',
                    subtitle: 'الخروج من هذا الجهاز',
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.authController.logout();
                    },
                  ),

                  const SizedBox(height: 8),

                  // 4. Delete Account (Apple Guideline 5.1.1(v) Compliance)
                  _buildOptionTile(
                    icon: Icons.delete_forever_rounded,
                    iconColor: const Color(0xFFEF4444),
                    title: 'حذف الحساب',
                    subtitle: 'محو بياناتك وسجلك نهائياً',
                    isDestructive: true,
                    onTap: _showDeleteAccountConfirmation,
                  ),
                ],
              ),
            ),

            if (_isDeleting) ...[
              const SizedBox(height: 16),
              const CircularProgressIndicator(color: Color(0xFFEF4444)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOptionTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isDestructive
              ? const Color(0xFFEF4444).withValues(alpha: 0.08)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDestructive
                ? const Color(0xFFEF4444).withValues(alpha: 0.3)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: isDestructive ? const Color(0xFFFCA5A5) : Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white38, size: 20),
          ],
        ),
      ),
    );
  }
}
