import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';
import '../domain/entities/free_cohort.dart';

/// Entry requests of free cohorts and the agreement with the administration.
class FreeCohortApi {
  final ApiClient apiClient;
  final Future<String?> Function() tokenProvider;

  FreeCohortApi({ApiClient? apiClient, Future<String?> Function()? tokenProvider})
      : apiClient = apiClient ?? ApiClient(),
        tokenProvider = tokenProvider ?? AuthLocalDataSourceImpl().getToken;

  static List<Map<String, dynamic>> _rows(Object? response) {
    final data = response is Map ? response['data'] : null;
    return data is List ? data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
  }

  static String _message(Object? response, String fallback) =>
      response is Map && response['message'] is String ? response['message'] as String : fallback;

  /// Words for the person; never a technical text.
  static String errorText(Object e) => e is ServerException && RegExp('[\u0600-\u06FF]').hasMatch(e.message)
      ? e.message
      : 'تعذر الاتصال. تأكد من الإنترنت ثم حاول مرة أخرى.';

  // ── Student ──────────────────────────────────────────────────────────────
  Future<void> ask(int cohortId, {required String packageType, String? message}) async {
    await apiClient.post('/student/cohorts/$cohortId/join',
        body: {
          'package_type': packageType,
          'by_request': true,
          if (message != null && message.trim().isNotEmpty) 'message': message.trim(),
        },
        token: await tokenProvider());
  }

  Future<List<MyJoinRequest>> mine() async =>
      _rows(await apiClient.get('/student/join-requests', token: await tokenProvider()))
          .map(MyJoinRequest.fromJson)
          .toList();

  Future<void> withdraw(int cohortId) async =>
      apiClient.delete('/student/cohorts/$cohortId/join-request', token: await tokenProvider());

  // ── Teacher and institution ──────────────────────────────────────────────
  Future<List<CohortJoinRequest>> waiting({int? cohortId}) async => _rows(await apiClient
          .get('/cohort-join-requests${cohortId == null ? '' : '?cohort_id=$cohortId'}', token: await tokenProvider()))
      .map(CohortJoinRequest.fromJson)
      .toList();

  Future<String> accept(int requestId) async => _message(
      await apiClient.post('/cohort-join-requests/$requestId/accept', body: const {}, token: await tokenProvider()),
      'دخل التلميذ إلى الفوج.');

  Future<String> reject(int requestId, {String? reason}) async => _message(
      await apiClient.post('/cohort-join-requests/$requestId/reject',
          body: {if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim()},
          token: await tokenProvider()),
      'رفضت الطلب.');

  Future<String> askAdministration(int cohortId, {String? note}) async => _message(
      await apiClient.post('/cohorts/$cohortId/free-review',
          body: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()}, token: await tokenProvider()),
      'أرسلنا طلبك إلى الإدارة.');

  Future<String> acceptTerms(int cohortId) async => _message(
      await apiClient.post('/cohorts/$cohortId/free-review/accept-terms', body: const {}, token: await tokenProvider()),
      'قبلت الشروط، والفوج مفتوح الآن.');
}
