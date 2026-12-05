import 'package:flutter/material.dart';
import '../../../../core/constants/algerian_education_constants.dart';
import 'teacher_showcase_entity.dart';

/// Represents an educational cycle / level of study
class AcademicLevel {
  final String id;
  final String title;
  final String arabicTitle;
  final String badge;
  final IconData icon;
  final Color accentColor;
  final List<Color> gradientColors;
  final List<AcademicYear> years;

  const AcademicLevel({
    required this.id,
    required this.title,
    required this.arabicTitle,
    required this.badge,
    required this.icon,
    required this.accentColor,
    required this.gradientColors,
    required this.years,
  });
}

/// Represents an academic year / grade within a level
class AcademicYear {
  final String id;
  final String levelId;
  final String title;
  final String arabicTitle;
  final String code;
  final List<AcademicSubject> subjects;

  const AcademicYear({
    required this.id,
    required this.levelId,
    required this.title,
    required this.arabicTitle,
    required this.code,
    required this.subjects,
  });
}

/// Represents a specific subject taught within an academic year
class AcademicSubject {
  final String id;
  final String title;
  final String arabicTitle;
  final IconData icon;
  final Color color;
  final String categoryTag;

  const AcademicSubject({
    required this.id,
    required this.title,
    required this.arabicTitle,
    required this.icon,
    required this.color,
    required this.categoryTag,
  });
}

/// Teacher directory item returned for subject queries
class TeacherDirectoryItem {
  final int id;
  final String name;
  final String email;
  final String teacherId;
  final String deepLinkUrl;
  final List<String> teachingLevels;
  final List<String> teachingYears;
  final List<String> teachingSubjects;
  final String headline;
  final String bio;
  final bool isLive;
  final String? liveSessionId;
  final int totalCourses;
  final int totalStudents;
  final String? avatarUrl;
  final int? yearsOfExperience;
  final List<StudentAchievementEntity> studentAchievements;

  const TeacherDirectoryItem({
    required this.id,
    required this.name,
    required this.email,
    required this.teacherId,
    required this.deepLinkUrl,
    required this.teachingLevels,
    required this.teachingYears,
    required this.teachingSubjects,
    required this.headline,
    required this.bio,
    required this.isLive,
    this.liveSessionId,
    required this.totalCourses,
    required this.totalStudents,
    this.avatarUrl,
    this.yearsOfExperience,
    this.studentAchievements = const [],
  });

  factory TeacherDirectoryItem.fromJson(Map<String, dynamic> json) {
    final activeSession = json['active_session'];
    final metrics = json['metrics'] as Map<String, dynamic>? ?? {};

    final rawAchievements = json['student_achievements'] as List<dynamic>? ?? [];
    final parsedAchievements = rawAchievements
        .whereType<Map<String, dynamic>>()
        .map((a) => StudentAchievementEntity.fromJson(a))
        .toList();

    final expRaw = json['years_of_experience'];
    final exp = expRaw is num ? expRaw.toInt() : int.tryParse(expRaw?.toString() ?? '');
    final avatar = json['avatar_url']?.toString();

    return TeacherDirectoryItem(
      id: json['id'] as int? ?? 0,
      name: json['name'] as String? ?? 'Instructor',
      email: json['email'] as String? ?? '',
      teacherId: json['teacher_id'] as String? ?? 'TCH_101',
      deepLinkUrl: json['deep_link_url'] as String? ?? '',
      teachingLevels: (json['teaching_levels'] as List? ?? []).map((e) => e.toString()).toList(),
      teachingYears: (json['teaching_years'] as List? ?? []).map((e) => e.toString()).toList(),
      teachingSubjects: (json['teaching_subjects'] as List? ?? []).map((e) => e.toString()).toList(),
      headline: json['headline'] as String? ?? 'Verified Instructor at Pindo Future',
      bio: json['bio'] as String? ?? '',
      isLive: activeSession != null && (activeSession['is_live'] == true),
      liveSessionId: activeSession != null ? activeSession['session_id'] as String? : null,
      totalCourses: metrics['total_courses'] as int? ?? 0,
      totalStudents: metrics['total_enrolled_students'] as int? ?? 0,
      avatarUrl: (avatar != null && avatar.trim().isNotEmpty) ? avatar : null,
      yearsOfExperience: exp,
      studentAchievements: parsedAchievements,
    );
  }
}

