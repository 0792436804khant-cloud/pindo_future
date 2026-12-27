import '../../../core/network/api_client.dart';

/// What the search box finds. [cohort] is a study group («فوج»).
enum SearchKind { teacher, live, institution, cohort }

class SearchResult {
  final SearchKind kind;
  final int id;
  final String name;
  final String subtitle;
  final String? imageUrl;
  final bool verified;
  final bool isLive;

  /// The student may enter this live class now.
  final bool canJoin;
  final String? sessionId;
  final String? teacherId;

  /// The institution's page (also set for the cohorts and classes of an institution).
  final String? slug;
  final String? institutionType;
  final List<String> offers;

  const SearchResult({
    required this.kind,
    required this.id,
    required this.name,
    this.subtitle = '',
    this.imageUrl,
    this.verified = false,
    this.isLive = false,
    this.canJoin = false,
    this.sessionId,
    this.teacherId,
    this.slug,
    this.institutionType,
    this.offers = const [],
  });

  static String? _text(dynamic v) => v == null || v.toString().isEmpty ? null : v.toString();

  /// Null for a kind this version of the app does not know.
  static SearchResult? fromJson(Map<String, dynamic> json) {
    final kind = SearchKind.values.asNameMap()[json['type']];
    if (kind == null) return null;
    return SearchResult(
      kind: kind,
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      subtitle: json['subtitle']?.toString() ?? '',
      imageUrl: _text(json['image_url']),
      verified: json['verified'] == true,
      isLive: json['is_live'] == true,
      canJoin: json['can_join'] == true,
      sessionId: _text(json['session_id']),
      teacherId: _text(json['teacher_id']),
      slug: _text(json['slug']),
      institutionType: _text(json['institution_type']),
      offers: (json['offers'] as List? ?? const []).map((e) => e.toString()).toList(),
    );
  }
}

class SearchPage {
  final List<SearchResult> items;
  final int total;
  final bool hasMore;

  const SearchPage(this.items, {this.total = 0, this.hasMore = false});
}

/// One search for teachers, live classes, schools, academies and cohorts (GET /search).
class SearchApi {
  SearchApi({ApiClient? apiClient, this.tokenProvider}) : _api = apiClient ?? ApiClient();

  final ApiClient _api;

  /// The account decides which live classes can be entered; searching works without one.
  final Future<String?> Function()? tokenProvider;

  static const int pageSize = 20;

  /// [type]: teacher, live, school, academy or cohort; null searches everything.
  Future<SearchPage> search(String query, {String? type, int offset = 0}) async {
    final params = <String, String>{
      if (query.isNotEmpty) 'q': query,
      if (type != null) 'type': type,
      if (offset > 0) 'offset': '$offset',
      'limit': '$pageSize',
    };
    final response = await _api.get('/search?${Uri(queryParameters: params).query}', token: await tokenProvider?.call());
    final data = response is Map ? response['data'] : null;
    if (data is! List) return const SearchPage([]);
    return SearchPage(
      data.whereType<Map<String, dynamic>>().map(SearchResult.fromJson).nonNulls.toList(),
      total: ((response as Map)['total'] as num?)?.toInt() ?? data.length,
      hasMore: response['has_more'] == true,
    );
  }
}
