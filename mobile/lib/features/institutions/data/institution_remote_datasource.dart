import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../classroom/domain/entities/speaking_report.dart';
import '../domain/institution_entities.dart';

/// Arabic message of a failed call (the server already writes them in Arabic).
String institutionErrorMessage(Object error) {
  if (error is ServerException) {
    final data = error.data;
    if (data is Map && data['errors'] is Map) {
      final first = (data['errors'] as Map).values.whereType<List>().expand((e) => e).firstOrNull;
      if (first != null) return first.toString();
    }
    return error.message;
  }
  if (error is NetworkException) return error.message;
  return 'تعذر إتمام العملية، أعد المحاولة.';
}

/// Endpoints of the institution owner (/institution/*), the teacher's invitations
/// (/teacher/institutions/*) and the public directory (/institutions, /tracks).
class InstitutionRemoteDataSource {
  final ApiClient apiClient;
  final Future<String?> Function() tokenProvider;

  InstitutionRemoteDataSource({required this.apiClient, required this.tokenProvider});

  static Map<String, dynamic> _map(dynamic v) => v is Map<String, dynamic> ? v : const <String, dynamic>{};
  static List<Map<String, dynamic>> _list(dynamic v) =>
      v is List ? v.whereType<Map<String, dynamic>>().toList() : const <Map<String, dynamic>>[];

  // ---------------------------------------------------------------- owner

  Future<InstitutionProfile> fetchInstitution() async {
    final res = await apiClient.get('/institution', token: await tokenProvider());
    return InstitutionProfile.fromJson(_map(_map(res)['data']));
  }

  Future<InstitutionProfile> updateProfile(Map<String, dynamic> fields) async {
    final res = await apiClient.patch('/institution', body: fields, token: await tokenProvider());
    return InstitutionProfile.fromJson(_map(_map(res)['data']));
  }

  Future<InstitutionProfile> uploadIdDocument(List<int> bytes, String filename) async {
    final res = await apiClient.postMultipartBytes(
      '/institution/id-document',
      fileField: 'document',
      bytes: bytes,
      filename: filename,
      token: await tokenProvider(),
      timeout: const Duration(minutes: 2),
    );
    return InstitutionProfile.fromJson(_map(_map(res)['data']));
  }

  Future<List<InstitutionMemberEntry>> fetchMembers() async {
    final res = await apiClient.get('/institution/members', token: await tokenProvider());
    return _list(_map(res)['data']).map(InstitutionMemberEntry.fromJson).toList();
  }

  Future<String> invite(String identifier, {String role = 'teacher'}) async {
    final res = await apiClient.post('/institution/members',
        body: {'identifier': identifier, 'role': role}, token: await tokenProvider());
    return _map(res)['message']?.toString() ?? 'أُرسلت الدعوة.';
  }

  Future<void> changeRole(int memberId, String role) async {
    await apiClient.patch('/institution/members/$memberId', body: {'role': role}, token: await tokenProvider());
  }

  Future<void> removeMember(int memberId) async {
    await apiClient.delete('/institution/members/$memberId', token: await tokenProvider());
  }

  Future<List<InstitutionCohortEntry>> fetchCohorts() async {
    final res = await apiClient.get('/institution/cohorts', token: await tokenProvider());
    return _list(_map(res)['data']).map(InstitutionCohortEntry.fromJson).toList();
  }

  Future<InstitutionCohortEntry> createCohort(Map<String, dynamic> body) async {
    final res = await apiClient.post('/institution/cohorts', body: body, token: await tokenProvider());
    return InstitutionCohortEntry.fromJson(_map(_map(res)['data']));
  }

  Future<InstitutionCohortEntry> updateCohort(int cohortId, Map<String, dynamic> body) async {
    final res = await apiClient.patch('/institution/cohorts/$cohortId', body: body, token: await tokenProvider());
    return InstitutionCohortEntry.fromJson(_map(_map(res)['data']));
  }

  Future<SpeakingReport> fetchCohortSpeakingReport(int cohortId) async {
    final res = await apiClient.get('/institution/cohorts/$cohortId/speaking-report', token: await tokenProvider());
    return SpeakingReport.fromJson(_map(_map(res)['report']));
  }

  Future<InstitutionEarnings> fetchEarnings() async {
    final res = await apiClient.get('/institution/earnings', token: await tokenProvider());
    return InstitutionEarnings.fromJson(_map(res));
  }

  Future<String> requestPayout({required double amount, required String ccpAccount, required String holderName}) async {
    final res = await apiClient.post(
      '/institution/payouts/request',
      body: {
        'amount': amount,
        'payout_method': 'ccp',
        'ccp_account': ccpAccount,
        'account_holder_name': holderName,
      },
      token: await tokenProvider(),
    );
    return _map(res)['message']?.toString() ?? 'أُرسل طلب السحب.';
  }

  // ---------------------------------------------------------------- teacher

  Future<List<TeacherMembership>> fetchTeacherMemberships() async {
    final res = await apiClient.get('/teacher/institutions', token: await tokenProvider());
    return _list(_map(res)['data']).map(TeacherMembership.fromJson).toList();
  }

  Future<List<TeacherMembership>> respond(int membershipId, String action) async {
    assert(const {'accept', 'decline', 'leave'}.contains(action));
    final res = await apiClient.post('/teacher/institutions/$membershipId/$action', body: const {}, token: await tokenProvider());
    return _list(_map(res)['data']).map(TeacherMembership.fromJson).toList();
  }

  // ---------------------------------------------------------------- administration

  Future<List<AdminInstitutionEntry>> fetchAdminInstitutions({String? status}) async {
    final query = status == null ? '' : '?status=${Uri.encodeComponent(status)}';
    final res = await apiClient.get('/admin/institutions$query', token: await tokenProvider());
    return _list(_map(res)['data']).map(AdminInstitutionEntry.fromJson).toList();
  }

  /// action: approve | reject | suspend | reinstate. Reject and suspend need a reason.
  Future<String> decide(int institutionId, String action, {String? reason}) async {
    assert(const {'approve', 'reject', 'suspend', 'reinstate'}.contains(action));
    final res = await apiClient.post(
      '/admin/institutions/$institutionId/$action',
      body: {if (reason != null) 'reason': reason},
      token: await tokenProvider(),
    );
    return _map(res)['message']?.toString() ?? 'تم.';
  }

  // ---------------------------------------------------------------- public

  Future<TracksCatalog> fetchCatalog() async {
    try {
      final res = await apiClient.get('/tracks');
      return TracksCatalog.fromJson(_map(_map(res)['data']));
    } catch (_) {
      return TracksCatalog.fallback;
    }
  }

  Future<List<InstitutionSummary>> fetchDirectory({String? type}) async {
    final query = type == null ? '' : '?type=${Uri.encodeComponent(type)}';
    final res = await apiClient.get('/institutions$query');
    return _list(_map(res)['data']).map(InstitutionSummary.fromJson).toList();
  }
}
