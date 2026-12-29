import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_screens.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pindo_future_mobile/core/constants/api_constants.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import '../modals/teacher_story_viewer_modal.dart';
import '../modals/add_teacher_story_modal.dart';
import '../modals/add_workplace_modal.dart';
import '../modals/add_student_result_modal.dart';
import '../modals/add_cohort_schedule_modal.dart';
import '../modals/edit_teacher_profile_modal.dart';
import '../modals/live_camera_capture_modal.dart';
import '../../../../profile_showcase/data/profile_showcase_api.dart';
import '../../controllers/teacher_verification_controller.dart';
import '../verification/teacher_verification_card.dart';

class TeacherAccountTab extends StatefulWidget {
  final TeacherDashboardModel dashboard;
  final VoidCallback onEditProfile;
  final VoidCallback onOpenAccountSettings;
  final VoidCallback onSignOut;
  final VoidCallback onPreviewShowcase;

  /// Saves the showcase on the server (injected in tests).
  final ProfileShowcaseApi? showcaseApi;

  /// The verification steps; without it the card is not shown.
  final TeacherVerificationController? verification;
  final VoidCallback? onOpenCohorts;

  const TeacherAccountTab({
    super.key,
    required this.dashboard,
    required this.onEditProfile,
    required this.onOpenAccountSettings,
    required this.onSignOut,
    required this.onPreviewShowcase,
    this.showcaseApi,
    this.verification,
    this.onOpenCohorts,
  });

  @override
  State<TeacherAccountTab> createState() => _TeacherAccountTabState();
}

class _TeacherAccountTabState extends State<TeacherAccountTab> {
  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _deepIndigo = Color(0xFF311B92);
  static const Color _gold = Color(0xFFFFD700);

  late TeacherProfileInfo _currentProfile;
  late List<TeacherStoryItem> _stories;
  late List<TeacherWorkplaceItem> _workplaces;
  late List<TeacherCohortScheduleItem> _cohortSchedules;
  late List<TeacherStudentResultItem> _studentResults;
  Uint8List? _customCoverBytes;
  String? _customCoverUrl;
  Uint8List? _customAvatarBytes;
  String? _customAvatarUrl;
  late final ProfileShowcaseApi _api = widget.showcaseApi ?? ProfileShowcaseApi();

