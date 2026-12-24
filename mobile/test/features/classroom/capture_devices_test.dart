import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' show MediaDevice;
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/capture_devices_dialog.dart';
import 'package:pindo_future_mobile/features/classroom/services/capture_devices.dart';

class MemoryStore implements CaptureDeviceStore {
  final Map<CaptureKind, DeviceChoice?> saved = {};

  @override
  Future<DeviceChoice?> read(CaptureKind kind) async => saved[kind];

  @override
  Future<void> write(CaptureKind kind, DeviceChoice? choice) async => saved[kind] = choice;
}

/// A computer with devices that can be plugged in and out.
class FakeComputer {
  static const webcam = MediaDevice('cam-in', 'Integrated Camera', 'videoinput', 'g1');
  static const logitech = MediaDevice('cam-ext', 'Logitech C920', 'videoinput', 'g2');
  static const laptopMic = MediaDevice('mic-in', 'Realtek Mic', 'audioinput', 'g1');
  static const usbMic = MediaDevice('mic-ext', 'USB Mic', 'audioinput', 'g3');

  List<MediaDevice> plugged = [webcam, logitech, laptopMic, usbMic];
  final Set<String> broken = {};
  final Map<CaptureKind, String?> opened = {};
  final List<String> openings = [];
  final StreamController<void> signals = StreamController.broadcast();
  final MemoryStore store = MemoryStore();
  late final CaptureDevices devices = CaptureDevices(
    enumerate: () async => [
      const MediaDevice('default', 'Default - Realtek Mic', 'audioinput', 'g1'),
      ...plugged,
    ],
    changes: () => signals.stream,
    openedId: (kind) => opened[kind],
    store: store,
    settle: const Duration(milliseconds: 10),
    open: (kind) async {
      final id = devices.idFor(kind) ?? _defaultOf(kind);
      if (id == null || broken.contains(id)) throw StateError('NotReadableError');
      openings.add(id);
      opened[kind] = id;
    },
  );

  String? _defaultOf(CaptureKind kind) => plugged.where((d) => d.kind == kind.browserKind).firstOrNull?.deviceId;

  /// Enters the class as the app does.
  Future<void> enter() async {
    await devices.prepare();
    for (final kind in CaptureKind.values) {
      await devices.open(kind);
    }
    await devices.started();
  }

  Future<List<DeviceNotice>> change(List<MediaDevice> now) async {
    final notices = <DeviceNotice>[];
    final sub = devices.notices.listen(notices.add);
    plugged = now;
    // One webcam gives several signals.
    signals
      ..add(null)
      ..add(null);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await sub.cancel();
    return notices;
  }
}

