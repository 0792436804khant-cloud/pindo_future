import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';

/// One step of the verification card. Only the required ones decide the verification.
class VerificationTask {
  final String key;
  final String title;
  final String hint;
  final bool done;
  final bool required;

  const VerificationTask({required this.key, required this.title, this.hint = '', this.done = false, this.required = false});

  factory VerificationTask.fromJson(Map<String, dynamic> json) => VerificationTask(
        key: json['key']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        hint: json['hint']?.toString() ?? '',
        done: json['done'] == true,
        required: json['required'] == true,
      );
}

/// Where the teacher's verification stands, as the server says it.
class TeacherVerificationState {
  final String status;
  final String? rejectionReason;
  final String? phone;
  final String? kind;
  final String? kindDetails;
  final String? kindLabel;
  final String? idType;
  final String? proofType;
  final bool canChangeId;
  final List<VerificationTask> tasks;
  final Map<String, String> kinds;
  final Map<String, String> idTypes;
  final Map<String, String> proofTypes;

  const TeacherVerificationState({
    this.status = 'unverified',
    this.rejectionReason,
    this.phone,
    this.kind,
    this.kindDetails,
    this.kindLabel,
    this.idType,
    this.proofType,
    this.canChangeId = true,
    this.tasks = const [],
    this.kinds = const {},
    this.idTypes = const {},
    this.proofTypes = const {},
  });

  bool get isVerified => status == 'verified';
  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';

  /// The teacher still has something essential to send.
  bool get needsTeacher => isRejected || (!isVerified && !isPending);

  int get done => tasks.where((t) => t.done).length;

  factory TeacherVerificationState.fromJson(Map<String, dynamic> json) {
    String? text(String key) {
      final value = json[key]?.toString().trim() ?? '';
      return value.isEmpty ? null : value;
    }

    final options = json['options'] is Map ? json['options'] as Map : const {};
    Map<String, String> choices(String key) => {
          for (final o in (options[key] as List? ?? const []).whereType<Map>()) o['key'].toString(): o['label'].toString(),
        };

    return TeacherVerificationState(
      status: text('status') ?? 'unverified',
      rejectionReason: text('rejection_reason'),
      phone: text('phone'),
      kind: text('kind'),
      kindDetails: text('kind_details'),
      kindLabel: text('kind_label'),
      idType: text('id_document_type'),
      proofType: text('proof_type'),
      canChangeId: json['can_change_id'] != false,
      tasks: (json['tasks'] as List? ?? const [])
          .whereType<Map>()
          .map((t) => VerificationTask.fromJson(Map<String, dynamic>.from(t)))
          .toList(),
      kinds: choices('kinds'),
      idTypes: choices('id_types'),
      proofTypes: choices('proof_types'),
    );
  }
}

/// /teacher/verification/*: every call answers with the new state.
class TeacherVerificationApi {
  final ApiClient apiClient;
  final Future<String?> Function() tokenProvider;

  TeacherVerificationApi({ApiClient? apiClient, Future<String?> Function()? tokenProvider})
      : apiClient = apiClient ?? ApiClient(),
        tokenProvider = tokenProvider ?? (() => AuthLocalDataSourceImpl().getToken());

  static TeacherVerificationState _state(dynamic res) => TeacherVerificationState.fromJson(
      res is Map && res['data'] is Map ? Map<String, dynamic>.from(res['data'] as Map) : const {});

  Future<TeacherVerificationState> fetch() async =>
      _state(await apiClient.get('/teacher/verification/tasks', token: await tokenProvider()));

  Future<TeacherVerificationState> savePhone(String phone) => _save({'phone': phone});

  Future<TeacherVerificationState> saveKind(String kind, String details) =>
      _save({'kind': kind, 'kind_details': details.isEmpty ? null : details});

  Future<TeacherVerificationState> _save(Map<String, dynamic> body) async =>
      _state(await apiClient.patch('/teacher/verification/details', body: body, token: await tokenProvider()));

  /// slot: "id" (identity document) or "proof" (optional).
  Future<TeacherVerificationState> sendDocument(String slot, String type, Uint8List bytes, String filename) async =>
      _state(await apiClient.postMultipartBytes(
        '/teacher/verification/documents/$slot',
        fileField: 'document',
        bytes: bytes,
        filename: filename,
        fields: {'type': type},
        token: await tokenProvider(),
        timeout: const Duration(minutes: 3),
      ));
}
