import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

/// The raised-hand ring in the browser and on the iPhone.
///
/// Browsers keep a page silent until it is touched, so the sound is made ready when the teacher
/// enters the class and woken by any touch on the page.
class HandRaiseRinger {
  static const String _asset = 'assets/sounds/hand_raised.wav';

  web.AudioContext? _context;
  web.AudioBuffer? _sound;
  Future<void>? _loading;
  late final JSFunction _onTouch = ((web.Event _) => _wake()).toJS;

  void prepare() {
    if (_context != null) return;
    try {
      _context = web.AudioContext();
      web.document.addEventListener('pointerdown', _onTouch);
      _loading = _load();
    } catch (e) {
      debugPrint('HandRaiseRinger unavailable: $e');
    }
  }

  Future<void> _load() async {
    try {
      final bytes = await rootBundle.load(_asset);
      final copy = Uint8List.fromList(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
      _sound = await _context!.decodeAudioData(copy.buffer.toJS).toDart;
    } catch (e) {
      debugPrint('HandRaiseRinger could not load its sound: $e');
    }
  }

  /// Also after a phone call or another app took the sound away.
  void _wake() {
    final context = _context;
    if (context != null && context.state != 'running') context.resume().toDart.ignore();
  }

  Future<void> ring() async {
    prepare();
    final navigator = web.window.navigator as JSObject;
    if (navigator.has('vibrate')) {
      try {
        navigator.callMethod('vibrate'.toJS, [250, 150, 250].jsify());
      } catch (_) {}
    }
    await _loading;
    final context = _context;
    final sound = _sound;
    if (context == null || sound == null) return;
    try {
      _wake();
      context.createBufferSource()
        ..buffer = sound
        ..connect(context.destination)
        ..start();
    } catch (e) {
      debugPrint('HandRaiseRinger failed: $e');
    }
  }

  void dispose() {
    final context = _context;
    _context = null;
    _sound = null;
    if (context == null) return;
    web.document.removeEventListener('pointerdown', _onTouch);
    context.close().toDart.ignore();
  }
}
