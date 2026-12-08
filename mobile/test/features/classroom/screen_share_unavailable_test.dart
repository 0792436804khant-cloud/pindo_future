import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/screen_share_unavailable_dialog.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';

void main() {
  test('reads the device from the user agent', () {
    expect(
      screenShareDeviceFrom('Mozilla/5.0 (Linux; Android 14; SM-A546B) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36'),
      ScreenShareDevice.androidBrowser,
    );
    expect(
      screenShareDeviceFrom('Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148'),
      ScreenShareDevice.appleMobileBrowser,
    );
    // iPad in desktop mode claims to be a Mac but keeps "Mobile/".
    expect(
      screenShareDeviceFrom('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/17.5 Mobile/15E148 Safari/604.1'),
      ScreenShareDevice.appleMobileBrowser,
    );
    expect(
      screenShareDeviceFrom('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36'),
      ScreenShareDevice.otherBrowser,
    );
  });

  test('outside the browser (tests, Android app) screen sharing is available', () {
    expect(LiveKitRoomService.isScreenShareSupported, isTrue);
  });

  Future<void> open(WidgetTester tester, ScreenShareDevice device, {VoidCallback? onWhiteboard}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => ScreenShareUnavailableDialog.show(context, device: device, onOpenWhiteboard: onWhiteboard),
            child: const Text('share'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('share'));
    await tester.pumpAndSettle();
  }

  testWidgets('Android browser: offers the Android app download', (tester) async {
    await open(tester, ScreenShareDevice.androidBrowser);
    expect(find.text('مشاركة الشاشة من الهاتف عبر تطبيق Pindo'), findsOneWidget);
    expect(find.byKey(const ValueKey('download_android_app')), findsOneWidget);
  });

  testWidgets('iPhone: explains Apple blocks it and points to a computer, no app download', (tester) async {
    await open(tester, ScreenShareDevice.appleMobileBrowser);
    expect(find.text('مشاركة الشاشة غير متاحة على الآيفون والآيباد'), findsOneWidget);
    expect(find.byKey(const ValueKey('download_android_app')), findsNothing);
  });

  testWidgets('can switch to the whiteboard in one tap', (tester) async {
    var whiteboard = 0;
    await open(tester, ScreenShareDevice.appleMobileBrowser, onWhiteboard: () => whiteboard++);
    await tester.tap(find.text('اشرح على السبورة بدلاً من ذلك'));
    await tester.pumpAndSettle();
    expect(whiteboard, 1);
    expect(find.byType(ScreenShareUnavailableDialog), findsNothing);
  });
}
