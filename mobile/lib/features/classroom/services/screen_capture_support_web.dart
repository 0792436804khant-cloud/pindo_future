import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Whether this browser can share the screen at all (getDisplayMedia). Desktop Chrome, Edge,
/// Firefox and Safari can; phone and tablet browsers (Android, iPhone, iPad) cannot.
bool browserCanCaptureScreen() {
  try {
    final devices = (web.window.navigator as JSObject).getProperty<JSObject?>('mediaDevices'.toJS);
    return devices != null && devices.has('getDisplayMedia');
  } catch (_) {
    return false;
  }
}

String browserUserAgent() {
  try {
    return web.window.navigator.userAgent;
  } catch (_) {
    return '';
  }
}
