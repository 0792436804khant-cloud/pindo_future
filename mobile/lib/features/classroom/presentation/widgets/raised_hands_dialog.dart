import 'package:flutter/material.dart';

import '../../domain/entities/hand_raise_request.dart';
import '../../domain/entities/speaking_mode_state.dart';
import '../controllers/speaking_mode_controller.dart';

/// The teacher's queue of raised hands. With speaking mode on, a hand can be answered by opening
/// that student's microphone, which also lowers the hand.
class RaisedHandsDialog extends StatelessWidget {
  /// Rebuilds the queue when hands go up or down.
  final Listenable listenable;
  final List<HandRaiseRequest> Function() raisedHands;
  final void Function(String participantIdentity) onLowerHand;

  /// Null when this account cannot open students' microphones.
  final SpeakingModeController? speaking;

  const RaisedHandsDialog({
    super.key,
    required this.listenable,
    required this.raisedHands,
    required this.onLowerHand,
    this.speaking,
  });

  Future<void> _openMic(BuildContext context, HandRaiseRequest request) async {
    final speaking = this.speaking;
    if (speaking == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final error = await speaking.toggle(request.participantIdentity);
    if (error == null) {
      onLowerHand(request.participantIdentity);
      return;
    }
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(error), duration: const Duration(seconds: 3)));
  }

  @override
  Widget build(BuildContext context) {
    final speaking = this.speaking;
    return Dialog(
      backgroundColor: const Color(0xFF1E293B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListenableBuilder(
        listenable: Listenable.merge([listenable, if (speaking != null) speaking]),
        builder: (context, _) {
          final hands = raisedHands();
          final canOpenMics = speaking != null && speaking.isAvailable && speaking.isEnabled;
          return Container(
            width: 380,
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.front_hand, color: Color(0xFFF59E0B), size: 24),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'الأيدي المرفوعة',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    if (speaking != null && speaking.isAvailable)
                      Text(
                        '${speaking.openCount}/${speaking.maxOpenMics}',
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    IconButton(
                      tooltip: 'إغلاق',
                      icon: const Icon(Icons.close, color: Colors.white60, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  hands.isEmpty ? 'لا أحد يطلب الكلام الآن' : '${hands.length} تلميذ يطلب الكلام',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
                const SizedBox(height: 14),
                const Divider(color: Color(0xFF334155), height: 1),
                const SizedBox(height: 12),
                if (hands.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Icon(Icons.check_circle_outline, color: Color(0xFF10B981), size: 36),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: hands.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) => _tile(context, hands[index], canOpenMics),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, HandRaiseRequest request, bool canOpenMics) {
    final speaking = this.speaking;
    final id = studentIdFromIdentity(request.participantIdentity);
    final pending = speaking != null && id != null && speaking.isPending(id);
    final granted = speaking?.isGranted(request.participantIdentity) ?? false;
    final full = speaking?.isFull ?? false;
    final time =
        '${request.timestamp.hour.toString().padLeft(2, '0')}:${request.timestamp.minute.toString().padLeft(2, '0')}';

    return Container(
      key: Key('hand-${request.participantIdentity}'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.2),
            child: Text(
              request.participantName.isNotEmpty ? request.participantName.characters.first : '?',
              style: const TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  request.participantName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                Text('رفع يده عند $time', style: const TextStyle(color: Colors.white38, fontSize: 10)),
              ],
            ),
          ),
          if (canOpenMics && id != null && !granted) ...[
            if (pending)
              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Tooltip(
                message: full ? 'بلغت الحد الأقصى. أغلق مايكاً أولاً.' : '',
                child: TextButton.icon(
                  key: Key('hand-open-mic-${request.participantIdentity}'),
                  onPressed: full ? null : () => _openMic(context, request),
                  icon: const Icon(Icons.mic, size: 14),
                  label: const Text('فتح المايك', style: TextStyle(fontSize: 11)),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: const Color(0xFF10B981),
                    disabledForegroundColor: Colors.white38,
                    disabledBackgroundColor: const Color(0xFF334155),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                ),
              ),
            const SizedBox(width: 6),
          ],
          TextButton(
            key: Key('hand-lower-${request.participantIdentity}'),
            onPressed: () => onLowerHand(request.participantIdentity),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white70,
              backgroundColor: const Color(0xFF334155),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            child: const Text('خفض اليد', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }
}