/// Comprehensive Educational Curriculum Catalog
class AcademicCurriculumCatalog {
  static const Color brightCyan = Color(0xFF00E5FF);
  static const Color electricPurple = Color(0xFF7C4DFF);
  static const Color deepIndigo = Color(0xFF311B92);
  static const Color neonEmerald = Color(0xFF10B981);
  static const Color warmAmber = Color(0xFFF59E0B);
  static const Color coralRose = Color(0xFFF43F5E);

  static List<AcademicLevel> getAllLevels() {
    return [
      // 1. PRIMARY SCHOOL
      AcademicLevel(
        id: 'primary',
        title: 'Primary School',
        arabicTitle: 'التعليم الابتدائي',
        badge: '5 Academic Years (1AP - 5AP)',
        icon: Icons.backpack_rounded,
        accentColor: neonEmerald,
        gradientColors: [
          const Color(0xFF064E3B).withValues(alpha: 0.85),
          const Color(0xFF059669).withValues(alpha: 0.45),
          const Color(0xFF0F172A).withValues(alpha: 0.90),
        ],
        years: [
          AcademicYear(
            id: '1ap',
            levelId: 'primary',
            title: '1st Year Primary',
            arabicTitle: 'السنة الأولى ابتدائي',
            code: '1AP',
            subjects: _getPrimarySubjects(),
          ),
          AcademicYear(
            id: '2ap',
            levelId: 'primary',
            title: '2nd Year Primary',
            arabicTitle: 'السنة الثانية ابتدائي',
            code: '2AP',
            subjects: _getPrimarySubjects(),
          ),
          AcademicYear(
            id: '3ap',
            levelId: 'primary',
            title: '3rd Year Primary',
            arabicTitle: 'السنة الثالثة ابتدائي',
            code: '3AP',
            subjects: _getPrimarySubjects(),
          ),
          AcademicYear(
            id: '4ap',
            levelId: 'primary',
            title: '4th Year Primary',
            arabicTitle: 'السنة الرابعة ابتدائي',
            code: '4AP',
            subjects: _getPrimarySubjects(),
          ),
          AcademicYear(
            id: '5ap',
            levelId: 'primary',
            title: '5th Year Primary (Graduation)',
            arabicTitle: 'السنة الخامسة ابتدائي (امتحان التخرج)',
            code: '5AP',
            subjects: _getPrimarySubjects(),
          ),
        ],
      ),

      // 2. MIDDLE SCHOOL (CEM)
      AcademicLevel(
        id: 'middle',
        title: 'Middle School (CEM)',
        arabicTitle: 'التعليم المتوسط',
        badge: '4 Academic Years (1AM - 4AM BEM)',
        icon: Icons.school_rounded,
        accentColor: brightCyan,
        gradientColors: [
          const Color(0xFF0C4A6E).withValues(alpha: 0.85),
          const Color(0xFF0284C7).withValues(alpha: 0.45),
          const Color(0xFF0F172A).withValues(alpha: 0.90),
        ],
        years: [
          AcademicYear(
            id: '1am',
            levelId: 'middle',
            title: '1st Middle School',
            arabicTitle: 'السنة الأولى متوسط',
            code: '1AM',
            subjects: _getMiddleSubjects(),
          ),
          AcademicYear(
            id: '2am',
            levelId: 'middle',
            title: '2nd Middle School',
            arabicTitle: 'السنة الثانية متوسط',
            code: '2AM',
            subjects: _getMiddleSubjects(),
          ),
          AcademicYear(
            id: '3am',
            levelId: 'middle',
            title: '3rd Middle School',
            arabicTitle: 'السنة الثالثة متوسط',
            code: '3AM',
            subjects: _getMiddleSubjects(),
          ),
          AcademicYear(
            id: '4am',
            levelId: 'middle',
            title: '4th Middle School (BEM Exam)',
            arabicTitle: 'السنة الرابعة متوسط (شهادة التعليم المتوسط BEM)',
            code: '4AM (BEM)',
            subjects: _getMiddleSubjects(),
          ),
        ],
      ),

      // 3. HIGH SCHOOL (SECONDARY)
      AcademicLevel(
        id: 'high',
        title: 'High School (Secondary)',
        arabicTitle: 'التعليم الثانوي',
        badge: '3 Academic Years (1AS - 3AS BAC)',
        icon: Icons.auto_stories_rounded,
        accentColor: electricPurple,
        gradientColors: [
          deepIndigo.withValues(alpha: 0.85),
          electricPurple.withValues(alpha: 0.50),
          const Color(0xFF0F172A).withValues(alpha: 0.90),
        ],
        years: [
          AcademicYear(
            id: '1as',
            levelId: 'high',
            title: '1st Year Secondary (Tronc Commun)',
            arabicTitle: 'السنة الأولى ثانوي (جذع مشترك)',
            code: '1AS',
            subjects: _getHighSchoolSubjects(),
          ),
          AcademicYear(
            id: '2as',
            levelId: 'high',
            title: '2nd Year Secondary (Filières)',
            arabicTitle: 'السنة الثانية ثانوي (تخصص شعب)',
            code: '2AS',
            subjects: _getHighSchoolSubjects(),
          ),
          AcademicYear(
            id: '3as_bac',
            levelId: 'high',
            title: '3rd Year Secondary (Baccalaureate - BAC)',
            arabicTitle: 'السنة الثالثة ثانوي (بكالوريا BAC)',
            code: '3AS (BAC)',
            subjects: _getHighSchoolSubjects(),
          ),
        ],
      ),

      // 4. UNIVERSITY & HIGHER ED (All Algerian Universities MESRS Specialties & Modules)
      AcademicLevel(
        id: 'university',
        title: 'University & Higher Ed',
        arabicTitle: 'التعليم الجامعي والعالي (MESRS)',
        badge: 'LMD • Ingéniorat • Médecine • Écoles Supérieures',
        icon: Icons.account_balance_rounded,
        accentColor: warmAmber,
        gradientColors: [
          const Color(0xFF78350F).withValues(alpha: 0.85),
          const Color(0xFFD97706).withValues(alpha: 0.45),
          const Color(0xFF0F172A).withValues(alpha: 0.90),
        ],
        years: _getUniversitySpecialtyYears(),
      ),
    ];
  }

