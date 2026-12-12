import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import 'android_update_checker.dart';
import 'app_update_service.dart';

/// Shows a small banner above every screen when an update waits for the user:
/// - web: a new build is out while a live class / exam holds the automatic reload, or the
///   browser kept the old files after the automatic reload;
/// - Android: a newer APK is published on the website.
class AppUpdateOverlay extends StatelessWidget {
  const AppUpdateOverlay({
    super.key,
    required this.child,
    AppUpdateService? webUpdates,
    AndroidUpdateChecker? androidUpdates,
  })  : _webUpdates = webUpdates,
        _androidUpdates = androidUpdates;

  final Widget child;
  final AppUpdateService? _webUpdates;
  final AndroidUpdateChecker? _androidUpdates;

  @override
  Widget build(BuildContext context) {
    final web = _webUpdates ?? AppUpdateService.instance;
    final android = _androidUpdates ?? AndroidUpdateChecker.instance;
    return Stack(
      children: [
        child,
        ListenableBuilder(
          listenable: Listenable.merge([web, android]),
          builder: (context, _) {
            final Widget? banner;
            if (web.showBanner) {
              banner = _UpdateBanner(
                key: const ValueKey('web_update_banner'),
                icon: Icons.system_update_alt_rounded,
                message: web.isHeld && !web.automaticReloadFailed
                    ? 'نسخة جديدة من التطبيق جاهزة، وستُطبَّق تلقائياً بعد انتهاء الحصة.'
                    : 'نسخة جديدة من التطبيق متاحة.',
                actionLabel: 'تحديث الآن',
                onAction: web.applyNow,
              );
            } else if (android.available != null) {
              final release = android.available!;
              final details = [
                if (release.versionName.isNotEmpty) 'v${release.versionName}',
                if (release.sizeMb != null) '${release.sizeMb!.toStringAsFixed(1)} MB',
              ].join(' • ');
              banner = _UpdateBanner(
                key: const ValueKey('android_update_banner'),
                icon: Icons.android_rounded,
                message: details.isEmpty
                    ? 'نسخة جديدة من تطبيق الأندرويد متاحة.'
                    : 'نسخة جديدة من تطبيق الأندرويد متاحة ($details).',
                actionLabel: 'تحميل التحديث',
                onAction: () => launchUrl(Uri.parse(release.downloadUrl), mode: LaunchMode.externalApplication),
                onClose: android.dismiss,
              );
            } else {
              banner = null;
            }
            if (banner == null) return const SizedBox.shrink();
            return Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(bottom: false, child: banner),
            );
          },
        ),
      ],
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({
    super.key,
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.onClose,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Material(
              color: const Color(0xFF1E1B4B),
              elevation: 8,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0x6622D3EE)),
                ),
                child: Row(
                  children: [
                    Icon(icon, color: const Color(0xFF22D3EE), size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        message,
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: onAction,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF22D3EE),
                        foregroundColor: const Color(0xFF0F172A),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        textStyle: const TextStyle(fontFamilyFallback: AppTheme.arabicFontFallback, fontSize: 12.5, fontWeight: FontWeight.w800),
                      ),
                      child: Text(actionLabel),
                    ),
                    if (onClose != null)
                      IconButton(
                        tooltip: 'لاحقاً',
                        onPressed: onClose,
                        icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
