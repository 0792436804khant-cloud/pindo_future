import 'package:flutter/foundation.dart';

import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';
import '../../cohorts/data/models/study_cohort_model.dart';
import '../../cohorts/domain/entities/study_cohort_entity.dart';

/// A cohort on its teacher's page, with the school or academy that owns it, if any.
class TeacherCohort {
  final StudyCohortEntity cohort;
  final String? institutionName;

  const TeacherCohort(this.cohort, {this.institutionName});

  factory TeacherCohort.fromJson(Map<String, dynamic> json) {
    final name = json['institution'] is Map ? json['institution']['name']?.toString().trim() : null;
    return TeacherCohort(StudyCohortModel.fromJson(json), institutionName: name == null || name.isEmpty ? null : name);
  }
}

/// A teacher the student follows.
class FollowedTeacher {
  final int id;
  final String teacherId;
  final String name;
  final bool verified;
  final List<String> subjects;
  final String? avatarUrl;
  final int openCohorts;

  const FollowedTeacher({
    required this.id,
    required this.teacherId,
    required this.name,
    this.verified = false,
    this.subjects = const [],
    this.avatarUrl,
    this.openCohorts = 0,
  });

  factory FollowedTeacher.fromJson(Map<String, dynamic> json) => FollowedTeacher(
        id: (json['id'] as num?)?.toInt() ?? 0,
        teacherId: json['teacher_id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        verified: json['is_verified'] == true,
        subjects: (json['teaching_subjects'] as List? ?? const []).map((e) => e.toString()).toList(),
        avatarUrl: (json['avatar_url']?.toString() ?? '').isEmpty ? null : json['avatar_url'].toString(),
        openCohorts: (json['open_cohorts'] as num?)?.toInt() ?? 0,
      );
}

/// What a teacher's page needs: the cohorts, the student's place in them, and following.
class TeacherPageApi {
  final ApiClient _api;
  final Future<String?> Function() _token;

  TeacherPageApi({ApiClient? apiClient, Future<String?> Function()? tokenProvider})
      : _api = apiClient ?? ApiClient(),
        _token = tokenProvider ?? AuthLocalDataSourceImpl().getToken;

  ApiClient get client => _api;
  Future<String?> Function() get token => _token;

  /// Moves each time a teacher is followed or left, so that open lists read again.
  static final ValueNotifier<int> followChanges = ValueNotifier(0);

  static List<Map<String, dynamic>> _rows(Object? response) {
    final data = response is Map ? response['data'] : null;
    return data is List ? data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
  }

  /// Every cohort a student can enter now, school support and languages alike.
  Future<List<TeacherCohort>> cohortsOf(int teacherUserId) async =>
      _rows(await _api.get('/cohorts?teacher_id=$teacherUserId&per_page=100')).map(TeacherCohort.fromJson).toList();

  /// Cohorts where this student is an active member.
  Future<Set<int>> myCohortIds() async => {
        for (final row in _rows(await _api.get('/student/cohorts', token: await _token())))
          if (row['pivot'] is Map && row['pivot']['status'] == 'active') (row['id'] as num).toInt(),
      };

  /// Follows or leaves; answers the number of followers now.
  Future<int> setFollowing(String teacherId, bool follow) async {
    final path = '/student/followed-teachers/${Uri.encodeComponent(teacherId)}';
    final token = await _token();
    final response = follow ? await _api.post(path, body: const {}, token: token) : await _api.delete(path, token: token);
    followChanges.value++;
    final data = response is Map ? response['data'] : null;
    return data is Map ? (data['followers'] as num?)?.toInt() ?? 0 : 0;
  }

  Future<List<FollowedTeacher>> followed() async =>
      _rows(await _api.get('/student/followed-teachers', token: await _token())).map(FollowedTeacher.fromJson).toList();
}
