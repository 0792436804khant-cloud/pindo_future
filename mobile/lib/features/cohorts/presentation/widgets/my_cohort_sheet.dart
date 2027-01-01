import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/notifications/notification_center.dart';
import '../../../../core/utils/session_window_helper.dart';
import '../../../auth/data/datasources/auth_local_datasource.dart';
import '../../../chat/presentation/widgets/cohort_chat_room_modal.dart';
import '../../../library/data/datasources/library_remote_datasource.dart';
import '../../../library/data/repositories/library_repository_impl.dart';
import '../../../library/presentation/controllers/library_controller.dart';
import '../../../library/presentation/screens/cohort_library_screen.dart';
import '../../../student/data/models/student_dashboard_model.dart';
import '../../../student/presentation/widgets/modals/subscription_package_modal.dart';
import '../../../student/presentation/widgets/views/cohort_session_history_view.dart';

/// A cohort as its member sees it: what is left of the subscription, the next classes, and the way to
/// the class, the library, the chat and the renewal. [onNotMember] runs instead when the server says
/// that this student is not inside (any more).
Future<void> showMyCohort(
  BuildContext context, {
  required int cohortId,
  String? cohortName,
  String? description,
  VoidCallback? onNotMember,
  ApiClient? apiClient,
  Future<String?> Function()? tokenProvider,
}) async {
  final member = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => MyCohortSheet(
      cohortId: cohortId,
      cohortName: cohortName,
      description: description,
      apiClient: apiClient,
      tokenProvider: tokenProvider,
    ),
  );
  if (member == false && context.mounted) onNotMember?.call();
}

class MyCohortSheet extends StatefulWidget {
  final int cohortId;
  final String? cohortName;
  final String? description;
  final ApiClient? apiClient;
  final Future<String?> Function()? tokenProvider;

  const MyCohortSheet({
    super.key,
    required this.cohortId,
    this.cohortName,
    this.description,
    this.apiClient,
    this.tokenProvider,
  });

  @override
  State<MyCohortSheet> createState() => _MyCohortSheetState();
}

class _MyCohortSheetState extends State<MyCohortSheet> {
  static const Color _cyan = Color(0xFF00E5FF);
  static const Color _green = Color(0xFF34D399);
  static const Color _amber = Color(0xFFFBBF24);

