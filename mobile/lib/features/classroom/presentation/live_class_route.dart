import 'package:flutter/material.dart';

/// The route of a live class. While one is open, nothing else may close the screens below it: a
/// tap on a notification must never take someone out of their class.
class LiveClassRoute<T> extends MaterialPageRoute<T> {
  LiveClassRoute({required super.builder});

  static int _open = 0;

  static bool get isOpen => _open > 0;

  @override
  void install() {
    super.install();
    _open++;
  }

  @override
  void dispose() {
    _open--;
    super.dispose();
  }
}
