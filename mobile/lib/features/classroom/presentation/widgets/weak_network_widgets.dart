import 'package:flutter/material.dart';

const _accent = Color(0xFF00E5FF);

/// Shown while the app brings someone back by itself after the connection was cut off.
class RejoiningView extends StatelessWidget {
  final bool isTeacher;
  final VoidCallback onLeave;

  const RejoiningView({super.key, required this.isTeacher, required this.onLeave});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: _accent),
            const SizedBox(height: 20),
            const Text(
              'انقطع الإنترنت، نُعيدك إلى الحصة تلقائياً',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              isTeacher
                  ? 'لا تغلق التطبيق. السبورة والمحادثة محفوظتان، ومايكك وكاميرتك يعودان كما كانا. إن كنت تشارك شاشتك فأعد مشاركتها بعد الرجوع.'
                  : 'لا تغلق التطبيق. السبورة والمحادثة محفوظتان، ولن تُحسب عليك حصة أخرى.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.6),
            ),
            const SizedBox(height: 20),
            OutlinedButton(
              key: const Key('rejoin-leave'),
              onPressed: onLeave,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white24),
              ),
              child: const Text('مغادرة الحصة'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Takes the place of the video when the student follows with the voice only.
class VoiceOnlyStage extends StatelessWidget {
  /// The app chose it because the line is weak; otherwise the student did.
  final bool automatic;
  final VoidCallback onResumeVideo;
  final BorderRadius borderRadius;

  const VoiceOnlyStage({
    super.key,
    required this.automatic,
    required this.onResumeVideo,
    this.borderRadius = BorderRadius.zero,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: borderRadius),
      alignment: Alignment.center,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.graphic_eq_rounded, size: 44, color: _accent),
            const SizedBox(height: 12),
            Text(
              automatic ? 'إنترنتك ضعيف الآن، فأوقفنا الفيديو ليبقى صوت الأستاذ واضحاً' : 'أنت تتابع بالصوت والسبورة فقط',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold, height: 1.5),
            ),
            const SizedBox(height: 6),
            Text(
              automatic
                  ? 'يعود الفيديو وحده حين يتحسن الاتصال.'
                  : 'هذا الوضع يستهلك أقل قدر من الإنترنت.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('voice-only-resume'),
              onPressed: onResumeVideo,
              icon: const Icon(Icons.videocam_rounded, size: 18),
              label: const Text('إرجاع الفيديو الآن'),
              style: OutlinedButton.styleFrom(
                foregroundColor: _accent,
                side: BorderSide(color: _accent.withValues(alpha: 0.6)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small note over the whiteboard or the lighter video. Tapping it asks for the full video.
class WeakNetworkChip extends StatelessWidget {
  final bool voiceOnly;
  final VoidCallback onResumeVideo;

  const WeakNetworkChip({super.key, required this.voiceOnly, required this.onResumeVideo});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'إرجاع الفيديو الكامل',
      child: Material(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onResumeVideo,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  voiceOnly ? Icons.graphic_eq_rounded : Icons.network_check_rounded,
                  size: 15,
                  color: const Color(0xFFFBBF24),
                ),
                const SizedBox(width: 6),
                Text(
                  voiceOnly ? 'صوت وسبورة فقط' : 'إنترنت ضعيف: فيديو مخفف',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
