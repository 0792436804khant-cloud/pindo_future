import 'package:flutter/material.dart';

const _green = Color(0xFF10B981);
const _red = Color(0xFFEF4444);

/// Shown to a student once the teacher opens their microphone, until they turn it on or close it.
/// The student decides when to speak: nothing is sent before they press the button.
class SpeakingGrantBanner extends StatelessWidget {
  final bool recorded;
  final bool busy;
  final VoidCallback onTurnOn;
  final VoidCallback onDismiss;

  const SpeakingGrantBanner({
    super.key,
    required this.recorded,
    required this.onTurnOn,
    required this.onDismiss,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        key: const Key('speaking-grant-banner'),
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A).withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _green, width: 1.4),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 14)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.record_voice_over_rounded, color: _green, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'سمح لك الأستاذ بالكلام',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                IconButton(
                  tooltip: 'لاحقاً',
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close, color: Colors.white54, size: 18),
                ),
              ],
            ),
            const _Tip(icon: Icons.headphones_rounded, text: 'ضع سماعات الأذن حتى لا يرجع صوت الحصة إلى مايكك.'),
            if (recorded)
              const _Tip(icon: Icons.fiber_manual_record, color: _red, text: 'الحصة مسجلة: صوتك سيدخل التسجيل.'),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('speaking-turn-on'),
                onPressed: busy ? null : onTurnOn,
                icon: busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.mic),
                label: const Text('تشغيل المايك'),
                style: FilledButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _Tip({required this.icon, required this.text, this.color = Colors.white60});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 14),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: const TextStyle(color: Colors.white70, fontSize: 12))),
        ],
      ),
    );
  }
}

/// Who is speaking right now, for everyone in the class.
class SpeakersNowChip extends StatelessWidget {
  final List<String> names;

  const SpeakersNowChip({super.key, required this.names});

  static String label(List<String> names) {
    if (names.length <= 3) return names.join('، ');
    return '${names.take(3).join('، ')} و${names.length - 3} آخرين';
  }

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('speakers-now'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _green),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.graphic_eq_rounded, color: _green, size: 15),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              'يتكلم: ${label(names)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// «هذه الحصة مسجلة»: shown to everyone while the class is recorded.
class RecordedClassBadge extends StatelessWidget {
  const RecordedClassBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('recorded-class-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: _red.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.fiber_manual_record, color: Colors.white, size: 10),
          SizedBox(width: 4),
          Text('هذه الحصة مسجلة', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
