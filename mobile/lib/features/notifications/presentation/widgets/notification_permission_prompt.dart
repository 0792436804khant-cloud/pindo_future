import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/notifications/permission/notification_permission_controller.dart';

const Color _cyan = Color(0xFF22D3EE);
const Color _panel = Color(0xFF111827);

/// Explains and enables browser notifications in as few taps as the browser allows:
/// one tap when it can still ask, the exact steps for this browser when they are blocked,
/// and the home-screen steps on iPhone. It follows the permission live, so enabling it in
/// the browser's settings is picked up without reloading.
class NotificationPermissionDialog extends StatefulWidget {
  const NotificationPermissionDialog({super.key, required this.controller});

  final NotificationPermissionController controller;

  /// True while the dialog is on screen (it then announces "enabled" itself).
  static bool get isOpen => _openCount > 0;
  static int _openCount = 0;

  static Future<void> show(BuildContext context, NotificationPermissionController controller) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => NotificationPermissionDialog(controller: controller),
    );
  }

  @override
  State<NotificationPermissionDialog> createState() => _NotificationPermissionDialogState();
}

class _NotificationPermissionDialogState extends State<NotificationPermissionDialog> {
  bool _requesting = false;
  Timer? _closeTimer;

  NotificationPermissionController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    NotificationPermissionDialog._openCount++;
    c.addListener(_onChanged);
    c.refresh();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
    if (c.isEnabled && _closeTimer == null) {
      _closeTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    NotificationPermissionDialog._openCount--;
    c.removeListener(_onChanged);
    super.dispose();
  }

  Future<void> _enable() async {
    setState(() => _requesting = true);
    await c.request();
    if (mounted) setState(() => _requesting = false);
  }

  void _later() {
    if (!c.isEnabled) c.snooze();
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color iconColor, String title, String body, List<String> steps) = switch (c.status) {
      NotificationPermissionStatus.enabled => (
          Icons.notifications_active_rounded,
          const Color(0xFF34D399),
          'تم تفعيل الإشعارات ✓',
          'سيصلك تنبيه لحظة بدء الحصة المباشرة، حتى والتطبيق مغلق.',
          const <String>[],
        ),
      NotificationPermissionStatus.askable => (
          Icons.notifications_none_rounded,
          _cyan,
          'فعّل الإشعارات',
          'ليصلك تنبيه لحظة بدء الحصة المباشرة، وعند تغيير المواعيد وتأكيد الدفع، حتى والتطبيق مغلق. '
              'اضغط الزر ثم اختر «سماح».',
          const <String>[],
        ),
      NotificationPermissionStatus.blocked => (
          Icons.notifications_off_outlined,
          const Color(0xFFFBBF24),
          'الإشعارات محظورة في هذا المتصفح',
          'بعد الحظر لا يستطيع أي موقع طلب الإذن من جديد، لكن رفعه يأخذ ثوانٍ:',
          c.unblockSteps,
        ),
      NotificationPermissionStatus.needsHomeScreen => (
          Icons.add_to_home_screen_rounded,
          _cyan,
          'الإشعارات على الآيفون',
          'يسمح الآيفون بالإشعارات للتطبيقات المضافة إلى الشاشة الرئيسية فقط:',
          NotificationPermissionController.homeScreenSteps,
        ),
      NotificationPermissionStatus.unavailable => (
          Icons.notifications_off_outlined,
          Colors.white54,
          'الإشعارات غير مدعومة هنا',
          c.isAppleMobile
              ? 'حدّث الآيفون إلى iOS 16.4 أو أحدث من «الإعدادات» ثم «عام» ثم «تحديث البرامج»، لتصلك الإشعارات.'
              : 'هذا المتصفح لا يدعم الإشعارات. استعمل Chrome أو Edge أو Firefox، أو تطبيق الأندرويد.',
          const <String>[],
        ),
    };

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: _panel,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: iconColor.withValues(alpha: 0.35)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: iconColor.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(color: iconColor.withValues(alpha: 0.4)),
                    ),
                    child: Icon(icon, color: iconColor, size: 28),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.6),
                ),
                if (steps.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  for (var i = 0; i < steps.length; i++) _Step(number: i + 1, text: steps[i]),
                ],
                if (c.status == NotificationPermissionStatus.blocked) ...[
                  const SizedBox(height: 6),
                  const Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: _cyan),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'بانتظار السماح… يتم التفعيل تلقائياً دون إعادة تحميل الصفحة.',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                if (c.status == NotificationPermissionStatus.askable)
                  FilledButton.icon(
                    key: const ValueKey('enable_notifications_button'),
                    onPressed: _requesting ? null : _enable,
                    icon: const Icon(Icons.notifications_active_rounded, size: 20),
                    label: Text(_requesting ? 'اختر «سماح» في نافذة المتصفح…' : 'تفعيل الإشعارات'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _cyan,
                      foregroundColor: const Color(0xFF0F172A),
                      minimumSize: const Size.fromHeight(50),
                      textStyle: const TextStyle(fontFamilyFallback: AppTheme.arabicFontFallback, fontSize: 15, fontWeight: FontWeight.w800),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                TextButton(
                  onPressed: _later,
                  child: Text(
                    c.isEnabled || c.status == NotificationPermissionStatus.unavailable ? 'تم' : 'ليس الآن',
                    style: const TextStyle(color: Colors.white60, fontSize: 13.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: _cyan.withValues(alpha: 0.16), shape: BoxShape.circle),
            child: Text('$number', style: const TextStyle(color: _cyan, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.5)),
          ),
        ],
      ),
    );
  }
}

/// Compact status row for the notification center: one tap to enable when possible,
/// otherwise opens the dialog with the steps.
class NotificationPermissionTile extends StatelessWidget {
  const NotificationPermissionTile({super.key, required this.controller});

  final NotificationPermissionController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.needsAction) return const SizedBox.shrink();
        final askable = controller.status == NotificationPermissionStatus.askable;
        final message = switch (controller.status) {
          NotificationPermissionStatus.askable => 'إشعارات المتصفح غير مفعّلة.',
          NotificationPermissionStatus.blocked => 'الإشعارات محظورة في هذا المتصفح.',
          _ => 'أضف التطبيق للشاشة الرئيسية لتصلك الإشعارات.',
        };
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Container(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 6, 6),
            decoration: BoxDecoration(
              color: const Color(0x1AFBBF24),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0x55FBBF24)),
            ),
            child: Row(
              children: [
                const Icon(Icons.notifications_off_outlined, color: Color(0xFFFBBF24), size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(message, style: const TextStyle(color: Colors.white, fontSize: 12.5))),
                TextButton(
                  key: const ValueKey('notification_permission_tile_action'),
                  onPressed: () => askable
                      ? controller.request()
                      : NotificationPermissionDialog.show(context, controller),
                  child: Text(
                    askable ? 'تفعيل' : 'كيف أفعّلها؟',
                    style: const TextStyle(color: _cyan, fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
