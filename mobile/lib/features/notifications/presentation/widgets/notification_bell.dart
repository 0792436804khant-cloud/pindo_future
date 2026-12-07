import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';

import 'notification_center_sheet.dart';

/// Bell with a live unread counter; opens the shared notification center.
class NotificationBell extends StatelessWidget {
  /// Builds the bell's look (each dashboard keeps its own header button style).
  final Widget Function(BuildContext context, Widget badgedIcon, VoidCallback? onPressed)? frameBuilder;
  final double iconSize;

  const NotificationBell({super.key, this.frameBuilder, this.iconSize = 21});

  static const Color _badgeColor = Color(0xFFEF4444);

  @override
  Widget build(BuildContext context) {
    final center = NotificationCenter.instance;
    if (center == null) {
      return _frame(context, Icon(Icons.notifications_outlined, color: Colors.white70, size: iconSize), null);
    }
    return ListenableBuilder(
      listenable: center,
      builder: (context, _) {
        final count = center.unreadCount;
        final icon = Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(
              count > 0 ? Icons.notifications_active_rounded : Icons.notifications_outlined,
              color: count > 0 ? Colors.white : Colors.white70,
              size: iconSize,
            ),
            if (count > 0)
              PositionedDirectional(
                top: -6,
                end: -8,
                child: Container(
                  key: const ValueKey('notification_badge'),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  decoration: BoxDecoration(
                    color: _badgeColor,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0xFF0F172A), width: 1.2),
                  ),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold, height: 1.2),
                  ),
                ),
              ),
          ],
        );
        return _frame(context, icon, () => NotificationCenterSheet.show(context, center));
      },
    );
  }

  Widget _frame(BuildContext context, Widget icon, VoidCallback? onPressed) {
    if (frameBuilder != null) {
      return frameBuilder!(context, icon, onPressed);
    }
    return IconButton(tooltip: 'الإشعارات والتنبيهات', icon: icon, onPressed: onPressed);
  }
}
