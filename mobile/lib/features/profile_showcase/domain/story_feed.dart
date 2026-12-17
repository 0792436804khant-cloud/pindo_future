import '../../teachers/data/models/teacher_dashboard_model.dart';

/// Active stories of one teacher or one institution, for the students' stories bar.
class StoryFeedGroup {
  final String ownerType; // teacher | institution
  final int ownerId;
  final String name;
  final String? avatarUrl;
  final String? slug;
  final String? teacherId;
  final bool isMine;
  final bool hasLiveAlert;
  final List<TeacherStoryItem> stories;

  const StoryFeedGroup({
    required this.ownerType,
    required this.ownerId,
    required this.name,
    this.avatarUrl,
    this.slug,
    this.teacherId,
    this.isMine = false,
    this.hasLiveAlert = false,
    this.stories = const [],
  });

  bool get isInstitution => ownerType == 'institution';

  factory StoryFeedGroup.fromJson(Map<String, dynamic> json) => StoryFeedGroup(
        ownerType: json['owner_type']?.toString() ?? 'teacher',
        ownerId: (json['owner_id'] as num?)?.toInt() ?? 0,
        name: json['name']?.toString() ?? '',
        avatarUrl: json['avatar_url']?.toString(),
        slug: json['slug']?.toString(),
        teacherId: json['teacher_id']?.toString(),
        isMine: json['is_mine'] == true,
        hasLiveAlert: json['has_live_alert'] == true,
        stories: (json['stories'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TeacherStoryItem.fromJson)
            .toList(),
      );

  /// The header the story player shows (name and picture).
  TeacherProfileInfo toProfile() => TeacherProfileInfo(
        id: ownerId,
        name: name,
        email: '',
        teacherId: teacherId ?? '',
        avatarUrl: avatarUrl,
        isVerified: true,
        yearsOfExperience: 0,
        headline: '',
        subjects: const [],
        levels: const [],
        stories: stories,
      );
}
