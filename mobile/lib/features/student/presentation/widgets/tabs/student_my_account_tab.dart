import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_screens.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pindo_future_mobile/core/constants/algerian_education_constants.dart';
import 'package:pindo_future_mobile/features/institutions/data/institution_remote_datasource.dart' show institutionErrorMessage;
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/data/student_photo_api.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/live_camera_capture_modal.dart';
import '../guardians_card.dart';

class StudentMyAccountTab extends StatefulWidget {
  final StudentDashboardData dashboardData;
  final VoidCallback onOpenAccountSettings;
  final VoidCallback onLogout;
  final ValueChanged<int>? onNavigateToTab;

  /// The saved photo changed: the dashboard data is out of date.
  final VoidCallback? onPhotoChanged;

  /// Replace the server and the phone's camera and gallery in tests.
  final StudentPhotoApi? photoApi;
  final Future<Uint8List?> Function({required bool camera})? pickPhoto;

  const StudentMyAccountTab({
    super.key,
    required this.dashboardData,
    required this.onOpenAccountSettings,
    required this.onLogout,
    this.onNavigateToTab,
    this.onPhotoChanged,
    this.photoApi,
    this.pickPhoto,
  });

  @override
  State<StudentMyAccountTab> createState() => _StudentMyAccountTabState();
}

class _StudentMyAccountTabState extends State<StudentMyAccountTab> {
  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _deepIndigo = Color(0xFF311B92);

  /// The photo saved on the server, and the one chosen here (kept on screen once it is saved).
  late String? _photoUrl = widget.dashboardData.student.avatarUrl;
  Uint8List? _chosenPhoto;
  bool _photoBusy = false;
  late final StudentPhotoApi _photoApi = widget.photoApi ?? StudentPhotoApi();

  @override
  void didUpdateWidget(StudentMyAccountTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final url = widget.dashboardData.student.avatarUrl;
    if (url != oldWidget.dashboardData.student.avatarUrl && url != _photoUrl) {
      _photoUrl = url;
      _chosenPhoto = null;
    }
  }

