import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'web_handoff_service.dart';
import 'web_subscription_intent.dart';

const Color _cyan = Color(0xFF00E5FF);
const Color _green = Color(0xFF10B981);
const Color _panel = Color(0xFF0F172A);

/// Google Play app: "انضم معنا" opens the website, signed in, on the chosen subscription.
class JoinOnWebFlow {
  JoinOnWebFlow._();

  static Future<void> start(BuildContext context, WebSubscriptionIntent intent) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.maybeOf(context);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator(color: _cyan)),
      ),
    );

    final error = await WebHandoffService.instance.continueOnWeb(intent);
    if (navigator.mounted) navigator.pop();

    if (error != null) {
      messenger?.showSnackBar(SnackBar(
        content: Text(error, textDirection: TextDirection.rtl),
        backgroundColor: const Color(0xFFB91C1C),
      ));
    }
  }
}

/// Website, after the receipt was sent from a Google Play hand-off: one tap back to the app.
class ReturnToAppDialog extends StatelessWidget {
  final int reviewEtaHours;
  final int? cohortId;

  const ReturnToAppDialog({super.key, required this.reviewEtaHours, this.cohortId});

  static Future<void> show(BuildContext context, {required int reviewEtaHours, int? cohortId}) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => ReturnToAppDialog(reviewEtaHours: reviewEtaHours, cohortId: cohortId),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: _panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _green, width: 1.5),
        ),
        title: const Row(
          children: [
            Icon(Icons.verified, color: Color(0xFF34D399), size: 28),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'وصلنا طلبك بنجاح 🎉',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'سيتم انضمامك إلى الفوج ${reviewEtaPhrase(reviewEtaHours)} على الأكثر بعد تأكيد الوصل. '
          'ارجع الآن إلى التطبيق، وستصلك رسالة فور القبول.',
          style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.5),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              key: const ValueKey('return_to_app_button'),
              onPressed: () {
                launchUrl(
                  WebHandoffService.returnToAppUri(reviewEtaHours: reviewEtaHours, cohortId: cohortId),
                  webOnlyWindowName: '_self',
                );
              },
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                backgroundColor: _cyan,
                foregroundColor: const Color(0xFF070B14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.phone_android_rounded),
              label: const Text('العودة إلى التطبيق', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('البقاء في الموقع', style: TextStyle(color: Colors.white54)),
          ),
        ],
      ),
    );
  }
}

/// Google Play app, back from the website: the student is told when they will join the cohort.
class PaymentSubmittedDialog extends StatelessWidget {
  final int reviewEtaHours;

  const PaymentSubmittedDialog({super.key, required this.reviewEtaHours});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: _panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _cyan, width: 1.5),
        ),
        title: const Row(
          children: [
            Icon(Icons.hourglass_top_rounded, color: _cyan, size: 28),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'مرحبًا بك معنا! 🎓',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'سيتم انضمامك إلى الفوج عن قريب، ${reviewEtaPhrase(reviewEtaHours)} على الأكثر. '
          'فريقنا يتحقق الآن من طلبك، وفور القبول تُفتح لك الحصص والمكتبة حسب اشتراكك وتصلك رسالة.',
          style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.6),
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: _cyan,
                foregroundColor: const Color(0xFF070B14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('حسنًا', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Google Play app: listens for `pindofuture://payment-submitted` (sent by the website after the
/// receipt) and shows the waiting message.
class AppReturnLinkListener {
  AppReturnLinkListener._();

  static const MethodChannel _channel = MethodChannel('pindo_future/app_links');

  static void start(GlobalKey<NavigatorState> navigatorKey) {
    if (!WebHandoffService.joinsOnWeb) return;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') _handle(call.arguments?.toString(), navigatorKey);
    });

    // The app may have been started by the link itself.
    _channel.invokeMethod<String>('initialLink').then((link) => _handle(link, navigatorKey)).catchError((_) => null);
  }

  static void _handle(String? link, GlobalKey<NavigatorState> navigatorKey) {
    final uri = link == null ? null : Uri.tryParse(link);
    if (uri == null || uri.scheme != WebHandoffService.returnScheme || uri.host != WebHandoffService.returnHost) {
      return;
    }
    final eta = int.tryParse(uri.queryParameters['eta'] ?? '') ?? WebHandoffService.instance.reviewEtaHours;

    void present([int attempt = 0]) {
      final context = navigatorKey.currentContext;
      if (context == null) {
        // Still on the splash screen: try again shortly.
        if (attempt < 20) Future.delayed(const Duration(milliseconds: 500), () => present(attempt + 1));
        return;
      }
      showDialog<void>(context: context, builder: (_) => PaymentSubmittedDialog(reviewEtaHours: eta));
    }

    present();
  }
}
