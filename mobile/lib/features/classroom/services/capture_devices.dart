import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:livekit_client/livekit_client.dart' show MediaDevice;

enum CaptureKind {
  camera('videoinput'),
  microphone('audioinput');

  const CaptureKind(this.browserKind);

  /// Name of this kind in the browser's device list.
  final String browserKind;
}

/// What the teacher picked. The label is kept too: some browsers change the ids between visits.
class DeviceChoice {
  final String id;
  final String label;
  const DeviceChoice(this.id, this.label);
}

/// Something the teacher must know about a camera or microphone.
class DeviceNotice {
  final String text;

  /// Students no longer hear or see the teacher.
  final bool critical;
  const DeviceNotice(this.text, {this.critical = false});
}

/// Remembers the choice on this computer.
class CaptureDeviceStore {
  const CaptureDeviceStore();

  static const _storage = FlutterSecureStorage();
  static String _key(CaptureKind kind) => 'live_${kind.name}_choice';

  Future<DeviceChoice?> read(CaptureKind kind) async {
    try {
      final raw = await _storage.read(key: _key(kind));
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return DeviceChoice(data['id'] as String, data['label'] as String);
    } catch (_) {
      return null; // Nothing usable was saved: the default device is used.
    }
  }

  Future<void> write(CaptureKind kind, DeviceChoice? choice) async {
    try {
      choice == null
          ? await _storage.delete(key: _key(kind))
          : await _storage.write(key: _key(kind), value: jsonEncode({'id': choice.id, 'label': choice.label}));
    } catch (e) {
      debugPrint('Device choice not saved: $e');
    }
  }
}

/// The teacher's camera and microphone on a computer: which ones exist, which one was chosen, and
/// what to do when one is unplugged or plugged in during the class.
class CaptureDevices extends ChangeNotifier {
  CaptureDevices({
    required this.enumerate,
    required this.changes,
    required this.open,
    required this.openedId,
    this.store = const CaptureDeviceStore(),
    this.settle = const Duration(milliseconds: 900),
  });

  final Future<List<MediaDevice>> Function() enumerate;

  /// Fires when something is plugged in or out. Read only once the class started.
  final Stream<Object?> Function() changes;

  /// Films or listens with the device that [idFor] gives now. Throws when it cannot.
  final Future<void> Function(CaptureKind kind) open;

  /// The browser's id of the device being used, or null when nothing is captured.
  final String? Function(CaptureKind kind) openedId;
  final CaptureDeviceStore store;

  /// One unplugged webcam gives several signals, and the lost track needs a moment to go away.
  final Duration settle;

  final StreamController<DeviceNotice> _notices = StreamController.broadcast();
  Stream<DeviceNotice> get notices => _notices.stream;

  List<MediaDevice> _all = const [];
  final Map<CaptureKind, DeviceChoice?> _choices = {};
  final Map<CaptureKind, String?> _targets = {};
  final Map<CaptureKind, String?> _inUse = {};
  StreamSubscription<Object?>? _subscription;
  Timer? _settleTimer;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  /// Device to capture with; null lets the browser use the computer's default.
  String? idFor(CaptureKind kind) => _targets[kind];

  /// Real devices only: Chrome also lists "default" and "communications", which are copies of them.
  List<MediaDevice> list(CaptureKind kind) => [
        for (final d in _all)
          if (d.kind == kind.browserKind && !const {'', 'default', 'communications'}.contains(d.deviceId)) d,
      ];

  MediaDevice? inUse(CaptureKind kind) => list(kind).where((d) => d.deviceId == _inUse[kind]).firstOrNull;

  /// The saved choice when it is plugged in now.
  MediaDevice? chosen(CaptureKind kind) {
    final choice = _choices[kind];
    if (choice == null) return null;
    final devices = list(kind);
    return devices.where((d) => d.deviceId == choice.id).firstOrNull ??
        devices.where((d) => d.label.isNotEmpty && d.label == choice.label).firstOrNull;
  }

  /// A choice was saved but that device is not plugged in.
  String? missingChoice(CaptureKind kind) => chosen(kind) == null ? _choices[kind]?.label : null;

  /// Before the class: use the saved devices when they are plugged in.
  Future<void> prepare() async {
    for (final kind in CaptureKind.values) {
      _choices[kind] = await store.read(kind);
    }
    await _refresh();
    for (final kind in CaptureKind.values) {
      _targets[kind] = chosen(kind)?.deviceId;
    }
  }

  /// Once the camera and microphone are open. The first time on a computer, the browser names the
  /// devices only from now on, so a saved choice may have to be applied here.
  Future<void> started() => _enqueue(() async {
        await _refresh();
        _subscription ??= changes().listen((_) {
          _settleTimer?.cancel();
          _settleTimer = Timer(settle, () => unawaited(_enqueue(_reconcile)));
        });
        for (final kind in CaptureKind.values) {
          _syncInUse(kind);
          final wanted = chosen(kind);
          if (wanted != null && _targets[kind] != wanted.deviceId) await _switch(kind, wanted.deviceId);
        }
        _changed();
      });

