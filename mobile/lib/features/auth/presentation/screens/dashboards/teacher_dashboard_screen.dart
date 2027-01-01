import 'dart:async';
import '../../../../institutions/presentation/screens/teacher_institutions_screen.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/live_class_route.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/cohort_members_modal.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/controllers/teacher_verification_controller.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/open_teacher_page.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/core/utils/session_window_helper.dart';
import 'package:pindo_future_mobile/core/widgets/glassmorphism.dart';
import 'package:pindo_future_mobile/core/widgets/pindo_brand_logo.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/auth/presentation/widgets/teacher_profile_editor_modal.dart';
import 'package:pindo_future_mobile/features/auth/presentation/widgets/user_account_settings_modal.dart';
import 'package:pindo_future_mobile/features/classroom/data/datasources/classroom_remote_datasource.dart';
import 'package:pindo_future_mobile/features/classroom/data/datasources/whiteboard_remote_datasource.dart';
import 'package:pindo_future_mobile/features/classroom/data/repositories/classroom_repository_impl.dart';
import 'package:pindo_future_mobile/features/classroom/data/repositories/whiteboard_repository_impl.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/get_room_token_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/get_whiteboard_snapshots_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/save_whiteboard_snapshot_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/controllers/classroom_controller.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/screens/live_classroom_screen.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';
import 'package:pindo_future_mobile/features/monetization/data/datasources/monetization_remote_datasource.dart';
import 'package:pindo_future_mobile/features/monetization/data/repositories/monetization_repository_impl.dart';
import 'package:pindo_future_mobile/features/monetization/presentation/controllers/monetization_controller.dart';
import 'package:pindo_future_mobile/features/monetization/presentation/screens/teacher_earnings_screen.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import 'package:pindo_future_mobile/features/teachers/data/teacher_verification_api.dart';
import 'package:pindo_future_mobile/features/notifications/presentation/widgets/notification_bell.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_account_tab.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_finance_tab.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_groups_tab.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_home_tab.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_schedule_tab.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/teacher_bottom_nav_bar.dart';
import 'package:pindo_future_mobile/features/chat/presentation/widgets/cohort_chats_hub_modal.dart';
import 'package:pindo_future_mobile/features/chat/services/cohort_chat_service.dart';

class TeacherDashboardScreen extends StatefulWidget {
  final User user;
  final AuthController authController;

  const TeacherDashboardScreen({
    super.key,
    required this.user,
    required this.authController,
  });

