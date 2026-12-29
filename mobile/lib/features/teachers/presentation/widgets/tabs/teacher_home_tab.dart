import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/utils/session_window_helper.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import '../../controllers/teacher_verification_controller.dart';
import '../modals/create_cohort_modal.dart';
import '../modals/create_session_modal.dart';
import '../modals/teacher_cohort_library_modal.dart';
import '../verification/teacher_verification_card.dart';
import 'package:pindo_future_mobile/features/chat/presentation/widgets/cohort_chat_room_modal.dart';

class TeacherHomeTab extends StatelessWidget {
  final TeacherDashboardModel dashboard;
  final VoidCallback onStartLiveSession;
  final ValueChanged<int> onNavigateToTab;
  final VoidCallback? onRefresh;
  final Future<void> Function(Map<String, dynamic> payload)? onCreateCohort;
  final Future<void> Function(Map<String, dynamic> payload)? onCreateSession;
  final Future<void> Function(String sessionId, Map<String, dynamic> payload)? onUpdateSession;
  final Future<void> Function(String sessionId, String title)? onDeleteSession;
  final void Function(TeacherScheduleItem item)? onStartScheduledSession;
  final List<String> allowedTeachingYears;
  final List<String> allowedTeachingSubjects;
  final TeacherVerificationController? verification;

  const TeacherHomeTab({
    super.key,
    required this.dashboard,
    required this.onStartLiveSession,
    required this.onNavigateToTab,
    this.onRefresh,
    this.onCreateCohort,
    this.onCreateSession,
    this.onUpdateSession,
    this.onDeleteSession,
    this.onStartScheduledSession,
    this.allowedTeachingYears = const [],
    this.allowedTeachingSubjects = const [],
    this.verification,
  });

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _deepIndigo = Color(0xFF311B92);

