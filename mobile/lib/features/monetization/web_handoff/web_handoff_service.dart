import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/constants/app_distribution.dart';
import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';
import 'web_subscription_intent.dart';

/// Google Play app: subscriptions are finished on the website. The app asks the server for a
/// one-time sign-in code (5 minutes, single use) and opens the web app with it, so the student
/// lands signed in on the very subscription they chose. After sending the receipt the website
/// sends them back to the app (`pindofuture://payment-submitted`).
class WebHandoffService {
  WebHandoffService._();

  static final WebHandoffService instance = WebHandoffService._();

  /// Query parameter that carries the one-time code to the web app.
  static const String queryParameter = 'handoff';

  /// Link the website opens to bring the student back to the app.
  static const String returnScheme = 'pindofuture';
  static const String returnHost = 'payment-submitted';

  /// Last review time announced by the server, in hours.
  int reviewEtaHours = 24;

  /// True in the Google Play app, where payment is never made inside the app.
  static bool get joinsOnWeb => AppDistribution.isPlayStore && !kIsWeb;

  /// "انضم معنا" in the Google Play app, [label] everywhere else.
  static String ctaLabel(String label) => joinsOnWeb ? 'انضم معنا الآن 🚀' : label;

  /// Opens the website, signed in, on [intent]. Returns an Arabic error message, or null on success.
  Future<String?> continueOnWeb(WebSubscriptionIntent intent) async {
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      final response = await ApiClient().post(
        ApiConstants.webHandoffEndpoint,
        body: intent.toJson(),
        token: token,
      ) as Map<String, dynamic>;

      final code = response['code']?.toString() ?? '';
      if (code.isEmpty) return 'تعذّر تجهيز صفحة الانضمام. حاول مرة أخرى.';
      reviewEtaHours = int.tryParse('${response['review_eta_hours']}') ?? reviewEtaHours;

      final url = Uri.parse('${ApiConstants.webOrigin}/app/').replace(queryParameters: {queryParameter: code});
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);

      return opened ? null : 'تعذّر فتح المتصفح على هذا الهاتف.';
    } catch (_) {
      return 'تعذّر الاتصال بالخادم. تأكد من الإنترنت ثم حاول مرة أخرى.';
    }
  }

  /// Web app: trades the code for a session. Returns the server answer (user, token, intent).
  Future<Map<String, dynamic>> exchange(String code) async {
    final response = await ApiClient().post(ApiConstants.webHandoffExchangeEndpoint, body: {'code': code});

    return (response as Map).cast<String, dynamic>();
  }

  /// Web app: the link that brings the student back to the Google Play app.
  static Uri returnToAppUri({required int reviewEtaHours, int? cohortId}) => Uri(
        scheme: returnScheme,
        host: returnHost,
        queryParameters: {
          'eta': '$reviewEtaHours',
          if (cohortId != null) 'cohort': '$cohortId',
        },
      );
}
