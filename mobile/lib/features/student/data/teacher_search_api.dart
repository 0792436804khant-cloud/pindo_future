import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/courses/domain/entities/academic_curriculum.dart';

/// Teacher search for the student's home search box (GET /teachers).
///
/// The server matches every typed word against the teacher's name, ID, subjects and headline,
/// in any order and ignoring case and Arabic spelling variants.
class TeacherSearchApi {
  TeacherSearchApi({ApiClient? apiClient}) : _api = apiClient ?? ApiClient();

  final ApiClient _api;

  /// Results shown under the search box.
  static const int resultLimit = 20;

  Future<List<TeacherDirectoryItem>> search({
    String query = '',
    String? subject,
    String? track,
  }) async {
    final params = <String, String>{
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (subject != null && subject.isNotEmpty) 'subject': subject,
      if (track != null && track.isNotEmpty) 'track': track,
      'limit': '$resultLimit',
    };

    final response = await _api.get('/teachers?${Uri(queryParameters: params).query}');
    if (response is Map<String, dynamic> && response['data'] is List) {
      return (response['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map(TeacherDirectoryItem.fromJson)
          .toList();
    }

    return const [];
  }
}
