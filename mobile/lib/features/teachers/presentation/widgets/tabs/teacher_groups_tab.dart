import 'package:pindo_future_mobile/features/cohorts/domain/entities/cohort_offers.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/free/free_review_box.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/edit_cohort_offers_modal.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/classroom/data/datasources/speaking_mode_remote_datasource.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/speaking_report_dialog.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import '../modals/create_cohort_modal.dart';
import '../modals/attendance_excel_sheet_modal.dart';
import '../modals/cohort_members_modal.dart';
import '../modals/teacher_cohort_library_modal.dart';
import 'package:pindo_future_mobile/features/chat/presentation/widgets/cohort_chat_room_modal.dart';
import 'package:pindo_future_mobile/features/chat/presentation/widgets/cohort_chats_hub_modal.dart';

class TeacherGroupsTab extends StatefulWidget {
  final List<TeacherCohortItem> cohorts;
  final Future<void> Function(Map<String, dynamic> payload)? onCreateCohort;
  final Future<void> Function(int cohortId, Map<String, dynamic> payload)? onUpdateCohort;
  final VoidCallback? onRefresh;
  final String? teacherName;
  final List<String> allowedTeachingYears;
  final List<String> allowedTeachingSubjects;

  const TeacherGroupsTab({
    super.key,
    required this.cohorts,
    this.onCreateCohort,
    this.onUpdateCohort,
    this.onRefresh,
    this.teacherName,
    this.allowedTeachingYears = const [],
    this.allowedTeachingSubjects = const [],
  });

  @override
  State<TeacherGroupsTab> createState() => _TeacherGroupsTabState();
}

