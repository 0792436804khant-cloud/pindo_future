import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Browser side of the web app's self-update.
///
/// Every published web build carries `build.json` next to `index.html`. The app compares the
/// build id it was compiled with against that file and, when they differ, refreshes the
/// browser's copies of the app files and reloads.
class WebUpdateBridge {
  WebUpdateBridge._();

  /// Files that make up the app shell. Refreshing them before reloading makes sure even a
  /// browser that kept an old copy (Safari / iPhone home-screen apps) starts the new build.
  static const List<String> _appFiles = [
    'index.html',
    'flutter_bootstrap.js',
    'main.dart.js',
    'manifest.json',
  ];

  /// The build id the server currently publishes, or null when it cannot be read (offline,
  /// local development without build.json).
  static Future<String?> fetchServerBuildId() async {
    try {
      final url = _resolve('build.json?t=${DateTime.now().millisecondsSinceEpoch}');
      final response = await web.window
          .fetch(url.toJS, web.RequestInit(cache: 'no-store', credentials: 'omit'))
          .toDart;
      if (!response.ok) return null;
      final text = (await response.text().toDart).toDart;
      final decoded = jsonDecode(text);
      if (decoded is Map && decoded['build_id'] is String) {
        final id = (decoded['build_id'] as String).trim();
        return id.isEmpty ? null : id;
      }
    } catch (_) {
      // Network errors are expected on weak connections: try again later.
    }
    return null;
  }

  /// Replaces the HTTP-cached app files with fresh copies, then reloads the page.
  static Future<void> refreshAndReload() async {
    for (final file in _appFiles) {
      try {
        await web.window.fetch(_resolve(file).toJS, web.RequestInit(cache: 'reload')).toDart;
      } catch (_) {
        // A file that fails to refresh is fetched again by the reload anyway.
      }
    }
    web.window.location.reload();
  }

  /// Calls [onVisible] whenever the page comes back into view: switching back to the tab,
  /// reopening a home-screen app (iPhone keeps it in memory), restoring it from the back/forward
  /// cache, or getting the network back. Focus is not required, unlike the app lifecycle.
  static void listenForForeground(void Function() onVisible) {
    void fire() => onVisible();
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.document.visibilityState == 'visible') fire();
      }).toJS,
    );
    web.window.addEventListener('pageshow', ((web.Event _) => fire()).toJS);
    web.window.addEventListener('online', ((web.Event _) => fire()).toJS);
  }

  static String? readSession(String key) {
    try {
      return web.window.sessionStorage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  static void writeSession(String key, String value) {
    try {
      web.window.sessionStorage.setItem(key, value);
    } catch (_) {}
  }

  /// Resolves [path] against the app's base URL (`/app/` in production).
  static String _resolve(String path) {
    final base = web.document.baseURI;
    return Uri.parse(base).resolve(path).toString();
  }
}