  static List<AcademicSubject> _getPrimarySubjects() {
    return [
      const AcademicSubject(
        id: 'prim_math',
        title: 'Mathematics',
        arabicTitle: 'الرياضيات',
        icon: Icons.calculate_rounded,
        color: brightCyan,
        categoryTag: 'Mathematics',
      ),
      const AcademicSubject(
        id: 'prim_arabic',
        title: 'Arabic Language',
        arabicTitle: 'اللغة العربية',
        icon: Icons.menu_book_rounded,
        color: neonEmerald,
        categoryTag: 'Languages',
      ),
      const AcademicSubject(
        id: 'prim_french',
        title: 'French Language',
        arabicTitle: 'اللغة الفرنسية',
        icon: Icons.language_rounded,
        color: electricPurple,
        categoryTag: 'Languages',
      ),
      const AcademicSubject(
        id: 'prim_science',
        title: 'Science & Technology',
        arabicTitle: 'التربية العلمية والتكنولوجية',
        icon: Icons.science_rounded,
        color: warmAmber,
        categoryTag: 'Sciences',
      ),
      const AcademicSubject(
        id: 'prim_islamic',
        title: 'Islamic Education',
        arabicTitle: 'التربية الإسلامية',
        icon: Icons.brightness_medium_rounded,
        color: coralRose,
        categoryTag: 'Humanities',
      ),
      const AcademicSubject(
        id: 'prim_history_geo',
        title: 'History & Geography',
        arabicTitle: 'التاريخ والجغرافيا (الاجتماعيات)',
        icon: Icons.map_rounded,
        color: warmAmber,
        categoryTag: 'Social Studies',
      ),
      const AcademicSubject(
        id: 'prim_civic',
        title: 'Civic Education',
        arabicTitle: 'التربية المدنية',
        icon: Icons.account_balance_outlined,
        color: neonEmerald,
        categoryTag: 'Humanities',
      ),
      const AcademicSubject(
        id: 'prim_english',
        title: 'English Language',
        arabicTitle: 'اللغة الإنجليزية',
        icon: Icons.public_rounded,
        color: brightCyan,
        categoryTag: 'Languages',
      ),
      const AcademicSubject(
        id: 'prim_amazigh',
        title: 'Tamazight Language',
        arabicTitle: 'اللغة الأمازيغية',
        icon: Icons.translate_rounded,
        color: electricPurple,
        categoryTag: 'Languages',
      ),
    ];
  }

