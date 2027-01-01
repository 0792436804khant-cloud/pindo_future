import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/features/support/presentation/support_screens.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../../core/network/api_client.dart';
import '../../../auth/data/datasources/auth_local_datasource.dart';
import '../../../auth/domain/entities/user.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../profile_showcase/data/profile_showcase_api.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import '../widgets/institution_cohorts_tab.dart';
import '../widgets/institution_money_tab.dart';
import '../widgets/institution_showcase_tab.dart';
import '../widgets/institution_teachers_tab.dart';
import '../widgets/institution_ui.dart';
import '../widgets/art_backdrop.dart';
import '../widgets/language_motion.dart';

export '../widgets/institution_profile_form.dart';

/// Home of a language school / academy owner: a guided start, teachers, cohorts (with speaking
/// reports), money and «واجهتي» (logo, cover, stories, results, gallery and profile details).
/// Phones get a bottom bar, wide screens a side rail.
class InstitutionDashboardScreen extends StatefulWidget {
  final User user;
  final AuthController authController;
  final InstitutionRemoteDataSource? dataSource;
  final ProfileShowcaseApi? showcaseApi;

  const InstitutionDashboardScreen({
    super.key,
    required this.user,
    required this.authController,
    this.dataSource,
    this.showcaseApi,
  });

  @override
  State<InstitutionDashboardScreen> createState() => _InstitutionDashboardScreenState();
}

class _Section {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Key key;
  const _Section(this.label, this.icon, this.selectedIcon, this.key);
}

class _InstitutionDashboardScreenState extends State<InstitutionDashboardScreen> {
  late final InstitutionRemoteDataSource _api = widget.dataSource ??
      InstitutionRemoteDataSource(apiClient: ApiClient(), tokenProvider: () => AuthLocalDataSourceImpl().getToken());
  late final ProfileShowcaseApi _showcaseApi =
      widget.showcaseApi ?? ProfileShowcaseApi(apiClient: _api.apiClient, tokenProvider: _api.tokenProvider);

  static const _sections = [
    _Section('الرئيسية', Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, Key('tab_home')),
    _Section('الأساتذة', Icons.groups_outlined, Icons.groups_rounded, Key('tab_teachers')),
    _Section('الأفواج', Icons.class_outlined, Icons.class_rounded, Key('tab_cohorts')),
    _Section('المال', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded, Key('tab_money')),
    _Section('واجهتي', Icons.storefront_outlined, Icons.storefront_rounded, Key('tab_profile')),
  ];

  static const _sectionArt = ['home', 'teachers', 'cohorts', 'money', 'showcase'];

  InstitutionProfile? _profile;
  String? _error;
  bool _loading = true;
  bool _uploading = false;
  int _index = 0;
  final Set<int> _visited = {0};

  /// What a tapped notification can open here.
  late final DashboardActions _actions = DashboardActions(openTab: (index) {
    if (!mounted) return;
    _go(index);
    _load(quiet: true);
  });

  @override
  void initState() {
    super.initState();
    NotificationCenter.instance?.dashboard = _actions;
    _load();
  }