void main() {
  const camera = CaptureKind.camera;
  const mic = CaptureKind.microphone;
  late FakeComputer pc;

  setUp(() => pc = FakeComputer());

  test('without a choice the default devices are used and nothing is reopened', () async {
    await pc.enter();
    expect(pc.openings, ['cam-in', 'mic-in']);
    expect(pc.devices.idFor(camera), isNull);
    expect(pc.devices.inUse(camera)?.label, 'Integrated Camera');
    expect(pc.devices.list(mic).map((d) => d.deviceId), ['mic-in', 'mic-ext'], reason: 'no "default" copy');
  });

  test('the browser\'s "default" device is shown under its real name', () async {
    await pc.enter();
    pc.opened[mic] = 'default';
    await pc.devices.started();
    expect(pc.devices.inUse(mic)?.label, 'Realtek Mic');
  });

  test('a choice is applied at once and used again in the next class', () async {
    await pc.enter();
    expect(await pc.devices.choose(camera, FakeComputer.logitech), isNull);
    expect(await pc.devices.choose(mic, FakeComputer.usbMic), isNull);
    expect(pc.opened, {camera: 'cam-ext', mic: 'mic-ext'});

    final next = FakeComputer()..store.saved.addAll(pc.store.saved);
    await next.enter();
    expect(next.openings, ['cam-ext', 'mic-ext'], reason: 'opened directly, without passing by the default');
  });

  test('a saved device is recognised by its name when the browser changed its id', () async {
    pc.store.saved[mic] = const DeviceChoice('old-id', 'USB Mic');
    await pc.enter();
    expect(pc.opened[mic], 'mic-ext');
  });

  test('a saved device that is not plugged in is not asked for', () async {
    pc.store.saved[camera] = const DeviceChoice('gone', 'Old camera');
    await pc.enter();
    expect(pc.opened[camera], 'cam-in');
    expect(pc.devices.missingChoice(camera), 'Old camera');
  });

  test('names that appear only after permission still apply the saved choice', () async {
    pc.store.saved[camera] = const DeviceChoice('cam-ext', 'Logitech C920');
    final real = pc.plugged;
    pc.plugged = const [MediaDevice('', '', 'videoinput', '')];
    await pc.devices.prepare();
    expect(pc.devices.idFor(camera), isNull);
    pc.plugged = real;
    await pc.devices.open(camera);
    await pc.devices.started();
    expect(pc.opened[camera], 'cam-ext');
  });

  test('a busy device leaves the previous one running and is not saved', () async {
    await pc.enter();
    pc.broken.add('cam-ext');
    expect(await pc.devices.choose(camera, FakeComputer.logitech), contains('Logitech C920'));
    expect(pc.opened[camera], 'cam-in');
    expect(pc.store.saved[camera], isNull);
  });

  test('unplugging goes to another device, plugging back returns to the chosen one', () async {
    await pc.enter();
    await pc.devices.choose(mic, FakeComputer.usbMic);
    var notices = await pc.change([FakeComputer.webcam, FakeComputer.logitech, FakeComputer.laptopMic]);
    expect(pc.opened[mic], 'mic-in');
    expect(notices.single.text, allOf(contains('USB Mic'), contains('Realtek Mic')));
    expect(notices.single.critical, isFalse);

    notices = await pc.change([FakeComputer.webcam, FakeComputer.logitech, FakeComputer.laptopMic, FakeComputer.usbMic]);
    expect(pc.opened[mic], 'mic-ext');
    expect(notices.single.text, contains('رجع الجهاز'));
  });

  test('losing the only microphone is a clear alarm, and any new one is used', () async {
    pc.plugged = [FakeComputer.webcam, FakeComputer.laptopMic];
    await pc.enter();
    var notices = await pc.change([FakeComputer.webcam]);
    expect(notices.single.critical, isTrue);
    expect(notices.single.text, contains('لا يسمعونك'));

    notices = await pc.change([FakeComputer.webcam, FakeComputer.usbMic]);
    expect(pc.opened[mic], 'mic-ext');
  });

  test('a new device beside a working one is announced, not forced', () async {
    pc.plugged = [FakeComputer.webcam, FakeComputer.laptopMic];
    await pc.enter();
    final notices = await pc.change([FakeComputer.webcam, FakeComputer.laptopMic, FakeComputer.usbMic]);
    expect(pc.opened[mic], 'mic-in');
    expect(notices.single.text, contains('الأجهزة'));
  });

  test('a webcam with its own microphone gives one message', () async {
    await pc.enter();
    await pc.devices.choose(camera, FakeComputer.logitech);
    await pc.devices.choose(mic, FakeComputer.usbMic);
    final notices = await pc.change([FakeComputer.webcam, FakeComputer.laptopMic]);
    expect(notices, hasLength(1));
    expect(notices.single.text, allOf(contains('Logitech C920'), contains('USB Mic')));
  });

  test('nothing happens after leaving the class', () async {
    await pc.enter();
    pc.devices.stop();
    pc.openings.clear();
    expect(await pc.change([FakeComputer.webcam]), isEmpty);
    expect(pc.openings, isEmpty);
  });

  testWidgets('the dialog lists the devices, changes them and shows an error', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(pc.enter);
    pc.broken.add('mic-ext');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CaptureDevicesDialog(devices: pc.devices))));

    expect(find.text('Logitech C920'), findsOneWidget);
    expect(find.text('يعمل الآن'), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('camera-cam-ext')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(pc.opened[camera], 'cam-ext');

    await tester.ensureVisible(find.byKey(const Key('microphone-mic-ext')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('microphone-mic-ext')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(find.textContaining('ربما يستعمله برنامج آخر'), findsOneWidget);
    expect(pc.opened[mic], 'mic-in');
    expect(tester.takeException(), isNull);
  });
}
