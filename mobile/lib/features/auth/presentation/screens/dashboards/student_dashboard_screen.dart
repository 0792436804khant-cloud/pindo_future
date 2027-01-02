import 'dart:async';
import '../../../../../core/theme/app_theme.dart';
import '../../../../institutions/presentation/screens/languages_academies_screen.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/live_class_route.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/data/datasources/auth_local_datasource.dart';
import '../../../../../core/widgets/pindo_brand_logo.dart';
import '../../../../classroom/data/datasources/classroom_remote_datasource.dart';
import '../../../../classroom/data/datasources/whiteboard_remote_datasource.dart';
import '../../../../classroom/data/repositories/classroom_repository_impl.dart';
import '../../../../classroom/data/repositories/whiteboard_repository_impl.dart';
import '../../../../classroom/domain/usecases/get_room_token_usecase.dart';
import '../../../../classroom/domain/usecases/get_whiteboard_snapshots_usecase.dart';
import '../../../../classroom/presentation/controllers/classroom_controller.dart';
import '../../../../classroom/presentation/screens/live_classroom_screen.dart';
import '../../../../classroom/services/livekit_room_service.dart';
import '../../../../cohorts/data/datasources/cohort_remote_datasource.dart';
import '../../../../cohorts/data/repositories/cohort_repository_impl.dart';
import '../../../../cohorts/presentation/controllers/cohort_controller.dart';
import '../../../../cohorts/presentation/screens/student_cohort_explorer_screen.dart';
import '../../../../exams/data/datasources/exam_remote_datasource.dart';
import '../../../../exams/data/repositories/exam_bank_repository_impl.dart';
import '../../../../exams/presentation/controllers/exam_bank_controller.dart';
import '../../../../exams/presentation/screens/exam_bank_explorer_screen.dart';
import '../../../../library/presentation/screens/protected_recording_player_screen.dart';
import '../../../domain/entities/user.dart';
import '../../controllers/auth_controller.dart';
import '../../widgets/user_account_settings_modal.dart';
import 'package:pindo_future_mobile/features/search/presentation/open_search.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/student_bottom_nav_bar.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_home_tab.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_my_classes_tab.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_subscriptions_tab.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_library_tab.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_my_account_tab.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/features/notifications/presentation/widgets/notification_bell.dart';
import '../../../../chat/presentation/widgets/cohort_chats_hub_modal.dart';
import '../../../../chat/services/cohort_chat_service.dart';

class StudentDashboardScreen extends StatefulWidget {
  final User user;
  final AuthController authController;

  const StudentDashboardScreen({
    super.key,
    required this.user,
    required this.authController,
  });