  @override
  Widget build(BuildContext context) {
    final stats = dashboard.stats;
    final rawUpcoming = dashboard.upcomingSession;
    final upcoming = (rawUpcoming != null &&
            SessionWindowHelper.evaluateFromRaw(
                  rawUpcoming.scheduledAt,
                  durationMinutes: rawUpcoming.durationMinutes,
                ) !=
                BroadcastWindowState.expired)
        ? rawUpcoming
        : null;
    final schedule = dashboard.todaySchedule
        .where((item) =>
            item.status != 'ended' &&
            item.status != 'cancelled' &&
            SessionWindowHelper.evaluateWindow(
                  item.scheduledAt,
                  durationMinutes: item.durationMinutes,
                ) !=
                BroadcastWindowState.expired)
        .toList();

    return RefreshIndicator(
      color: _brightCyan,
      backgroundColor: const Color(0xFF0F172A),
      onRefresh: () async {},
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Teacher Header Profile & Greeting
                _buildGreetingHeader(),

                if (verification != null)
                  TeacherVerificationReminder(controller: verification!, onOpen: () => onNavigateToTab(4)),

                const SizedBox(height: 20),

                // Upcoming / Live Session Hero Card
                _buildUpcomingSessionCard(context, upcoming),

                const SizedBox(height: 24),

                // Quick Actions Bar
                _buildQuickActionsRow(context),

                const SizedBox(height: 24),

                // 8 KPI Quick Stats Grid (Section 1 in specifications)
                _buildKpiStatsSection(stats),

                const SizedBox(height: 24),

                // Today's Schedule (Section 1.3 in specifications)
                _buildTodayScheduleSection(context, schedule),

                const SizedBox(height: 24),

                // Recent Alerts preview
                _buildRecentAlertsPreview(context),

                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGreetingHeader() {
    final profile = dashboard.teacherProfile;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: _brightCyan, width: 2),
            boxShadow: [
              BoxShadow(
                color: _brightCyan.withValues(alpha: 0.3),
                blurRadius: 10,
              ),
            ],
          ),
          child: CircleAvatar(
            radius: 26,
            backgroundColor: _deepIndigo,
            backgroundImage: (profile.avatarBytes != null
                ? MemoryImage(profile.avatarBytes!)
                : (profile.avatarUrl != null ? NetworkImage(profile.avatarUrl!) : null)) as ImageProvider<Object>?,
            child: (profile.avatarBytes == null && profile.avatarUrl == null)
                ? Text(
                    profile.name.isNotEmpty ? profile.name[0] : 'أ',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20),
                  )
                : null,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      'مرحباً، ${profile.name} 👋',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (profile.isVerified) ...[
                    const SizedBox(width: 6),
                    const Icon(Icons.verified_rounded, color: _brightCyan, size: 18),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                profile.headline,
                style: const TextStyle(fontSize: 12, color: Colors.white60),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUpcomingSessionCard(BuildContext context, TeacherUpcomingSession? session) {
    if (session == null) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _brightCyan.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.calendar_today_rounded, color: _brightCyan, size: 24),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'لا توجد حصص قادمة مبرمجة اليوم',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'اضغط على زر «برمجة حصة» لجدولة حصة مباشرة جديدة لأفواجك.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final windowState = SessionWindowHelper.evaluateFromRaw(
      session.scheduledAt,
      durationMinutes: session.durationMinutes,
    );
    final isLive = session.isLive && windowState == BroadcastWindowState.open;
    final canLaunch = windowState == BroadcastWindowState.open;
    final formattedSchedule = SessionWindowHelper.formatArabicSchedule(session.scheduledAt);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isLive
              ? [const Color(0xFFDC2626).withValues(alpha: 0.4), const Color(0xFF0F172A)]
              : [_deepIndigo.withValues(alpha: 0.6), const Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isLive ? Colors.redAccent.withValues(alpha: 0.6) : _electricPurple.withValues(alpha: 0.5),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: isLive ? Colors.red.withValues(alpha: 0.25) : _electricPurple.withValues(alpha: 0.2),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isLive ? Colors.red : _electricPurple,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      isLive ? Icons.sensors_rounded : Icons.schedule_rounded,
                      color: Colors.white,
                      size: 14,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isLive
                          ? 'الحصة مباشرة الآن'
                          : (windowState == BroadcastWindowState.expired ? 'انتهت الحصة' : 'الحصة القادمة'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.people_alt_outlined, color: Colors.white70, size: 15),
                  const SizedBox(width: 4),
                  Text(
                    '${session.enrolledStudents} مسجل',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  if (onUpdateSession != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'تعديل تفاصيل وموعد الحصة',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      icon: const Icon(Icons.edit_outlined, color: _brightCyan, size: 18),
                      onPressed: () {
                        final dt = SessionWindowHelper.parseScheduledAt(session.scheduledAt);
                        final hh = dt != null ? dt.hour.toString().padLeft(2, '0') : '00';
                        final mm = dt != null ? dt.minute.toString().padLeft(2, '0') : '00';
                        CreateSessionModal.show(
                          context,
                          cohorts: dashboard.cohorts,
                          initialSession: TeacherScheduleItem(
                            id: session.id,
                            sessionId: session.sessionId,
                            cohortId: session.cohortId,
                            title: session.title,
                            description: session.description,
                            cohortName: session.cohortName,
                            subject: session.subject,
                            scheduledAt: dt,
                            timeFormatted: '$hh:$mm',
                            durationMinutes: session.durationMinutes,
                            status: session.status,
                            allowChat: session.allowChat,
                            recordSession: session.recordSession,
                            muteOnEntry: session.muteOnEntry,
                            sessionNumber: session.sessionNumber,
                            sessionCategory: session.sessionCategory,
                            extraPriceDzd: session.extraPriceDzd,
                          ),
                          onSave: (payload) => onUpdateSession!(session.sessionId, payload),
                        );
                      },
                    ),
                  ],
                  if (onDeleteSession != null)
                    IconButton(
                      tooltip: 'حذف الحصة',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                      onPressed: () => _confirmHeroDelete(context, session),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            session.title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.school_outlined, color: _brightCyan, size: 15),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${session.subject} • ${session.cohortName}',
                  style: const TextStyle(color: _brightCyan, fontSize: 12.5, fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                formattedSchedule,
                style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 46),
            child: ElevatedButton.icon(
              onPressed: canLaunch ? onStartLiveSession : null,
              icon: Icon(
                !canLaunch
                    ? Icons.lock_clock_rounded
                    : (isLive ? Icons.meeting_room_rounded : Icons.videocam_rounded),
                size: 20,
              ),
              label: Text(
                windowState == BroadcastWindowState.tooEarly
                    ? 'يُفتح البث في الموعد ($formattedSchedule)'
                    : windowState == BroadcastWindowState.expired
                        ? 'انتهى وقت الحصة'
                        : (isLive ? 'انضم إلى البث المباشر فوراً' : 'ابدأ البث المباشر الآن'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                textAlign: TextAlign.center,
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: !canLaunch
                    ? Colors.white.withValues(alpha: 0.08)
                    : (isLive ? Colors.redAccent : const Color(0xFF10B981)),
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
                disabledForegroundColor: Colors.white54,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: canLaunch ? 4 : 0,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 40,
            child: OutlinedButton.icon(
              onPressed: () => CohortChatRoomModal.show(
                context,
                cohortId: (session.cohortId ?? session.sessionId).toString(),
                cohortName: session.cohortName,
                academicLevel: 'ثالثة ثانوي',
                currentUserName: dashboard.teacherProfile.name,
                currentUserRole: 'teacher',
              ),
              icon: const Icon(Icons.forum_outlined, size: 17, color: _brightCyan),
              label: const Text(
                'محادثة هذا الفوج والطلبة 💬',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                backgroundColor: Colors.white.withValues(alpha: 0.05),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionsRow(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _buildActionTile(
            title: 'إنشاء فوج',
            icon: Icons.group_add_rounded,
            color: const Color(0xFF10B981),
            onTap: () => CreateCohortModal.show(
              context,
              onSave: onCreateCohort,
              allowedTeachingYears: allowedTeachingYears.isNotEmpty
                  ? allowedTeachingYears
                  : dashboard.teacherProfile.teachingYears,
              allowedTeachingSubjects: allowedTeachingSubjects.isNotEmpty
                  ? allowedTeachingSubjects
                  : dashboard.teacherProfile.subjects,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildActionTile(
            title: 'برمجة حصة',
            icon: Icons.more_time_rounded,
            color: _brightCyan,
            onTap: () => CreateSessionModal.show(
              context,
              cohorts: dashboard.cohorts,
              onSave: onCreateSession,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildActionTile(
            title: 'مكتبتي',
            icon: Icons.video_library_rounded,
            color: const Color(0xFFEC4899),
            onTap: () async {
              await TeacherCohortLibraryModal.show(context);
              onRefresh?.call();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildActionTile(
            title: 'المداخيل',
            icon: Icons.account_balance_wallet_rounded,
            color: Colors.amber,
            onTap: () => onNavigateToTab(3),
          ),
        ),
      ],
    );
  }

  Widget _buildActionTile({
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 5),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiStatsSection(TeacherStats stats) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final int crossAxisCount = width > 850 ? 4 : (width > 520 ? 3 : 2);
        final double childAspectRatio = width > 850 ? 2.5 : (width > 520 ? 2.3 : 2.0);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '📊 الإحصائيات العامة للمنصة',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _brightCyan.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _brightCyan.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.circle, color: Color(0xFF10B981), size: 7),
                      SizedBox(width: 5),
                      Text(
                        'مباشر ومحدث',
                        style: TextStyle(color: _brightCyan, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: crossAxisCount,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: childAspectRatio,
              children: [
                _buildStatCard('إجمالي الطلاب', '${stats.enrolledStudentsCount}', Icons.people_alt_rounded, const Color(0xFF10B981)),
                _buildStatCard('الأفواج النشطة', '${stats.activeCohortsCount}', Icons.groups_rounded, _brightCyan),
                _buildStatCard('حصص مكتملة', '${stats.completedSessionsCount}', Icons.check_circle_rounded, _electricPurple),
                _buildStatCard('حصص مجدولة', '${stats.scheduledSessionsCount}', Icons.pending_actions_rounded, Colors.orangeAccent),
                _buildStatCard('المداخيل المحققة', '${stats.totalEarnings.toStringAsFixed(0)} دج', Icons.monetization_on_rounded, Colors.amber),
                _buildStatCard('مداخيل قيد التأكيد', '${stats.pendingEarnings.toStringAsFixed(0)} دج', Icons.hourglass_top_rounded, Colors.amberAccent),
                _buildStatCard('انتهى رصيدهم', '${stats.expiredCreditsStudentsCount}', Icons.credit_card_off_rounded, Colors.redAccent),
                _buildStatCard('تسجيلات المكتبة', '${stats.libraryRecordingsCount}', Icons.video_library_rounded, const Color(0xFFEC4899)),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.28)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodayScheduleSection(BuildContext context, List<TeacherScheduleItem> schedule) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              '📅 جدول الحصص القادمة',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
            ),
            TextButton(
              onPressed: () => onNavigateToTab(2),
              child: const Text('عرض الرزنامة الكاملة', style: TextStyle(color: _brightCyan, fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (schedule.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Center(
              child: Text(
                'لا توجد حصص مجدولة حالياً.',
                style: TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: schedule.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, idx) {
              final item = schedule[idx];
              final dt = item.scheduledAt;
              final now = DateTime.now();
              final dateBadge = dt == null
                  ? ''
                  : (dt.year == now.year && dt.month == now.month && dt.day == now.day)
                      ? 'اليوم'
                      : '${dt.day}/${dt.month}';
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: _brightCyan.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        children: [
                          Text(
                            item.timeFormatted,
                            style: const TextStyle(color: _brightCyan, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          if (dateBadge.isNotEmpty)
                            Text(
                              dateBadge,
                              style: const TextStyle(color: Colors.white70, fontSize: 10),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5),
                          ),
                          Text(
                            '${item.subject} • ${item.cohortName}',
                            style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    if (onUpdateSession != null)
                      IconButton(
                        tooltip: 'تعديل الحصة',
                        icon: const Icon(Icons.edit_outlined, color: _brightCyan, size: 17),
                        onPressed: () => CreateSessionModal.show(
                          context,
                          cohorts: dashboard.cohorts,
                          initialSession: item,
                          onSave: (payload) => onUpdateSession!(item.sessionId, payload),
                        ),
                      ),
                    if (onDeleteSession != null)
                      IconButton(
                        tooltip: 'حذف الحصة',
                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 17),
                        onPressed: () async {
                          final ok = await _showDeleteConfirmDialog(context, item.title);
                          if (ok == true) {
                            await onDeleteSession!(item.sessionId, item.title);
                          }
                        },
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildRecentAlertsPreview(BuildContext context) {
    final alerts = dashboard.notifications;
    if (alerts.isEmpty) return const SizedBox.shrink();

    final first = alerts.first;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _electricPurple.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _electricPurple.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.notifications_active_rounded, color: _brightCyan, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  first.title,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                Text(
                  first.body,
                  style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmHeroDelete(BuildContext context, TeacherUpcomingSession session) async {
    final ok = await _showDeleteConfirmDialog(context, session.title);
    if (ok == true && onDeleteSession != null) {
      await onDeleteSession!(session.sessionId, session.title);
    }
  }

  Future<bool?> _showDeleteConfirmDialog(BuildContext context, String title) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Colors.white12),
        ),
        title: const Text('تأكيد حذف الحصة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(
          'هل تريد حذف الحصة «$title» من البرنامج وإشعار التلاميذ بإلغائها؟',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('تراجع', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('حذف الحصة', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
