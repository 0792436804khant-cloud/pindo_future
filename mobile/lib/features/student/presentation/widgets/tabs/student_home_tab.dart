import 'package:pindo_future_mobile/features/student/presentation/widgets/pay_extra_session_button.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../../core/widgets/dark_filter_chip.dart';
import 'package:pindo_future_mobile/core/utils/session_window_helper.dart';
import 'package:pindo_future_mobile/core/widgets/glassmorphism.dart';
import 'package:pindo_future_mobile/core/widgets/bento_card.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/chat/presentation/widgets/cohort_chat_room_modal.dart';
import 'package:pindo_future_mobile/features/chat/presentation/widgets/cohort_chats_hub_modal.dart';
import 'package:pindo_future_mobile/features/chat/services/cohort_chat_service.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/modals/teacher_story_viewer_modal.dart';
import 'package:pindo_future_mobile/features/profile_showcase/data/profile_showcase_api.dart';
import 'package:pindo_future_mobile/features/profile_showcase/domain/story_feed.dart';
import 'package:pindo_future_mobile/features/courses/domain/entities/academic_curriculum.dart';
import 'package:pindo_future_mobile/features/student/data/teacher_search_api.dart';

class StudentHomeTab extends StatefulWidget {
  final StudentDashboardData dashboardData;
  final VoidCallback onRefresh;
  final Function(String sessionId) onJoinLiveClassroom;
  final Function(int recordingId) onOpenRecording;
  final VoidCallback onOpenExamBank;
  final VoidCallback onOpenWeeklySchedule;
  final VoidCallback onManageSubscriptions;
  final VoidCallback onOpenAccountSettings;
  final Function(String teacherId)? onOpenTeacherShowcase;

  /// Loads the stories bar (injected in tests).
  final ProfileShowcaseApi? storiesApi;

  /// Searches teachers from the home search box (injected in tests).
  final TeacherSearchApi? teacherSearchApi;

  const StudentHomeTab({
    super.key,
    required this.dashboardData,
    required this.onRefresh,
    required this.onJoinLiveClassroom,
    required this.onOpenRecording,
    required this.onOpenExamBank,
    required this.onOpenWeeklySchedule,
    required this.onManageSubscriptions,
    required this.onOpenAccountSettings,
    this.onOpenTeacherShowcase,
    this.storiesApi,
    this.teacherSearchApi,
  });

  @override
  State<StudentHomeTab> createState() => _StudentHomeTabState();
}

class _StudentHomeTabState extends State<StudentHomeTab> {
  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _deepIndigo = Color(0xFF311B92);

  // Quick live join controller
  final TextEditingController _quickJoinController = TextEditingController();

  // Teacher Search state
  final TextEditingController _searchTeacherController = TextEditingController();
  int _selectedSearchChip = 0; // 0: الكل, 1: الرياضيات, 2: الفيزياء, 3: العلوم, 4: الفلسفة, 5: اللغات
  String _searchQuery = '';
  late final TeacherSearchApi _teacherSearchApi = widget.teacherSearchApi ?? TeacherSearchApi();
  List<TeacherDirectoryItem> _searchResults = const [];
  bool _searching = false;
  bool _searchFailed = false;
  Timer? _searchDebounce;
  int _searchRequest = 0;

  /// Subject sent to the server for each filter chip (null = any subject).
  static const List<String?> _chipSubjects = [null, 'الرياضيات', 'الفيزياء', 'العلوم', 'الفلسفة', null];
  static const int _languagesChip = 5;

  // Cycle marquee banner state
  int _activeCycleIndex = 0;
  Timer? _cycleTimer;

  // Today Schedule Alarm toggles
  final Set<String> _enabledScheduleAlarms = {'18:00'};

