import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_theme.dart';

/// Which device the teacher is on, as far as screen sharing is concerned.
enum ScreenShareDevice { androidBrowser, appleMobileBrowser, otherBrowser }

/// Reads the device from the browser's user agent.
ScreenShareDevice screenShareDeviceFrom(String userAgent) {
  final ua = userAgent;
  if (ua.contains('Android')) return ScreenShareDevice.androidBrowser;
  // iPhone, iPod, and iPads (which report "Macintosh" in desktop mode but have a touch screen).
  if (ua.contains('iPhone') || ua.contains('iPad') || ua.contains('iPod')) {
    return ScreenShareDevice.appleMobileBrowser;
  }
  if (ua.contains('Macintosh') && ua.contains('Mobile/')) return ScreenShareDevice.appleMobileBrowser;
  return ScreenShareDevice.otherBrowser;
}

/// Shown instead of an error when this browser cannot share the screen: says why, and gives the
/// one thing that works on this device (the Android app, or a computer).
class ScreenShareUnavailableDialog extends StatelessWidget {
  const ScreenShareUnavailableDialog({super.key, required this.device, this.onOpenWhiteboard});

  final ScreenShareDevice device;
  final VoidCallback? onOpenWhiteboard;

  static Future<void> show(BuildContext context, {required ScreenShareDevice device, VoidCallback? onOpenWhiteboard}) {
    return showDialog<void>(
      context: context,
      builder: (_) => ScreenShareUnavailableDialog(device: device, onOpenWhiteboard: onOpenWhiteboard),
    );
  }

  static const Color _cyan = Color(0xFF22D3EE);

  @override
  Widget build(BuildContext context) {
    final (String title, String body, List<String> steps) = switch (device) {
      ScreenShareDevice.androidBrowser => (
          'مشاركة الشاشة من الهاتف عبر تطبيق Pindo',
          'متصفحات الهاتف (Chrome وغيره) لا تسمح لأي موقع بمشاركة الشاشة. تطبيق Pindo للأندرويد يشاركها مباشرة:',
          const [
            'حمّل تطبيق Pindo Future وثبّته (زر التحميل أدناه).',
            'سجّل الدخول بنفس الحساب وادخل إلى نفس الحصة.',
            'اضغط «مشاركة الشاشة» ثم «ابدأ الآن».',
          ],
        ),
      ScreenShareDevice.appleMobileBrowser => (
          'مشاركة الشاشة غير متاحة على الآيفون والآيباد',
          'Apple لا تسمح لأي موقع بمشاركة شاشة الآيفون أو الآيباد من المتصفح. لمشاركة الشاشة:',
          const [
            'ادخل إلى نفس الحصة من حاسوب (Windows أو Mac) بمتصفح Chrome أو Edge أو Safari.',
            'أو من هاتف أندرويد عبر تطبيق Pindo Future.',
            'يمكنك البقاء في الحصة من الآيفون للكاميرا والسبورة.',
          ],
        ),
      ScreenShareDevice.otherBrowser => (
          'هذا المتصفح لا يدعم مشاركة الشاشة',
          'افتح الحصة في متصفح حديث على الحاسوب:',
          const [
            'Google Chrome أو Microsoft Edge (الأفضل)، أو Firefox، أو Safari على Mac.',
            'حدّث المتصفح إلى آخر نسخة إن كان قديماً.',
          ],
        ),
    };

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: const Color(0xFF111827),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: _cyan.withValues(alpha: 0.35)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.screen_share_outlined, color: _cyan, size: 34),
                const SizedBox(height: 10),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(body, style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.6)),
                const SizedBox(height: 12),
                for (var i = 0; i < steps.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${i + 1}. ', style: const TextStyle(color: _cyan, fontWeight: FontWeight.w800)),
                        Expanded(
                          child: Text(steps[i], style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.5)),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                if (device == ScreenShareDevice.androidBrowser)
                  FilledButton.icon(
                    key: const ValueKey('download_android_app'),
                    onPressed: () => launchUrl(Uri.base.resolve('/download/android'), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.android_rounded),
                    label: const Text('تحميل تطبيق Pindo للأندرويد'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _cyan,
                      foregroundColor: const Color(0xFF0F172A),
                      minimumSize: const Size.fromHeight(48),
                      textStyle: const TextStyle(fontFamilyFallback: AppTheme.arabicFontFallback, fontWeight: FontWeight.w800),
                    ),
                  ),
                if (onOpenWhiteboard != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        onOpenWhiteboard!();
                      },
                      icon: const Icon(Icons.draw_rounded, color: Colors.white70),
                      label: const Text('اشرح على السبورة بدلاً من ذلك', style: TextStyle(color: Colors.white)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.white24),
                        minimumSize: const Size.fromHeight(44),
                      ),
                    ),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('حسناً', style: TextStyle(color: Colors.white60)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
