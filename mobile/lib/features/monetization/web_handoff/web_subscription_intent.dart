/// The subscription a student chose in the Google Play app, finished on the website.
class WebSubscriptionIntent {
  final int? cohortId;

  /// Set when one extra session, or a course, is paid instead of a cohort offer.
  final String? sessionId;
  final int? courseId;
  final String cohortName;
  final String teacherName;
  final String subject;
  final String packageName;
  final String? packageType;
  final int priceDzd;
  final int? livePriceDzd;
  final int? libraryPriceDzd;
  final int? includedSessionsCount;
  final bool isQuickRenewal;

  const WebSubscriptionIntent({
    this.cohortId,
    this.sessionId,
    this.courseId,
    required this.cohortName,
    required this.teacherName,
    required this.subject,
    required this.packageName,
    this.packageType,
    required this.priceDzd,
    this.livePriceDzd,
    this.libraryPriceDzd,
    this.includedSessionsCount,
    this.isQuickRenewal = false,
  });

  Map<String, dynamic> toJson() => {
        if (cohortId != null) 'cohort_id': cohortId,
        if (sessionId != null) 'session_id': sessionId,
        if (courseId != null) 'course_id': courseId,
        'cohort_name': cohortName,
        'teacher_name': teacherName,
        'subject': subject,
        'package_name': packageName,
        if (packageType != null) 'package_type': packageType,
        'price_dzd': priceDzd,
        if (livePriceDzd != null) 'live_price_dzd': livePriceDzd,
        if (libraryPriceDzd != null) 'library_price_dzd': libraryPriceDzd,
        if (includedSessionsCount != null) 'included_sessions_count': includedSessionsCount,
        'is_quick_renewal': isQuickRenewal,
      };

  factory WebSubscriptionIntent.fromJson(Map<String, dynamic> json) {
    int? asInt(Object? v) => v == null ? null : int.tryParse(v.toString());

    return WebSubscriptionIntent(
      cohortId: asInt(json['cohort_id']),
      sessionId: json['session_id']?.toString(),
      courseId: asInt(json['course_id']),
      cohortName: (json['cohort_name'] ?? '').toString(),
      teacherName: (json['teacher_name'] ?? '').toString(),
      subject: (json['subject'] ?? '').toString(),
      packageName: (json['package_name'] ?? '').toString(),
      packageType: json['package_type']?.toString(),
      priceDzd: asInt(json['price_dzd']) ?? 0,
      livePriceDzd: asInt(json['live_price_dzd']),
      libraryPriceDzd: asInt(json['library_price_dzd']),
      includedSessionsCount: asInt(json['included_sessions_count']),
      isQuickRenewal: json['is_quick_renewal'] == true || json['is_quick_renewal'] == 1,
    );
  }
}

/// "خلال 24 ساعة" / "خلال يومين" – how long the receipt review takes, in words.
String reviewEtaPhrase(int hours) {
  final h = hours < 1 ? 24 : hours;
  if (h % 24 == 0) {
    final days = h ~/ 24;
    if (days == 1) return 'خلال يوم واحد';
    if (days == 2) return 'خلال يومين';
    if (days <= 10) return 'خلال $days أيام';
    return 'خلال $days يومًا';
  }
  if (h == 1) return 'خلال ساعة واحدة';
  if (h == 2) return 'خلال ساعتين';
  if (h <= 10) return 'خلال $h ساعات';
  return 'خلال $h ساعة';
}

/// Path, remaining query and fragment of [uri] without the [name] parameter.
String addressWithout(Uri uri, String name) {
  final params = Map<String, String>.from(uri.queryParameters)..remove(name);
  final query = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
  final fragment = uri.hasFragment ? '#${uri.fragment}' : '';

  return '${uri.path}$query$fragment';
}
