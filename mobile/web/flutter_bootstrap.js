{{flutter_js}}
{{flutter_build_config}}

// Without Flutter's own service worker: it takes the place of push-sw.js and then removes itself,
// which silenced notifications while the app is closed.
_flutter.loader.load();