  void _tell(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? const Color(0xFFEF4444) : const Color(0xFF10B981),
    ));
  }

  Future<Uint8List?> _pick({required bool camera}) async {
    if (widget.pickPhoto != null) return widget.pickPhoto!(camera: camera);
    if (camera) return (await LiveCameraCaptureModal.show(context))?.bytes;
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024, imageQuality: 85);
    return picked?.readAsBytes();
  }

  /// Says "saved" only once the server has the photo; otherwise the previous one comes back.
  Future<void> _changePhoto({required bool camera}) async {
    if (_photoBusy) return;
    final Uint8List? bytes;
    try {
      bytes = await _pick(camera: camera);
    } catch (_) {
      _tell(camera ? 'تعذر فتح الكاميرا. اسمح بها من إعدادات الهاتف.' : 'تعذر فتح الصور. اسمح بها من إعدادات الهاتف.', error: true);
      return;
    }
    if (!mounted || bytes == null || bytes.isEmpty) return;
    final chosen = bytes;
    await _savePhoto(chosen, () => _photoApi.upload(chosen), 'حُفظت صورتك.');
  }

  Future<void> _removePhoto() => _savePhoto(null, () async {
        await _photoApi.remove();
        return null;
      }, 'أُزيلت صورتك.');

  Future<void> _savePhoto(Uint8List? chosen, Future<String?> Function() send, String done) async {
    if (_photoBusy) return;
    final previous = _chosenPhoto;
    setState(() {
      _photoBusy = true;
      if (chosen != null) _chosenPhoto = chosen;
    });
    try {
      final url = await send();
      if (!mounted) return;
      setState(() {
        _photoUrl = url;
        _chosenPhoto = chosen;
      });
      _tell(done);
      widget.onPhotoChanged?.call();
    } catch (e) {
      if (mounted) setState(() => _chosenPhoto = previous);
      _tell(institutionErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  void _showProfilePhotoOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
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
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'صورة الملف الشخصي (Photo de profil) 📸',
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              'اختر كيفية تحديث صورتك الشخصية على المنصة:',
              style: TextStyle(color: Colors.white60, fontSize: 12),
            ),
            const SizedBox(height: 18),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _brightCyan.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.camera_alt_outlined, color: _brightCyan, size: 20),
              ),
              title: const Text('التقاط صورة جديدة بالكاميرا 📷', style: TextStyle(color: Colors.white, fontSize: 13.5)),
              onTap: () {
                Navigator.of(ctx).pop();
                _changePhoto(camera: true);
              },
            ),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _electricPurple.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.photo_library_outlined, color: _electricPurple, size: 20),
              ),
              title: const Text('اختيار صورة من معرض الصور 🖼️', style: TextStyle(color: Colors.white, fontSize: 13.5)),
              onTap: () {
                Navigator.of(ctx).pop();
                _changePhoto(camera: false);
              },
            ),
            if (_photoUrl != null)
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.delete_outline, color: Color(0xFFEF4444), size: 20),
                ),
                title: const Text('إزالة الصورة والعودة للحرف الافتراضي', style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 13.5)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _removePhoto();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final student = widget.dashboardData.student;
    final subs = widget.dashboardData.subscriptions;
    final attendance = widget.dashboardData.attendance;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 95),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          const Text(
            'الملف الشخصي وحسابي 👤',
            style: TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'بياناتك، ومواظبتك على الحصص، وإعدادات حسابك',
            style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 18),

          // 1. Digital Student Passport Card
          _buildStudentPassportCard(student),
          const SizedBox(height: 18),

          // 2. Learning Passport & Overall Academic Metrics
          _buildLearningPassportMetrics(attendance),
          const SizedBox(height: 20),

          // 3. Quick Navigation Hub to the 3 Pillars
          _buildPillarsQuickHub(subs.expiresAt),
          const SizedBox(height: 20),

          // 4. The name shown over classes and recordings
          _buildWatermarkNote(student),
          const SizedBox(height: 20),

          // 5. Support & Settings Buttons
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => SupportInboxScreen.open(context, teacher: false),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                  ),
                  icon: const Icon(Icons.help_outline_rounded, color: _brightCyan, size: 18),
                  label: const Text('رسائلي مع الإدارة', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: widget.onOpenAccountSettings,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                  ),
                  icon: const Icon(Icons.security_rounded, color: Color(0xFF10B981), size: 18),
                  label: const Text('الأمان وكلمة المرور', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 6. Sign Out Button
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: widget.onLogout,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFEF4444),
                side: const BorderSide(color: Color(0xFFEF4444)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.logout, size: 18),
              label: const Text('تسجيل الخروج من الحساب', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            ),
          ),
        ],
      ),
    );
  }

  // 1. Student Passport Card with Photo de Profil
  Widget _buildStudentPassportCard(StudentProfile student) {
    final ImageProvider? photo = _chosenPhoto != null
        ? MemoryImage(_chosenPhoto!)
        : (_photoUrl != null ? NetworkImage(_photoUrl!) as ImageProvider : null);
    final level = [student.academicLevel, student.stream].whereType<String>().where((v) => v.trim().isNotEmpty).join(' • ');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_deepIndigo, Color(0xFF1E1B4B), Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _brightCyan.withValues(alpha: 0.40), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: _brightCyan.withValues(alpha: 0.15),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar with camera change button
              Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [_brightCyan, _electricPurple],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _brightCyan.withValues(alpha: 0.3),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: CircleAvatar(
                      radius: 32,
                      backgroundColor: const Color(0xFF0F172A),
                      // The letter stays underneath while the photo loads, or if it cannot be loaded.
                      foregroundImage: photo,
                      onForegroundImageError: photo == null ? null : (_, __) {},
                      child: Text(
                        student.name.isNotEmpty ? student.name[0].toUpperCase() : 'S',
                        style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: InkWell(
                      onTap: _photoBusy ? null : () => _showProfilePhotoOptions(context),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: _brightCyan,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF0F172A), width: 2),
                        ),
                        child: _photoBusy
                            ? const SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF070B14)),
                              )
                            : const Icon(Icons.camera_alt, color: Color(0xFF070B14), size: 13),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            student.name,
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF10B981), width: 0.8),
                          ),
                          child: const Text('تلميذ', style: TextStyle(color: Color(0xFF34D399), fontSize: 10, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      student.email,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(color: Colors.white12, height: 1),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              // Only what is known about this student: nothing is filled in for them.
              if (student.studentId != null) _passportInfoPill(Icons.fingerprint, 'معرف التلميذ:', student.studentId!),
              if (level.isNotEmpty) _passportInfoPill(Icons.school_outlined, 'المستوى:', level),
              if (student.wilaya != null)
                _passportInfoPill(Icons.location_on_outlined, 'الولاية:', AlgerianEducationConstants.getWilayaName(student.wilaya)),
            ],
          ),
          const SizedBox(height: 12),
          GuardiansCard(initialCode: student.guardianLinkCode),
        ],
      ),
    );
  }

  Widget _passportInfoPill(IconData icon, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _brightCyan, size: 13),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10.5)),
          const SizedBox(width: 4),
          Flexible(child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold))),
        ],
      ),
    );
  }

  /// Classes left in the paid subscriptions; free cohorts are not counted down.
  ({int remaining, int quota})? get _balance {
    final counted = widget.dashboardData.enrolledCohorts.where((c) => c.liveAccess && !c.unlimitedSessions);
    if (counted.isEmpty) return null;
    return (
      remaining: counted.fold(0, (sum, c) => sum + c.remainingSessions),
      quota: counted.fold(0, (sum, c) => sum + c.sessionsQuota),
    );
  }

  // 2. Learning Passport Metrics (جواز التعلّم والمواظبة)
  Widget _buildLearningPassportMetrics(StudentAttendanceSummary attendance) {
    final cohorts = widget.dashboardData.enrolledCohorts;
    final balance = _balance;
    final library = cohorts.any((c) => c.libraryAccess);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.workspace_premium_rounded, color: Color(0xFFF59E0B), size: 18),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'جواز التعلّم وإحصائيات المواظبة 📊',
                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _metricBox(
              icon: Icons.groups_rounded,
              color: _brightCyan,
              title: 'الأفواج المنخرط بها',
              value: '${cohorts.length}',
              subtitle: cohorts.isEmpty ? 'لم تنضم إلى فوج بعد' : 'أفواج نشطة',
            ),
            const SizedBox(width: 10),
            _metricBox(
              icon: Icons.fact_check_rounded,
              color: const Color(0xFF10B981),
              title: 'نسبة المواظبة',
              value: attendance.totalSessions == 0 ? '—' : '${attendance.attendanceRate}%',
              subtitle: attendance.totalSessions == 0
                  ? 'لم تُعقد حصص بعد'
                  : 'حضرت ${attendance.attendedSessions} من ${attendance.totalSessions}',
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _metricBox(
              icon: Icons.event_available_rounded,
              color: const Color(0xFFF59E0B),
              title: 'الحصص المتبقية',
              value: balance == null ? '—' : '${balance.remaining}',
              subtitle: balance == null
                  ? (cohorts.any((c) => c.unlimitedSessions) ? 'فوج مجاني' : 'لا يوجد اشتراك')
                  : 'من ${balance.quota} حصة',
            ),
            const SizedBox(width: 10),
            _metricBox(
              icon: Icons.video_library_outlined,
              color: _electricPurple,
              title: 'المكتبة والتسجيلات',
              value: library ? 'متاحة' : 'غير متاحة',
              subtitle: library ? 'ضمن اشتراكك' : 'ليست ضمن اشتراكك',
            ),
          ],
        ),
      ],
    );
  }

  Widget _metricBox({
    required IconData icon,
    required Color color,
    required String title,
    required String value,
    required String subtitle,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A).withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, color: color, size: 15),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white38, fontSize: 10),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  // 3. Quick Navigation Hub to the 3 Pillars
  Widget _buildPillarsQuickHub(String expiresAt) {
    final balance = _balance;
    final details = [
      if (balance != null) 'الرصيد: ${balance.remaining} حصص متبقية',
      if (expiresAt.length > 1) 'ينتهي: $expiresAt',
    ].join(' • ');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'روابط الوصول السريع لأركان الحساب:',
            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          _hubRow(
            icon: Icons.credit_card_rounded,
            color: _brightCyan,
            title: 'اشتراكاتي وباقات الدفع 💳',
            description: details.isEmpty ? 'اشتراكاتك الحالية والسابقة ووصولات الدفع' : details,
            actionText: 'إدارة الباقات والتجديد',
            onTap: () {
              widget.onNavigateToTab?.call(2); // Switch to Tab 2: الاشتراكات
            },
          ),
          const Divider(color: Colors.white10, height: 18),
          _hubRow(
            icon: Icons.calendar_month_rounded,
            color: _electricPurple,
            title: 'حصصي وجدول الدروس التاريخي 🎓',
            description: 'سجل جميع حصصك من أول يوم اشتراك مع روابط التسجيل والبث',
            actionText: 'الانتقال لخانة الحصص',
            onTap: () {
              if (widget.onNavigateToTab != null) {
                widget.onNavigateToTab!(1); // Switch to Tab 1: حصصي
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _hubRow({
    required IconData icon,
    required Color color,
    required String title,
    required String description,
    required String actionText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(description, style: const TextStyle(color: Colors.white60, fontSize: 11)),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios, color: Colors.white38, size: 12),
          ],
        ),
      ),
    );
  }

  // 4. What the student should know before sharing a recording
  Widget _buildWatermarkNote(StudentProfile student) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.shield_outlined, color: Color(0xFF10B981), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'حماية الحصص والتسجيلات',
                  style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'يظهر اسمك «${student.name}» فوق الحصص والتسجيلات التي تشاهدها، فلا تنشرها',
                  style: const TextStyle(color: Colors.white60, fontSize: 11.5, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