  final List<Map<String, dynamic>> _educationalCycles = [
    {
      'id': 'primary',
      'title': 'الطور الابتدائي (1AP - 5AP)',
      'subtitle': 'تأسيس متين وقواعد اللغة والحساب بأسلوب تفاعلي مشوّق',
      'badge': 'الابتدائي 1AP-5AP',
      'color': const Color(0xFF10B981),
      'icon': Icons.child_care_rounded,
      'stats': 'مرافقة يومية • معلمين أكفاء',
    },
    {
      'id': 'middle',
      'title': 'الطور المتوسط (BEM 1AM - 4AM)',
      'subtitle': 'تحضير مكثف لشهادة التعليم المتوسط مع بنك مواضيع BEM الرسمية',
      'badge': 'شهادة BEM 2025',
      'color': const Color(0xFF00E5FF),
      'icon': Icons.backpack_rounded,
      'stats': 'نسبة نجاح 98% • حلول نموذجية',
    },
    {
      'id': 'high',
      'title': 'الطور الثانوي (1AS - 3AS BAC)',
      'subtitle': 'دورات البكالوريا التخصصية مع نخبة أساتذة الجزائر ومعدي الامتحانات',
      'badge': 'بكالوريا BAC 2025',
      'color': const Color(0xFF7C4DFF),
      'icon': Icons.school_rounded,
      'stats': 'أعلى معدلات وطنية • 19+/20',
    },
    {
      'id': 'university',
      'title': 'الطور الجامعي والمدارس العليا (MESRS)',
      'subtitle': 'كل التخصصات ومقاييسها: إعلام آلي، طب، صيدلة، هندسة، اقتصاد، حقوق ولغات',
      'badge': 'الجامعي • +25 تخصصاً',
      'color': const Color(0xFFF59E0B),
      'icon': Icons.account_balance_rounded,
      'stats': 'L1-L3 • ماستر • هندسة • طب',
    },
  ];

  late final ProfileShowcaseApi _storiesApi = widget.storiesApi ?? ProfileShowcaseApi();
  List<StoryFeedGroup> _storyGroups = const [];

  Future<void> _loadStories() async {
    try {
      final groups = await _storiesApi.fetchFeed();
      if (mounted) setState(() => _storyGroups = groups);
    } catch (_) {
      // The stories bar stays hidden when it cannot load.
    }
  }