  static List<AcademicSubject> _getMiddleSubjects() {
    return [
      const AcademicSubject(
        id: 'mid_math',
        title: 'Mathematics',
        arabicTitle: 'الرياضيات',
        icon: Icons.calculate_rounded,
        color: brightCyan,
        categoryTag: 'Mathematics',
      ),
      const AcademicSubject(
        id: 'mid_physics',
        title: 'Physical Sciences & Chemistry',
        arabicTitle: 'العلوم الفيزيائية والتكنولوجيا',
        icon: Icons.bolt_rounded,
        color: electricPurple,
        categoryTag: 'Physics',
      ),
      const AcademicSubject(
        id: 'mid_biology',
        title: 'Natural & Life Sciences',
        arabicTitle: 'علوم الطبيعة والحياة',
        icon: Icons.biotech_rounded,
        color: neonEmerald,
        categoryTag: 'Biology',
      ),
      const AcademicSubject(
        id: 'mid_arabic',
        title: 'Arabic Language & Literature',
        arabicTitle: 'اللغة العربية وآدابها',
        icon: Icons.menu_book_rounded,
        color: coralRose,
        categoryTag: 'Languages',
      ),
      const AcademicSubject(
        id: 'mid_french',
        title: 'French Language',
        arabicTitle: 'اللغة الفرنسية',
        icon: Icons.language_rounded,
        color: warmAmber,
        categoryTag: 'Languages',
      ),
      const AcademicSubject(
        id: 'mid_english',
        title: 'English Language',
        arabicTitle: 'اللغة الإنجليزية',
        icon: Icons.public_rounded,
        color: brightCyan,
        categoryTag: 'Languages',
      ),
      const AcademicSubject(
        id: 'mid_history',
        title: 'History & Geography',
        arabicTitle: 'التاريخ والجغرافيا (الاجتماعيات)',
        icon: Icons.map_rounded,
        color: warmAmber,
        categoryTag: 'Social Studies',
      ),
      const AcademicSubject(
        id: 'mid_islamic',
        title: 'Islamic Education',
        arabicTitle: 'التربية الإسلامية',
        icon: Icons.brightness_medium_rounded,
        color: neonEmerald,
        categoryTag: 'Humanities',
      ),
      const AcademicSubject(
        id: 'mid_civic',
        title: 'Civic Education',
        arabicTitle: 'التربية المدنية',
        icon: Icons.gavel_rounded,
        color: coralRose,
        categoryTag: 'Humanities',
      ),
      const AcademicSubject(
        id: 'mid_cs',
        title: 'Computer Science',
        arabicTitle: 'الإعلام الآلي',
        icon: Icons.computer_rounded,
        color: electricPurple,
        categoryTag: 'Technology',
      ),
      const AcademicSubject(
        id: 'mid_amazigh',
        title: 'Tamazight Language',
        arabicTitle: 'اللغة الأمازيغية',
        icon: Icons.translate_rounded,
        color: brightCyan,
        categoryTag: 'Languages',
      ),
    ];
  }

