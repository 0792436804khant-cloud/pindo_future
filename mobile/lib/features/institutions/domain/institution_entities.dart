/// Languages & Academies: what the apps read from /institution, /institutions and /tracks.
library;

import '../../cohorts/domain/entities/cohort_offers.dart';
import '../../cohorts/domain/entities/free_cohort.dart';

int _int(Object? v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0;
int? _intOrNull(Object? v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
double _double(Object? v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0;
String? _str(Object? v) {
  final s = v?.toString();
  return (s == null || s.trim().isEmpty) ? null : s;
}

Map<String, dynamic> _map(Object? v) => v is Map<String, dynamic> ? v : const <String, dynamic>{};
List<Map<String, dynamic>> _maps(Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

/// Institution review states (backend Institution::STATUS_*).
class InstitutionStatus {
  static const pending = 'pending';
  static const approved = 'approved';
  static const rejected = 'rejected';
  static const suspended = 'suspended';
}

class InstitutionStats {
  final int teachers;
  final int pendingInvitations;
  final int cohorts;
  final int activeCohorts;
  final int students;
  final double netEarned;
  final double availableBalance;

  const InstitutionStats({
    this.teachers = 0,
    this.pendingInvitations = 0,
    this.cohorts = 0,
    this.activeCohorts = 0,
    this.students = 0,
    this.netEarned = 0,
    this.availableBalance = 0,
  });

  factory InstitutionStats.fromJson(Map<String, dynamic> json) => InstitutionStats(
        teachers: _int(json['teachers']),
        pendingInvitations: _int(json['pending_invitations']),
        cohorts: _int(json['cohorts']),
        activeCohorts: _int(json['active_cohorts']),
        students: _int(json['students']),
        netEarned: _double(json['net_earned']),
        availableBalance: _double(json['available_balance']),
      );
}

class InstitutionProfile {
  final int id;
  final String slug;
  final String type;
  final String typeLabel;
  final String track;
  final String name;
  final String? description;
  final int? wilaya;
  final String? city;
  final String? phone;
  final String status;
  final String statusLabel;
  final String? reviewNote;
  final bool hasIdDocument;
  final String? idDocumentUrl;
  final InstitutionStats stats;
  final String? logoUrl;
  final String? coverUrl;
  final String? headline;

  /// What the institution teaches (AutoCAD, accounting, cooking...), shown on its page.
  final List<String> specialties;
  final int? yearsOfExperience;
  final String? address;
  final String? websiteUrl;
  final String? facebookUrl;
  final String? instagramUrl;
  final String? youtubeUrl;
  final String? telegramUrl;

  const InstitutionProfile({
    required this.id,
    required this.slug,
    required this.type,
    required this.typeLabel,
    required this.track,
    required this.name,
    this.description,
    this.wilaya,
    this.city,
    this.phone,
    required this.status,
    required this.statusLabel,
    this.reviewNote,
    this.hasIdDocument = false,
    this.idDocumentUrl,
    this.stats = const InstitutionStats(),
    this.logoUrl,
    this.coverUrl,
    this.headline,
    this.specialties = const [],
    this.yearsOfExperience,
    this.address,
    this.websiteUrl,
    this.facebookUrl,
    this.instagramUrl,
    this.youtubeUrl,
    this.telegramUrl,
  });

  /// Same institution with a new logo or cover (after an upload).
  InstitutionProfile withImages({String? logoUrl, String? coverUrl, bool clearLogo = false}) => InstitutionProfile(
        id: id,
        slug: slug,
        type: type,
        typeLabel: typeLabel,
        track: track,
        name: name,
        description: description,
        wilaya: wilaya,
        city: city,
        phone: phone,
        status: status,
        statusLabel: statusLabel,
        reviewNote: reviewNote,
        hasIdDocument: hasIdDocument,
        idDocumentUrl: idDocumentUrl,
        stats: stats,
        logoUrl: clearLogo ? null : (logoUrl ?? this.logoUrl),
        coverUrl: coverUrl ?? this.coverUrl,
        headline: headline,
        specialties: specialties,
        yearsOfExperience: yearsOfExperience,
        address: address,
        websiteUrl: websiteUrl,
        facebookUrl: facebookUrl,
        instagramUrl: instagramUrl,
        youtubeUrl: youtubeUrl,
        telegramUrl: telegramUrl,
      );

  /// How far the owner is in setting up the institution (for the steps guide).
  bool get hasShowcase => logoUrl != null && (description ?? '').isNotEmpty;

  bool get isApproved => status == InstitutionStatus.approved;
  bool get isPending => status == InstitutionStatus.pending;
  bool get isRejected => status == InstitutionStatus.rejected;
  bool get isSuspended => status == InstitutionStatus.suspended;
  bool get isLanguageSchool => track == 'languages';

  /// The owner may (re)send the ID card while the institution waits or was rejected.
  bool get canSendIdDocument => isPending || isRejected;

  factory InstitutionProfile.fromJson(Map<String, dynamic> json) => InstitutionProfile(
        id: _int(json['id']),
        slug: json['slug']?.toString() ?? '',
        type: json['type']?.toString() ?? '',
        typeLabel: json['type_label']?.toString() ?? '',
        track: json['track']?.toString() ?? 'languages',
        name: json['name']?.toString() ?? '',
        description: _str(json['description']),
        wilaya: _intOrNull(json['wilaya']),
        city: _str(json['city']),
        phone: _str(json['phone']),
        status: json['status']?.toString() ?? InstitutionStatus.pending,
        statusLabel: json['status_label']?.toString() ?? '',
        reviewNote: _str(json['review_note']),
        hasIdDocument: json['has_id_document'] == true,
        idDocumentUrl: _str(json['id_document_url']),
        stats: InstitutionStats.fromJson(_map(json['stats'])),
        logoUrl: _str(json['logo_url']),
        coverUrl: _str(json['cover_url']),
        headline: _str(json['headline']),
        specialties: _strings(json['specialties']),
        yearsOfExperience: _intOrNull(json['years_of_experience']),
        address: _str(json['address']),
        websiteUrl: _str(json['website_url']),
        facebookUrl: _str(json['facebook_url']),
        instagramUrl: _str(json['instagram_url']),
        youtubeUrl: _str(json['youtube_url']),
        telegramUrl: _str(json['telegram_url']),
      );
}

/// A teacher in the institution (active member or pending invitation).
class InstitutionMemberEntry {
  final int id;
  final String role;
  final String status;
  final int activeCohorts;
  final int teacherUserId;
  final String teacherName;
  final String? teacherEmail;
  final String? teacherCode;
  final List<String> subjects;
  final bool isVerified;

  const InstitutionMemberEntry({
    required this.id,
    required this.role,
    required this.status,
    this.activeCohorts = 0,
    required this.teacherUserId,
    required this.teacherName,
    this.teacherEmail,
    this.teacherCode,
    this.subjects = const [],
    this.isVerified = false,
  });

  bool get isActive => status == 'active';
  bool get isInvited => status == 'invited';
  bool get isManager => role == 'manager';

  factory InstitutionMemberEntry.fromJson(Map<String, dynamic> json) {
    final teacher = _map(json['teacher']);
    return InstitutionMemberEntry(
      id: _int(json['id']),
      role: json['role']?.toString() ?? 'teacher',
      status: json['status']?.toString() ?? 'invited',
      activeCohorts: _int(json['active_cohorts']),
      teacherUserId: _int(teacher['id']),
      teacherName: teacher['name']?.toString() ?? '',
      teacherEmail: _str(teacher['email']),
      teacherCode: _str(teacher['teacher_id']),
      subjects: teacher['subjects'] is List ? (teacher['subjects'] as List).map((e) => e.toString()).toList() : const [],
      isVerified: teacher['is_verified'] == true,
    );
  }
}

/// A cohort of the institution (or shown on a public institution page).
class InstitutionCohortEntry {
  final int id;
  final String name;
  final String subject;
  final String track;
  final String? language;
  final String? languageLabel;
  final String? cefrLevel;
  final String? field;
  final String? fieldLabel;
  final String? levelLabel;
  final int maxStudents;
  final int enrolledCount;
  final CohortOffers offers;
  final bool extraSessionsIsPaid;
  final int extraSessionPrice;
  final int includedSessions;
  final String? description;
  final bool isActive;
  final int? teacherId;
  final String? teacherName;

  /// The agreement with the administration when the cohort offers something free.
  final FreeReview? freeReview;

  /// Students who ask to enter and wait for an answer.
  final int waitingRequests;

  const InstitutionCohortEntry({
    required this.id,
    required this.name,
    required this.subject,
    required this.track,
    this.language,
    this.languageLabel,
    this.cefrLevel,
    this.field,
    this.fieldLabel,
    this.levelLabel,
    this.maxStudents = 0,
    this.enrolledCount = 0,
    this.offers = const CohortOffers(live: 0),
    this.extraSessionsIsPaid = false,
    this.extraSessionPrice = 0,
    this.includedSessions = 0,
    this.description,
    this.isActive = true,
    this.teacherId,
    this.teacherName,
    this.freeReview,
    this.waitingRequests = 0,
  });

  /// "الإنجليزية • B1" or "البرمجة • مبتدئ".
  String get levelSummary {
    final parts = <String>[
      if (languageLabel != null) languageLabel!,
      if (cefrLevel != null) cefrLevel!,
      if (fieldLabel != null) fieldLabel!,
      if (levelLabel != null) levelLabel!,
    ];
    return parts.join(' • ');
  }

  factory InstitutionCohortEntry.fromJson(Map<String, dynamic> json) {
    final teacher = _map(json['teacher']);
    return InstitutionCohortEntry(
      id: _int(json['id']),
      name: json['name']?.toString() ?? '',
      subject: json['subject']?.toString() ?? '',
      track: json['track']?.toString() ?? 'school',
      language: _str(json['language']),
      languageLabel: _str(json['language_label']),
      cefrLevel: _str(json['cefr_level']),
      field: _str(json['field']),
      fieldLabel: _str(json['field_label']),
      levelLabel: _str(json['level_label']),
      maxStudents: _int(json['max_students']),
      enrolledCount: _int(json['enrolled_count']),
      offers: CohortOffers.fromJson(json),
      extraSessionsIsPaid: json['extra_sessions_is_paid'] == true,
      extraSessionPrice: _double(json['extra_session_price_dzd']).round(),
      includedSessions: _int(json['included_sessions_count']),
      description: _str(json['description']),
      freeReview: FreeReview.fromJson(json['free_review']),
      waitingRequests: _int(json['waiting_requests']),
      isActive: json['is_active'] != false,
      teacherId: teacher.isEmpty ? null : _int(teacher['id']),
      teacherName: _str(teacher['name']),
    );
  }
}

/// A teacher's view of one institution: an invitation or a membership.
class TeacherMembership {
  final int id;
  final String role;
  final String status;
  final int activeCohorts;
  final InstitutionSummary institution;

  const TeacherMembership({
    required this.id,
    required this.role,
    required this.status,
    this.activeCohorts = 0,
    required this.institution,
  });

  bool get isInvitation => status == 'invited';
  bool get isManager => role == 'manager';

  factory TeacherMembership.fromJson(Map<String, dynamic> json) => TeacherMembership(
        id: _int(json['id']),
        role: json['role']?.toString() ?? 'teacher',
        status: json['status']?.toString() ?? 'invited',
        activeCohorts: _int(json['active_cohorts']),
        institution: InstitutionSummary.fromJson(_map(json['institution'])),
      );
}

/// Public card of an approved institution.
class InstitutionSummary {
  final int id;
  final String slug;
  final String type;
  final String typeLabel;
  final String track;
  final String name;
  final String? description;
  final int? wilaya;
  final String? city;
  final int activeCohorts;
  final String? logoUrl;
  final String? headline;

  const InstitutionSummary({
    required this.id,
    required this.slug,
    required this.type,
    required this.typeLabel,
    required this.track,
    required this.name,
    this.description,
    this.wilaya,
    this.city,
    this.activeCohorts = 0,
    this.logoUrl,
    this.headline,
  });

  factory InstitutionSummary.fromJson(Map<String, dynamic> json) => InstitutionSummary(
        id: _int(json['id']),
        slug: json['slug']?.toString() ?? '',
        type: json['type']?.toString() ?? '',
        typeLabel: json['type_label']?.toString() ?? '',
        track: json['track']?.toString() ?? 'languages',
        name: json['name']?.toString() ?? '',
        description: _str(json['description']),
        wilaya: _intOrNull(json['wilaya']),
        city: _str(json['city']),
        activeCohorts: _int(json['active_cohorts']),
        logoUrl: _str(json['logo_url']),
        headline: _str(json['headline']),
      );
}

/// The public page of an institution: its profile, teachers, open cohorts and showcase.
class InstitutionPublicPage {
  final InstitutionProfile profile;
  final List<Map<String, dynamic>> teachers;
  final List<InstitutionCohortEntry> cohorts;
  final List<Map<String, dynamic>> stories;
  final List<Map<String, dynamic>> results;
  final List<Map<String, dynamic>> gallery;

  const InstitutionPublicPage({
    required this.profile,
    this.teachers = const [],
    this.cohorts = const [],
    this.stories = const [],
    this.results = const [],
    this.gallery = const [],
  });

  factory InstitutionPublicPage.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> list(String key) =>
        (json[key] as List? ?? const []).whereType<Map<String, dynamic>>().toList();
    return InstitutionPublicPage(
      profile: InstitutionProfile.fromJson({'status': InstitutionStatus.approved, ...json}),
      teachers: list('teachers'),
      cohorts: list('cohorts').map(InstitutionCohortEntry.fromJson).toList(),
      stories: list('stories'),
      results: list('student_results'),
      gallery: list('gallery'),
    );
  }
}

/// A value and its Arabic label (languages, CEFR levels, academy fields).
class CatalogOption {
  final String value;
  final String label;

  const CatalogOption(this.value, this.label);
}

/// The tracks catalog from GET /tracks. Defaults mirror the server so forms work offline.
class TracksCatalog {
  final List<CatalogOption> languages;
  final List<CatalogOption> cefrLevels;
  final List<CatalogOption> academyFields;

  const TracksCatalog({required this.languages, required this.cefrLevels, required this.academyFields});

  static const fallback = TracksCatalog(
    languages: [
      CatalogOption('en', 'الإنجليزية'),
      CatalogOption('fr', 'الفرنسية'),
      CatalogOption('de', 'الألمانية'),
      CatalogOption('es', 'الإسبانية'),
      CatalogOption('it', 'الإيطالية'),
      CatalogOption('tr', 'التركية'),
      CatalogOption('zh', 'الصينية'),
      CatalogOption('ja', 'اليابانية'),
      CatalogOption('ko', 'الكورية'),
      CatalogOption('ru', 'الروسية'),
      CatalogOption('ar', 'العربية لغير الناطقين بها'),
    ],
    cefrLevels: [
      CatalogOption('A1', 'A1 مبتدئ'),
      CatalogOption('A2', 'A2 أساسي'),
      CatalogOption('B1', 'B1 متوسط'),
      CatalogOption('B2', 'B2 فوق المتوسط'),
      CatalogOption('C1', 'C1 متقدم'),
      CatalogOption('C2', 'C2 متمكن'),
    ],
    academyFields: [
      CatalogOption('programming', 'البرمجة'),
      CatalogOption('design', 'التصميم'),
      CatalogOption('quran', 'القرآن والتجويد'),
      CatalogOption('music', 'الموسيقى'),
      CatalogOption('marketing', 'التسويق الرقمي'),
      CatalogOption('photography', 'التصوير والمونتاج'),
      CatalogOption('business', 'إدارة الأعمال'),
      CatalogOption('other', 'مجالات أخرى'),
    ],
  );

  static List<CatalogOption> _options(Object? raw, List<CatalogOption> fallback) {
    final list = _maps(raw)
        .map((m) => CatalogOption(m['value']?.toString() ?? '', m['label']?.toString() ?? ''))
        .where((o) => o.value.isNotEmpty)
        .toList();
    return list.isEmpty ? fallback : list;
  }

  factory TracksCatalog.fromJson(Map<String, dynamic> json) => TracksCatalog(
        languages: _options(json['languages'], fallback.languages),
        cefrLevels: _options(json['cefr_levels'], fallback.cefrLevels),
        academyFields: _options(json['academy_fields'], fallback.academyFields),
      );

  String languageLabel(String? value) =>
      languages.where((o) => o.value == value).map((o) => o.label).firstOrNull ?? (value ?? '');

  String fieldLabel(String? value) =>
      academyFields.where((o) => o.value == value).map((o) => o.label).firstOrNull ?? (value ?? '');
}

/// Money of the institution (GET /institution/earnings, same shape as the teacher's).
class InstitutionEarnings {
  final double availableBalance;
  final double pendingPayout;

  /// Kept until a student's complaint about its receipt is settled.
  final double held;
  final double paidOut;
  final double totalNet;
  final double platformFees;

  /// Saved CCP / bank details, reused to prefill the withdrawal form.
  final String ccpAccount;
  final String accountHolderName;
  final String bankName;
  final String bankAccountRib;

  /// 'ccp' or 'bank_transfer': how the last withdrawal was asked for.
  final String preferredMethod;

  bool get hasBankAccount => bankName.isNotEmpty && bankAccountRib.isNotEmpty;

  const InstitutionEarnings({
    this.ccpAccount = '',
    this.accountHolderName = '',
    this.bankName = '',
    this.bankAccountRib = '',
    this.preferredMethod = 'ccp',
    this.availableBalance = 0,
    this.pendingPayout = 0,
    this.held = 0,
    this.paidOut = 0,
    this.totalNet = 0,
    this.platformFees = 0,
  });

  factory InstitutionEarnings.fromJson(Map<String, dynamic> json) {
    final summary = json['summary'] is Map<String, dynamic> ? json['summary'] as Map<String, dynamic> : json;
    final accounts = _map(json['payout_accounts']);
    return InstitutionEarnings(
      ccpAccount: accounts['ccp_account']?.toString() ?? '',
      accountHolderName: accounts['account_holder_name']?.toString() ?? '',
      bankName: accounts['bank_name']?.toString() ?? '',
      bankAccountRib: accounts['bank_account_rib']?.toString() ?? '',
      preferredMethod: accounts['preferred_method']?.toString() == 'bank_transfer' ? 'bank_transfer' : 'ccp',
      availableBalance: _double(summary['available_balance']),
      pendingPayout: _double(summary['pending_payout']),
      held: _double(summary['held_balance']),
      paidOut: _double(summary['paid_out']),
      totalNet: _double(summary['total_net_earned']),
      platformFees: _double(summary['platform_fees']),
    );
  }
}

/// One institution in the administration's review queue (GET /admin/institutions).
class AdminInstitutionEntry {
  final InstitutionProfile profile;
  final String ownerName;
  final String? ownerEmail;
  final String? ownerPhone;
  final String? createdAt;

  const AdminInstitutionEntry({
    required this.profile,
    required this.ownerName,
    this.ownerEmail,
    this.ownerPhone,
    this.createdAt,
  });

  /// Approve needs the ID card and a pending or rejected file (backend InstitutionReviewService).
  bool get canApprove => profile.hasIdDocument && (profile.isPending || profile.isRejected);
  bool get canReject => profile.isPending;
  bool get canSuspend => profile.isApproved;
  bool get canReinstate => profile.isSuspended;

  factory AdminInstitutionEntry.fromJson(Map<String, dynamic> json) {
    final owner = _map(json['owner']);
    return AdminInstitutionEntry(
      profile: InstitutionProfile.fromJson(json),
      ownerName: owner['name']?.toString() ?? '',
      ownerEmail: _str(owner['email']),
      ownerPhone: _str(owner['phone']),
      createdAt: _str(json['created_at']),
    );
  }
}

List<String> _strings(Object? v) =>
    v is List ? v.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList() : const [];