  void _openStoryGroup(StoryFeedGroup group) {
    TeacherStoryViewerModal.show(
      context,
      stories: group.stories,
      teacherProfile: group.toProfile(),
      onViewed: (story) => _storiesApi.recordView(story.id),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadStories();
    _cycleTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (mounted) {
        setState(() {
          _activeCycleIndex = (_activeCycleIndex + 1) % _educationalCycles.length;
        });
      }
    });
  }

  @override
  void dispose() {
    _cycleTimer?.cancel();
    _quickJoinController.dispose();
    _searchTeacherController.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  bool get _isSearchActive => _searchQuery.isNotEmpty || _selectedSearchChip != 0;

  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value.trim());
    _searchDebounce?.cancel();
    if (!_isSearchActive) {
      _searchRequest++;
      setState(() {
        _searchResults = const [];
        _searching = false;
        _searchFailed = false;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 350), _runTeacherSearch);
  }

  void _onSearchChipSelected(int index) {
    setState(() => _selectedSearchChip = index);
    _searchDebounce?.cancel();
    if (_isSearchActive) {
      _runTeacherSearch();
    } else {
      _onSearchChanged(_searchTeacherController.text);
    }
  }

  Future<void> _runTeacherSearch() async {
    _searchDebounce?.cancel();
    if (!_isSearchActive) return;
    final request = ++_searchRequest;
    setState(() {
      _searching = true;
      _searchFailed = false;
    });
    try {
      final results = await _teacherSearchApi.search(
        query: _searchQuery,
        subject: _chipSubjects[_selectedSearchChip],
        track: _selectedSearchChip == _languagesChip ? 'languages' : null,
      );
      if (!mounted || request != _searchRequest) return;
      setState(() {
        _searchResults = results;
        _searching = false;
      });
    } catch (_) {
      if (!mounted || request != _searchRequest) return;
      setState(() {
        _searching = false;
        _searchFailed = true;
      });
    }
  }

  void _submitQuickLiveJoin() {
    final code = _quickJoinController.text.trim();
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال رمز حصة صالح أو رابط مباشر (مثال: SES_8PP4LVG1).'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    // Extract code if user pasted a full URL
    String cleanCode = code;
    if (code.contains('/')) {
      cleanCode = code.split('/').last.trim();
    }

    widget.onJoinLiveClassroom(cleanCode);
  }

  void _toggleScheduleAlarm(String time) {
    setState(() {
      if (_enabledScheduleAlarms.contains(time)) {
        _enabledScheduleAlarms.remove(time);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم إلغاء التنبيه لحصة الساعة $time.'),
            backgroundColor: const Color(0xFF0F172A),
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        _enabledScheduleAlarms.add(time);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.alarm_on, color: Color(0xFF34D399), size: 18),
                const SizedBox(width: 8),
                Text('تم ضبط التنبيه لحصة الساعة $time! ستتلقى إشعاراً قبل 15 دقيقة ⏰'),
              ],
            ),
            backgroundColor: const Color(0xFF10B981),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final student = widget.dashboardData.student;
    final rawNextSession = widget.dashboardData.nextSession;
    final nextSession = (rawNextSession != null &&
            SessionWindowHelper.evaluateFromRaw(
                  rawNextSession.scheduledAt,
                  durationMinutes: rawNextSession.durationMinutes,
                ) !=
                BroadcastWindowState.expired)
        ? rawNextSession
        : null;
    final subscriptions = widget.dashboardData.subscriptions;

    return RefreshIndicator(
      onRefresh: () async => widget.onRefresh(),
      color: _brightCyan,
      backgroundColor: const Color(0xFF0F172A),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 90),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Welcome & Greeting Bar
            _buildWelcomeBar(context, student),
            const SizedBox(height: 16),

            // 2. Teacher Stories Tray (شريط القصص المنشورة من طرف الأساتذة)
            _buildTeacherStoriesTray(),
            const SizedBox(height: 18),

            // 3. Quick Live Join Bar for New & Enrolled Students (خانة وضع رابط اللايف)
            _buildQuickLiveJoinBar(),
            const SizedBox(height: 18),

            // 4. Smart Teacher Search Bar (شريط البحث عن الأساتذة)
            _buildTeacherSearchBar(),
            const SizedBox(height: 18),

            // 5. Animated Educational Cycles Promotional Marquee (شريط ترويجي متحرك للأطوار)
            _buildAnimatedCyclesMarqueeBanner(),
            const SizedBox(height: 20),

            // 6. Next Session Hero Card (بطاقة الحصة القادمة)
            if (nextSession != null) ...[
              _buildNextSessionHeroCard(context, nextSession),
              const SizedBox(height: 20),
            ] else ...[
              _buildNoActiveSessionCard(context),
              const SizedBox(height: 20),
            ],

            // 7. Today's Master Schedule with Alarms & Notifications (جدول اليوم مع التنبيهات)
            _buildTodayScheduleCard(context),
            const SizedBox(height: 20),

            // 8. Subscriptions & Credit Ledger Summary (اشتراكاتي ورصيدي)
            _buildSubscriptionsSummary(subscriptions),
            const SizedBox(height: 20),

            // 9. Algerian National Exam Bank & Timed Simulations
            _buildExamBankBento(),
            const SizedBox(height: 20),

            // 10. Recent Protected Recordings (آخر التسجيلات)
            _buildRecentRecordingsSection(),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeBar(BuildContext context, StudentProfile student) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [_brightCyan, _electricPurple],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _brightCyan.withValues(alpha: 0.35),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: CircleAvatar(
                radius: 22,
                backgroundColor: const Color(0xFF0F172A),
                child: Text(
                  student.name.isNotEmpty ? student.name[0].toUpperCase() : 'S',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مرحباً، ${student.name.split(' ').first} 👋',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'منظومتك التعليمية الذكية • Pindo Future',
                  style: TextStyle(color: Colors.white60, fontSize: 11.5),
                ),
              ],
            ),
          ],
        ),
        Row(
          children: [
            // Cohort Chats Icon
            Stack(
              clipBehavior: Clip.none,
              children: [
                IconButton(
                  tooltip: 'محادثات الأفواج والرسائل',
                  icon: const Icon(Icons.forum_outlined, color: Colors.white, size: 21),
                  onPressed: () => CohortChatsHubModal.show(
                    context,
                    currentUserName: student.name,
                    currentUserRole: 'student',
                  ),
                ),
                Positioned(
                  top: 7,
                  right: 7,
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
            IconButton(
              icon: const Icon(Icons.settings_outlined, color: Colors.white70, size: 20),
              onPressed: widget.onOpenAccountSettings,
            ),
          ],
        ),
      ],
    );
  }

  // 1. Teacher Stories Tray: real 24-hour stories of the student's teachers and schools first.
  Widget _buildTeacherStoriesTray() {
    if (_storyGroups.isEmpty) return const SizedBox.shrink();

    return Column(
      key: const Key('student_stories_tray'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.auto_stories_rounded, color: _brightCyan, size: 16),
            SizedBox(width: 6),
            Text(
              'قصص الأساتذة والمدارس',
              style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 94,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: _storyGroups.length,
            itemBuilder: (context, index) {
              final group = _storyGroups[index];
              final hasLive = group.hasLiveAlert;
              final initial = group.name.isNotEmpty ? group.name.characters.first : 'أ';

              return Padding(
                padding: const EdgeInsets.only(left: 14),
                child: InkWell(
                  key: Key('story_group_${group.ownerType}_${group.ownerId}'),
                  onTap: () => _openStoryGroup(group),
                  borderRadius: BorderRadius.circular(36),
                  child: Column(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: hasLive
                                    ? [const Color(0xFFEF4444), const Color(0xFFF59E0B)]
                                    : group.isInstitution
                                        ? [const Color(0xFFF59E0B), const Color(0xFF10B981)]
                                        : [_brightCyan, _electricPurple],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (hasLive ? const Color(0xFFEF4444) : _brightCyan).withValues(alpha: 0.40),
                                  blurRadius: 8,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                            child: CircleAvatar(
                              radius: 26,
                              backgroundColor: const Color(0xFF0F172A),
                              backgroundImage: group.avatarUrl != null ? NetworkImage(group.avatarUrl!) : null,
                              child: group.avatarUrl == null
                                  ? (group.isInstitution
                                      ? const Icon(Icons.apartment_rounded, color: Colors.white, size: 22)
                                      : Text(
                                          initial,
                                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                                        ))
                                  : null,
                            ),
                          ),
                          if (hasLive)
                            Positioned(
                              bottom: -2,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEF4444),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'مباشر',
                                    style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 68,
                        child: Text(
                          group.name,
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // 2. Quick Live Join Bar (خانة وضع رابط اللايف للطلبة الجدد)
  Widget _buildQuickLiveJoinBar() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF7F1D1D).withValues(alpha: 0.35),
            const Color(0xFF0F172A).withValues(alpha: 0.85),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.sensors, color: Color(0xFFEF4444), size: 18),
              SizedBox(width: 8),
              Text(
                'الانضمام السريع لحصة تفاعلية مباشرة 🔴',
                style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'للطلبة الجدد: ضع رابط الحصة أو رمز الدخول (SES_XXXX) للانضمام فوراً للبث.',
            style: TextStyle(color: Colors.white60, fontSize: 11),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: TextField(
                    controller: _quickJoinController,
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                    decoration: InputDecoration(
                      hintText: 'SES_8PP4LVG1 أو رابط الحصة...',
                      hintStyle: const TextStyle(color: Colors.white38, fontSize: 11.5),
                      prefixIcon: const Icon(Icons.link_rounded, color: Colors.white54, size: 18),
                      filled: true,
                      fillColor: const Color(0xFF070B14),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 42,
                child: ElevatedButton.icon(
                  onPressed: _submitQuickLiveJoin,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.play_arrow, size: 16),
                  label: const Text('دخول الحصة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 3. Smart Teacher Search Bar (شريط البحث عن الأساتذة)
  Widget _buildTeacherSearchBar() {
    final chips = ['الكل 🌐', 'الرياضيات 📐', 'الفيزياء ⚡', 'العلوم 🔬', 'الفلسفة 📖', 'اللغات 🌍'];
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: _brightCyan.withValues(alpha: 0.45), width: 1.5),
    );

    return Container(
      key: const Key('teacher_search_section'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1224),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _brightCyan.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.person_search_rounded, color: _brightCyan, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ابحث عن أستاذك',
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'اكتب اسم الأستاذ أو جزءاً منه، أو اسم المادة.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('teacher_search_field'),
            controller: _searchTeacherController,
            onChanged: _onSearchChanged,
            onSubmitted: (_) => _runTeacherSearch(),
            textInputAction: TextInputAction.search,
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
            cursorColor: _brightCyan,
            decoration: InputDecoration(
              hintText: 'مثال: مهدي، أو الرياضيات',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 14.5),
              prefixIcon: const Padding(
                padding: EdgeInsetsDirectional.only(start: 12, end: 8),
                child: Icon(Icons.search_rounded, color: _brightCyan, size: 26),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 46, minHeight: 46),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      key: const Key('teacher_search_clear'),
                      tooltip: 'مسح',
                      icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 22),
                      onPressed: () {
                        _searchTeacherController.clear();
                        _onSearchChanged('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: const Color(0xFF111A2E),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
              border: fieldBorder,
              enabledBorder: fieldBorder,
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: _brightCyan, width: 2.2),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(chips.length, (idx) {
                return Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: DarkFilterChip(
                    key: Key('teacher_search_chip_$idx'),
                    label: chips[idx],
                    selected: _selectedSearchChip == idx,
                    accent: _brightCyan,
                    fontSize: 12.5,
                    onTap: () => _onSearchChipSelected(idx),
                  ),
                );
              }),
            ),
          ),

          if (_isSearchActive) ...[
            const SizedBox(height: 12),
            _buildTeacherSearchResults(),
          ],
        ],
      ),
    );
  }

  Widget _buildTeacherSearchResults() {
    if (_searching && _searchResults.isEmpty) {
      return const Padding(
        key: Key('teacher_search_loading'),
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: _brightCyan)),
            SizedBox(width: 10),
            Text('جاري البحث…', style: TextStyle(color: Colors.white70, fontSize: 13.5)),
          ],
        ),
      );
    }

    if (_searchFailed) {
      return Column(
        key: const Key('teacher_search_error'),
        children: [
          const Text(
            'تعذّر البحث الآن. تحقّق من اتصال الإنترنت ثم أعد المحاولة.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          TextButton.icon(
            onPressed: _runTeacherSearch,
            icon: const Icon(Icons.refresh_rounded, color: _brightCyan),
            label: const Text('إعادة المحاولة', style: TextStyle(color: _brightCyan, fontWeight: FontWeight.bold)),
          ),
        ],
      );
    }

    if (_searchResults.isEmpty) {
      return const Padding(
        key: Key('teacher_search_empty'),
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'لم نجد أستاذاً بهذا الاسم. جرّب كتابة جزء من الاسم فقط، أو تأكّد من الحروف.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
      );
    }

    return Column(
      key: const Key('teacher_search_results'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _searchResults.length == 1 ? 'أستاذ واحد مطابق:' : '${_searchResults.length} أساتذة مطابقون:',
          style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ..._searchResults.map(_buildTeacherResultRow),
      ],
    );
  }

  Widget _buildTeacherResultRow(TeacherDirectoryItem teacher) {
    final subtitle = teacher.teachingSubjects.isNotEmpty ? teacher.teachingSubjects.join(' • ') : teacher.headline;
    final avatar = teacher.avatarUrl;
    void open() => widget.onOpenTeacherShowcase?.call(teacher.teacherId);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFF111A2E),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: Key('teacher_search_result_${teacher.teacherId}'),
          borderRadius: BorderRadius.circular(14),
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: _electricPurple.withValues(alpha: 0.35),
                  backgroundImage: avatar != null && avatar.isNotEmpty ? NetworkImage(avatar) : null,
                  child: avatar != null && avatar.isNotEmpty
                      ? null
                      : Text(
                          teacher.name.isNotEmpty ? teacher.name.characters.first.toUpperCase() : 'أ',
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              teacher.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (teacher.isLive) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text('مباشر', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ],
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: open,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _brightCyan,
                    side: const BorderSide(color: _brightCyan),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('الملف والأفواج', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 4. Animated Educational Cycles Promotional Marquee Banner (شريط ترويجي متحرك للأطوار)
  Widget _buildAnimatedCyclesMarqueeBanner() {
    final cycle = _educationalCycles[_activeCycleIndex];
    final color = cycle['color'] as Color;

    return InkWell(
      onTap: () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم اختيار: ${cycle['title']}. يتم عرض البرامج المخصصة لهذا الطور.'),
            backgroundColor: const Color(0xFF0F172A),
            duration: const Duration(seconds: 2),
          ),
        );
      },
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              color.withValues(alpha: 0.22),
              const Color(0xFF0F172A).withValues(alpha: 0.85),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.45), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.15),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.25),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(cycle['icon'] as IconData, color: color, size: 18),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      cycle['title'] as String,
                      style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color, width: 0.8),
                  ),
                  child: Text(
                    cycle['badge'] as String,
                    style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              cycle['subtitle'] as String,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.35),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  cycle['stats'] as String,
                  style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
                ),
                Row(
                  children: List.generate(_educationalCycles.length, (i) {
                    final isCurrent = i == _activeCycleIndex;
                    return Container(
                      margin: const EdgeInsets.only(left: 4),
                      width: isCurrent ? 16 : 6,
                      height: 5,
                      decoration: BoxDecoration(
                        color: isCurrent ? color : Colors.white24,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // 5. No Active Live Session Placeholder Card
  Widget _buildNoActiveSessionCard(BuildContext context) {
    return GlassmorphicContainer(
      borderRadius: BorderRadius.circular(22),
      blurSigma: 16.0,
      borderWidth: 1.2,
      borderColor: Colors.white.withValues(alpha: 0.12),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFF0F172A).withValues(alpha: 0.85),
          const Color(0xFF1E293B).withValues(alpha: 0.65),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _brightCyan.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.school_outlined, color: _brightCyan, size: 24),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'لا توجد حصة مباشرة نشطة الآن',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                SizedBox(height: 3),
                Text(
                  'راجع جدول مواعيد حصص اليوم، أو تصفح الأفواج الدراسية المتاحة للانضمام.',
                  style: TextStyle(color: Colors.white60, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 5. Next Session Hero Card
  Widget _buildNextSessionHeroCard(BuildContext context, StudentNextSession session) {
    final windowState = SessionWindowHelper.evaluateFromRaw(
      session.scheduledAt,
      durationMinutes: session.durationMinutes,
    );
    final bool isLive = session.isLive && windowState == BroadcastWindowState.open;
    final bool hasQuota = session.isCovered;
    final bool canJoinNow = isLive && hasQuota;
    final String formattedSchedule = SessionWindowHelper.formatArabicSchedule(session.scheduledAt);

    return GlassmorphicContainer(
      borderRadius: BorderRadius.circular(22),
      blurSigma: 18.0,
      borderWidth: 1.4,
      borderColor: isLive ? const Color(0xFFEF4444).withValues(alpha: 0.6) : _brightCyan.withValues(alpha: 0.4),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          isLive
              ? const Color(0xFF7F1D1D).withValues(alpha: 0.85)
              : _deepIndigo.withValues(alpha: 0.85),
          const Color(0xFF1E1B4B).withValues(alpha: 0.70),
          const Color(0xFF0F172A).withValues(alpha: 0.90),
        ],
      ),
      boxShadow: [
        BoxShadow(
          color: isLive ? const Color(0xFFEF4444).withValues(alpha: 0.3) : _brightCyan.withValues(alpha: 0.2),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isLive
                      ? const Color(0xFFEF4444).withValues(alpha: 0.25)
                      : _brightCyan.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isLive ? const Color(0xFFEF4444) : _brightCyan,
                    width: 1.2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: isLive ? const Color(0xFFEF4444) : _brightCyan,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isLive ? 'الحصة بدأت الآن (بث حي)' : 'الحصة القادمة 🎥',
                      style: TextStyle(
                        color: isLive ? const Color(0xFFFCA5A5) : _brightCyan,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                isLive ? '🔴 LIVE' : formattedSchedule,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          Text(
            session.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.bold,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.school_outlined, color: _brightCyan, size: 15),
              const SizedBox(width: 6),
              Text(
                '${session.subject} • ${session.teacherName}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.groups_outlined, color: Color(0xFF10B981), size: 15),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  session.cohortName,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          if (session.isPaidExtra && !session.isCovered)
            PayExtraSessionButton(session: session, student: widget.dashboardData.student)
          else
            ElevatedButton(
            onPressed: canJoinNow ? () => widget.onJoinLiveClassroom(session.sessionId) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: canJoinNow ? const Color(0xFFEF4444) : Colors.white.withValues(alpha: 0.08),
              foregroundColor: canJoinNow ? Colors.white : Colors.white54,
              disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
              disabledForegroundColor: Colors.white54,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              elevation: canJoinNow ? 4 : 0,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  !canJoinNow
                      ? Icons.lock_clock_rounded
                      : Icons.sensors_rounded,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    !hasQuota
                        ? 'انتهى رصيد الحصص — يرجى تجديد الاشتراك'
                        : windowState == BroadcastWindowState.tooEarly
                            ? 'يُفتح البث في الموعد ($formattedSchedule)'
                            : windowState == BroadcastWindowState.expired
                                ? 'انتهى وقت هذه الحصة'
                                : (isLive ? 'ادخل إلى الحصة الآن 🔴' : 'بانتظار بدء الأستاذ ($formattedSchedule)'),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.2,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => CohortChatRoomModal.show(
              context,
              cohortId: (session.cohortId ?? session.sessionId).toString(),
              cohortName: session.cohortName,
              academicLevel: 'ثالثة ثانوي',
              currentUserName: widget.dashboardData.student.name,
              currentUserRole: 'student',
            ),
            icon: const Icon(Icons.forum_outlined, size: 16, color: _brightCyan),
            label: const Text(
              'محادثة ودردشة هذا الفوج 💬',
              style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
              backgroundColor: Colors.white.withValues(alpha: 0.05),
              padding: const EdgeInsets.symmetric(vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  // 6. Subscriptions & Credit Ledger Summary
  Widget _buildSubscriptionsSummary(StudentSubscriptionSummary subs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'اشتراكاتي ورصيدي',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextButton(
              onPressed: widget.onManageSubscriptions,
              style: TextButton.styleFrom(
                foregroundColor: _brightCyan,
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('إدارة الاشتراك ←', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            // Card 1: Remaining Credits
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: _brightCyan.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.confirmation_num_outlined, color: _brightCyan, size: 16),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'رصيد الحصص',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${subs.remainingCredits} حصص',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'متبقية في الباقة الحالية',
                      style: TextStyle(color: Color(0xFF10B981), fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Card 2: Library Status
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.video_library_rounded, color: Color(0xFF10B981), size: 16),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'المكتبة المحمية',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'متاحة ✓',
                      style: TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'وصول للتسجيلات والمذكرات',
                      style: TextStyle(color: Colors.white54, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // 7. Today's Master Schedule with Alarms & Notifications (جدول اليوم مع التنبيهات)
  Widget _buildTodayScheduleCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.70),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.calendar_today_rounded, color: _electricPurple, size: 18),
                  SizedBox(width: 8),
                  Text(
                    'جدول اليوم والرزنامة الأساسية',
                    style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              TextButton(
                onPressed: widget.onOpenWeeklySchedule,
                style: TextButton.styleFrom(
                  foregroundColor: _brightCyan,
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('البرنامج الأسبوعي ←', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (widget.dashboardData.todaySchedule.where((item) =>
              SessionWindowHelper.evaluateWindow(
                item.scheduledAt,
                durationMinutes: item.durationMinutes,
              ) !=
              BroadcastWindowState.expired).isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.event_available_outlined, color: Colors.white.withValues(alpha: 0.35), size: 32),
                    const SizedBox(height: 8),
                    const Text(
                      'لا توجد حصص مبرمجة لليوم في أفواجك',
                      style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'تفقد البرنامج الأسبوعي أو تصفح الأفواج المتاحة للاشتراك',
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                ),
              ),
            )
          else
            ...(widget.dashboardData.todaySchedule
                .where((item) =>
                    SessionWindowHelper.evaluateWindow(
                      item.scheduledAt,
                      durationMinutes: item.durationMinutes,
                    ) !=
                    BroadcastWindowState.expired)
                .toList()
              ..sort((a, b) => (a.scheduledAt ?? DateTime(2099)).compareTo(b.scheduledAt ?? DateTime(2099))))
                .map((item) {
            final isLive = item.status == 'live';
            final hasAlarm = _enabledScheduleAlarms.contains(item.time);
            final dt = item.scheduledAt;
            final now = DateTime.now();
            final dateLabel = dt == null
                ? ''
                : (dt.year == now.year && dt.month == now.month && dt.day == now.day)
                    ? 'اليوم'
                    : '${dt.day}/${dt.month}';

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isLive ? _brightCyan.withValues(alpha: 0.10) : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isLive ? _brightCyan.withValues(alpha: 0.35) : Colors.white10,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: _electricPurple.withValues(alpha: 0.20),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        children: [
                          Text(
                            item.time,
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          if (dateLabel.isNotEmpty)
                            Text(
                              dateLabel,
                              style: const TextStyle(color: _brightCyan, fontSize: 9.5, fontWeight: FontWeight.w600),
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
                            item.topic.isNotEmpty ? '${item.subject} • ${item.topic}' : item.subject,
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${item.teacher}${dateLabel.isNotEmpty ? ' • $dateLabel' : ''} • ${item.time}',
                            style: const TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    if (isLive)
                      ElevatedButton(
                        onPressed: () => widget.onJoinLiveClassroom(
                          item.sessionId.isNotEmpty
                              ? item.sessionId
                              : (widget.dashboardData.nextSession?.sessionId ?? 'SES_LIVE'),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                        ),
                        child: const Text('دخول الآن 🔴', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                      )
                    else
                      IconButton(
                        tooltip: hasAlarm ? 'التنبيه مفعّل' : 'تفعيل التنبيه',
                        icon: Icon(
                          hasAlarm ? Icons.alarm_on : Icons.alarm_add_outlined,
                          color: hasAlarm ? const Color(0xFF34D399) : Colors.white60,
                          size: 20,
                        ),
                        onPressed: () => _toggleScheduleAlarm(item.time),
                      ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  // 8. Algerian National Exam Bank & Timed Simulations
  Widget _buildExamBankBento() {
    return BentoCard(
      isHero: true,
      title: 'بنك الامتحانات الرسمية والمحاكاة (BAC & BEM)',
      subtitle: 'تدرّب على مواضيع البكالوريا والتعليم المتوسط الرسمية (2008–2025) مع سلم التنقيط الوزاري ومحاكي الامتحانات الموقوت.',
      icon: Icons.history_edu_rounded,
      accentColor: const Color(0xFFF59E0B),
      secondaryAccent: const Color(0xFF10B981),
      badgeText: 'BEM & BAC 2008-2025',
      badgeColor: const Color(0xFFF59E0B),
      onTap: widget.onOpenExamBank,
    );
  }

  // 9. Recent Protected Recordings
  Widget _buildRecentRecordingsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.video_library_rounded, color: _brightCyan, size: 18),
            SizedBox(width: 8),
            Text(
              'آخر التسجيلات المتاحة لك',
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (widget.dashboardData.recentRecordings.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Center(
              child: Column(
                children: [
                  Icon(Icons.video_library_outlined, color: Colors.white.withValues(alpha: 0.35), size: 30),
                  const SizedBox(height: 8),
                  const Text(
                    'لا توجد تسجيلات متوفرة حالياً',
                    style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'سيتم حفظ وأرشفة تسجيلات حصصك التفاعلية هنا تلقائياً بعد انتهائها',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ],
              ),
            ),
          )
        else
          ...widget.dashboardData.recentRecordings.map((rec) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              onTap: () => widget.onOpenRecording(rec.id),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _brightCyan.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.play_arrow_rounded, color: _brightCyan, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rec.title,
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${rec.subject} • ${rec.teacherName} • ${rec.durationMinutes} دقيقة',
                            style: const TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios, color: Colors.white38, size: 12),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
