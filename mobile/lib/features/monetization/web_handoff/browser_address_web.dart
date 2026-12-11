import 'package:web/web.dart' as web;

/// Drops a query parameter (e.g. the one-time sign-in code) from the address bar without
/// reloading, so it is never bookmarked, shared or kept in history.
void removeQueryParameterFromAddressBar(String name) {
  try {
    final uri = Uri.parse(web.window.location.href);
    if (!uri.queryParameters.containsKey(name)) return;
    final params = Map<String, String>.from(uri.queryParameters)..remove(name);
    final cleaned = uri.replace(queryParameters: params.isEmpty ? null : params);
    web.window.history.replaceState(null, '', cleaned.toString().replaceFirst(RegExp(r'\?$'), ''));
  } catch (_) {}
}
