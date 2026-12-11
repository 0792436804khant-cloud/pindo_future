/// Where this Android build is distributed, set at build time:
///
///   flutter build apk                                          -> website APK (default)
///   flutter build appbundle --dart-define=DISTRIBUTION=play    -> Google Play
///
/// Google Play forbids apps from updating themselves outside the store, so a Play build must
/// never offer the website APK.
class AppDistribution {
  AppDistribution._();

  static const String channel = String.fromEnvironment('DISTRIBUTION', defaultValue: 'website');

  static const bool isPlayStore = channel == 'play';

  /// Package name of the Google Play Store app, reported as the installer of Play installs.
  static const String playStoreInstaller = 'com.android.vending';
}