  static List<AcademicSubject> _getHighSchoolSubjects() {
    return [
      const AcademicSubject(
        id: 'high_math',
        title: 'Advanced Mathematics',
        arabicTitle: 'الرياضيات المتقدمة',
        icon: Icons.functions_rounded,
        color: brightCyan,
        categoryTag: 'Advanced Mathematics',
      ),
      const AcademicSubject(
        id: 'high_physics',
        title: 'Physics & Chemistry',
        arabicTitle: 'الفيزياء والكيمياء',
        icon: Icons.biotech_rounded,
        color: electricPurple,
        categoryTag: 'Physics & Chemistry',
      ),
      const AcademicSubject(
        id: 'high_sciences',
        title: 'Natural & Life Sciences',
        arabicTitle: 'علوم الطبيعة والحياة',
        icon: Icons.eco_rounded,
        color: neonEmerald,
        categoryTag: 'Natural Sciences',
      ),
      const AcademicSubject(
        id: 'high_philosophy',
        title: 'Philosophy & Logic',
        arabicTitle: 'الفلسفة والمنطق',
        icon: Icons.psychology_rounded,
        color: warmAmber,
        categoryTag: 'Philosophy',
      ),
      const AcademicSubject(
        id: 'high_arabic',
        title: 'Arabic Literature',
        arabicTitle: 'الأدب العربي',
        icon: Icons.auto_stories_rounded,
        color: coralRose,
        categoryTag: 'Languages',
      ),
      const AcademicSubject(
        id: 'high_cs',
        title: 'Computer Science & Algorithms',
        arabicTitle: 'الإعلام الآلي والخوارزميات',
        icon: Icons.code_rounded,
        color: brightCyan,
        categoryTag: 'Computer Science',
      ),
      const AcademicSubject(
        id: 'high_languages',
        title: 'Foreign Languages (EN/FR)',
        arabicTitle: 'اللغات الأجنبية (فرنسية / إنجليزية)',
        icon: Icons.translate_rounded,
        color: electricPurple,
        categoryTag: 'Foreign Languages',
      ),
      const AcademicSubject(
        id: 'high_economics',
        title: 'Economics, Accounting & Law',
        arabicTitle: 'التسيير المحاسبي والاقتصاد والقانون',
        icon: Icons.trending_up_rounded,
        color: neonEmerald,
        categoryTag: 'Economics',
      ),
      const AcademicSubject(
        id: 'high_history_geo',
        title: 'History & Geography',
        arabicTitle: 'التاريخ والجغرافيا (الاجتماعيات)',
        icon: Icons.map_rounded,
        color: warmAmber,
        categoryTag: 'Social Studies',
      ),
      const AcademicSubject(
        id: 'high_islamic',
        title: 'Islamic Sciences',
        arabicTitle: 'العلوم الإسلامية',
        icon: Icons.brightness_medium_rounded,
        color: neonEmerald,
        categoryTag: 'Humanities',
      ),
      const AcademicSubject(
        id: 'high_engineering',
        title: 'Technical Engineering (Civil/Elec/Mech/Process)',
        arabicTitle: 'التكنولوجيا والهندسة (مدنية / كهربائية / ميكانيكية / طرائق)',
        icon: Icons.precision_manufacturing_rounded,
        color: brightCyan,
        categoryTag: 'Engineering',
      ),
      const AcademicSubject(
        id: 'high_third_lang',
        title: '3rd Foreign Languages (ES/DE/IT) & Tamazight',
        arabicTitle: 'اللغات (إسبانية / ألمانية / إيطالية / أمازيغية)',
        icon: Icons.public_rounded,
        color: coralRose,
        categoryTag: 'Foreign Languages',
      ),
    ];
  }