  @override
  void dispose() {
    final center = NotificationCenter.instance;
    if (center != null && identical(center.dashboard, _actions)) center.dashboard = null;
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final p = await _api.fetchInstitution();
      if (mounted) setState(() => _profile = p);
    } catch (e) {
      if (mounted && !quiet) setState(() => _error = institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _go(int index) => setState(() {
        _index = index;
        _visited.add(index);
      });

  Future<void> _uploadIdCard() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
      withData: true,
    );
    final file = picked?.files.firstOrNull;
    if (file == null || file.bytes == null) return;
    setState(() => _uploading = true);
    try {
      final p = await _api.uploadIdDocument(file.bytes!, file.name);
      if (!mounted) return;
      setState(() => _profile = p);
      messenger.showSnackBar(const SnackBar(content: Text('استلمنا بطاقة الهوية. ستراجعها الإدارة ونعلمك بالنتيجة.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    final wide = MediaQuery.sizeOf(context).width >= 840;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Stack(children: [
        Positioned.fill(
          // Each section has its own pictures; switching sections crossfades them.
          // The profile section («واجهتي») stays plain: only the school's own pictures show there.
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 900),
            child: _index == 4
                ? const ColoredBox(key: ValueKey('institution_backdrop_plain'), color: InstitutionUi.bg)
                : ArtBackdrop(
                    key: ValueKey('institution_backdrop_${_sectionArt[_index]}'),
                    images: LanguageArt.section(_sectionArt[_index], languages: p?.isLanguageSchool ?? true),
                    languages: p?.isLanguageSchool ?? true,
                    dim: 0.74,
                    bubbleOpacity: 0.4,
                    slide: const Duration(seconds: 9),
                  ),
          ),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: _appBar(p),
          body: _loading && p == null
              ? const Center(child: CircularProgressIndicator())
              : p == null
                  ? _errorView()
                  : Row(children: [
                      if (wide)
                        NavigationRail(
                          backgroundColor: const Color(0xCC0B1220),
                          selectedIndex: _index,
                          onDestinationSelected: _go,
                          labelType: NavigationRailLabelType.all,
                          indicatorColor: InstitutionUi.accent.withValues(alpha: 0.18),
                          selectedIconTheme: const IconThemeData(color: InstitutionUi.accent),
                          unselectedIconTheme: const IconThemeData(color: Colors.white54),
                          selectedLabelTextStyle:
                              const TextStyle(color: InstitutionUi.accent, fontWeight: FontWeight.bold),
                          unselectedLabelTextStyle: const TextStyle(color: Colors.white54),
                          destinations: [
                            for (final s in _sections)
                              NavigationRailDestination(
                                  icon: Icon(s.icon), selectedIcon: Icon(s.selectedIcon), label: Text(s.label)),
                          ],
                        ),
                      Expanded(
                        child: IndexedStack(index: _index, children: [
                          for (var i = 0; i < _sections.length; i++)
                            _visited.contains(i) ? _page(i, p) : const SizedBox.shrink(),
                        ]),
                      ),
                    ]),
          bottomNavigationBar: p == null || wide
              ? null
              : NavigationBar(
                  backgroundColor: const Color(0xE60B1220),
                  indicatorColor: InstitutionUi.accent.withValues(alpha: 0.18),
                  selectedIndex: _index,
                  onDestinationSelected: _go,
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  destinations: [
                    for (final s in _sections)
                      NavigationDestination(
                        key: s.key,
                        icon: Icon(s.icon, color: Colors.white54),
                        selectedIcon: Icon(s.selectedIcon, color: InstitutionUi.accent),
                        label: s.label,
                      ),
                  ],
                ),
        ),
      ]),
    );
  }

  PreferredSizeWidget _appBar(InstitutionProfile? p) => AppBar(
        backgroundColor: const Color(0xCC0B1220),
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        titleSpacing: 12,
        title: Row(children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: InstitutionUi.accent.withValues(alpha: 0.2),
            backgroundImage: p?.logoUrl != null ? NetworkImage(p!.logoUrl!) : null,
            child: p?.logoUrl == null
                ? Icon(p?.isLanguageSchool == false ? Icons.school_rounded : Icons.translate_rounded,
                    size: 18, color: InstitutionUi.accent)
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p?.name ?? 'لوحة المؤسسة',
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              if (p != null) Text(p.typeLabel, style: const TextStyle(fontSize: 11, color: Colors.white54)),
            ]),
          ),
        ]),
        actions: [
          IconButton(
            key: const Key('institution_support'),
            tooltip: 'رسائلي مع الإدارة',
            icon: const Icon(Icons.support_agent_rounded),
            onPressed: () => SupportInboxScreen.open(context, teacher: true),
          ),
          IconButton(tooltip: 'تحديث', onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
          IconButton(
              tooltip: 'خروج', onPressed: () => widget.authController.logout(), icon: const Icon(Icons.logout_rounded)),
        ],
      );

  Widget _errorView() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Image.asset('assets/images/languages/online_school.webp',
              height: 150, errorBuilder: (_, __, ___) => const SizedBox()),
          const SizedBox(height: 12),
          Text(_error ?? 'تعذر تحميل المؤسسة.', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 8),
          FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
        ]),
      );

  Widget _page(int index, InstitutionProfile p) => switch (index) {
        0 => RefreshIndicator(onRefresh: _load, child: _overview(p)),
        1 => p.isApproved ? InstitutionTeachersTab(api: _api, onChanged: () => _load(quiet: true)) : _locked(p),
        2 => InstitutionCohortsTab(api: _api, institution: p, onChanged: () => _load(quiet: true)),
        3 => p.isApproved ? InstitutionMoneyTab(api: _api) : _locked(p),
        _ => InstitutionShowcaseTab(
            api: _api,
            showcaseApi: _showcaseApi,
            profile: p,
            onProfileChanged: (updated) => setState(() => _profile = updated),
          ),
      };

  Widget _locked(InstitutionProfile p) => ListView(padding: const EdgeInsets.all(24), children: [
        const SizedBox(height: 20),
        Image.asset('assets/images/languages/online_school.webp',
            height: 160, errorBuilder: (_, __, ___) => const SizedBox()),
        InstitutionUi.empty(p.isSuspended
            ? 'المؤسسة موقوفة من الإدارة، فلا يمكن إدارة الأساتذة والمال الآن.'
            : 'يفتح هذا القسم بعد قبول الإدارة للمؤسسة. جهّز واجهتك في الأثناء.'),
        if (!p.isSuspended)
          Center(
            child: OutlinedButton.icon(
              onPressed: () => _go(4),
              icon: const Icon(Icons.storefront_outlined),
              label: const Text('تجهيز واجهتي'),
            ),
          ),
      ]);

  // ---------------------------------------------------------------- overview

  Widget _overview(InstitutionProfile p) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        _hero(p),
        const SizedBox(height: 14),
        _statusCard(p).animate().fadeIn(delay: 120.ms, duration: 350.ms).slideY(begin: 0.08),
        const SizedBox(height: 14),
        _stepsGuide(p).animate().fadeIn(delay: 200.ms, duration: 350.ms).slideY(begin: 0.08),
        const SizedBox(height: 14),
        _statsGrid(p),
        const SizedBox(height: 14),
        _quickActions(p).animate().fadeIn(delay: 320.ms, duration: 350.ms),
      ],
    );
  }

  Widget _hero(InstitutionProfile p) {
    final greeting = p.isLanguageSchool ? 'مرحباً · Welcome · Bienvenue · Hola' : 'مرحباً بك في أكاديميتك';
    return ClipRRect(
      key: const Key('institution_hero'),
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        height: 240,
        child: Stack(fit: StackFit.expand, children: [
          ArtBackdrop(
            images: p.coverUrl == null ? LanguageArt.forTrack(p.isLanguageSchool) : const [],
            languages: p.isLanguageSchool,
            dim: 0.4,
            scrim: true,
            fadeTo: Alignment.bottomRight,
          ),
          if (p.coverUrl != null)
            Opacity(
              opacity: 0.55,
              child: Image.network(p.coverUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(greeting,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                          shadows: LanguageArt.textShadows)),
                  const SizedBox(height: 4),
                  ShimmerText(
                    p.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      height: 1.2,
                      shadows: LanguageArt.textShadows,
                    ),
                  ),
                  if ((p.headline ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(p.headline!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              shadows: LanguageArt.textShadows)),
                    ),
                  const SizedBox(height: 10),
                  InstitutionUi.chip(p.statusLabel, InstitutionUi.statusColor(p.status)),
                ]),
          ),
        ]),
      ),
    ).animate().fadeIn(duration: 500.ms).scaleXY(begin: 0.96, end: 1, curve: Curves.easeOutCubic);
  }

  Widget _statusCard(InstitutionProfile p) {
    const text = TextStyle(color: Colors.white70, height: 1.6);
    final statusColor = InstitutionUi.statusColor(p.status);
    return InstitutionUi.box(
      border: statusColor.withValues(alpha: 0.4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(
            p.isApproved
                ? Icons.verified_rounded
                : p.isPending
                    ? Icons.hourglass_top_rounded
                    : Icons.error_outline_rounded,
            color: statusColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${p.typeLabel} • ${p.statusLabel}',
                key: const Key('institution_status'),
                style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 15.5)),
          ),
        ]),
        const SizedBox(height: 8),
        if (p.isPending && !p.hasIdDocument)
          const Text('الخطوة التالية: ارفع صورة بطاقة هوية المالك لتبدأ الإدارة مراجعة المؤسسة.', style: text),
        if (p.isPending && p.hasIdDocument)
          const Text('بطاقة الهوية عند الإدارة للمراجعة. سنعلمك بالنتيجة.', style: text),
        if (p.isRejected) Text('رُفض الطلب: ${p.reviewNote ?? ''}\nيمكنك إرسال بطاقة جديدة.', style: text),
        if (p.isSuspended) Text('المؤسسة موقوفة من الإدارة: ${p.reviewNote ?? ''}', style: text),
        if (p.isApproved) const Text('المؤسسة مقبولة وتظهر للتلاميذ. ادعُ أساتذتك وافتح أفواجك.', style: text),
        if (p.canSendIdDocument) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('upload_id_card'),
            onPressed: _uploading ? null : _uploadIdCard,
            icon: const Icon(Icons.badge_outlined),
            label: Text(_uploading ? 'جارٍ الرفع...' : (p.hasIdDocument ? 'استبدال بطاقة الهوية' : 'رفع بطاقة الهوية')),
          ),
        ],
      ]),
    );
  }

  Widget _stepsGuide(InstitutionProfile p) {
    final steps = <(String, bool, VoidCallback?)>[
      ('إنشاء الحساب', true, null),
      ('بطاقة هوية المالك', p.hasIdDocument, p.canSendIdDocument ? _uploadIdCard : null),
      ('قبول الإدارة', p.isApproved, null),
      ('الشعار والتعريف في واجهتي', p.hasShowcase, () => _go(4)),
      ('أول أستاذ في فريقك', p.stats.teachers > 0, p.isApproved ? () => _go(1) : null),
      ('أول فوج مفتوح', p.stats.activeCohorts > 0, () => _go(2)),
    ];
    final done = steps.where((s) => s.$2).length;
    return InstitutionUi.box(
      key: const Key('institution_steps'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.flag_rounded, color: InstitutionUi.accent, size: 20),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('خطوات الانطلاق',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
          ),
          Text('$done / ${steps.length}',
              style: const TextStyle(color: InstitutionUi.accent, fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 10),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: done / steps.length),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: v,
              minHeight: 8,
              backgroundColor: Colors.white10,
              valueColor: const AlwaysStoppedAnimation(InstitutionUi.accent),
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final s in steps)
          InkWell(
            onTap: s.$2 ? null : s.$3,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
              child: Row(children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: s.$2 ? InstitutionUi.accent : Colors.transparent,
                    border: Border.all(color: s.$2 ? InstitutionUi.accent : Colors.white30, width: 1.5),
                  ),
                  child: s.$2 ? const Icon(Icons.check_rounded, size: 16, color: Colors.black) : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(s.$1,
                      style: TextStyle(
                        color: s.$2 ? Colors.white54 : Colors.white,
                        decoration: s.$2 ? TextDecoration.lineThrough : null,
                        decorationColor: Colors.white38,
                      )),
                ),
                if (!s.$2 && s.$3 != null) const Icon(Icons.chevron_left_rounded, color: InstitutionUi.accent),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _statsGrid(InstitutionProfile p) {
    final stats = <(String, double, String, IconData, Color)>[
      ('الأساتذة', p.stats.teachers.toDouble(), '', Icons.groups_rounded, const Color(0xFF38BDF8)),
      (
        'دعوات معلّقة',
        p.stats.pendingInvitations.toDouble(),
        '',
        Icons.mark_email_unread_outlined,
        const Color(0xFFF59E0B)
      ),
      ('الأفواج النشطة', p.stats.activeCohorts.toDouble(), '', Icons.class_rounded, const Color(0xFFA78BFA)),
      ('التلاميذ', p.stats.students.toDouble(), '', Icons.school_rounded, const Color(0xFF34D399)),
      ('الرصيد المتاح', p.stats.availableBalance, ' دج', Icons.account_balance_wallet_rounded, InstitutionUi.accent),
    ];
    return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth >= 700 ? 5 : (box.maxWidth >= 420 ? 3 : 2);
      final width = (box.maxWidth - (columns - 1) * 10) / columns;
      return Wrap(spacing: 10, runSpacing: 10, children: [
        for (var i = 0; i < stats.length; i++)
          Container(
            width: width,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                colors: [stats[i].$5.withValues(alpha: 0.16), InstitutionUi.card],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              border: Border.all(color: stats[i].$5.withValues(alpha: 0.25)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(stats[i].$4, color: stats[i].$5, size: 20),
              const SizedBox(height: 8),
              CountUpText(
                value: stats[i].$2,
                suffix: stats[i].$3,
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
              ),
              Text(stats[i].$1, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ]),
          ).animate().fadeIn(delay: (250 + i * 70).ms, duration: 300.ms).slideY(begin: 0.15),
      ]);
    });
  }

  Widget _quickActions(InstitutionProfile p) {
    final actions = <(String, IconData, VoidCallback?)>[
      ('نشر قصة', Icons.auto_awesome_rounded, () => _go(4)),
      ('دعوة أستاذ', Icons.person_add_alt_1_rounded, p.isApproved ? () => _go(1) : null),
      ('فتح فوج', Icons.add_box_outlined, () => _go(2)),
      ('السحب والمال', Icons.payments_outlined, p.isApproved ? () => _go(3) : null),
    ];
    return Wrap(spacing: 10, runSpacing: 10, children: [
      for (final a in actions)
        ActionChip(
          onPressed: a.$3,
          avatar: Icon(a.$2, size: 18, color: a.$3 == null ? Colors.white24 : InstitutionUi.accent),
          label: Text(a.$1),
          labelStyle: TextStyle(color: a.$3 == null ? Colors.white30 : Colors.white),
          backgroundColor: InstitutionUi.card,
          side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
    ]);
  }
}
