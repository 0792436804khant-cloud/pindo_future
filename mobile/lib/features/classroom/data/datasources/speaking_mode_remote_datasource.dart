import '../../../../core/network/api_client.dart';
import '../../domain/entities/speaking_mode_state.dart';
import '../../domain/entities/speaking_report.dart';

/// Result of "open all": who got a microphone and who did not fit under the limit.
class OpenAllResult {
  final SpeakingModeState state;
  final List<int> opened;
  final List<int> skipped;

  const OpenAllResult({required this.state, this.opened = const [], this.skipped = const []});
}

/// Teacher endpoints under /teacher/sessions/{id}/speaking (see backend SpeakingModeController).
abstract class SpeakingModeRemoteDataSource {
  Future<SpeakingModeState> fetchState(String sessionId);
  Future<SpeakingModeState> setEnabled(String sessionId, bool enabled);
  Future<SpeakingModeState> grant(String sessionId, int studentId);
  Future<SpeakingModeState> revoke(String sessionId, int studentId);
  Future<OpenAllResult> openAll(String sessionId);
  Future<SpeakingModeState> closeAll(String sessionId);

  /// Student: after (re)connecting, asks the server to re-apply a microphone the teacher opened.
  /// Returns whether one was open.
  Future<bool> sync(String sessionId);

  /// Teacher: seconds each student was heard since the last batch (student id → seconds).
  Future<void> recordActivity(String sessionId, Map<int, int> secondsByStudent);

  Future<SpeakingReport> fetchSessionReport(String sessionId);
  Future<SpeakingReport> fetchCohortReport(int cohortId);
}

class SpeakingModeRemoteDataSourceImpl implements SpeakingModeRemoteDataSource {
  final ApiClient apiClient;
  final Future<String?> Function() tokenProvider;

  SpeakingModeRemoteDataSourceImpl({required this.apiClient, required this.tokenProvider});

  String _path(String sessionId) => '/teacher/sessions/${Uri.encodeComponent(sessionId)}/speaking';

  static Map<String, dynamic> _speaking(dynamic response) {
    final map = response is Map<String, dynamic> ? response : const <String, dynamic>{};
    return map['speaking'] is Map<String, dynamic> ? map['speaking'] as Map<String, dynamic> : const {};
  }

  static List<int> _ids(Object? raw) =>
      raw is List ? raw.whereType<num>().map((e) => e.toInt()).toList() : const [];

  @override
  Future<SpeakingModeState> fetchState(String sessionId) async {
    final res = await apiClient.get(_path(sessionId), token: await tokenProvider());
    return SpeakingModeState.fromJson(_speaking(res));
  }

  @override
  Future<SpeakingModeState> setEnabled(String sessionId, bool enabled) async {
    final res = await apiClient.patch(_path(sessionId), body: {'enabled': enabled}, token: await tokenProvider());
    return SpeakingModeState.fromJson(_speaking(res));
  }

  @override
  Future<SpeakingModeState> grant(String sessionId, int studentId) async {
    final res = await apiClient.post(
      '${_path(sessionId)}/grants',
      body: {'student_id': studentId},
      token: await tokenProvider(),
    );
    return SpeakingModeState.fromJson(_speaking(res));
  }

  @override
  Future<SpeakingModeState> revoke(String sessionId, int studentId) async {
    final res = await apiClient.delete('${_path(sessionId)}/grants/$studentId', token: await tokenProvider());
    return SpeakingModeState.fromJson(_speaking(res));
  }

  @override
  Future<OpenAllResult> openAll(String sessionId) async {
    final res = await apiClient.post('${_path(sessionId)}/open-all', token: await tokenProvider());
    final speaking = _speaking(res);
    return OpenAllResult(
      state: SpeakingModeState.fromJson(speaking),
      opened: _ids(speaking['opened']),
      skipped: _ids(speaking['skipped']),
    );
  }

  @override
  Future<SpeakingModeState> closeAll(String sessionId) async {
    final res = await apiClient.post('${_path(sessionId)}/close-all', token: await tokenProvider());
    return SpeakingModeState.fromJson(_speaking(res));
  }

  @override
  Future<bool> sync(String sessionId) async {
    final res = await apiClient.post(
      '/sessions/${Uri.encodeComponent(sessionId)}/speaking/sync',
      token: await tokenProvider(),
    );
    return _speaking(res)['granted'] == true;
  }

  @override
  Future<void> recordActivity(String sessionId, Map<int, int> secondsByStudent) async {
    if (secondsByStudent.isEmpty) return;
    await apiClient.post(
      '${_path(sessionId)}/activity',
      body: {
        'items': [
          for (final e in secondsByStudent.entries) {'student_id': e.key, 'seconds': e.value},
        ],
      },
      token: await tokenProvider(),
    );
  }

  static Map<String, dynamic> _report(dynamic response) {
    final map = response is Map<String, dynamic> ? response : const <String, dynamic>{};
    return map['report'] is Map<String, dynamic> ? map['report'] as Map<String, dynamic> : const {};
  }

  @override
  Future<SpeakingReport> fetchSessionReport(String sessionId) async {
    final res = await apiClient.get('${_path(sessionId)}/report', token: await tokenProvider());
    return SpeakingReport.fromJson(_report(res));
  }

  @override
  Future<SpeakingReport> fetchCohortReport(int cohortId) async {
    final res = await apiClient.get('/teacher/cohorts/$cohortId/speaking-report', token: await tokenProvider());
    return SpeakingReport.fromJson(_report(res));
  }
}
