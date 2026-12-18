import 'package:flutter/material.dart';

/// Small shared pieces for the institution screens (dark theme of the app).
class InstitutionUi {
  static const bg = Color(0xFF070B14);

  /// Slightly see-through so the animated backdrop shows behind the cards.
  static const card = Color(0xE8111827);
  static const accent = Color(0xFF2DD4BF);
  static const muted = TextStyle(
      color: Colors.white70, fontSize: 12, height: 1.5, shadows: [Shadow(color: Colors.black, blurRadius: 6)]);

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

  /// The institution's specialties as bright tags, each with its own colour.
  static Widget specialties(List<String> items, {Key? key}) => Wrap(
        key: key,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var i = 0; i < items.length; i++)
            Container(
              key: Key('specialty_$i'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _tagColors[i % _tagColors.length].withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _tagColors[i % _tagColors.length].withValues(alpha: 0.45)),
              ),
              child: Text(items[i],
                  style:
                      TextStyle(color: _tagColors[i % _tagColors.length], fontSize: 12.5, fontWeight: FontWeight.w700)),
            ),
        ],
      );

  static const _tagColors = [
    Color(0xFF2DD4BF),
    Color(0xFF38BDF8),
    Color(0xFFFBBF24),
    Color(0xFFF472B6),
    Color(0xFFA78BFA),
    Color(0xFF4ADE80),
    Color(0xFFFB923C),
  ];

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

  /// An empty state with a small illustration of the branch above the text.
  static Widget empty(String text, {String art = 'assets/images/languages/language_lineart.webp'}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Opacity(
              opacity: 0.85,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(art, height: 90, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
              ),
            ),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: muted),
          ]),
        ),
      );

  /// Asks for a written reason (reject, suspend). Returns null when cancelled.
  static Future<String?> askReason(BuildContext context, {required String title, String hint = 'السبب'}) {
    return showDialog<String>(context: context, builder: (_) => _ReasonDialog(title: title, hint: hint));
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
            FilledButton(
                key: const Key('confirm_ok'), onPressed: () => Navigator.pop(ctx, true), child: const Text('نعم')),
          ],
        ),
      ),
    );
    return ok == true;
  }
}

/// Owns its text controller so it lives until the dialog's closing animation ends.
class _ReasonDialog extends StatefulWidget {
  final String title;
  final String hint;

  const _ReasonDialog({required this.title, required this.hint});

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _controller = TextEditingController();
  bool _tooShort = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(widget.title),
        content: TextField(
          key: const Key('reason_field'),
          controller: _controller,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: widget.hint,
            errorText: _tooShort ? 'اكتب 5 أحرف على الأقل' : null,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(
            key: const Key('reason_confirm'),
            onPressed: () {
              final text = _controller.text.trim();
              if (text.length < 5) {
                setState(() => _tooShort = true);
                return;
              }
              Navigator.pop(context, text);
            },
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
  }
}