  @override
  State<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends State<StudentDashboardScreen> {
  int _currentTabIndex = 0;
  late StudentDashboardData _dashboardData;
  bool _hasLoadedOnce = false;
  Timer? _notificationSyncTimer;

  final ApiClient _apiClient = ApiClient();
  static final Listenable _noNotifications = ChangeNotifier();

  /// What a tapped notification can open here.
  late final DashboardActions _actions = DashboardActions(
    openTab: (index) {
      if (!mounted) return;
      setState(() => _currentTabIndex = index);
      _loadDashboardData();
    },
    openRecording: _openProtectedRecording,
  );

  @override
  void initState() {
    super.initState();
    _dashboardData = StudentDashboardData.empty(widget.user.name, widget.user.email);
    _loadDashboardData();
    _notificationSyncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) _loadDashboardData();
    });
    // "Join now" from a live-class alert (banner, tray or browser notification) opens the classroom.
    NotificationCenter.instance?.joinLiveHandler = _joinClassroom;
    NotificationCenter.instance?.dashboard = _actions;
  }

  @override
  void dispose() {
    _notificationSyncTimer?.cancel();
    final center = NotificationCenter.instance;
    if (center != null && center.joinLiveHandler == _joinClassroom) center.joinLiveHandler = null;
    if (center != null && identical(center.dashboard, _actions)) center.dashboard = null;
    super.dispose();
  }

  Future<void> _loadDashboardData() async {
    try {
      final token = widget.user.token ?? await AuthLocalDataSourceImpl().getToken();
      final response = await _apiClient.get('/student/dashboard', token: token);
      if (token != null && token.isNotEmpty) {
        unawaited(CohortChatService().syncSummariesFromApi(token: token).catchError((_) => <CohortSummary>[]));
      }
      if (response is Map<String, dynamic> && response['data'] is Map<String, dynamic>) {
        if (mounted) {
          setState(() {
            _dashboardData = StudentDashboardData.fromJson(response['data'] as Map<String, dynamic>);
            _hasLoadedOnce = true;
          });
        }
        return;
      }
    } catch (_) {
      // Fall through: keep the last real data (or the empty state) and tell the student.
    }

    // Only warn when nothing real has been loaded yet; later 60s refresh failures stay silent.
    if (mounted && !_hasLoadedOnce) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر تحميل بياناتك من الخادم. تحقق من الاتصال، سيُعاد المحاولة تلقائياً.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  void _joinClassroom(String sessionId) {
    final cleanId = sessionId.trim();
    if (cleanId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال رمز حصة صالح (مثل SES_XXXX)'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    final remoteDataSource = ClassroomRemoteDataSourceImpl(apiClient: _apiClient);
    final authLocalDataSource = AuthLocalDataSourceImpl();
    final repository = ClassroomRepositoryImpl(
      remoteDataSource: remoteDataSource,
      authLocalDataSource: authLocalDataSource,
    );
    final getRoomTokenUseCase = GetRoomTokenUseCase(repository);
    final roomService = LiveKitRoomService();
    final whiteboardRemoteDataSource = WhiteboardRemoteDataSourceImpl(apiClient: _apiClient);
    final whiteboardRepository = WhiteboardRepositoryImpl(remoteDataSource: whiteboardRemoteDataSource);
    final getWhiteboardSnapshotsUseCase = GetWhiteboardSnapshotsUseCase(whiteboardRepository);

    final classroomController = ClassroomController(
      getRoomTokenUseCase: getRoomTokenUseCase,
      roomService: roomService,
      getWhiteboardSnapshotsUseCase: getWhiteboardSnapshotsUseCase,
    );

    Navigator.of(context).push(
      LiveClassRoute(
        builder: (_) => LiveClassroomScreen(
          sessionId: cleanId,
          roomTitle: 'Live Classroom ($cleanId)',
          controller: classroomController,
        ),
      ),
    );
  }

  /// Students see both branches: school support and languages & academies.
  Future<void> _navigateToCohortExplorer() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              key: const Key('branch_school'),
              leading: const Icon(Icons.school_outlined, color: Colors.white70),
              title: const Text('الدعم المدرسي', style: TextStyle(color: Colors.white)),
              subtitle: const Text('أفواج المواد حسب سنتك وشعبتك', style: TextStyle(color: Colors.white54)),
              onTap: () => Navigator.pop(ctx, 'school'),
            ),
            ListTile(
              key: const Key('branch_languages'),
              leading: const Icon(Icons.translate_rounded, color: Colors.white70),
              title: const Text('اللغات والأكاديميات', style: TextStyle(color: Colors.white)),
              subtitle: const Text('لغات بمستويات A1 إلى C2، برمجة، تصميم، قرآن...', style: TextStyle(color: Colors.white54)),
              onTap: () => Navigator.pop(ctx, 'languages'),
            ),
          ]),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'languages') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => LanguagesAcademiesScreen(student: widget.user)));
      return;
    }
    _openSchoolCohortExplorer();
  }

  void _openSchoolCohortExplorer() {
    final remoteDataSource = CohortRemoteDataSourceImpl(apiClient: _apiClient);
    final repository = CohortRepositoryImpl(remoteDataSource: remoteDataSource);
    final controller = CohortController(cohortRepository: repository);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StudentCohortExplorerScreen(
          student: widget.user,
          cohortController: controller,
        ),
      ),
    );
  }

  void _openSearch(String? type) => openSearch(context, user: widget.user, type: type, onJoinLive: _joinClassroom);

  void _navigateToExamBank() async {
    final authLocalDataSource = AuthLocalDataSourceImpl();
    final token = await authLocalDataSource.getToken();
    final remoteDataSource = ExamRemoteDataSourceImpl(apiClient: _apiClient);
    final repository = ExamBankRepositoryImpl(remoteDataSource: remoteDataSource);
    final controller = ExamBankController(repository: repository, userToken: token);

    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        // The exam screens are drawn light.
        builder: (_) => Theme(data: AppTheme.lightTheme, child: ExamBankExplorerScreen(controller: controller)),
      ),
    );
  }

  Future<void> _openProtectedRecording(int recordingId) async {
    if (recordingId <= 0) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: Color(0xFF00E5FF)),
      ),
    );

    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      if (token == null || token.isEmpty) {
        throw Exception('يرجى تسجيل الدخول أولاً لمشاهدة التسجيلات المحمية.');
      }

      final res = await _apiClient.get('/student/recordings/$recordingId/stream', token: token);
      final signedUrl = res['stream_url']?.toString() ?? '';
      if (signedUrl.isEmpty) {
        throw Exception(res['message']?.toString() ?? 'رابط التسجيل غير متاح حالياً.');
      }

      final recInfo = res['recording'] as Map<String, dynamic>? ?? {};
      final watermarkInfo = res['watermark'] as Map<String, dynamic>? ?? {};

      if (!mounted) return;
      Navigator.of(context).pop(); // close loading spinner

      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProtectedRecordingPlayerScreen(
            title: recInfo['title']?.toString() ?? 'تسجيل الحصة المحمية',
            description: recInfo['description']?.toString() ??
                'حصة دراسية مسجلة ومحمية ببصمتك الرقمية داخل مكتبة Pindo Future.',
            streamUrl: signedUrl,
            watermarkText: watermarkInfo['watermark_text']?.toString() ??
                '${widget.user.name} • ${widget.user.email}',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop(); // close loading spinner
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  String _tabTitle(int index) {
    switch (index) {
      case 0:
        return 'مركز التلميذ • الرئيسية';
      case 1:
        return 'حصصي والدروس المباشرة';
      case 2:
        return 'اشتراكاتي وباقات الدفع';
      case 3:
        return 'مكتبتي المحمية';
      case 4:
        return 'حسابي والأمان';
      default:
        return 'Pindo Future';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF070B14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.90),
        elevation: 0,
        title: Row(
          children: [
            const PindoBrandLogo(size: 26, showText: false, withGlow: true),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _tabTitle(_currentTabIndex),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16.5,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('dashboard_search'),
            tooltip: 'بحث',
            icon: const Icon(Icons.search_rounded, color: Colors.white70, size: 22),
            onPressed: () => _openSearch(null),
          ),
          IconButton(
            tooltip: 'محادثات الأفواج والرسائل',
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.forum_outlined, color: Colors.white70, size: 21),
                Positioned(
                  top: -2,
                  right: -2,
                  child: ValueListenableBuilder<int>(
                    valueListenable: CohortChatService().unreadCountNotifier,
                    builder: (_, unread, __) {
                      return Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                          color: Color(0xFF00E5FF),
                          shape: BoxShape.circle,
                        ),
                        constraints: const BoxConstraints(minWidth: 13, minHeight: 13),
                        child: Text(
                          '$unread',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF070B14),
                            fontSize: 8.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            onPressed: () => CohortChatsHubModal.show(
              context,
              currentUserName: widget.user.name,
              currentUserRole: 'student',
            ),
          ),
          const NotificationBell(),
          IconButton(
            tooltip: 'الإعدادات والأمان',
            icon: const Icon(Icons.settings_outlined, color: Colors.white70, size: 20),
            onPressed: () => UserAccountSettingsModal.show(
              context,
              user: widget.user,
              authController: widget.authController,
            ),
          ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            icon: const Icon(Icons.logout, color: Colors.white70, size: 19),
            onPressed: () => widget.authController.logout(),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Stack(
            children: [
              IndexedStack(
                index: _currentTabIndex,
                children: [
                  // Tab 0: الرئيسية (Home - Pillar 3)
                  StudentHomeTab(
                    dashboardData: _dashboardData,
                    onRefresh: _loadDashboardData,
                    onJoinLiveClassroom: _joinClassroom,
                    onOpenRecording: _openProtectedRecording,
                    onOpenExamBank: _navigateToExamBank,
                    onOpenWeeklySchedule: () => setState(() => _currentTabIndex = 1),
                    onManageSubscriptions: () => setState(() => _currentTabIndex = 2),
                    onOpenAccountSettings: () => UserAccountSettingsModal.show(
                      context,
                      user: widget.user,
                      authController: widget.authController,
                    ),
                    onSearch: _openSearch,
                  ),

                  // Tab 1: حصصي والدروس المباشرة (My Classes & Live - Pillar 2)
                  StudentMyClassesTab(
                    dashboardData: _dashboardData,
                    onJoinLiveClassroom: _joinClassroom,
                    onOpenCohortsExplorer: _navigateToCohortExplorer,
                  ),

                  // Tab 2: اشتراكاتي وباقات الدفع (Subscriptions & Payment Hub - Pillar 1)
                  StudentSubscriptionsTab(
                    dashboardData: _dashboardData,
                    onOpenCohortsExplorer: _navigateToCohortExplorer,
                  ),

                  // Tab 3: مكتبتي (My Library)
                  StudentLibraryTab(
                    dashboardData: _dashboardData,
                    onOpenRecording: _openProtectedRecording,
                  ),

                  // Tab 4: حسابي (My Account)
                  StudentMyAccountTab(
                    dashboardData: _dashboardData,
                    onPhotoChanged: _loadDashboardData,
                    onOpenAccountSettings: () => UserAccountSettingsModal.show(
                      context,
                      user: widget.user,
                      authController: widget.authController,
                    ),
                    onLogout: () => widget.authController.logout(),
                    onNavigateToTab: (index) => setState(() => _currentTabIndex = index),
                  ),
                ],
              ),

              // Floating 5-Tab Bottom Navigation Bar
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: ListenableBuilder(
                      listenable: NotificationCenter.instance ?? _noNotifications,
                      builder: (context, _) => StudentBottomNavBar(
                        currentIndex: _currentTabIndex,
                        onTap: (index) => setState(() => _currentTabIndex = index),
                        unreadNotificationsCount: NotificationCenter.instance?.unreadCount ?? 0,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