  @override
  State<TeacherDashboardScreen> createState() => _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState extends State<TeacherDashboardScreen> {
  int _currentTabIndex = 0;
  bool _isLoading = false;
  late TeacherDashboardModel _dashboard;
  late User _currentUser;
  Timer? _notificationSyncTimer;

  static const Color _brightCyan = Color(0xFF00E5FF);

  late final TeacherVerificationController _verification = TeacherVerificationController(
    api: TeacherVerificationApi(tokenProvider: () async => _currentUser.token ?? await AuthLocalDataSourceImpl().getToken()),
  );

  /// What a tapped notification can open here.
  late final DashboardActions _actions = DashboardActions(
    openTab: (index) {
      if (!mounted) return;
      _onTabSelected(index);
      _fetchDashboardData();
    },
    openCohort: (cohortId) {
      if (!mounted) return;
      final cohort = _dashboard.cohorts.where((c) => c.id == cohortId).firstOrNull;
      CohortMembersModal.show(context,
          cohortId: cohortId, cohortName: cohort?.name ?? 'تلاميذ الفوج', onMembersChanged: _fetchDashboardData);
    },
  );

  @override
  void initState() {
    super.initState();
    _currentUser = widget.user;
    _dashboard = TeacherDashboardModel.empty(
      teacherName: widget.user.name.isNotEmpty ? widget.user.name : 'الأستاذ',
      teacherId: widget.user.teacherId ?? 'TCH_DZ',
    );
    _dashboard = _dashboard.copyWith(
      teacherProfile: _dashboard.teacherProfile.copyWith(
        subjects: widget.user.teachingSubjects,
        levels: widget.user.teachingLevels,
        teachingYears: widget.user.teachingYears,
      ),
    );
    NotificationCenter.instance?.dashboard = _actions;
    _fetchDashboardData();
    _verification.load();
    _notificationSyncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) _fetchDashboardData();
    });
  }

  @override
  void dispose() {
    _notificationSyncTimer?.cancel();
    final center = NotificationCenter.instance;
    if (center != null && identical(center.dashboard, _actions)) center.dashboard = null;
    _verification.dispose();
    super.dispose();
  }

  Future<void> _fetchDashboardData() async {
    setState(() => _isLoading = true);
    try {
      final apiClient = ApiClient();
      final authLocal = AuthLocalDataSourceImpl();
      final token = _currentUser.token ?? await authLocal.getToken();

      final response = await apiClient.get('/teacher/dashboard', token: token);
      if (token != null && token.isNotEmpty) {
        unawaited(CohortChatService().syncSummariesFromApi(token: token).catchError((_) => <CohortSummary>[]));
      }
      if (response is Map<String, dynamic> && response['data'] != null) {
        final parsed = TeacherDashboardModel.fromJson(response);
        final mergedYears = parsed.teacherProfile.teachingYears.isNotEmpty
            ? parsed.teacherProfile.teachingYears
            : _currentUser.teachingYears;
        final mergedSubjects = parsed.teacherProfile.subjects.isNotEmpty
            ? parsed.teacherProfile.subjects
            : _currentUser.teachingSubjects;
        final mergedLevels = parsed.teacherProfile.levels.isNotEmpty
            ? parsed.teacherProfile.levels
            : _currentUser.teachingLevels;

        if (mounted) {
          setState(() {
            _dashboard = parsed.copyWith(
              teacherProfile: parsed.teacherProfile.copyWith(
                teachingYears: mergedYears,
                subjects: mergedSubjects,
                levels: mergedLevels,
              ),
            );
            _isLoading = false;
          });
        }
        return;
      }
    } catch (_) {
      // Graceful fallback
    }
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _createCohort(Map<String, dynamic> payload) async {
    final apiClient = ApiClient();
    final authLocal = AuthLocalDataSourceImpl();
    final token = _currentUser.token ?? await authLocal.getToken();

    final response = await apiClient.post(
      '/teacher/cohorts',
      body: payload,
      token: token,
    );

    if (response is Map<String, dynamic> && response['data'] is Map<String, dynamic>) {
      final createdJson = Map<String, dynamic>.from(response['data'] as Map<String, dynamic>);
      final newItem = TeacherCohortItem.fromJson(createdJson);

      if (mounted) {
        setState(() {
          final existing = _dashboard.cohorts.where((c) => c.id != newItem.id).toList();
          _dashboard = _dashboard.copyWith(cohorts: [newItem, ...existing]);
        });
      }
      // Refresh summary & stats in background from server
      await _fetchDashboardData();
    } else {
      throw Exception('استجابة غير متوقعة من الخادم عند إنشاء الفوج.');
    }
  }

  Future<void> _updateCohort(int cohortId, Map<String, dynamic> payload) async {
    final token = _currentUser.token ?? await AuthLocalDataSourceImpl().getToken();
    await ApiClient().put('/teacher/cohorts/$cohortId', body: payload, token: token);
    await _fetchDashboardData();
  }

  Future<void> _createSession(Map<String, dynamic> payload) async {
    final cohortId = payload['cohort_id'];
    if (cohortId == null) {
      throw Exception('يرجى اختيار الفوج الدراسي المرتبط بالحصة.');
    }

    final apiClient = ApiClient();
    final authLocal = AuthLocalDataSourceImpl();
    final token = _currentUser.token ?? await authLocal.getToken();

    final response = await apiClient.post(
      '/teacher/cohorts/$cohortId/sessions',
      body: payload,
      token: token,
    );

    if (response is Map<String, dynamic> && response['data'] is Map<String, dynamic>) {
      final createdJson = Map<String, dynamic>.from(response['data'] as Map<String, dynamic>);
      final matchedCohort = _dashboard.cohorts.where((c) => c.id == cohortId).firstOrNull;
      final scheduledRaw = createdJson['scheduled_at']?.toString() ?? payload['scheduled_at']?.toString();
      final scheduledDt = scheduledRaw != null ? DateTime.tryParse(scheduledRaw)?.toLocal() : null;
      final hh = (scheduledDt?.hour ?? 0).toString().padLeft(2, '0');
      final mm = (scheduledDt?.minute ?? 0).toString().padLeft(2, '0');

      final newScheduleItem = TeacherScheduleItem(
        id: createdJson['id'] is num ? (createdJson['id'] as num).toInt() : 0,
        sessionId: createdJson['session_id']?.toString() ?? '',
        cohortId: cohortId is num ? cohortId.toInt() : int.tryParse(cohortId.toString()),
        title: createdJson['title']?.toString() ?? payload['title']?.toString() ?? 'حصة جديدة',
        cohortName: matchedCohort?.name ?? 'فوج',
        subject: matchedCohort?.subject ?? 'مادة تعليمية',
        scheduledAt: scheduledDt,
        timeFormatted: '$hh:$mm',
        durationMinutes: payload['duration_minutes'] is num ? (payload['duration_minutes'] as num).toInt() : 120,
        status: createdJson['status']?.toString() ?? 'scheduled',
      );

      if (mounted) {
        setState(() {
          final merged = [
            ..._dashboard.todaySchedule.where((s) => s.sessionId != newScheduleItem.sessionId),
            newScheduleItem,
          ]..sort((a, b) => (a.scheduledAt ?? DateTime(2099)).compareTo(b.scheduledAt ?? DateTime(2099)));
          _dashboard = _dashboard.copyWith(todaySchedule: merged);
        });
      }

      await _fetchDashboardData();
    } else {
      throw Exception('استجابة غير متوقعة من الخادم عند برمجة الحصة.');
    }
  }

  Future<void> _updateSession(String sessionId, Map<String, dynamic> payload) async {
    final apiClient = ApiClient();
    final authLocal = AuthLocalDataSourceImpl();
    final token = _currentUser.token ?? await authLocal.getToken();

    await apiClient.put(
      '/teacher/sessions/$sessionId',
      body: payload,
      token: token,
    );

    await _fetchDashboardData();
  }

  Future<void> _deleteSession(String sessionId, String title) async {
    final apiClient = ApiClient();
    final authLocal = AuthLocalDataSourceImpl();
    final token = _currentUser.token ?? await authLocal.getToken();

    try {
      await apiClient.delete('/teacher/sessions/$sessionId', token: token);
      if (mounted) {
        setState(() {
          final updatedSchedule = _dashboard.todaySchedule
              .where((s) => s.sessionId != sessionId)
              .toList();
          _dashboard = _dashboard.copyWith(todaySchedule: updatedSchedule);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم حذف الحصة «$title» من البرنامج بنجاح.'),
            backgroundColor: const Color(0xFF0F172A),
          ),
        );
      }
      await _fetchDashboardData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تعذر حذف الحصة: ${e.toString().replaceFirst("Exception: ", "")}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  void _onTabSelected(int index) {
    setState(() => _currentTabIndex = index);
    // The administration may have answered meanwhile.
    if (index == 4) _verification.load();
  }

  void _openProfileEditorModal() {
    TeacherProfileEditorModal.show(
      context: context,
      user: _currentUser,
      initialHeadline: _dashboard.teacherProfile.headline,
      initialBio: _currentUser.bio,
      initialAvatarUrl: _dashboard.teacherProfile.avatarUrl,
      initialExperience: _dashboard.teacherProfile.yearsOfExperience,
      initialSubjects: _dashboard.teacherProfile.subjects,
      initialYears: _currentUser.teachingYears,
      initialLevels: _dashboard.teacherProfile.levels,
      initialAchievements: const [],
      onSaveSuccess: (updatedUser, updatedAchievements) {
        setState(() {
          _currentUser = updatedUser;
        });
        _fetchDashboardData();
      },
    );
  }

  void _openSettingsModal() {
    UserAccountSettingsModal.show(
      context,
      user: _currentUser,
      authController: widget.authController,
    );
  }

  void _navigateToPublicShowcase(String teacherId) {
    openTeacherPage(Navigator.of(context), teacherId: teacherId, viewer: _currentUser, isOwner: true);
  }

  Future<void> _navigateToEarnings() async {
    final apiClient = ApiClient();
    final authLocalDataSource = AuthLocalDataSourceImpl();
    final token = await authLocalDataSource.getToken() ?? '';
    final remoteDataSource = MonetizationRemoteDataSourceImpl(apiClient: apiClient);
    final repository = MonetizationRepositoryImpl(remoteDataSource: remoteDataSource);
    final controller = MonetizationController(repository: repository, authToken: token);

    if (mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TeacherEarningsScreen(monetizationController: controller),
        ),
      );
    }
  }

  Future<void> _submitPayoutRequest(Map<String, dynamic> payload) async {
    final apiClient = ApiClient();
    final token = _currentUser.token ?? await AuthLocalDataSourceImpl().getToken();
    if (token == null || token.isEmpty) {
      throw Exception('يرجى تسجيل الدخول لإرسال طلب السحب.');
    }

    final response = await apiClient.post('/teacher/payouts/request', body: payload, token: token);
    if (mounted) {
      final msg = response is Map && response['message'] != null
          ? response['message'].toString()
          : 'تم إرسال طلب السحب إلى مركز التحكم بنجاح.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: const Color(0xFF10B981)),
      );
    }
    await _fetchDashboardData();
  }

  Future<void> _savePayoutAccounts(Map<String, dynamic> payload) async {
    final apiClient = ApiClient();
    final token = _currentUser.token ?? await AuthLocalDataSourceImpl().getToken();
    if (token == null || token.isEmpty) {
      throw Exception('يرجى تسجيل الدخول لحفظ بيانات الحساب.');
    }

    final response = await apiClient.put('/teacher/payout-accounts', body: payload, token: token);
    if (mounted) {
      final msg = response is Map && response['message'] != null
          ? response['message'].toString()
          : 'تم حفظ حساب CCP والحساب البنكي بنجاح.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: const Color(0xFF10B981)),
      );
    }
    await _fetchDashboardData();
  }

  Future<void> _launchLiveSession({
    String? sessionId,
    String? roomTitle,
    DateTime? scheduledAt,
    int durationMinutes = 120,
  }) async {
    final targetSessionId = (sessionId != null && sessionId.isNotEmpty)
        ? sessionId
        : (_dashboard.upcomingSession?.sessionId ?? 'SES_MATH_BAC_01');
    final targetTitle = (roomTitle != null && roomTitle.isNotEmpty)
        ? roomTitle
        : (_dashboard.upcomingSession?.title ?? 'حصة البث المباشر');
    final effectiveScheduled = scheduledAt ??
        SessionWindowHelper.parseScheduledAt(_dashboard.upcomingSession?.scheduledAt);
    final effectiveDuration = durationMinutes > 0
        ? durationMinutes
        : (_dashboard.upcomingSession?.durationMinutes ?? 120);

    final windowState = SessionWindowHelper.evaluateWindow(
      effectiveScheduled,
      durationMinutes: effectiveDuration,
    );
    if (windowState == BroadcastWindowState.tooEarly) {
      final when = effectiveScheduled != null
          ? SessionWindowHelper.formatDateTimeArabic(effectiveScheduled)
          : '';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('لا يمكن بدء البث المباشر قبل الموعد المحدد في البرنامج ($when). يُفتح البث قبل 15 دقيقة من الموعد.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return;
    }
    if (windowState == BroadcastWindowState.expired) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('انتهت الفترة الزمنية المحددة لهذه الحصة في البرنامج. يرجى برمجة حصة جديدة.'),
            backgroundColor: Colors.orangeAccent,
          ),
        );
      }
      return;
    }

    final apiClient = ApiClient();
    final authLocalDataSource = AuthLocalDataSourceImpl();
    final token = _currentUser.token ?? await authLocalDataSource.getToken();

    // Mark scheduled session as LIVE ONLY if backend validates the broadcast time window
    if (token != null && token.isNotEmpty && targetSessionId.isNotEmpty) {
      try {
        await apiClient.post('/teacher/sessions/$targetSessionId/start', token: token);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Exception: ', '')),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }
    }

    final classroomRemote = ClassroomRemoteDataSourceImpl(apiClient: apiClient);
    final classroomRepo = ClassroomRepositoryImpl(
      remoteDataSource: classroomRemote,
      authLocalDataSource: authLocalDataSource,
    );
    final whiteboardRemote = WhiteboardRemoteDataSourceImpl(apiClient: apiClient);
    final whiteboardRepo = WhiteboardRepositoryImpl(remoteDataSource: whiteboardRemote);
    final getRoomToken = GetRoomTokenUseCase(classroomRepo);
    final saveWhiteboardSnapshot = SaveWhiteboardSnapshotUseCase(whiteboardRepo);
    final getWhiteboardSnapshots = GetWhiteboardSnapshotsUseCase(whiteboardRepo);
    final livekitService = LiveKitRoomService();
    final classroomController = ClassroomController(
      getRoomTokenUseCase: getRoomToken,
      roomService: livekitService,
      saveWhiteboardSnapshotUseCase: saveWhiteboardSnapshot,
      getWhiteboardSnapshotsUseCase: getWhiteboardSnapshots,
    );

    if (!mounted) return;
    await Navigator.of(context).push(
      LiveClassRoute(
        builder: (_) => LiveClassroomScreen(
          sessionId: targetSessionId,
          roomTitle: targetTitle,
          controller: classroomController,
        ),
      ),
    );
    if (mounted) {
      await _fetchDashboardData();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF070B14), // Deep Cosmic Midnight
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.90),
          elevation: 0,
          title: const Row(
            children: [
              PindoBrandLogo(size: 28, showText: false, withGlow: true),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'لوحة الأستاذ',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
        actions: [
          if (_isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsetsDirectional.only(end: 8.0),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: _brightCyan),
                ),
              ),
            ),

          // Language schools / academies: invitations and memberships
          const TeacherInstitutionsButton(),

          // Cohort Chats Button
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6.0),
            child: GlassmorphicScaleButton(
              tooltip: 'محادثات الأفواج والرسائل',
              onPressed: () => CohortChatsHubModal.show(
                context,
                currentUserName: _currentUser.name,
                currentUserRole: 'teacher',
              ),
              child: Stack(
                alignment: Alignment.topRight,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                    ),
                    child: const Icon(Icons.forum_outlined, color: Colors.white70, size: 19),
                  ),
                  Positioned(
                    top: 2,
                    right: 2,
                    child: ValueListenableBuilder<int>(
                      valueListenable: CohortChatService().unreadCountNotifier,
                      builder: (_, unread, __) {
                        return Container(
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                            color: _brightCyan,
                            shape: BoxShape.circle,
                          ),
                          constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
                          child: Text(
                            '$unread',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF070B14),
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Notifications Bell Button (live unread counter, shared notification center)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6.0),
            child: NotificationBell(
              iconSize: 19,
              frameBuilder: (context, icon, onPressed) => GlassmorphicScaleButton(
                tooltip: 'الإشعارات والتنبيهات',
                onPressed: onPressed ?? () {},
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.08),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  child: icon,
                ),
              ),
            ),
          ),

          // Settings Button
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6.0),
            child: GlassmorphicScaleButton(
              tooltip: 'إعدادات الحساب',
              onPressed: _openSettingsModal,
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                ),
                child: const Icon(Icons.settings_outlined, color: Colors.white70, size: 19),
              ),
            ),
          ),

          // Sign Out Button
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8.0),
            child: GlassmorphicScaleButton(
              tooltip: 'تسجيل الخروج',
              onPressed: () => widget.authController.logout(),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                ),
                child: const Icon(Icons.logout_rounded, color: Colors.white70, size: 19),
              ),
            ),
          ),
        ],
      ),

      // 5-Tab Body via IndexedStack
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: IndexedStack(
            index: _currentTabIndex,
            children: [
              // 0. الرئيسية (Home)
              TeacherHomeTab(
                verification: _verification,
                dashboard: _dashboard,
                onStartLiveSession: () => _launchLiveSession(),
                onNavigateToTab: _onTabSelected,
                onRefresh: _fetchDashboardData,
                onCreateCohort: _createCohort,
                onCreateSession: _createSession,
                onUpdateSession: _updateSession,
                onDeleteSession: _deleteSession,
                onStartScheduledSession: (item) => _launchLiveSession(
                  sessionId: item.sessionId,
                  roomTitle: item.title,
                  scheduledAt: item.scheduledAt,
                  durationMinutes: item.durationMinutes,
                ),
                allowedTeachingYears: _dashboard.teacherProfile.teachingYears.isNotEmpty
                    ? _dashboard.teacherProfile.teachingYears
                    : _currentUser.teachingYears,
                allowedTeachingSubjects: _dashboard.teacherProfile.subjects.isNotEmpty
                    ? _dashboard.teacherProfile.subjects
                    : _currentUser.teachingSubjects,
              ),

              // 1. أفواجي (Groups Management)
              TeacherGroupsTab(
                cohorts: _dashboard.cohorts,
                onCreateCohort: _createCohort,
                onUpdateCohort: _updateCohort,
                onRefresh: _fetchDashboardData,
                teacherName: _currentUser.name,
                allowedTeachingYears: _dashboard.teacherProfile.teachingYears.isNotEmpty
                    ? _dashboard.teacherProfile.teachingYears
                    : _currentUser.teachingYears,
                allowedTeachingSubjects: _dashboard.teacherProfile.subjects.isNotEmpty
                    ? _dashboard.teacherProfile.subjects
                    : _currentUser.teachingSubjects,
              ),

              // 2. الجدول (Schedule & Broadcasts)
              TeacherScheduleTab(
                schedule: _dashboard.todaySchedule,
                cohorts: _dashboard.cohorts,
                onStartLiveSession: () => _launchLiveSession(),
                onStartScheduledSession: (item) => _launchLiveSession(
                  sessionId: item.sessionId,
                  roomTitle: item.title,
                  scheduledAt: item.scheduledAt,
                  durationMinutes: item.durationMinutes,
                ),
                onCreateSession: _createSession,
                onUpdateSession: _updateSession,
                onDeleteSession: (item) => _deleteSession(item.sessionId, item.title),
              ),

              // 3. المداخيل (Finance & Payouts)
              TeacherFinanceTab(
                dashboard: _dashboard,
                onOpenDetailedEarnings: _navigateToEarnings,
                onRequestPayout: _submitPayoutRequest,
                onSavePayoutAccounts: _savePayoutAccounts,
              ),

              // 4. حسابي (My Account & External Platforms)
              TeacherAccountTab(
                verification: _verification,
                onOpenCohorts: () => _onTabSelected(1),
                dashboard: _dashboard,
                onEditProfile: _openProfileEditorModal,
                onOpenAccountSettings: _openSettingsModal,
                onSignOut: () => widget.authController.logout(),
                onPreviewShowcase: () => _navigateToPublicShowcase(_currentUser.teacherId ?? 'TCH_123'),
              ),
            ],
          ),
        ),
      ),

      // Floating Glassmorphic 5-Tab Navigation Bar
      bottomNavigationBar: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: TeacherBottomNavBar(
            currentIndex: _currentTabIndex,
            onTabSelected: _onTabSelected,
          ),
        ),
      ),
    ),
    );
  }
}