  StudentProfile? _student;
  StudentEnrolledCohortItem? _cohort;
  String? _token;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _token = await (widget.tokenProvider ?? AuthLocalDataSourceImpl().getToken)();
      final response = await (widget.apiClient ?? ApiClient()).get('/student/dashboard', token: _token);
      final data = StudentDashboardData.fromJson(Map<String, dynamic>.from(response['data'] as Map));
      if (!mounted) return;
      final mine = data.enrolledCohorts.where((c) => c.cohortId == widget.cohortId);
      if (mine.isEmpty) {
        Navigator.of(context).pop(false);
        return;
      }
      setState(() {
        _student = data.student;
        _cohort = mine.first;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cohort = _cohort;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const Key('my_cohort_sheet'),
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        decoration: const BoxDecoration(
          color: Color(0xFF0F172A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: Colors.white24, width: 1.2)),
        ),
        padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + MediaQuery.of(context).padding.bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: Text(
                    cohort?.cohortName ?? widget.cohortName ?? 'فوجك',
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold, height: 1.35),
                  ),
                ),
                IconButton(
                  tooltip: 'إغلاق',
                  icon: const Icon(Icons.close, color: Colors.white60),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ]),
              if (cohort != null)
                ..._details(cohort)
              else if (_failed) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('تعذّر تحميل تفاصيل الفوج. تحقّق من اتصال الإنترنت.',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 13.5)),
                ),
                TextButton.icon(
                  onPressed: () {
                    setState(() => _failed = false);
                    _load();
                  },
                  icon: const Icon(Icons.refresh_rounded, color: _cyan),
                  label: const Text('إعادة المحاولة', style: TextStyle(color: _cyan, fontWeight: FontWeight.bold)),
                ),
              ] else
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator(color: _cyan)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _details(StudentEnrolledCohortItem c) {
    final live = c.upcomingSessions.where((s) =>
        s.isLive &&
        s.isCovered &&
        SessionWindowHelper.evaluateFromRaw(s.scheduledAt, durationMinutes: s.durationMinutes) == BroadcastWindowState.open);
    final join = NotificationCenter.instance?.joinLiveHandler;
    final renewal = c.renewal;
    final canRenew = renewal != null && renewal.isPaid;
    final warning = canRenew ? _warning(c) : null;
    final about = widget.description?.trim() ?? '';
    return [
      Text('${c.subject} • ${c.teacherName}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
      if (about.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(about, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.5)),
      ],
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(children: [
          _line(Icons.check_circle_rounded, _green, 'أنت منخرط في هذا الفوج', c.isFree ? 'فوج مجاني' : c.packageName),
          if (c.liveAccess)
            _line(Icons.sensors_rounded, _cyan, 'الحصص المباشرة',
                c.unlimitedSessions ? 'دون حد' : 'بقيت ${c.remainingSessions} من ${c.sessionsQuota}'),
          _line(Icons.video_library_rounded, c.libraryAccess ? _cyan : Colors.white38, 'المكتبة',
              c.libraryAccess ? 'مفتوحة لك' : 'غير مشمولة في باقتك'),
          if (c.endsAt != null) _line(Icons.event_rounded, _amber, 'ينتهي اشتراكك في', c.endsAt!),
        ]),
      ),
      if (warning != null) ...[
        const SizedBox(height: 10),
        Container(
          key: const Key('my_cohort_warning'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _amber.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _amber.withValues(alpha: 0.45)),
          ),
          child: Text(warning, style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 13, height: 1.45)),
        ),
      ],
      if (live.isNotEmpty && join != null) ...[
        const SizedBox(height: 12),
        _button('my_cohort_live', Icons.sensors_rounded, 'ادخل الحصة الآن', const Color(0xFFEF4444), Colors.white, () {
          Navigator.of(context).pop();
          join(live.first.sessionId);
        }),
      ],
      const SizedBox(height: 16),
      const Text('الحصص القادمة', style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (c.upcomingSessions.isEmpty)
        const Text('لا توجد حصة مبرمجة الآن. يصلك تذكير قبل كل حصة.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.5))
      else
        for (final s in c.upcomingSessions.take(5))
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(s.isLive ? Icons.sensors_rounded : Icons.event_note, color: s.isLive ? const Color(0xFFEF4444) : _green, size: 17),
              const SizedBox(width: 7),
              Expanded(child: Text(s.title, style: const TextStyle(color: Colors.white, fontSize: 13))),
              const SizedBox(width: 8),
              Text(s.isLive ? 'مباشرة الآن' : SessionWindowHelper.formatArabicSchedule(s.scheduledAt),
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
            ]),
          ),
      const SizedBox(height: 14),
      _button('my_cohort_library', Icons.video_library_rounded, 'المكتبة: التسجيلات والملخصات', _cyan, const Color(0xFF070B14), _openLibrary),
      const SizedBox(height: 8),
      _button('my_cohort_chat', Icons.forum_rounded, 'محادثة الفوج', const Color(0xFF1E293B), Colors.white, _openChat),
      const SizedBox(height: 8),
      _button('my_cohort_sessions', Icons.fact_check_rounded, 'كل الحصص وحضوري', const Color(0xFF1E293B), Colors.white, _openSessions),
      if (canRenew) ...[
        const SizedBox(height: 8),
        _button('my_cohort_renew', Icons.autorenew_rounded, 'تجديد الاشتراك', const Color(0xFF10B981), Colors.white, _renew),
      ],
    ];
  }

  /// Said before it is too late, and only where there is something to pay.
  String? _warning(StudentEnrolledCohortItem c) {
    if (c.liveAccess && !c.unlimitedSessions && c.remainingSessions == 0) {
      return 'نفدت حصص اشتراكك. جدد الدفع لتدخل الحصة القادمة.';
    }
    final end = DateTime.tryParse(c.endsAt ?? '');
    if (end != null && end.difference(DateTime.now()).inDays < 3) return 'ينتهي اشتراكك قريباً. جدده لتواصل دون انقطاع.';
    if (c.liveAccess && !c.unlimitedSessions && c.remainingSessions == 1) {
      return 'بقيت لك حصة واحدة. جدد اشتراكك لتواصل دون انقطاع.';
    }
    return null;
  }

  Widget _line(IconData icon, Color color, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13))),
          const SizedBox(width: 8),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
          ),
        ]),
      );

  Widget _button(String key, IconData icon, String label, Color background, Color foreground, VoidCallback onPressed) =>
      ElevatedButton.icon(
        key: Key(key),
        style: ElevatedButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
          ),
        ),
        icon: Icon(icon, size: 19),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        onPressed: onPressed,
      );

  void _openLibrary() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CohortLibraryScreen(
          cohortId: widget.cohortId,
          cohortName: _cohort!.cohortName,
          controller: LibraryController(
            repository: LibraryRepositoryImpl(
              remoteDataSource: LibraryRemoteDataSourceImpl(apiClient: widget.apiClient ?? ApiClient()),
            ),
          ),
          token: _token,
        ),
      ));

  void _openChat() => CohortChatRoomModal.show(
        context,
        cohortId: '${widget.cohortId}',
        cohortName: _cohort!.cohortName,
        currentUserName: _student!.name,
        currentUserRole: 'student',
      );

  void _openSessions() => CohortSessionHistoryView.open(
        context,
        cohortId: '${widget.cohortId}',
        cohortName: _cohort!.cohortName,
        teacherName: _cohort!.teacherName,
        subject: _cohort!.subject,
        studentName: _student!.name,
        studentEmail: _student!.email,
        remainingCredits: _cohort!.remainingSessions,
        unlimitedSessions: _cohort!.unlimitedSessions,
        onJoinLiveClassroom: (id) => NotificationCenter.instance?.joinLiveHandler?.call(id),
      );

  void _renew() {
    final c = _cohort!;
    final offer = c.renewal!;
    SubscriptionPackageModal.show(
      context,
      cohortId: c.cohortId,
      cohortName: c.cohortName,
      teacherName: c.teacherName,
      subject: c.subject,
      offers: offer.offers,
      currentPackageType: c.packageType,
      includedSessionsCount: offer.includedSessionsCount,
      extraSessionsCount: offer.extraSessionsCount,
      extraSessionsIsPaid: offer.extraSessionsIsPaid,
      extraSessionPriceDzd: offer.extraSessionPrice,
      studentToken: _token,
      studentName: _student!.name,
      studentEmail: _student!.email,
    );
  }
}