  void _toast(String message, {bool error = false, Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? Colors.redAccent : (color ?? const Color(0xFF10B981)),
    ));
  }

  String _fileNameFor(String prefix, Uint8List bytes) {
    // PNG starts with 0x89 'P'; everything else from the pickers is JPEG.
    final isPng = bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50;
    return '$prefix.${isPng ? 'png' : 'jpg'}';
  }

  /// Uploads the profile photo or the cover; reverts the preview when it fails.
  Future<void> _saveImage(String slot, Uint8List bytes) async {
    try {
      final url = await _api.uploadImage(slot, bytes, _fileNameFor(slot, bytes));
      if (!mounted) return;
      setState(() {
        if (slot == 'avatar') {
          _customAvatarUrl = url;
          _currentProfile = _currentProfile.copyWith(avatarUrl: url);
        } else {
          _customCoverUrl = url;
        }
      });
      _toast(slot == 'avatar' ? 'حُفظت صورة الملف الشخصي.' : 'حُفظت صورة الغلاف.');
      if (slot == 'avatar') widget.verification?.load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (slot == 'avatar') {
          _customAvatarBytes = null;
        } else {
          _customCoverBytes = null;
        }
      });
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  Future<void> _savePresetCover(String url) async {
    final previous = _customCoverUrl;
    try {
      await _api.setTeacherCoverUrl(url);
    } catch (e) {
      if (!mounted) return;
      setState(() => _customCoverUrl = previous);
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  Future<void> _removeAvatar() async {
    try {
      await _api.removeImage('avatar');
    } catch (e) {
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  static Map<String, dynamic> _workplaceFields(TeacherWorkplaceItem w) => {
        'name': w.name,
        'type': w.type,
        'wilaya': w.wilaya,
        'role': w.role,
        'period': w.period,
        'is_current': w.isCurrent,
      };

  static Map<String, dynamic> _scheduleFields(TeacherCohortScheduleItem c) => {
        'cohort_name': c.cohortName,
        'subject': c.subject,
        'level_and_stream': c.levelAndStream,
        'days_and_times': c.daysAndTimes,
        'location': c.location,
        'enrolled_count': c.enrolledCount,
        'max_capacity': c.maxCapacity,
        'monthly_price': c.monthlyPrice,
        'status': c.status,
      };

  static Map<String, dynamic> _resultFields(TeacherStudentResultItem r) => {
        'student_name': r.studentName,
        'exam': r.exam,
        'stream': r.stream,
        'mark': r.mark,
        if (r.generalAverage != null) 'general_average': r.generalAverage,
        'appreciation': r.appreciation,
        'wilaya': r.wilaya,
        if (r.school != null && r.school!.isNotEmpty) 'school': r.school,
        'testimonial': r.testimonial,
      };

  /// Saves an item; shows it at once, swaps in the saved copy, or removes it when saving fails.
  Future<void> _persistItem<T>({
    required String kind,
    required T local,
    required List<T> list,
    required Map<String, dynamic> fields,
    required T Function(Map<String, dynamic>) fromJson,
  }) async {
    try {
      final saved = fromJson(await _api.addItem(kind, fields));
      if (!mounted) return;
      setState(() {
        final i = list.indexOf(local);
        if (i >= 0) list[i] = saved;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => list.remove(local));
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  /// Deletes a saved item; puts it back when the server refuses.
  Future<void> _deleteItem<T>(List<T> list, T item, String id, String doneMessage) async {
    final index = list.indexOf(item);
    setState(() => list.remove(item));
    try {
      if (int.tryParse(id) != null) await _api.deleteItem(id);
      _toast(doneMessage, color: Colors.orangeAccent);
    } catch (e) {
      if (!mounted) return;
      setState(() => list.insert(index.clamp(0, list.length), item));
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  Future<void> _persistStory(TeacherStoryItem local) async {
    final type = local.mediaType;
    final bytes = type == 'image' ? local.imageBytes : local.mediaBytes;
    if (type != 'text' && (bytes == null || bytes.isEmpty)) {
      setState(() => _stories.remove(local));
      _toast('تعذر قراءة الملف المختار، اختره مرة أخرى.', error: true);
      return;
    }
    try {
      final data = await _api.addStory(
        mediaType: type,
        text: local.text,
        media: type == 'text' ? null : bytes,
        filename: type == 'image'
            ? _fileNameFor('story', bytes!)
            : (local.fileName ?? local.videoUrl ?? (type == 'video' ? 'story.mp4' : 'story.pdf')),
        tag: local.tag,
        linkUrl: local.customLinkUrl ?? local.actionLink,
        linkTitle: local.customLinkTitle ?? local.actionButtonText,
        isLiveAlert: local.isLiveAlert,
      );
      if (!mounted) return;
      final saved = TeacherStoryItem.fromJson(data);
      setState(() {
        final i = _stories.indexOf(local);
        if (i >= 0) _stories[i] = saved;
      });
      _toast('نُشرت الستوري، وتبقى ظاهرة 24 ساعة.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _stories.remove(local));
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  Future<void> _deleteStory(TeacherStoryItem story) async {
    final index = _stories.indexOf(story);
    setState(() => _stories.remove(story));
    try {
      if (int.tryParse(story.id) != null) await _api.deleteStory(story.id);
      _toast('حُذفت الستوري.', color: Colors.orangeAccent);
    } catch (e) {
      if (!mounted) return;
      setState(() => _stories.insert(index.clamp(0, _stories.length), story));
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  /// Name, headline, bio, years, wilaya and social links.
  Future<void> _saveProfileDetails(TeacherProfileInfo updated, TeacherProfileInfo previous) async {
    String? link(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    try {
      await _api.apiClient.put('/teacher/platform', body: {
        'name': updated.name,
        'headline': updated.headline,
        'bio': updated.bio,
        'years_of_experience': updated.yearsOfExperience,
        'settings': {
          'wilaya_label': updated.wilaya,
          'facebook_url': link(updated.facebookUrl),
          'telegram_url': link(updated.telegramUrl),
          'youtube_url': link(updated.youtubeUrl),
        },
      }, token: await _api.tokenProvider());
      _toast('حُفظت معلومات ملفك.');
      widget.verification?.load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _currentProfile = previous);
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  @override
  void initState() {
    super.initState();
    _currentProfile = widget.dashboard.teacherProfile;
    _stories = List.from(_currentProfile.stories);
    _workplaces = List.from(_currentProfile.workplaces);
    _cohortSchedules = List.from(_currentProfile.cohortSchedules);
    _studentResults = List.from(_currentProfile.studentResults);
    _customCoverUrl = _currentProfile.coverImageUrl;
    _customAvatarUrl = _currentProfile.avatarUrl;
  }

  void _openStoryViewer({int initialIndex = 0}) {
    if (_stories.isEmpty) {
      _openAddStoryModal();
      return;
    }
    TeacherStoryViewerModal.show(
      context,
      stories: _stories,
      teacherProfile: _currentProfile,
      initialIndex: initialIndex,
      onDelete: _deleteStory,
    );
  }

  void _openAddStoryModal() {
    AddTeacherStoryModal.show(
      context,
      onStoryAdded: (newStory) {
        setState(() {
          _stories.insert(0, newStory);
        });
        _persistStory(newStory);
      },
    );
  }

  void _openAddWorkplaceModal() {
    AddWorkplaceModal.show(
      context,
      onWorkplaceAdded: (newWp) {
        setState(() {
          _workplaces.add(newWp);
        });
        _persistItem<TeacherWorkplaceItem>(
          kind: 'workplace',
          local: newWp,
          list: _workplaces,
          fields: _workplaceFields(newWp),
          fromJson: TeacherWorkplaceItem.fromJson,
        );
      },
    );
  }

  void _deleteWorkplace(String id) {
    final item = _workplaces.where((wp) => wp.id == id).firstOrNull;
    if (item == null) return;
    _deleteItem(_workplaces, item, id, 'تم حذف مكان العمل من ملفك.');
  }

  void _openAddCohortScheduleModal() {
    AddCohortScheduleModal.show(
      context,
      onCohortScheduleAdded: (newCs) {
        setState(() {
          _cohortSchedules.add(newCs);
        });
        _persistItem<TeacherCohortScheduleItem>(
          kind: 'cohort_schedule',
          local: newCs,
          list: _cohortSchedules,
          fields: _scheduleFields(newCs),
          fromJson: TeacherCohortScheduleItem.fromJson,
        );
      },
    );
  }

  void _deleteCohortSchedule(String id) {
    final item = _cohortSchedules.where((cs) => cs.id == id).firstOrNull;
    if (item == null) return;
    _deleteItem(_cohortSchedules, item, id, 'تم حذف موعد الفوج من جدولك.');
  }

  void _openAddStudentResultModal() {
    AddStudentResultModal.show(
      context,
      onResultAdded: (newRes) {
        setState(() {
          _studentResults.insert(0, newRes);
        });
        _persistItem<TeacherStudentResultItem>(
          kind: 'student_result',
          local: newRes,
          list: _studentResults,
          fields: _resultFields(newRes),
          fromJson: TeacherStudentResultItem.fromJson,
        );
      },
    );
  }

  void _deleteStudentResult(String id) {
    final item = _studentResults.where((sr) => sr.id == id).firstOrNull;
    if (item == null) return;
    _deleteItem(_studentResults, item, id, 'تمت إزالة النتيجة من لوحة الشرف.');
  }

  void _openEditProfileModal() {
    EditTeacherProfileModal.show(
      context,
      currentProfile: _currentProfile.copyWith(
        avatarBytes: _customAvatarBytes ?? _currentProfile.avatarBytes,
      ),
      onProfileSaved: (updated) {
        final previous = _currentProfile;
        final newAvatar = updated.avatarBytes != null && !identical(updated.avatarBytes, _customAvatarBytes)
            ? updated.avatarBytes
            : null;
        setState(() {
          _currentProfile = updated;
          if (updated.avatarBytes != null) {
            _customAvatarBytes = updated.avatarBytes;
          }
        });
        _saveProfileDetails(updated, previous);
        if (newAvatar != null) _saveImage('avatar', newAvatar);
      },
    );
  }


  void _showProfilePhotoOptions() {
    final hasStories = _stories.isNotEmpty;
    final hasCustomPhoto = _customAvatarBytes != null ||
        _customAvatarUrl != null ||
        _currentProfile.avatarUrl != null ||
        _currentProfile.avatarBytes != null;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [_brightCyan, _electricPurple]),
                  ),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: _deepIndigo,
                    backgroundImage: _customAvatarBytes != null
                        ? MemoryImage(_customAvatarBytes!)
                        : (_customAvatarUrl != null
                            ? NetworkImage(_customAvatarUrl!)
                            : (_currentProfile.avatarBytes != null
                                ? MemoryImage(_currentProfile.avatarBytes!)
                                : (_currentProfile.avatarUrl != null
                                    ? NetworkImage(_currentProfile.avatarUrl!)
                                    : null))) as ImageProvider<Object>?,
                    child: (_customAvatarBytes == null &&
                            _customAvatarUrl == null &&
                            _currentProfile.avatarBytes == null &&
                            _currentProfile.avatarUrl == null)
                        ? Text(
                            _currentProfile.name.isNotEmpty ? _currentProfile.name[0] : 'أ',
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'الصورة الشخصية (Photo de Profil)',
                        style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'اختر صورة سيلفي حية أو من جهازك لتعيينها كصورة رسمية لملفك',
                        style: TextStyle(color: Colors.white60, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white60),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Option 1: Live Camera Selfie
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: _brightCyan.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _brightCyan.withValues(alpha: 0.3)),
                ),
                child: const Icon(Icons.camera_alt_rounded, color: _brightCyan, size: 22),
              ),
              title: const Text('التقاط صورة سيلفي بالكاميرا الحية 📷',
                  style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
              subtitle: const Text('فتح كاميرا الجهاز والتقاط صورة شخصية مباشرة',
                  style: TextStyle(color: Colors.white60, fontSize: 11.5)),
              onTap: () async {
                Navigator.of(ctx).pop();
                final result = await LiveCameraCaptureModal.show(context);
                if (result != null && result.bytes.isNotEmpty) {
                  setState(() {
                    _customAvatarBytes = result.bytes;
                    _currentProfile = _currentProfile.copyWith(avatarBytes: result.bytes);
                  });
                  _saveImage('avatar', result.bytes);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('تم تعيين صورتك كصورة للملف الشخصي (Photo de profil) بنجاح! 📸'),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  }
                }
              },
            ),
            const SizedBox(height: 4),

            // Option 2: Pick from Gallery or Files
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: _electricPurple.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _electricPurple.withValues(alpha: 0.3)),
                ),
                child: const Icon(Icons.photo_library_rounded, color: _electricPurple, size: 22),
              ),
              title: const Text('اختيار صورة من المعرض أو الملفات 🖼️',
                  style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
              subtitle: const Text('رفع صورة شخصية من ألبوم الهاتف أو جهاز الكمبيوتر',
                  style: TextStyle(color: Colors.white60, fontSize: 11.5)),
              onTap: () async {
                Navigator.of(ctx).pop();
                try {
                  final picker = ImagePicker();
                  final picked = await picker.pickImage(source: ImageSource.gallery);
                  if (picked != null) {
                    final bytes = await picked.readAsBytes();
                    if (bytes.isEmpty) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('الملف المحدد فارغ أو لم يتم تحميل صورته بنجاح.'),
                            backgroundColor: Color(0xFFEF4444),
                          ),
                        );
                      }
                      return;
                    }
                    setState(() {
                      _customAvatarBytes = bytes;
                      _currentProfile = _currentProfile.copyWith(avatarBytes: bytes);
                    });
                    _saveImage('avatar', bytes);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تم تعيين صورتك كصورة للملف الشخصي (Photo de profil) بنجاح! 🖼️'),
                          backgroundColor: Color(0xFF10B981),
                        ),
                      );
                    }
                    return;
                  }
                } catch (_) {
                  final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
                  if (res != null && res.files.isNotEmpty && res.files.first.bytes != null) {
                    setState(() {
                      _customAvatarBytes = res.files.first.bytes;
                      _currentProfile = _currentProfile.copyWith(avatarBytes: res.files.first.bytes);
                    });
                    _saveImage('avatar', res.files.first.bytes!);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تم تعيين صورتك كصورة للملف الشخصي (Photo de profil) بنجاح! 🖼️'),
                          backgroundColor: Color(0xFF10B981),
                        ),
                      );
                    }
                  }
                }
              },
            ),

            // Option 3: View Full Screen Photo
            if (hasCustomPhoto) ...[
              const SizedBox(height: 4),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                  ),
                  child: const Icon(Icons.fullscreen_rounded, color: Colors.amber, size: 22),
                ),
                title: const Text('معاينة الصورة بالحجم الكامل 🔍',
                    style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                subtitle: const Text('عرض صورة الملف الشخصي بوضوح وتفاصيل كاملة',
                    style: TextStyle(color: Colors.white60, fontSize: 11.5)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showFullScreenAvatarDialog();
                },
              ),
            ],

            // Option 4: View Stories (if available)
            if (hasStories) ...[
              const SizedBox(height: 4),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF007A).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFF007A).withValues(alpha: 0.3)),
                  ),
                  child: const Icon(Icons.motion_photos_on_rounded, color: Color(0xFFFF007A), size: 22),
                ),
                title: const Text('مشاهدة الستوري المنشور ⭕',
                    style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                subtitle: const Text('عرض القصص والسطوريات النشطة في حسابك',
                    style: TextStyle(color: Colors.white60, fontSize: 11.5)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openStoryViewer();
                },
              ),
            ],

            // Option 5: Remove Custom Photo
            if (_customAvatarBytes != null || _customAvatarUrl != null) ...[
              const SizedBox(height: 4),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
                  ),
                  child: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 22),
                ),
                title: const Text('إزالة الصورة والرجوع للحرف الافتراضي 🗑️',
                    style: TextStyle(color: Colors.redAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _customAvatarBytes = null;
                    _customAvatarUrl = null;
                    _currentProfile = _currentProfile.copyWith(avatarBytes: null, avatarUrl: null);
                  });
                  _removeAvatar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تمت إزالة الصورة الشخصية بنجاح.'), backgroundColor: Colors.orangeAccent),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

  void _showFullScreenAvatarDialog() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: _brightCyan, width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'معاينة صورة الملف الشخصي',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white60),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: _brightCyan, width: 3),
                  boxShadow: [
                    BoxShadow(
                      color: _brightCyan.withValues(alpha: 0.35),
                      blurRadius: 20,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child: ClipOval(
                  child: _customAvatarBytes != null
                      ? Image.memory(_customAvatarBytes!, fit: BoxFit.cover)
                      : (_customAvatarUrl != null
                          ? Image.network(_customAvatarUrl!, fit: BoxFit.cover)
                          : (_currentProfile.avatarBytes != null
                              ? Image.memory(_currentProfile.avatarBytes!, fit: BoxFit.cover)
                              : (_currentProfile.avatarUrl != null
                                  ? Image.network(_currentProfile.avatarUrl!, fit: BoxFit.cover)
                                  : Container(
                                      color: _deepIndigo,
                                      child: Center(
                                        child: Text(
                                          _currentProfile.name.isNotEmpty ? _currentProfile.name[0] : 'أ',
                                          style: const TextStyle(color: Colors.white, fontSize: 72, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    )))),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _showProfilePhotoOptions();
                      },
                      icon: const Icon(Icons.camera_alt_rounded, size: 16),
                      label: const Text('تغيير الصورة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _brightCyan,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('إغلاق'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _changeCoverPhoto() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Container(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'تغيير صورة الغلاف للواجهة الشخصية',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded, color: _brightCyan),
                title: const Text('التقاط صورة للغلاف بالكاميرا الحية 📷', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                onTap: () async {
                  Navigator.of(context).pop();
                  final result = await LiveCameraCaptureModal.show(context);
                  if (result != null) {
                    setState(() {
                      _customCoverBytes = result.bytes;
                    });
                    _saveImage('cover', result.bytes);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم تحديث صورة الغلاف بنجاح! 🎉'), backgroundColor: Color(0xFF10B981)),
                      );
                    }
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded, color: _electricPurple),
                title: const Text('اختيار غلاف من جهازك 🖼️', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                onTap: () async {
                  Navigator.of(context).pop();
                  try {
                    final picker = ImagePicker();
                    final picked = await picker.pickImage(source: ImageSource.gallery);
                    if (picked != null) {
                      final bytes = await picked.readAsBytes();
                      setState(() {
                        _customCoverBytes = bytes;
                      });
                      _saveImage('cover', bytes);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم تحديث صورة الغلاف بنجاح! 🎉'), backgroundColor: Color(0xFF10B981)),
                        );
                      }
                      return;
                    }
                  } catch (_) {
                    final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
                    if (res != null && res.files.isNotEmpty && res.files.first.bytes != null) {
                      setState(() {
                        _customCoverBytes = res.files.first.bytes;
                      });
                      _saveImage('cover', res.files.first.bytes!);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم تحديث صورة الغلاف بنجاح! 🎉'), backgroundColor: Color(0xFF10B981)),
                        );
                      }
                    }
                  }
                },
              ),
              const Divider(color: Colors.white12),
              ListTile(
                leading: const Icon(Icons.palette_outlined, color: _brightCyan),
                title: const Text('غلاف الاستوديو الأكاديمي الرقمي', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                onTap: () {
                  setState(() {
                    _customCoverBytes = null;
                    _customCoverUrl = 'https://images.unsplash.com/photo-1509062522246-3755977927d7?w=1200&q=80';
                  });
                  _savePresetCover('https://images.unsplash.com/photo-1509062522246-3755977927d7?w=1200&q=80');
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث صورة الغلاف بنجاح!'), backgroundColor: Color(0xFF10B981)));
                },
              ),
              ListTile(
                leading: const Icon(Icons.school_outlined, color: _electricPurple),
                title: const Text('غلاف المدرج وقاعة المحاضرات', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                onTap: () {
                  setState(() {
                    _customCoverBytes = null;
                    _customCoverUrl = 'https://images.unsplash.com/photo-1524178232363-1fb2b075b655?w=1200&q=80';
                  });
                  _savePresetCover('https://images.unsplash.com/photo-1524178232363-1fb2b075b655?w=1200&q=80');
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث صورة الغلاف بنجاح!'), backgroundColor: Color(0xFF10B981)));
                },
              ),
              ListTile(
                leading: const Icon(Icons.science_outlined, color: _gold),
                title: const Text('غلاف المختبر والعلوم الطبيعية', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                onTap: () {
                  setState(() {
                    _customCoverBytes = null;
                    _customCoverUrl = 'https://images.unsplash.com/photo-1532094349884-543bc11b234d?w=1200&q=80';
                  });
                  _savePresetCover('https://images.unsplash.com/photo-1532094349884-543bc11b234d?w=1200&q=80');
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث صورة الغلاف بنجاح!'), backgroundColor: Color(0xFF10B981)));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _currentProfile;
    final deepLink = ApiConstants.teacherShowcaseUrl(profile.teacherId);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Title (Preserves test check: '👤 حساب الأستاذ والمنصات')
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '👤 حساب الأستاذ والمنصات',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'الملف الشخصي الاحترافي، الواجهة العامة، والسطوريات التفاعلية',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _openAddStoryModal,
                icon: const Icon(Icons.add_photo_alternate_rounded, size: 16),
                label: const Text('نشر ستوري', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _brightCyan,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          if (widget.verification != null)
            TeacherVerificationCard(
              controller: widget.verification!,
              onOpenProfile: _openEditProfileModal,
              onOpenCohorts: widget.onOpenCohorts,
            ),

          // 1. Facebook-style Teacher Showcase & Profile Card
          _buildTeacherShowcaseCard(context, profile),

          const SizedBox(height: 18),

          // 2. Facebook/Instagram Stories Bar
          _buildStoriesBar(profile),

          const SizedBox(height: 20),

          // 3. Workplaces & Teaching Centers (أماكن عمله)
          _buildWorkplacesSection(),

          const SizedBox(height: 20),

          // 4. Cohorts Schedule & Timings (مواقيت وأجندة الأفواج)
          _buildCohortsScheduleSection(),

          const SizedBox(height: 20),

          // 5. Student BAC Marks & Hall of Fame (نقاط تلاميذه)
          _buildStudentResultsSection(),

          const SizedBox(height: 20),

          // 6. External Platforms & Smart Deep Link
          _buildDeepLinkSection(context, deepLink, profile),

          const SizedBox(height: 20),

          // 7. Reports & Analytics Preview
          _buildAnalyticsPreviewCard(context),

          const SizedBox(height: 20),

          // 8. Settings & Support Tiles
          _buildActionsMenu(context),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  // --- 1. Teacher Showcase Card with Cover & Avatar Ring ---
  Widget _buildTeacherShowcaseCard(BuildContext context, TeacherProfileInfo profile) {
    final hasStories = _stories.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _electricPurple.withValues(alpha: 0.4), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cover Banner
          Stack(
            children: [
              Container(
                height: 130,
                width: double.infinity,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF311B92), Color(0xFF0F172A), Color(0xFF00695C)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: _customCoverBytes != null
                    ? Image.memory(
                        _customCoverBytes!,
                        fit: BoxFit.cover,
                        color: Colors.black.withValues(alpha: 0.25),
                        colorBlendMode: BlendMode.darken,
                      )
                    : (_customCoverUrl != null
                        ? Image.network(
                            _customCoverUrl!,
                            fit: BoxFit.cover,
                            color: Colors.black.withValues(alpha: 0.35),
                            colorBlendMode: BlendMode.darken,
                            errorBuilder: (context, error, stackTrace) => const SizedBox(),
                          )
                        : null),
              ),
              Positioned(
                top: 10,
                left: 10,
                child: InkWell(
                  onTap: _changeCoverPhoto,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.camera_alt_outlined, color: Colors.white, size: 14),
                        SizedBox(width: 4),
                        Text(
                          'تغيير الغلاف',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),

          // Profile Info Section with Overlapping Avatar (badges sit cleanly below cover)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Row: Avatar overlaps cover (-32), Badges stay completely below cover banner
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Transform.translate(
                      offset: const Offset(0, -32),
                      child: GestureDetector(
                        onTap: _showProfilePhotoOptions,
                        child: Container(
                          padding: const EdgeInsets.all(3.5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: hasStories
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFFFF007A),
                                      Color(0xFF7928CA),
                                      Color(0xFF0070F3),
                                      Color(0xFF00DFD8),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  )
                                : const LinearGradient(
                                    colors: [_brightCyan, _electricPurple],
                                  ),
                            boxShadow: hasStories
                                ? [
                                    BoxShadow(
                                      color: const Color(0xFFFF007A).withValues(alpha: 0.4),
                                      blurRadius: 12,
                                      spreadRadius: 2,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Stack(
                            alignment: Alignment.bottomRight,
                            children: [
                              CircleAvatar(
                                radius: 38,
                                backgroundColor: _deepIndigo,
                                backgroundImage: _customAvatarBytes != null
                                    ? MemoryImage(_customAvatarBytes!)
                                    : (_customAvatarUrl != null
                                        ? NetworkImage(_customAvatarUrl!)
                                        : (profile.avatarBytes != null
                                            ? MemoryImage(profile.avatarBytes!)
                                            : (profile.avatarUrl != null ? NetworkImage(profile.avatarUrl!) : null))) as ImageProvider<Object>?,
                                child: (_customAvatarBytes == null &&
                                        _customAvatarUrl == null &&
                                        profile.avatarBytes == null &&
                                        profile.avatarUrl == null)
                                    ? Text(
                                        profile.name.isNotEmpty ? profile.name[0] : 'أ',
                                        style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold),
                                      )
                                    : null,
                              ),
                              GestureDetector(
                                onTap: _showProfilePhotoOptions,
                                child: Container(
                                  padding: const EdgeInsets.all(5.5),
                                  decoration: BoxDecoration(
                                    color: _brightCyan,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.black, width: 2),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.5),
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                  child: const Icon(Icons.camera_alt_rounded, size: 14, color: Colors.black),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Quick badges placed cleanly below the cover photo with zero overlap
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                'خبرة ${profile.yearsOfExperience} سنوات',
                                style: const TextStyle(color: Colors.amber, fontSize: 10.5, fontWeight: FontWeight.bold),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: _brightCyan.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: _brightCyan.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.location_on_rounded, color: _brightCyan, size: 12),
                                  const SizedBox(width: 3),
                                  Text(
                                    profile.wilaya,
                                    style: const TextStyle(color: _brightCyan, fontSize: 10.5, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ),
                            InkWell(
                              onTap: _showProfilePhotoOptions,
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: _brightCyan.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: _brightCyan.withValues(alpha: 0.4)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.add_a_photo_rounded, color: _brightCyan, size: 12),
                                    SizedBox(width: 4),
                                    Text(
                                      'الصورة الشخصية (Photo de profil)',
                                      style: TextStyle(color: _brightCyan, fontSize: 10.5, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // Name & Headline (clean vertical flow under avatar/badges)
                const SizedBox(height: 2),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              profile.name,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (profile.isVerified) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.verified_rounded, color: _brightCyan, size: 20),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        profile.headline,
                        style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.3),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        profile.bio,
                        style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
                      ),
                      const SizedBox(height: 12),

                      // Subjects, Teaching Years & Levels chips
                      if (profile.teachingYears.isNotEmpty) ...[
                        const Text(
                          'السنوات الدراسية المختارة:',
                          style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: profile.teachingYears
                              .map((y) => _buildChip(y, const Color(0xFF10B981)))
                              .toList(),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ...profile.subjects.map((s) => _buildChip(s, _brightCyan)),
                          ...profile.levels.map((l) => _buildChip(l, _electricPurple)),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // Action Buttons
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _openEditProfileModal,
                              icon: const Icon(Icons.edit_rounded, size: 16, color: _brightCyan),
                              label: const Text('تعديل الملف والشهادات', style: TextStyle(color: Colors.white, fontSize: 12)),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: _brightCyan),
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: widget.onPreviewShowcase,
                              icon: const Icon(Icons.preview_rounded, size: 16),
                              label: const Text('معاينة الواجهة العامة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _electricPurple,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- 2. Stories Bar (سطوريات كانه فايسبوك) ---
  Widget _buildStoriesBar(TeacherProfileInfo profile) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white10),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.amp_stories_rounded, color: Color(0xFFFF007A), size: 18),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'السطوريات والتحديثات الحية (Stories)',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _openAddStoryModal,
                child: const Row(
                  children: [
                    Icon(Icons.add, color: _brightCyan, size: 16),
                    SizedBox(width: 2),
                    Text('إضافة ستوري', style: TextStyle(color: _brightCyan, fontSize: 12, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 92,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                // Create Story Bubble
                GestureDetector(
                  onTap: _openAddStoryModal,
                  child: Container(
                    width: 70,
                    margin: const EdgeInsets.only(left: 12),
                    child: Column(
                      children: [
                        Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor: Colors.white12,
                              backgroundImage: _customAvatarBytes != null
                                  ? MemoryImage(_customAvatarBytes!)
                                  : (_customAvatarUrl != null
                                      ? NetworkImage(_customAvatarUrl!)
                                      : (profile.avatarBytes != null
                                          ? MemoryImage(profile.avatarBytes!)
                                          : (profile.avatarUrl != null ? NetworkImage(profile.avatarUrl!) : null))) as ImageProvider<Object>?,
                              child: (_customAvatarBytes == null &&
                                      _customAvatarUrl == null &&
                                      profile.avatarBytes == null &&
                                      profile.avatarUrl == null)
                                  ? Text(profile.name.isNotEmpty ? profile.name[0] : 'أ', style: const TextStyle(color: Colors.white))
                                  : null,
                            ),
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(
                                color: _brightCyan,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.add, size: 14, color: Colors.black),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'ستوري جديدة',
                          style: TextStyle(color: Colors.white70, fontSize: 10.5),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),

                // Active Stories
                ..._stories.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final story = entry.value;
                  return GestureDetector(
                    onTap: () => _openStoryViewer(initialIndex: idx),
                    child: Container(
                      width: 74,
                      margin: const EdgeInsets.only(left: 10),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: story.isLiveAlert
                                    ? [Colors.red, Colors.deepOrangeAccent]
                                    : [const Color(0xFFFF007A), const Color(0xFF7928CA), _brightCyan],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                            child: CircleAvatar(
                              radius: 25,
                              backgroundColor: const Color(0xFF1E293B),
                              child: story.isLiveAlert
                                  ? const Icon(Icons.sensors_rounded, color: Colors.redAccent, size: 22)
                                  : Text(
                                      '#${idx + 1}',
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            story.tag ?? story.timeAgo,
                            style: TextStyle(
                              color: story.isLiveAlert ? Colors.redAccent : Colors.white70,
                              fontSize: 10,
                              fontWeight: story.isLiveAlert ? FontWeight.bold : FontWeight.normal,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- 3. Workplaces & Teaching Centers (أماكن عمله) ---
  Widget _buildWorkplacesSection() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white12),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.account_balance_rounded, color: _brightCyan, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '🏢 أماكن العمل والمراكز التعليمية',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _openAddWorkplaceModal,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _brightCyan.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _brightCyan.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.add, color: _brightCyan, size: 14),
                      SizedBox(width: 2),
                      Text('إضافة مؤسسة', style: TextStyle(color: _brightCyan, fontSize: 11, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'الثانويات، المدارس الخاصة، وأكاديميات دروس الدعم المعتمدة للأستاذ',
            style: TextStyle(color: Colors.white54, fontSize: 11.5),
          ),
          const SizedBox(height: 14),

          // Workplaces List
          ..._workplaces.map((wp) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: _electricPurple.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.school_rounded, color: _brightCyan, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  wp.name,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.teal.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  wp.type,
                                  style: const TextStyle(color: Colors.tealAccent, fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: () => _deleteWorkplace(wp.id),
                                child: const Padding(
                                  padding: EdgeInsets.all(4.0),
                                  child: Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 16),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            wp.role,
                            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(Icons.location_on_outlined, color: Colors.white54, size: 12),
                              const SizedBox(width: 2),
                              Text(wp.wilaya, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                              const SizedBox(width: 12),
                              const Icon(Icons.calendar_today_outlined, color: Colors.white54, size: 11),
                              const SizedBox(width: 2),
                              Text(wp.period, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  // --- 4. Cohorts Schedule & Timings (مواقيت وأجندة الأفواج) ---
  Widget _buildCohortsScheduleSection() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white12),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.calendar_month_rounded, color: _electricPurple, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '📅 مواقيت وأجندة الأفواج الدراسية',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _openAddCohortScheduleModal,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _electricPurple.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _electricPurple.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.add, color: _brightCyan, size: 14),
                      SizedBox(width: 2),
                      Text('إضافة موعد وفوج', style: TextStyle(color: _brightCyan, fontSize: 11, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'مواعيد الحصص الأسبوعية، القاعات، وحالة التسجيل لكل فوج',
            style: TextStyle(color: Colors.white54, fontSize: 11.5),
          ),
          const SizedBox(height: 14),

          ..._cohortSchedules.map((cs) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _electricPurple.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            cs.cohortName,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: cs.status.contains('مفتوح')
                                ? const Color(0xFF10B981).withValues(alpha: 0.15)
                                : Colors.amber.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: cs.status.contains('مفتوح')
                                  ? const Color(0xFF10B981).withValues(alpha: 0.3)
                                  : Colors.amber.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            cs.status,
                            style: TextStyle(
                              color: cs.status.contains('مفتوح') ? const Color(0xFF10B981) : Colors.amber,
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => _deleteCohortSchedule(cs.id),
                          child: const Padding(
                            padding: EdgeInsets.all(4.0),
                            child: Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 16),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.access_time_rounded, color: _brightCyan, size: 14),
                        const SizedBox(width: 5),
                        Text(
                          cs.daysAndTimes,
                          style: const TextStyle(color: _brightCyan, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.place_outlined, color: Colors.white60, size: 13),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            cs.location,
                            style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'المقاعد: ${cs.enrolledCount} / ${cs.maxCapacity} طالب',
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                        Text(
                          cs.monthlyPrice <= 0 ? 'مجاني' : '${cs.monthlyPrice.toInt()} دج / شهرياً',
                          style: const TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  // --- 5. Student BAC Marks & Hall of Fame (نقاط تلاميذه) ---
  Widget _buildStudentResultsSection() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _gold.withValues(alpha: 0.3)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.emoji_events_rounded, color: _gold, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '🏆 لوحة الشرف ونقاط المتفوقين في البكالوريا',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _openAddStudentResultModal,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _gold.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _gold.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.add, color: _gold, size: 14),
                      SizedBox(width: 2),
                      Text('إضافة نتيجة', style: TextStyle(color: _gold, fontSize: 11, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'العلامات الممتازة وشهادات طلاب الأستاذ في امتحانات البكالوريا الرسمية',
            style: TextStyle(color: Colors.white54, fontSize: 11.5),
          ),
          const SizedBox(height: 14),

          ..._studentResults.map((sr) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _gold.withValues(alpha: 0.2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Big Score Badge
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFB45309), Color(0xFF78350F)],
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _gold, width: 1.2),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${sr.mark % 1 == 0 ? sr.mark.toInt() : sr.mark}',
                                style: const TextStyle(color: _gold, fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              const Text('/ 20', style: TextStyle(color: Colors.white70, fontSize: 9.5)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),

                        // Student Info
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            sr.studentName,
                                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '(${sr.exam})',
                                          style: const TextStyle(color: Colors.white54, fontSize: 11),
                                        ),
                                      ],
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _deleteStudentResult(sr.id),
                                    child: const Padding(
                                      padding: EdgeInsets.all(4.0),
                                      child: Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 16),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${sr.stream} • ${sr.wilaya}',
                                style: const TextStyle(color: _brightCyan, fontSize: 11),
                              ),
                              if (sr.generalAverage != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  'المعدل العام للبكالوريا: ${sr.generalAverage}/20',
                                  style: const TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (sr.testimonial.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '« ${sr.testimonial} »',
                          style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontStyle: FontStyle.italic),
                        ),
                      ),
                    ],
                  ],
                ),
              )),
        ],
      ),
    );
  }

  // --- 6. External Platforms & Smart Deep Link ---
  Widget _buildDeepLinkSection(BuildContext context, String deepLink, TeacherProfileInfo profile) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.link_rounded, color: _brightCyan, size: 20),
              SizedBox(width: 8),
              Text(
                'الرابط الذكي لموقعك وعروضك الخارجية',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'شارك هذا الرابط في صفحتك على الفيسبوك أو الإنستغرام أو موقعك الخاص؛ سيفتح التطبيق مباشرة للطلاب وينقلهم لدروسك.',
            style: TextStyle(color: Colors.white60, fontSize: 11.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    deepLink,
                    style: const TextStyle(color: _brightCyan, fontSize: 12, fontFamily: 'monospace'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: deepLink));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('تم نسخ رابط الأستاذ الذكي للحافظة بنجاح!'),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  },
                  tooltip: 'نسخ الرابط',
                  icon: const Icon(Icons.copy_rounded, color: Colors.white70, size: 18),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Social Platforms quick links
          const Text(
            'صفحاتك وقنواتك التعليمية:',
            style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildSocialBtn(
                  'فيسبوك',
                  Icons.facebook_rounded,
                  const Color(0xFF1877F2),
                  profile.facebookUrl ?? 'https://facebook.com',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildSocialBtn(
                  'تيليغرام',
                  Icons.send_rounded,
                  const Color(0xFF229ED9),
                  profile.telegramUrl ?? 'https://t.me',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildSocialBtn(
                  'يوتيوب',
                  Icons.play_circle_fill_rounded,
                  const Color(0xFFFF0000),
                  profile.youtubeUrl ?? 'https://youtube.com',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSocialBtn(String label, IconData icon, Color color, String url) {
    return InkWell(
      onTap: () {
        Clipboard.setData(ClipboardData(text: url));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم نسخ رابط $label ($url) للحافظة!'),
            backgroundColor: color,
          ),
        );
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  // --- 7. Analytics Preview ---
  Widget _buildAnalyticsPreviewCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.insights_rounded, color: Colors.orangeAccent, size: 20),
              SizedBox(width: 8),
              Text(
                'تقارير الأداء ومعدل الحضور',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildReportMetric('متوسط الحضور', '91%', const Color(0xFF10B981)),
              _buildReportMetric('إتمام المنهاج', '68%', _brightCyan),
              _buildReportMetric('تجديد الاشتراكات', '85%', _electricPurple),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReportMetric(String label, String value, Color color) {
    return Column(
      children: [
        Text(value, style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
      ],
    );
  }

  // --- 8. Settings & Support Actions Menu ---
  Widget _buildActionsMenu(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.support_agent_rounded, color: _brightCyan),
            title: const Text('الدعم الفني والمشكلات التقنية', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: const Text('الإبلاغ عن انقطاع البث أو استفسار مالي', style: TextStyle(color: Colors.white54, fontSize: 11)),
            trailing: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white30, size: 14),
            onTap: () => SupportInboxScreen.open(context, teacher: true),
          ),
          const Divider(color: Colors.white10, height: 1),
          ListTile(
            leading: const Icon(Icons.settings_outlined, color: Colors.white70),
            title: const Text('إعدادات الحساب والأمان', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            trailing: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white30, size: 14),
            onTap: widget.onOpenAccountSettings,
          ),
          const Divider(color: Colors.white10, height: 1),
          ListTile(
            leading: const Icon(Icons.logout_rounded, color: Colors.redAccent),
            title: const Text('تسجيل الخروج', style: TextStyle(color: Colors.redAccent, fontSize: 13.5, fontWeight: FontWeight.bold)),
            onTap: widget.onSignOut,
          ),
        ],
      ),
    );
  }

  Widget _buildChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
    );
  }
}
