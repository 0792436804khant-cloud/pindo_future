import 'package:flutter/material.dart';

import '../../domain/entities/hand_raise_request.dart';

const _amber = Color(0xFFF59E0B);
const _green = Color(0xFF10B981);

/// Tells the teacher, above everything else on the class screen, who asks to speak.
class RaisedHandBanner extends StatelessWidget {
  /// Newest last, never empty.
  final List<HandRaiseRequest> hands;

  /// Opens the newest student's microphone. Null when that is not possible now.
  final VoidCallback? onOpenMic;
  final bool busy;
  final VoidCallback onShowAll;
  final VoidCallback onDismiss;

  const RaisedHandBanner({
    super.key,
    required this.hands,
    required this.onShowAll,
    required this.onDismiss,
    this.onOpenMic,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final newest = hands.last.participantName;
    final others = hands.length - 1;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: Colors.transparent,
        child: Container(
          key: const Key('raised-hand-banner'),
          constraints: const BoxConstraints(maxWidth: 440),
          padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 4, 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1F1605),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _amber, width: 2),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.front_hand, color: _amber, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      others == 0 ? '$newest يطلب الكلام' : '$newest يطلب الكلام، ومعه $others في الانتظار',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                  IconButton(
                    tooltip: 'لاحقاً',
                    onPressed: onDismiss,
                    icon: const Icon(Icons.close, color: Colors.white60, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: Row(
                  children: [
                    if (onOpenMic != null || busy) ...[
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('raised-hand-open-mic'),
                          onPressed: busy ? null : onOpenMic,
                          icon: const Icon(Icons.mic, size: 18),
                          label: const Text('افتح المايك'),
                          style: FilledButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('raised-hand-show-all'),
                        onPressed: onShowAll,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _amber,
                          side: const BorderSide(color: _amber),
                        ),
                        child: const Text('الطلبات'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
