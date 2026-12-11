import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/update/android_update_checker.dart';
import 'package:pindo_future_mobile/core/update/app_update_overlay.dart';
import 'package:pindo_future_mobile/core/update/app_update_service.dart';

/// Web update service wired to fakes: a server build id, a reload counter and session storage.
class _Harness {
  _Harness({String current = 'build-1', this.server = 'build-1'}) {
    service = AppUpdateService(
      currentBuildId: current,
      fetchServerBuildId: () async => server,
      applyUpdate: () async => reloads++,
      readSession: (key) => session[key],
      writeSession: (key, value) => session[key] = value,
      minCheckGap: Duration.zero,
    );
  }

  String? server;
  int reloads = 0;
  final session = <String, String>{};
  late final AppUpdateService service;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppUpdateService (web)', () {
    test('does nothing while the published build is the running one', () async {
      final h = _Harness();
      await h.service.check();
      expect(h.service.updateAvailable, isFalse);
      expect(h.reloads, 0);
    });

    test('reloads into a newer build right away', () async {
      final h = _Harness(server: 'build-2');
      await h.service.check();
      expect(h.reloads, 1);
      expect(h.session[AppUpdateService.attemptKey], 'build-2');
    });

    test('waits during a live class and applies the update when it ends', () async {
      final h = _Harness(server: 'build-2');
      final release = h.service.hold();
      await h.service.check();
      expect(h.reloads, 0, reason: 'never reload in the middle of a class');
      expect(h.service.showBanner, isTrue);

      release();
      await Future<void>.delayed(Duration.zero);
      expect(h.reloads, 1);
      release(); // releasing twice is harmless
      expect(h.service.isHeld, isFalse);
    });

    test('a browser stuck on the old files is not reloaded in a loop', () async {
      final h = _Harness(server: 'build-2');
      h.session[AppUpdateService.attemptKey] = 'build-2'; // the reload already happened once
      await h.service.check();
      expect(h.reloads, 0);
      expect(h.service.automaticReloadFailed, isTrue);
      expect(h.service.showBanner, isTrue);

      await h.service.applyNow(); // the user can still force it
      expect(h.reloads, 1);
    });

    test('a later build gets its own automatic attempt', () async {
      final h = _Harness(server: 'build-2');
      h.session[AppUpdateService.attemptKey] = 'build-2';
      await h.service.check();
      h.server = 'build-3';
      await h.service.check();
      expect(h.reloads, 1);
    });

    test('checks again when the page comes back into view', () async {
      void Function()? onVisible;
      var server = 'build-1';
      var reloads = 0;
      final service = AppUpdateService(
        currentBuildId: 'build-1',
        fetchServerBuildId: () async => server,
        applyUpdate: () async => reloads++,
        readSession: (_) => null,
        writeSession: (_, __) {},
        listenForForeground: (callback) => onVisible = callback,
        minCheckGap: Duration.zero,
      );
      addTearDown(service.dispose);
      service.start();
      await Future<void>.delayed(Duration.zero);
      expect(reloads, 0);

      server = 'build-2'; // published while the home-screen app sat in the background
      onVisible!();
      await Future<void>.delayed(Duration.zero);
      expect(reloads, 1);
    });

    test('offline checks and local builds without an id are ignored', () async {
      final offline = _Harness()..server = null;
      await offline.service.check();
      expect(offline.service.updateAvailable, isFalse);

      final local = _Harness(current: '', server: 'build-2');
      expect(local.service.enabled, isFalse);
      await local.service.check();
      expect(local.reloads, 0);
    });
  });

  group('AndroidUpdateChecker', () {
    AndroidUpdateChecker checker({
      required int installed,
      required Map<String, dynamic>? release,
      bool playBuild = false,
      String? installer,
      void Function()? onFetch,
    }) =>
        AndroidUpdateChecker(
          installedVersionCode: () async => installed,
          fetchRelease: () async {
            onFetch?.call();
            return release;
          },
          isPlayStoreBuild: playBuild,
          installerPackage: () async => installer,
        );

    const published = {
      'available': true,
      'version_code': 2,
      'version_name': '1.0.1',
      'size_mb': 105.8,
      'download_url': 'https://example.test/download/android',
    };

    test('offers a newer published APK', () async {
      final c = checker(installed: 1, release: published);
      await c.check();
      expect(c.available?.versionName, '1.0.1');
      c.dismiss();
      expect(c.available, isNull);
    });

    test('stays quiet when the installed app is current or nothing is published', () async {
      final current = checker(installed: 2, release: published);
      await current.check();
      expect(current.available, isNull);

      final missing = checker(installed: 1, release: {'available': false});
      await missing.check();
      expect(missing.available, isNull);

      final unknown = checker(installed: 1, release: {...published, 'version_code': null});
      await unknown.check();
      expect(unknown.available, isNull);
    });

    test('a Google Play build never asks the website for an APK', () async {
      var fetched = 0;
      final c = checker(installed: 1, release: published, playBuild: true, onFetch: () => fetched++);
      await c.check();
      expect(c.available, isNull);
      expect(fetched, 0);
    });

    test('a copy installed by Google Play never offers the website APK', () async {
      var fetched = 0;
      final c = checker(installed: 1, release: published, installer: 'com.android.vending', onFetch: () => fetched++);
      await c.check();
      expect(c.available, isNull);
      expect(fetched, 0);
    });

    test('website installs (browser or file manager) still get the APK offer', () async {
      for (final installer in [null, 'com.google.android.packageinstaller']) {
        final c = checker(installed: 1, release: published, installer: installer);
        await c.check();
        expect(c.available?.versionName, '1.0.1', reason: 'installer: $installer');
      }
    });
  });

  group('AppUpdateOverlay', () {
    testWidgets('shows the waiting update during a class and the Android update otherwise', (tester) async {
      final h = _Harness(server: 'build-2');
      final android = AndroidUpdateChecker(
        installedVersionCode: () async => 1,
        installerPackage: () async => null,
        fetchRelease: () async => const {
          'available': true,
          'version_code': 2,
          'version_name': '1.0.1',
          'download_url': 'https://example.test/download/android',
        },
      );

      await tester.pumpWidget(MaterialApp(
        home: AppUpdateOverlay(webUpdates: h.service, androidUpdates: android, child: const Text('screen')),
      ));
      expect(find.text('تحديث الآن'), findsNothing);

      final release = h.service.hold();
      await tester.runAsync(h.service.check);
      await tester.pump();
      expect(find.textContaining('بعد انتهاء الحصة'), findsOneWidget);
      expect(find.text('screen'), findsOneWidget);

      await tester.tap(find.text('تحديث الآن'));
      expect(h.reloads, 1);
      release();

      // A fresh harness with nothing pending: the Android offer shows and can be dismissed.
      final idle = _Harness();
      await tester.pumpWidget(MaterialApp(
        home: AppUpdateOverlay(webUpdates: idle.service, androidUpdates: android, child: const Text('screen')),
      ));
      await tester.runAsync(android.check);
      await tester.pump();
      expect(find.textContaining('v1.0.1'), findsOneWidget);
      await tester.tap(find.byTooltip('لاحقاً'));
      await tester.pump();
      expect(find.text('تحميل التحديث'), findsNothing);
    });
  });
}
