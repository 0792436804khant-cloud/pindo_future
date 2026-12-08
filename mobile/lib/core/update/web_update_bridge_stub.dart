/// Non-web platforms: the web app's self-update does not apply.
class WebUpdateBridge {
  WebUpdateBridge._();

  static Future<String?> fetchServerBuildId() async => null;

  static Future<void> refreshAndReload() async {}

  static void listenForForeground(void Function() onVisible) {}

  static String? readSession(String key) => null;

  static void writeSession(String key, String value) {}
}
