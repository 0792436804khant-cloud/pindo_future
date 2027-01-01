import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/core/notifications/permission/notification_permission_controller.dart';
import 'package:pindo_future_mobile/features/notifications/data/models/app_notification_model.dart';

import 'notification_permission_prompt.dart';

/// The notification center shared by students, parents and teachers: live list, swipe to
/// dismiss, tap to open, "mark all read" and "clear read".
class NotificationCenterSheet extends StatelessWidget {
  final NotificationCenter center;

  /// Browser notification permission; injected in tests, the shared instance on the web.
  final NotificationPermissionController? permissionController;

  const NotificationCenterSheet({super.key, required this.center, this.permissionController});

  static Future<void> show(BuildContext context, NotificationCenter center) {
    // Opening the center is the moment to get the exact server state (retired rows disappear).
    center.sync(full: true, ring: false);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => NotificationCenterSheet(center: center),
    );
  }

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _neonRed = Color(0xFFEF4444);

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A).withValues(alpha: 0.96),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 1.2),
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
              child: ListenableBuilder(
                listenable: center,
                builder: (context, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _header(context),
                    if (kIsWeb || permissionController != null)
                      NotificationPermissionTile(
                        controller: permissionController ?? NotificationPermissionController.instance,
                      ),
                    const SizedBox(height: 10),
                    const Divider(color: Colors.white12, height: 1),
                    const SizedBox(height: 10),
                    Flexible(child: _list(context)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final hasRead = center.items.any((n) => n.isRead);
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _electricPurple.withValues(alpha: 0.20),
            shape: BoxShape.circle,
            border: Border.all(color: _electricPurple.withValues(alpha: 0.50)),
          ),
          child: const Icon(Icons.notifications_active_rounded, color: _brightCyan, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'الإشعارات',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
              Text(
                center.unreadCount > 0 ? '${center.unreadCount} غير مقروء' : 'لا جديد',
                style: const TextStyle(color: Colors.white54, fontSize: 11.5),
              ),
            ],
          ),
        ),
        if (center.unreadCount > 0)
          TextButton(
            onPressed: center.markAllRead,
            child: const Text('قراءة الكل', style: TextStyle(color: _brightCyan, fontSize: 12)),
          ),
        if (hasRead)
          IconButton(
            tooltip: 'مسح المقروءة',
            icon: const Icon(Icons.delete_sweep_outlined, color: Colors.white60, size: 20),
            onPressed: center.clearRead,
          ),
        IconButton(
          tooltip: 'إغلاق',
          icon: const Icon(Icons.close, color: Colors.white60, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _list(BuildContext context) {
    final items = center.items;
    if (items.isEmpty) {
      if (center.isLoading) {
        return const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator(color: _brightCyan, strokeWidth: 2)),
        );
      }
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.notifications_none_rounded, color: Colors.white24, size: 48),
            SizedBox(height: 10),
            Text('لا توجد إشعارات حالياً', style: TextStyle(color: Colors.white54, fontSize: 13)),
          ],
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = items[index];
        return Dismissible(
          key: ValueKey('notification_${item.id}'),
          background: _dismissBackground(Alignment.centerRight),
          secondaryBackground: _dismissBackground(Alignment.centerLeft),
          onDismissed: (_) => center.dismiss(item.id),
          child: NotificationTile(
            item: item,
            onTap: () {
              center.markRead(item.id);
              final handler = center.openHandler;
              if (handler != null &&
                  ((item.channel == 'live' && item.data['session_id'] != null) ||
                      (item.type == 'support_case' && item.data['case_id'] != null) ||
                      item.type == 'cohort_join_requested' ||
                      (item.data['action'] == 'renew' && item.data['cohort_id'] != null) ||
                      (item.type == 'teacher_new_cohort' && item.data['teacher_id'] != null))) {
                Navigator.of(context).pop();
                handler({...item.data, 'type': item.type, 'channel': item.channel, 'notification_id': item.id});
              }
            },
          ),
        );
      },
    );
  }

  Widget _dismissBackground(Alignment alignment) {
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: _neonRed.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Icon(Icons.delete_outline_rounded, color: _neonRed, size: 20),
    );
  }
}

class NotificationTile extends StatelessWidget {
  final AppNotificationModel item;
  final VoidCallback? onTap;

  const NotificationTile({super.key, required this.item, this.onTap});

  static const Color _brightCyan = Color(0xFF00E5FF);

  @override
  Widget build(BuildContext context) {
    final accent = _accentFor(item);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: item.isRead ? Colors.white.withValues(alpha: 0.04) : _brightCyan.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: item.isRead ? Colors.white.withValues(alpha: 0.08) : _brightCyan.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_iconFor(item), color: accent, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: item.isRead ? FontWeight.w600 : FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(item.timeAgo, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                        if (!item.isRead) ...[
                          const SizedBox(width: 6),
                          Container(
                            margin: const EdgeInsets.only(top: 4),
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(color: _brightCyan, shape: BoxShape.circle),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(item.body, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Color _accentFor(AppNotificationModel n) {
    if (n.channel == 'live') return const Color(0xFFEF4444);
    if (n.type.contains('cancel')) return const Color(0xFFF59E0B);
    if (n.channel == 'sessions') return const Color(0xFF00E5FF);
    if (n.type.contains('payment') || n.type.contains('billing') || n.type.contains('subscription')) {
      return const Color(0xFF10B981);
    }
    return const Color(0xFF7C4DFF);
  }

  static IconData _iconFor(AppNotificationModel n) {
    if (n.channel == 'live') return Icons.sensors_rounded;
    if (n.type.contains('cancel')) return Icons.event_busy_rounded;
    if (n.type.contains('reschedul')) return Icons.update_rounded;
    if (n.channel == 'sessions') return Icons.alarm_rounded;
    if (n.type.contains('payment') || n.type.contains('billing') || n.type.contains('subscription')) {
      return Icons.receipt_long_rounded;
    }
    if (n.type == 'teacher_new_cohort') return Icons.group_add_rounded;
    if (n.type.startsWith('cohort_join') || n.type.startsWith('cohort_free')) return Icons.volunteer_activism_rounded;
    if (n.type.startsWith('support_case')) return Icons.support_agent_rounded;
    if (n.type.contains('library') || n.type.contains('book')) return Icons.menu_book_rounded;
    return Icons.notifications_rounded;
  }
}
