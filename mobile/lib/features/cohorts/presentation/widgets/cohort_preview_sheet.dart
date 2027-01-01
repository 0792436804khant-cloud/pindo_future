import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../teachers/presentation/widgets/teacher_verification_badge.dart';
import '../../domain/entities/study_cohort_entity.dart';

/// The teacher, the content and the next classes of a cohort, before joining it.
Future<void> showCohortPreview(BuildContext context, StudyCohortEntity cohort) async {
  Map<String, dynamic>? previewData;
  try {
    final res = await ApiClient().get('/cohorts/${cohort.id}/preview');
    if (res['status'] == 'success' && res['data'] is Map<String, dynamic>) {
      previewData = res['data'] as Map<String, dynamic>;
    }
  } catch (_) {
    // Fallback safely to already loaded StudyCohortEntity fields
  }

  if (!context.mounted) return;

  final cMap = previewData?['cohort'] as Map<String, dynamic>?;
  final tMap = previewData?['teacher'] as Map<String, dynamic>?;
  final teacherName = tMap?['name']?.toString() ?? cohort.teacherName ?? 'أستاذ المادة';
  final headline = tMap?['headline']?.toString() ?? cohort.teacherHeadline ?? 'أستاذ في منصة Pindo Future';
  final bio = tMap?['bio']?.toString() ?? cohort.teacherBio ?? '';
  final yearsExp = int.tryParse('${tMap?['years_of_experience'] ?? cohort.teacherYearsExperience}') ?? 0;
  // Only what the teacher wrote: an empty wilaya or experience is not shown.
  final hasWilaya = (tMap != null ? tMap['wilaya'] : cohort.teacherWilaya) != null;
  final wilayaText = hasWilaya ? (tMap?['wilaya_ar']?.toString() ?? cohort.wilayaName) : '';
  final teachingYears = (tMap?['teaching_years'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? cohort.teacherYears;
  final teachingSubjects = (tMap?['teaching_subjects'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? cohort.teacherSubjects;
  final upcomingSessions = (cMap?['upcoming_sessions_preview'] as List<dynamic>?) ?? const [];

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
        decoration: const BoxDecoration(
          color: Color(0xFF0F172A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: Colors.white24, width: 1.2)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: const Color(0xFF1E293B),
                    child: Text(
                      teacherName.isNotEmpty ? teacherName[0] : 'أ',
                      style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                teacherName,
                                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            TeacherVerificationBadge(isVerified: cohort.isTeacherVerified, size: 17),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(headline, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (yearsExp > 0)
                              Text('خبرة $yearsExp سنوات', style: const TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.w600)),
                            if (wilayaText.isNotEmpty)
                              Text(yearsExp > 0 ? '• $wilayaText' : wilayaText, style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white60),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              if (bio.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(bio, style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45)),
              ],
              if (teachingYears.isNotEmpty || teachingSubjects.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ...teachingYears.map((y) => cohortBadge(y, const Color(0xFF10B981))),
                    ...teachingSubjects.map((s) => cohortBadge(s, const Color(0xFF3B82F6))),
                  ],
                ),
              ],
              const Divider(color: Colors.white12, height: 26),
              Text(
                'تفاصيل الفوج: ${cohort.name}',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
              ),
              if (cohort.description != null && cohort.description!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(cohort.description!, style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.4)),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cohort.isFree
                          ? '🎁 فوج مجاني: الدخول بطلب يقبله صاحب الفوج، دون أي دفع'
                          : '📅 الحصص المشمولة: من الحصة 1 إلى الحصة ${cohort.includedSessionsCount}',
                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                    if (!cohort.isFree && cohort.extraSessionsCount > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        cohort.extraSessionsIsPaid
                            ? '➕ حصص إضافية: ${cohort.extraSessionsCount} (${cohort.extraSessionPriceDzd.toStringAsFixed(0)} دج للحصة)'
                            : '🎁 حصص إضافية مجانية للمشتركين: ${cohort.extraSessionsCount}',
                        style: const TextStyle(color: Color(0xFF34D399), fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      '👥 المقاعد المتاحة: ${cohort.availableSeats} / ${cohort.maxStudents}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (upcomingSessions.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('برنامج الحصص القادمة (معاينة العناوين فقط):',
                    style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ...upcomingSessions.take(5).map((s) {
                  final m = s as Map<String, dynamic>;
                  final numLabel = m['session_number'] != null ? 'حصة #${m['session_number']}' : 'حصة';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        const Icon(Icons.event_note, color: Color(0xFF10B981), size: 15),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '$numLabel: ${m['title'] ?? ''}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.lock_outline, color: Color(0xFFFBBF24), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ملاحظة الخصوصية: لا يمكنك الاطلاع على دردشة التلاميذ أو الدخول إلى البث المباشر إلا بعد ${cohort.isFree ? 'قبول طلبك' : 'إتمام الاشتراك وتأكيده'}.',
                        style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 11.5, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget cohortBadge(String label, Color color) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w600),
    ),
  );
}