  static List<AcademicYear> _getUniversitySpecialtyYears() {
    final entries = AlgerianEducationConstants.universitySpecialtyModules.entries.toList();
    return List<AcademicYear>.generate(entries.length, (index) {
      final entry = entries[index];
      final fullLabel = entry.key;
      final parenStart = fullLabel.indexOf('(');
      final parenEnd = fullLabel.lastIndexOf(')');
      final arabicPart = parenStart > 0 ? fullLabel.substring(0, parenStart).trim() : fullLabel;
      final frenchOrCode = (parenStart > 0 && parenEnd > parenStart)
          ? fullLabel.substring(parenStart + 1, parenEnd).trim()
          : arabicPart;
      final code = frenchOrCode.length > 16
          ? frenchOrCode.split('/').first.split('(').first.trim()
          : frenchOrCode;

      final subjects = List<AcademicSubject>.generate(entry.value.length, (modIdx) {
        final modLabel = entry.value[modIdx];
        final modParen = modLabel.indexOf('(');
        final modArabic = modParen > 0 ? modLabel.substring(0, modParen).trim() : modLabel;
        final modEnd = modLabel.lastIndexOf(')');
        final modFrench = (modParen > 0 && modEnd > modParen)
            ? modLabel.substring(modParen + 1, modEnd).trim()
            : modArabic;

        final palette = [brightCyan, electricPurple, neonEmerald, warmAmber, coralRose];
        final color = palette[(index + modIdx) % palette.length];

        return AcademicSubject(
          id: 'univ_${index}_$modIdx',
          title: modFrench,
          arabicTitle: modArabic,
          icon: _resolveUniversityIcon(fullLabel),
          color: color,
          categoryTag: frenchOrCode,
        );
      });

      return AcademicYear(
        id: 'univ_spec_$index',
        levelId: 'university',
        title: frenchOrCode,
        arabicTitle: arabicPart,
        code: code,
        subjects: subjects,
      );
    });
  }

  static IconData _resolveUniversityIcon(String specialty) {
    if (specialty.contains('الطب') || specialty.contains('الصيدلة') || specialty.contains('الأسنان') || specialty.contains('الشبه طبي')) {
      return Icons.local_hospital_rounded;
    }
    if (specialty.contains('الإعلام الآلي') || specialty.contains('الذكاء') || specialty.contains('الشبكات') || specialty.contains('MI')) {
      return Icons.terminal_rounded;
    }
    if (specialty.contains('الرياضيات')) {
      return Icons.functions_rounded;
    }
    if (specialty.contains('الهندسة') || specialty.contains('الإلكترونيك') || specialty.contains('الطرائق') || specialty.contains('علوم وتكنولوجيا') || specialty.contains('الأقسام التحضيرية')) {
      return Icons.precision_manufacturing_rounded;
    }
    if (specialty.contains('اقتصاد') || specialty.contains('المحاسبة') || specialty.contains('التسيير') || specialty.contains('التجارية')) {
      return Icons.analytics_rounded;
    }
    if (specialty.contains('الحقوق') || specialty.contains('السياسية')) {
      return Icons.gavel_rounded;
    }
    if (specialty.contains('الفيزياء') || specialty.contains('الكيمياء') || specialty.contains('البيولوجيا') || specialty.contains('البيوكيمياء')) {
      return Icons.science_rounded;
    }
    if (specialty.contains('اللغة') || specialty.contains('الترجمة') || specialty.contains('الأدب')) {
      return Icons.translate_rounded;
    }
    if (specialty.contains('الرياضية') || specialty.contains('STAPS')) {
      return Icons.sports_soccer_rounded;
    }
    return Icons.account_balance_rounded;
  }
}