  /// The room was left; the choices stay.
  void stop() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    _settleTimer?.cancel();
    _inUse.clear();
  }

  /// The chosen device could not be opened when entering: go on with the default one.
  void useDefault(CaptureKind kind) => _targets[kind] = null;

  /// Changes the device during the class; null means the computer's default. Returns an error to
  /// show, or null. A device that cannot be opened leaves the previous one running.
  Future<String?> choose(CaptureKind kind, MediaDevice? device) async {
    String? error;
    await _enqueue(() async {
      if (await _switch(kind, device?.deviceId)) {
        final choice = _choices[kind] = device == null ? null : DeviceChoice(device.deviceId, device.label);
        await store.write(kind, choice);
      } else {
        error = 'تعذّر فتح «${device?.label ?? 'الجهاز الافتراضي'}». ربما يستعمله برنامج آخر: أغلقه ثم حاول من جديد.';
      }
      _changed();
    });
    return error;
  }

  /// False when the device could not be opened; the one before is then opened again.
  Future<bool> _switch(CaptureKind kind, String? id) async {
    final previous = _targets[kind];
    _targets[kind] = id;
    try {
      await open(kind);
      _syncInUse(kind);
      return true;
    } catch (e) {
      debugPrint('Opening ${kind.name} failed: $e');
      _targets[kind] = list(kind).any((d) => d.deviceId == previous) ? previous : null;
      try {
        await open(kind);
      } catch (e) {
        debugPrint('Reopening ${kind.name} failed: $e');
      }
      _syncInUse(kind);
      return false;
    }
  }

  Future<void> _reconcile() async {
    final before = {for (final kind in CaptureKind.values) kind: list(kind)};
    final used = {for (final kind in CaptureKind.values) kind: inUse(kind)};
    await _refresh();

    final messages = <DeviceNotice>[];
    for (final kind in CaptureKind.values) {
      final notice = await _reconcileKind(kind, before[kind]!, used[kind]);
      if (notice != null) messages.add(notice);
    }
    // A webcam with its own microphone leaves as two devices: one message for both.
    if (messages.isNotEmpty && !_notices.isClosed) {
      _notices.add(DeviceNotice(
        messages.map((m) => m.text).join('\n'),
        critical: messages.any((m) => m.critical),
      ));
    }
    _changed();
  }

  Future<DeviceNotice?> _reconcileKind(CaptureKind kind, List<MediaDevice> before, MediaDevice? used) async {
    final now = list(kind);
    final name = kind == CaptureKind.camera ? 'الكاميرا' : 'المايك';

    if (used != null && !now.any((d) => d.deviceId == used.deviceId)) {
      if (now.isEmpty) {
        _targets[kind] = null;
        _inUse[kind] = null;
        return DeviceNotice(
          kind == CaptureKind.camera
              ? 'انفصلت الكاميرا «${used.label}» ولا توجد كاميرا أخرى. التلاميذ لا يرونك.'
              : 'انفصل المايك «${used.label}» ولا يوجد مايك آخر. التلاميذ لا يسمعونك.',
          critical: true,
        );
      }
      if (!await _switch(kind, null) && !await _switch(kind, now.first.deviceId)) {
        return DeviceNotice('انفصل الجهاز «${used.label}» وتعذّر فتح غيره. اختر جهازاً من زر «الأجهزة».', critical: true);
      }
      final other = inUse(kind)?.label;
      return DeviceNotice('انفصل الجهاز «${used.label}». $name الآن: ${other ?? 'الجهاز الافتراضي'}.');
    }

    final wanted = chosen(kind);
    if (wanted != null && _targets[kind] != wanted.deviceId) {
      return await _switch(kind, wanted.deviceId) ? DeviceNotice('رجع الجهاز «${wanted.label}» ونستعمله الآن.') : null;
    }

    final added = now.where((d) => !before.any((b) => b.deviceId == d.deviceId)).firstOrNull;
    if (added == null) {
      _syncInUse(kind);
      return null;
    }
    if (before.isEmpty) {
      // The first one ever: nothing else could be meant.
      return await _switch(kind, null) ? DeviceNotice('وُصل الجهاز «${added.label}» ونستعمله الآن.') : null;
    }
    return DeviceNotice('وُصل الجهاز «${added.label}». لاستعماله افتح زر «الأجهزة».');
  }

  Future<void> _refresh() async {
    try {
      _all = await enumerate();
    } catch (e) {
      debugPrint('Device list unavailable: $e');
    }
  }

  void _syncInUse(CaptureKind kind) {
    final id = openedId(kind);
    // Nothing is captured while the teacher has it off: remember what will be opened next.
    if (id == null) {
      _inUse[kind] = _targets[kind] ?? _inUse[kind];
      return;
    }
    _inUse[kind] = _real(kind, id);
  }

  /// Chrome says "default" for the default device: find the real one behind it.
  String _real(CaptureKind kind, String id) {
    if (id != 'default' && id != 'communications') return id;
    final alias = _all.where((d) => d.kind == kind.browserKind && d.deviceId == id).firstOrNull;
    if (alias == null) return id;
    final devices = list(kind);
    return (devices.where((d) => d.label.isNotEmpty && alias.label.endsWith(d.label)).firstOrNull ??
                devices.where((d) => d.groupId != null && d.groupId == alias.groupId).firstOrNull)
            ?.deviceId ??
        id;
  }

  /// One change at a time: two openings of the same camera would fight for it.
  Future<void> _enqueue(Future<void> Function() job) {
    final next = _queue.then((_) => _disposed ? Future<void>.value() : job());
    _queue = next.catchError((Object e) => debugPrint('Device change failed: $e'));
    return _queue;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    unawaited(_notices.close());
    super.dispose();
  }
}
