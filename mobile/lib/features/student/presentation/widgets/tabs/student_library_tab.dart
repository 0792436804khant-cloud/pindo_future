import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/library/data/datasources/library_remote_datasource.dart';
import 'package:pindo_future_mobile/features/library/data/repositories/library_repository_impl.dart';
import 'package:pindo_future_mobile/features/library/presentation/controllers/library_controller.dart';
import 'package:pindo_future_mobile/features/library/presentation/screens/cohort_library_screen.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';

class StudentLibraryTab extends StatefulWidget {
  final StudentDashboardData dashboardData;
  final Function(int recordingId) onOpenRecording;

  const StudentLibraryTab({
    super.key,
    required this.dashboardData,
    required this.onOpenRecording,
  });

  @override
  State<StudentLibraryTab> createState() => _StudentLibraryTabState();
}

class _StudentLibraryTabState extends State<StudentLibraryTab> {
  String _selectedFilter = 'الكل';
  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);

  Future<void> _openCohortFullLibrary(int cohortId, String cohortName) async {
    final token = await AuthLocalDataSourceImpl().getToken();
    if (!mounted || token == null || token.isEmpty) return;

    final apiClient = ApiClient();
    final ds = LibraryRemoteDataSourceImpl(apiClient: apiClient);
    final repo = LibraryRepositoryImpl(remoteDataSource: ds);
    final libController = LibraryController(repository: repo);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CohortLibraryScreen(
          cohortId: cohortId,
          cohortName: cohortName,
          controller: libController,
          token: token,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recordings = widget.dashboardData.recentRecordings;

    // Collect distinct subjects dynamically from real recordings
    final subjects = <String>{'الكل'};
    for (final r in recordings) {
      if (r.subject.trim().isNotEmpty) {
        subjects.add(r.subject.trim());
      }
    }
    if (!subjects.contains(_selectedFilter)) {
      _selectedFilter = 'الكل';
    }

    // Collect distinct enrolled cohorts that have sessions or recordings so student can open full PDF + Video library
    final cohortMap = <int, String>{};
    for (final r in recordings) {
      if (r.cohortId != null) {
        cohortMap[r.cohortId!] = r.cohortName;
      }
    }
    for (final s in widget.dashboardData.todaySchedule) {
      if (s.cohortId != null && s.cohortName.isNotEmpty) {
        cohortMap.putIfAbsent(s.cohortId!, () => s.cohortName);
      }
    }
    if (widget.dashboardData.nextSession?.cohortId != null) {
      cohortMap.putIfAbsent(
        widget.dashboardData.nextSession!.cohortId!,
        () => widget.dashboardData.nextSession!.cohortName,
      );
    }

    final filtered = _selectedFilter == 'الكل'
        ? recordings
        : recordings.where((r) => r.subject.trim() == _selectedFilter).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 90),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'مكتبتي التعليمية المحمية 📚',
            style: TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'جميع تسجيلات الحصص السابقة، ملخصات الأساتذة، ومذكرات التمارين المحمية ببصمة التتبع والحماية ضد التسريب.',
            style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 16),

          // Honest Anti-Piracy Security Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF10B981).withValues(alpha: 0.15),
                  const Color(0xFF0F172A).withValues(alpha: 0.8),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.40)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.verified_user_rounded, color: Color(0xFF34D399), size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        kIsWeb
                            ? 'بث محمي ومنع التحميل والمشاركة مع بصمة تتبع 🔒'
                            : 'حماية قصوى ضد لقطات الشاشة وتسجيل الفيديو (FLAG_SECURE) 🔒',
                        style: TextStyle(color: Color(0xFF34D399), fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        kIsWeb
                            ? 'يُمنع تنزيل الفيديوهات أو مشاركة روابطها، مع حجب فوري عند فقدان التركيز وبصمة مائية دائمة باسمك (${widget.dashboardData.student.name}).'
                            : 'يُمنع تسجيل أو تصوير الحلقات عتادياً. تعرض الفيديوهات بعلامة مائية مشفرة باسمك (${widget.dashboardData.student.name}).',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 10.5, height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Full Cohort Library Shortcut Pills (Videos + PDFs/Summaries)
          if (cohortMap.isNotEmpty) ...[
            const Text(
              'مكتبات الأفواج الكاملة (الفيديوهات + الملخصات والتمارين):',
              style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: cohortMap.entries
                  .map(
                    (e) => ActionChip(
                      avatar: const Icon(Icons.folder_special_rounded, color: Color(0xFF00E5FF), size: 16),
                      label: Text(
                        e.value,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      backgroundColor: const Color(0xFF1E1B4B).withValues(alpha: 0.7),
                      side: BorderSide(color: _brightCyan.withValues(alpha: 0.4)),
                      onPressed: () => _openCohortFullLibrary(e.key, e.value),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 16),
          ],

          // Dynamic Subject Filters
          if (subjects.length > 1) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: subjects.map((cat) {
                  final isSelected = _selectedFilter == cat;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(cat),
                      selected: isSelected,
                      onSelected: (_) => setState(() => _selectedFilter = cat),
                      selectedColor: _brightCyan,
                      backgroundColor: Colors.white.withValues(alpha: 0.06),
                      labelStyle: TextStyle(
                        color: isSelected ? const Color(0xFF070B14) : Colors.white70,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12,
                      ),
                      side: BorderSide(
                        color: isSelected ? _brightCyan : Colors.white12,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Recordings list
          if (filtered.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                children: [
                  Icon(Icons.video_library_outlined, color: Colors.white.withValues(alpha: 0.35), size: 38),
                  const SizedBox(height: 12),
                  const Text(
                    'مكتبتك التعليمية فارغة حالياً',
                    style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'ستظهر هنا جميع تسجيلات الحصص فور نشرها أو حفظها من طرف أستاذ الفوج.',
                    style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else
            ...filtered.map((item) {
              final canWatch = item.isAccessible;
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.70),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: canWatch
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.amber.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _electricPurple.withValues(alpha: 0.20),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.subject,
                            style: const TextStyle(color: _brightCyan, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Row(
                          children: [
                            const Icon(Icons.timer_outlined, color: Colors.white54, size: 13),
                            const SizedBox(width: 4),
                            Text(
                              item.durationMinutes > 0 ? '${item.durationMinutes} دقيقة' : 'فيديو مسجل',
                              style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.title,
                      style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'الأستاذ: ${item.teacherName} • ${item.cohortName}',
                      style: const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Icon(
                                canWatch ? Icons.lock_outline_rounded : Icons.lock_rounded,
                                color: canWatch ? const Color(0xFF10B981) : Colors.amber,
                                size: 14,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  canWatch ? 'مشفر ومحمي • ${item.createdAt}' : 'يتطلب اشتراك المكتبة',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: canWatch ? const Color(0xFF34D399) : Colors.amber,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: () {
                            if (!canWatch) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('باقتك الحالية لا تشمل المكتبة الرقمية. يرجى الترقية من تبويب الاشتراكات.'),
                                  backgroundColor: Colors.amber,
                                ),
                              );
                              return;
                            }
                            widget.onOpenRecording(item.id);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: canWatch ? _brightCyan : Colors.white12,
                            foregroundColor: canWatch ? const Color(0xFF070B14) : Colors.white60,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: Icon(canWatch ? Icons.play_arrow_rounded : Icons.lock_outline, size: 16),
                          label: Text(
                            canWatch ? 'تشغيل التسجيل' : 'مقفل',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
