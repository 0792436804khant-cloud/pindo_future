import 'package:flutter/foundation.dart';

import '../../../../core/errors/exceptions.dart';
import '../../data/datasources/speaking_mode_remote_datasource.dart';
import '../../domain/entities/speaking_mode_state.dart';

/// One student in the room, as the teacher's microphones panel shows them.
class SpeakingStudentRow {
  final String identity;
  final String name;
  final bool isSpeaking;
  final bool isMicOn;
  final bool handRaised;

  const SpeakingStudentRow({
    required this.identity,
    required this.name,
    this.isSpeaking = false,
    this.isMicOn = false,
    this.handRaised = false,
  });

  int? get studentId => studentIdFromIdentity(identity);
}

/// The teacher's side of speaking mode. The server decides and enforces everything; this keeps the
/// last state it returned and turns its answers into Arabic messages for the panel.
class SpeakingModeController extends ChangeNotifier {
  final SpeakingModeRemoteDataSource dataSource;
  final String sessionId;

  SpeakingModeState _state;
  bool _available = true;
  bool _bulkBusy = false;
  final Set<int> _pending = {};
  bool _disposed = false;

  SpeakingModeController({
    required this.dataSource,
    required this.sessionId,
    SpeakingSettings initialSettings = const SpeakingSettings(),
  }) : _state = SpeakingModeState(settings: initialSettings);

  SpeakingModeState get state => _state;
  SpeakingSettings get settings => _state.settings;
  int get openCount => _state.openCount;
  int get maxOpenMics => _state.settings.maxOpenMics;
  bool get isEnabled => _state.settings.enabled;
  bool get isFull => _state.isFull;

  /// False when the server refused this account (only the session's teacher manages microphones).
  bool get isAvailable => _available;
  bool get isBulkBusy => _bulkBusy;
  bool isPending(int studentId) => _pending.contains(studentId);
  bool isGranted(String identity) => _state.isGranted(identity);

  /// "Open all" is offered only while the room has no more students than the server allows.
  bool canOpenAll(int studentsInRoom) =>
      isEnabled && studentsInRoom > 0 && studentsInRoom <= _state.settings.openAllMaxStudents;

  Future<String?> refresh() => _run(() => dataSource.fetchState(sessionId));

  Future<String?> setEnabled(bool enabled) => _run(() => dataSource.setEnabled(sessionId, enabled), bulk: true);

  Future<String?> grant(int studentId) => _run(() => dataSource.grant(sessionId, studentId), studentId: studentId);

  Future<String?> revoke(int studentId) => _run(() => dataSource.revoke(sessionId, studentId), studentId: studentId);

  /// Opens or closes the microphone of the student with this LiveKit identity.
  Future<String?> toggle(String identity) {
    final id = studentIdFromIdentity(identity);
    if (id == null) return Future.value('لا يمكن فتح المايك إلا للتلاميذ.');
    return isGranted(identity) ? revoke(id) : grant(id);
  }

  Future<String?> closeAll() => _run(() => dataSource.closeAll(sessionId), bulk: true);

  /// Returns a message for the teacher: how many microphones opened, or why it failed.
  Future<String> openAll() async {
    OpenAllResult? result;
    final error = await _run(() async {
      result = await dataSource.openAll(sessionId);
      return result!.state;
    }, bulk: true);
    if (error != null) return error;

    final opened = result!.opened.length;
    final skipped = result!.skipped.length;
    if (opened == 0 && skipped == 0) return 'كل المايكات مفتوحة بالفعل.';
    if (skipped == 0) return 'فُتح المايك لـ $opened تلميذ.';
    return 'فُتح المايك لـ $opened تلميذ، ولم يتّسع الحد ($maxOpenMics) لـ $skipped.';
  }

  Future<String?> _run(
    Future<SpeakingModeState> Function() action, {
    int? studentId,
    bool bulk = false,
  }) async {
    if (studentId != null) _pending.add(studentId);
    if (bulk) _bulkBusy = true;
    _notify();
    try {
      _state = await action();
      _available = true;
      return null;
    } on ServerException catch (e) {
      return _messageFor(e);
    } on NetworkException {
      return 'تعذّر الاتصال بالخادم. تحقق من الإنترنت وحاول مرة أخرى.';
    } catch (_) {
      return 'حدث خطأ غير متوقع. حاول مرة أخرى.';
    } finally {
      if (studentId != null) _pending.remove(studentId);
      if (bulk) _bulkBusy = false;
      _notify();
    }
  }

  String _messageFor(ServerException e) {
    switch (e.statusCode) {
      case 401:
      case 403:
        _available = false;
        return 'لا تملك صلاحية التحكم في مايكات هذه الحصة.';
      case 404:
        return 'لم تعد هذه الحصة موجودة.';
      case 429:
        return 'طلبات كثيرة في وقت قصير. انتظر لحظة ثم أعد المحاولة.';
    }
    final data = e.data;
    if (data is Map && data['code'] == 'session_ended') {
      _state = SpeakingModeState(settings: _state.settings);
    }
    // The server already answers speaking-mode refusals in Arabic.
    return e.message;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
