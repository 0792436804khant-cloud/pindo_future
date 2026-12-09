import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// iPhone screen sharing only works when the app, the ReplayKit extension and their
/// entitlements all name the same App Group and extension id. A mismatch fails silently on the
/// device (the broadcast starts but no screen reaches the class), so check it here.
void main() {
  const appGroup = 'group.com.pindofuture.pindoFutureMobile';
  const extensionId = 'com.pindofuture.pindoFutureMobile.BroadcastExtension';

  String read(String path) => File(path).readAsStringSync();

  test('the app points flutter_webrtc at the extension and its App Group', () {
    final plist = read('ios/Runner/Info.plist');
    expect(plist, matches(RegExp(r'<key>RTCAppGroupIdentifier</key>\s*<string>' + RegExp.escape(appGroup))));
    expect(plist, matches(RegExp(r'<key>RTCScreenSharingExtension</key>\s*<string>' + RegExp.escape(extensionId))));
  });

  test('app and extension join the same App Group', () {
    expect(read('ios/Runner/Runner.entitlements'), contains('<string>$appGroup</string>'));
    expect(read('ios/BroadcastExtension/BroadcastExtension.entitlements'), contains('<string>$appGroup</string>'));
    expect(read('ios/BroadcastExtension/SampleHandler.swift'), contains('appGroupIdentifier = "$appGroup"'));
  });

  test('the Xcode script creates the extension with the id the app expects', () {
    final script = read('ios/scripts/add_broadcast_extension.rb');
    expect(script, contains("BUNDLE_ID = '$extensionId'"));
    for (final source in RegExp(r'(\w+\.swift)').allMatches(script).map((m) => m[1]!)) {
      expect(File('ios/BroadcastExtension/$source').existsSync(), isTrue, reason: source);
    }
  });

  test('the extension posts the broadcast notifications LiveKit listens for', () {
    final swift = read('ios/BroadcastExtension/DarwinNotificationCenter.swift');
    expect(swift, contains('"iOS_BroadcastStarted"'));
    expect(swift, contains('"iOS_BroadcastStopped"'));
  });
}