class _TeacherGroupsTabState extends State<TeacherGroupsTab> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  final String _selectedFilter = 'الكل';

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filteredCohorts = widget.cohorts.where((c) {
      final matchesSearch = c.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          c.subject.toLowerCase().contains(_searchQuery.toLowerCase());
      if (!matchesSearch) return false;
      if (_selectedFilter == 'النشطة فقط') return c.isActive;
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header & Create Button
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '👥 إدارة الأفواج الدراسية',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'تنظيم المجموعات، متابعة الطلاب، وسجلات الحضور',
                    style: TextStyle(fontSize: 12, color: Colors.white60),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => CohortChatsHubModal.show(
                      context,
                      currentUserName: widget.teacherName ?? 'الأستاذ',
                      currentUserRole: 'teacher',
                    ),
                    icon: const Icon(Icons.forum_outlined, size: 16, color: _brightCyan),
                    label: const Text('المحادثات 💬', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: _brightCyan),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => CreateCohortModal.show(
                      context,
                      onSave: widget.onCreateCohort,
                      allowedTeachingYears: widget.allowedTeachingYears,
                      allowedTeachingSubjects: widget.allowedTeachingSubjects,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('فوج جديد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Search & Filter
          TextField(
            controller: _searchController,
            onChanged: (val) => setState(() => _searchQuery = val),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'ابحث باسم الفوج أو المادة...',
              hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
              prefixIcon: const Icon(Icons.search_rounded, color: _brightCyan, size: 20),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.05),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),

          const SizedBox(height: 16),

          // Cohort Cards List
          if (filteredCohorts.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Center(
                child: Text(
                  'لم يتم العثور على أي أفواج مطابقة للبحث.\nاضغط على «فوج جديد» لإنشاء أول فوج.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 13, height: 1.5),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredCohorts.length,
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemBuilder: (context, idx) {
                final cohort = filteredCohorts[idx];
                return _buildCohortCard(context, cohort);
              },
            ),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildCohortCard(BuildContext context, TeacherCohortItem cohort) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: cohort.isActive ? _electricPurple.withValues(alpha: 0.4) : Colors.white12,
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _brightCyan.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _brightCyan.withValues(alpha: 0.4)),
                ),
                child: Text(
                  cohort.academicLevel,
                  style: const TextStyle(color: _brightCyan, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: cohort.isActive
                      ? const Color(0xFF10B981).withValues(alpha: 0.15)
                      : Colors.red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  cohort.isActive ? (cohort.offers.isFree ? '🎁 مجاني، بطلب' : '🟢 التسجيل مفتوح') : '🔴 التسجيل مغلق',
                  style: TextStyle(
                    color: cohort.isActive ? const Color(0xFF10B981) : Colors.redAccent,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          Text(
            cohort.name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),

          if (cohort.stream != null) ...[
            const SizedBox(height: 3),
            Text(
              'شعبة: ${cohort.stream}',
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: _brightCyan.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _brightCyan.withValues(alpha: 0.3)),
                ),
                child: Text(
                  cohort.offers.isFree
                      ? 'كل الحصص مجانية'
                      : 'الحصص المشمولة: من 1 إلى ${cohort.includedSessionsCount} حصص',
                  style: const TextStyle(color: _brightCyan, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              if (!cohort.offers.isFree && cohort.extraSessionsCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: (cohort.extraSessionsIsPaid ? Colors.amber : const Color(0xFF10B981)).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (cohort.extraSessionsIsPaid ? Colors.amber : const Color(0xFF10B981)).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    cohort.extraSessionsIsPaid
                        ? '+${cohort.extraSessionsCount} حصص إضافية (${cohort.extraSessionPriceDzd.toStringAsFixed(0)} دج/حصة)'
                        : '+${cohort.extraSessionsCount} حصص إضافية مجانية للمشتركين',
                    style: TextStyle(
                      color: cohort.extraSessionsIsPaid ? Colors.amber : const Color(0xFF34D399),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),

          FreeReviewBox(
            cohortId: cohort.id,
            review: cohort.freeReview,
            waitingRequests: cohort.waitingRequests,
            canAgree: !cohort.belongsToInstitution,
            onChanged: widget.onRefresh,
          ),

          if (cohort.belongsToInstitution) ...[
            const SizedBox(height: 10),
            Container(
              key: Key('cohort_institution_${cohort.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF2DD4BF).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                const Icon(Icons.apartment_rounded, color: Color(0xFF2DD4BF), size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'فوج «${cohort.institutionName ?? 'مؤسسة'}»${cohort.offers.isFree ? '' : ' • مداخيله تُدفع للمؤسسة'}',
                    style: const TextStyle(color: Color(0xFF99F6E4), fontSize: 12),
                  ),
                ),
              ]),
            ),
          ],

          const SizedBox(height: 12),

          // Details row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildMetric(
                  icon: Icons.people_alt_rounded,
                  label: 'المسجلين',
                  value: '${cohort.enrolledCount}/${cohort.maxStudents}',
                  color: const Color(0xFF10B981),
                ),
                for (final offer in cohort.offers.choices)
                  _buildMetric(
                    icon: switch (offer) {
                      CohortOffers.liveOnly => Icons.payments_rounded,
                      CohortOffers.libraryOnly => Icons.video_library_rounded,
                      _ => Icons.all_inclusive_rounded,
                    },
                    label: CohortOffers.shortNameOf(offer),
                    value: cohort.offers.priceOf(offer) == 0 ? 'مجاني' : '${cohort.offers.priceOf(offer)} دج',
                    color: switch (offer) {
                      CohortOffers.liveOnly => Colors.amber,
                      CohortOffers.libraryOnly => _brightCyan,
                      _ => const Color(0xFFA855F7),
                    },
                  ),
              ],
            ),
          ),

          // An institution's cohort is priced by the institution.
          if (!cohort.belongsToInstitution && widget.onUpdateCohort != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: Key('cohort_offers_${cohort.id}'),
                onPressed: () => EditCohortOffersModal.show(context, cohort: cohort, onSave: widget.onUpdateCohort!),
                icon: const Icon(Icons.sell_outlined, size: 16, color: Colors.amber),
                label: const Text('تعديل العروض والأسعار', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: Colors.amber.withValues(alpha: 0.6)),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ],

          const SizedBox(height: 14),

          // 1. Official Primary Cohort Chat Button (محادثة الفوج الرسمية)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => CohortChatRoomModal.show(
                context,
                cohortId: cohort.id.toString(),
                cohortName: cohort.name,
                academicLevel: cohort.academicLevel,
                currentUserName: widget.teacherName ?? 'الأستاذ',
                currentUserRole: 'teacher',
              ),
              icon: const Icon(Icons.forum_rounded, size: 17),
              label: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'محادثة الفوج والدردشة 💬',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  SizedBox(width: 8),
                  Icon(Icons.arrow_forward_ios_rounded, size: 12),
                ],
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _brightCyan,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 3,
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Action buttons for cohort
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => AttendanceExcelSheetModal.show(
                    context,
                    cohortId: cohort.id,
                    cohortName: cohort.name,
                    onSessionsChanged: widget.onRefresh,
                  ),
                  icon: const Icon(Icons.fact_check_rounded, size: 16, color: Color(0xFF10B981)),
                  label: const Text('سجل الحضور والحصص', style: TextStyle(color: Colors.white, fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF10B981)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => CohortMembersModal.show(
                    context,
                    cohortId: cohort.id,
                    cohortName: cohort.name,
                    onMembersChanged: widget.onRefresh,
                  ),
                  icon: const Icon(Icons.badge_rounded, size: 16),
                  label: const Text('قائمة الطلاب', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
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
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: Key('cohort-speaking-report-${cohort.id}'),
              onPressed: () => SpeakingReportDialog.show(
                context,
                heading: 'المشاركة الشفهية • ${cohort.name}',
                load: () => SpeakingModeRemoteDataSourceImpl(
                  apiClient: ApiClient(),
                  tokenProvider: () => AuthLocalDataSourceImpl().getToken(),
                ).fetchCohortReport(cohort.id),
              ),
              icon: const Icon(Icons.record_voice_over_rounded, size: 16, color: Color(0xFF10B981)),
              label: const Text('المشاركة الشفهية (من تكلّم وكم)', style: TextStyle(color: Colors.white, fontSize: 12)),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF10B981)),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                await TeacherCohortLibraryModal.show(
                  context,
                  cohortId: cohort.id,
                  cohortName: cohort.name,
                );
                widget.onRefresh?.call();
              },
              icon: const Icon(Icons.video_library_rounded, size: 17, color: Color(0xFFEC4899)),
              label: const Text(
                'مكتبة الفوج والتسجيلات والملخصات 📚',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: const Color(0xFFEC4899).withValues(alpha: 0.7)),
                backgroundColor: const Color(0xFFEC4899).withValues(alpha: 0.08),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetric({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10.5)),
      ],
    );
  }
}
