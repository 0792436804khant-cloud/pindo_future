import 'package:web/web.dart' as web;

import 'web_subscription_intent.dart';

/// Drops a query parameter (e.g. the one-time sign-in code) from the address bar without
/// reloading, so it is never bookmarked, shared or kept in history.
void removeQueryParameterFromAddressBar(String name) {
  try {
    final uri = Uri.parse(web.window.location.href);
    if (!uri.queryParameters.containsKey(name)) return;
    web.window.history.replaceState(web.window.history.state, '', addressWithout(uri, name));
  } catch (_) {}
}
