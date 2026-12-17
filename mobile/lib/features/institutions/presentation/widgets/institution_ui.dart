import 'package:flutter/material.dart';

/// Small shared pieces for the institution screens (dark theme of the app).
class InstitutionUi {
  static const bg = Color(0xFF070B14);
  static const card = Color(0xFF111827);
  static const accent = Color(0xFF2DD4BF);
  static const muted = TextStyle(color: Colors.white60, fontSize: 12, height: 1.5);

  static Color statusColor(String status) => switch (status) {
        'approved' || 'active' => const Color(0xFF22C55E),
        'rejected' || 'suspended' || 'removed' => const Color(0xFFEF4444),
        _ => const Color(0xFFF59E0B),
      };

  static Widget chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
      );

  static Widget box({required Widget child, Key? key, Color? border}) => Container(
        key: key,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border ?? Colors.white12),
        ),
        child: child,
      );

  static Widget empty(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(child: Text(text, textAlign: TextAlign.center, style: muted)),
      );

  /// Asks for a written reason (reject, suspend). Returns null when cancelled.
  static Future<String?> askReason(BuildContext context, {required String title, String hint = 'السبب'}) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: TextField(
            key: const Key('reason_field'),
            controller: controller,
            maxLines: 3,
            decoration: InputDecoration(hintText: hint),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              key: const Key('reason_confirm'),
              onPressed: () {
                final text = controller.text.trim();
                if (text.length < 5) return;
                Navigator.pop(ctx, text);
              },
              child: const Text('تأكيد'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  static Future<bool> confirm(BuildContext context, String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(key: const Key('confirm_ok'), onPressed: () => Navigator.pop(ctx, true), child: const Text('نعم')),
          ],
        ),
      ),
    );
    return ok == true;
  }
}
