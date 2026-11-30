import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;

typedef WebObscuredCallback = void Function(bool obscured);

class WebSecurityBridge {
  static JSFunction? _visibilityListener;
  static JSFunction? _blurListener;
  static JSFunction? _focusListener;
  static JSFunction? _pageHideListener;

  static void startProtectedSession({
    required bool blockCapture,
    required WebObscuredCallback onObscuredChanged,
  }) {
    stopProtectedSession();

    try {
      web.document.body?.classList.add('pindo-protected-zone');
      globalContext.setProperty('__pindoProtectedActive'.toJS, true.toJS);
      globalContext.setProperty('__pindoBlockDisplayCapture'.toJS, blockCapture.toJS);
      if (globalContext.hasProperty('__pindoHardenAllVideos'.toJS).toDart) {
        globalContext.callMethod('__pindoHardenAllVideos'.toJS);
      }
    } catch (_) {}

    _visibilityListener = ((web.Event _) {
      final hidden = web.document.visibilityState == 'hidden';
      onObscuredChanged(hidden);
    }).toJS;

    _blurListener = ((web.Event _) {
      onObscuredChanged(true);
    }).toJS;

    _focusListener = ((web.Event _) {
      final hidden = web.document.visibilityState == 'hidden';
      onObscuredChanged(hidden);
    }).toJS;

    _pageHideListener = ((web.Event _) {
      onObscuredChanged(true);
    }).toJS;

    web.document.addEventListener('visibilitychange', _visibilityListener);
    web.window.addEventListener('blur', _blurListener);
    web.window.addEventListener('focus', _focusListener);
    web.window.addEventListener('pagehide', _pageHideListener);
  }

  static void stopProtectedSession() {
    try {
      web.document.body?.classList.remove('pindo-protected-zone');
      globalContext.setProperty('__pindoProtectedActive'.toJS, false.toJS);
      globalContext.setProperty('__pindoBlockDisplayCapture'.toJS, false.toJS);
    } catch (_) {}

    if (_visibilityListener != null) {
      web.document.removeEventListener('visibilitychange', _visibilityListener);
      _visibilityListener = null;
    }
    if (_blurListener != null) {
      web.window.removeEventListener('blur', _blurListener);
      _blurListener = null;
    }
    if (_focusListener != null) {
      web.window.removeEventListener('focus', _focusListener);
      _focusListener = null;
    }
    if (_pageHideListener != null) {
      web.window.removeEventListener('pagehide', _pageHideListener);
      _pageHideListener = null;
    }
  }

  static Future<bool> setBrowserFullscreen(bool enabled) async {
    try {
      if (enabled) {
        final root = web.document.documentElement;
        if (root != null && web.document.fullscreenElement == null) {
          await root.requestFullscreen().toDart;
        }
      } else {
        if (web.document.fullscreenElement != null) {
          await web.document.exitFullscreen().toDart;
        }
      }
      return web.document.fullscreenElement != null;
    } catch (_) {
      // iOS Safari iPhone does not support requestFullscreen on non-<video> elements;
      // the Flutter viewport Theater/Full-Bleed mode handles visual maximization gracefully.
      return enabled;
    }
  }
}
