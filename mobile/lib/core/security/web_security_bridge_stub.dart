typedef WebObscuredCallback = void Function(bool obscured);

class WebSecurityBridge {
  static void startProtectedSession({
    required bool blockCapture,
    required WebObscuredCallback onObscuredChanged,
  }) {}

  static void stopProtectedSession() {}

  static Future<bool> setBrowserFullscreen(bool enabled) async => enabled;
}
