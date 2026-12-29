import 'package:flutter/foundation.dart';

import '../../data/teacher_verification_api.dart';

/// Shared by the reminder on the home tab and the card in the account tab.
class TeacherVerificationController extends ChangeNotifier {
  final TeacherVerificationApi api;

  TeacherVerificationController({TeacherVerificationApi? api}) : api = api ?? TeacherVerificationApi();

  /// Null until the server answered once: nothing is shown before that.
  TeacherVerificationState? state;
  bool _disposed = false;

  Future<void> load() async {
    try {
      _set(await api.fetch());
    } catch (e) {
      // The teacher works without this card; it comes back with the next visit.
      debugPrint('Verification tasks not loaded: $e');
    }
  }

  Future<void> savePhone(String phone) async => _set(await api.savePhone(phone));

  Future<void> saveKind(String kind, String details) async => _set(await api.saveKind(kind, details));

  Future<void> sendDocument(String slot, String type, Uint8List bytes, String filename) async =>
      _set(await api.sendDocument(slot, type, bytes, filename));

  void _set(TeacherVerificationState value) {
    if (_disposed) return;
    state = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
