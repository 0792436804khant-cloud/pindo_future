import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../classroom/domain/entities/speaking_report.dart';
import '../../cohorts/data/models/study_cohort_model.dart';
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

  /// One cohort with its students, the teacher's sessions (attendance, recordings) and its money.
  Future<Map<String, dynamic>> fetchCohortDetail(int cohortId) async {
    final res = await apiClient.get('/institution/cohorts/$cohortId', token: await tokenProvider());
    return _map(_map(res)['data']);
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

  /// Asks for a withdrawal to CCP, or to a bank account when [bankName] and [bankRib] are given.
  Future<String> requestPayout({
    required double amount,
    String ccpAccount = '',
    required String holderName,
    String? bankName,
    String? bankRib,
  }) async {
    final bank = (bankName ?? '').isNotEmpty && (bankRib ?? '').isNotEmpty;
    final res = await apiClient.post(
      '/institution/payouts/request',
      body: {
        'amount': amount,
        'payout_method': bank ? 'bank_transfer' : 'ccp',
        if (bank) ...{'bank_name': bankName, 'bank_account_rib': bankRib} else 'ccp_account': ccpAccount,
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

  /// Public cohorts of a branch (languages or academy) for students, with the institution's name
  /// when the cohort belongs to one.
  Future<List<TrackCohort>> fetchTrackCohorts({
    required String track,
    String? language,
    String? cefrLevel,
    String? field,
    int? institutionId,
    String? search,
  }) async {
    final query = <String, String>{
      'track': track,
      if (language != null) 'language': language,
      if (cefrLevel != null) 'cefr_level': cefrLevel,
      if (field != null) 'field': field,
      if (institutionId != null) 'institution_id': '$institutionId',
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    };
    final res = await apiClient.get('/cohorts?${Uri(queryParameters: query).query}', token: await tokenProvider());
    return _list(_map(res)['data']).map(TrackCohort.fromJson).toList();
  }

  Future<void> joinFreeCohort(int cohortId, {String packageType = 'full_bundle'}) async {
    await apiClient.post('/student/cohorts/$cohortId/join', body: {'package_type': packageType}, token: await tokenProvider());
  }

  /// Public page of one approved institution (anyone can open it).
  Future<InstitutionPublicPage> fetchInstitutionPage(String slug) async {
    final res = await apiClient.get('/institutions/$slug', token: await tokenProvider());
    return InstitutionPublicPage.fromJson(_map(_map(res)['data']));
  }

  Future<List<InstitutionSummary>> fetchDirectory({String? type}) async {
    final query = type == null ? '' : '?type=${Uri.encodeComponent(type)}';
    final res = await apiClient.get('/institutions$query');
    return _list(_map(res)['data']).map(InstitutionSummary.fromJson).toList();
  }
}

/// A public cohort of the languages / academy branch.
class TrackCohort {
  final StudyCohortModel cohort;
  final InstitutionCohortEntry details;
  final String? institutionName;
  final String? institutionType;

  const TrackCohort({required this.cohort, required this.details, this.institutionName, this.institutionType});

  factory TrackCohort.fromJson(Map<String, dynamic> json) {
    final institution = json['institution'] is Map<String, dynamic> ? json['institution'] as Map<String, dynamic> : null;
    return TrackCohort(
      cohort: StudyCohortModel.fromJson(json),
      details: InstitutionCohortEntry.fromJson(json),
      institutionName: institution?['name']?.toString(),
      institutionType: institution?['type']?.toString(),
    );
  }
}
