import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../constants/api_constants.dart';
import '../constants/app_distribution.dart';

/// A published APK that is newer than the installed app.
class AndroidRelease {
  const AndroidRelease({
    required this.versionCode,
    required this.versionName,
    required this.downloadUrl,
    this.sizeMb,
  });

  final int versionCode;
  final String versionName;
  final String downloadUrl;
  final double? sizeMb;
}

/// Android installs from the website's APK cannot update themselves silently.
/// This compares the installed version code with the published one and, when a newer APK is
/// out, exposes it so the app can offer a one-tap download.
///
/// Google Play installs update through the store only (Play policy forbids any other update
/// path), so the checker stays silent for a Play build and for any copy installed by Play.
class AndroidUpdateChecker extends ChangeNotifier {
  AndroidUpdateChecker({
    Future<int?> Function()? installedVersionCode,
    Future<Map<String, dynamic>?> Function()? fetchRelease,
    bool? isPlayStoreBuild,
    Future<String?> Function()? installerPackage,
  })  : _installedVersionCode = installedVersionCode ?? _readInstalledVersionCode,
        _fetchRelease = fetchRelease ?? _fetchPublishedRelease,
        _isPlayStoreBuild = isPlayStoreBuild ?? AppDistribution.isPlayStore,
        _installerPackage = installerPackage ?? _readInstallerPackage;

  static final AndroidUpdateChecker instance = AndroidUpdateChecker();

  static const MethodChannel _channel = MethodChannel('pindo_future/app_info');

  static bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final Future<int?> Function() _installedVersionCode;
  final Future<Map<String, dynamic>?> Function() _fetchRelease;
  final bool _isPlayStoreBuild;
  final Future<String?> Function() _installerPackage;

  AndroidRelease? _available;
  int? _dismissedVersionCode;
  bool _checked = false;

  /// The newer release to offer, unless the user dismissed it in this run of the app.
  AndroidRelease? get available =>
      _available != null && _available!.versionCode != _dismissedVersionCode ? _available : null;

  /// Checks once per app start (Android only).
  Future<void> start() async {
    if (!isSupported || _checked) return;
    _checked = true;
    await check();
  }

  Future<void> check() async {
    if (_isPlayStoreBuild) return;
    try {
      // A website build installed through Play (or Play's internal testing) must not offer the APK.
      if (await _installerPackage() == AppDistribution.playStoreInstaller) return;
      final installed = await _installedVersionCode();
      final data = await _fetchRelease();
      if (installed == null || data == null || data['available'] != true) return;
      final code = (data['version_code'] as num?)?.toInt();
      if (code == null || code <= installed) return;
      _available = AndroidRelease(
        versionCode: code,
        versionName: (data['version_name'] as String?) ?? '',
        downloadUrl: (data['download_url'] as String?) ?? '${ApiConstants.webOrigin}/download/android',
        sizeMb: (data['size_mb'] as num?)?.toDouble(),
      );
      notifyListeners();
    } catch (e) {
      debugPrint('AndroidUpdateChecker: $e');
    }
  }

  void dismiss() {
    final current = _available;
    if (current == null) return;
    _dismissedVersionCode = current.versionCode;
    notifyListeners();
  }

  static Future<int?> _readInstalledVersionCode() async {
    final info = await _channel.invokeMapMethod<String, dynamic>('versionInfo');
    return (info?['version_code'] as num?)?.toInt();
  }

  static Future<String?> _readInstallerPackage() async {
    final info = await _channel.invokeMapMethod<String, dynamic>('versionInfo');
    return info?['installer'] as String?;
  }

  static Future<Map<String, dynamic>?> _fetchPublishedRelease() async {
    final response = await http
        .get(
          Uri.parse('${ApiConstants.defaultBaseUrl}/app/android-release'),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(ApiConstants.receiveTimeout);
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(response.body);
    if (decoded is Map && decoded['data'] is Map) {
      return Map<String, dynamic>.from(decoded['data'] as Map);
    }
    return null;
  }
}
