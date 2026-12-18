import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/algerian_education_constants.dart';
import '../../../profile_showcase/data/profile_showcase_api.dart';
import '../../../teachers/data/models/teacher_dashboard_model.dart';
import '../../../teachers/presentation/widgets/modals/teacher_story_viewer_modal.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import '../widgets/art_backdrop.dart';
import '../widgets/institution_ui.dart';
import '../widgets/result_photos.dart';

/// What a student sees of a language school or academy: cover, logo with its 24-hour stories,
/// headline and description, students' results, gallery, teachers and open cohorts.
/// Pops with `true` when the student asks to see the institution's cohorts.
class InstitutionPublicScreen extends StatefulWidget {
  final InstitutionRemoteDataSource api;
  final String slug;
  final ProfileShowcaseApi? showcaseApi;

  const InstitutionPublicScreen({super.key, required this.api, required this.slug, this.showcaseApi});

  @override
  State<InstitutionPublicScreen> createState() => _InstitutionPublicScreenState();
}

class _InstitutionPublicScreenState extends State<InstitutionPublicScreen> {
  late final ProfileShowcaseApi _showcase = widget.showcaseApi ??
      ProfileShowcaseApi(apiClient: widget.api.apiClient, tokenProvider: widget.api.tokenProvider);
  InstitutionPublicPage? _page;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final page = await widget.api.fetchInstitutionPage(widget.slug);
      if (mounted) setState(() => _page = page);
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
    }
  }

  List<TeacherStoryItem> get _stories => (_page?.stories ?? const []).map(TeacherStoryItem.fromJson).toList();

  void _openStories() {
    final page = _page;
    if (page == null || page.stories.isEmpty) return;
    final p = page.profile;
    TeacherStoryViewerModal.show(
      context,
      stories: _stories,
      teacherProfile: TeacherProfileInfo(
        id: p.id,
        name: p.name,
        email: '',
        teacherId: '',
        avatarUrl: p.logoUrl,
        isVerified: true,
        yearsOfExperience: p.yearsOfExperience ?? 0,
        headline: p.headline ?? '',
        subjects: const [],
        levels: const [],
      ),
      onViewed: (story) => _showcase.recordView(story.id),
    );
  }

  Future<void> _open(String? url) async {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: InstitutionUi.bg,
        body: page == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: () {
                            setState(() => _error = null);
                            _load();
                          },
                          child: const Text('إعادة المحاولة'),
                        ),
                      ]),
              )
            : CustomScrollView(slivers: [
                _header(page.profile, page.stories.isNotEmpty),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  sliver: SliverList.list(children: [
                    _about(page.profile),
                    if (page.results.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _title(Icons.emoji_events_outlined, 'نتائج طلابنا'),
                      for (final r in page.results) _result(r),
                    ],
                    if (page.gallery.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _title(Icons.photo_library_outlined, 'المعرض'),
                      _gallery(page.gallery),
                    ],
                    if (page.teachers.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _title(Icons.groups_outlined, 'فريق الأساتذة'),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final t in page.teachers)
                          Chip(
                            avatar: CircleAvatar(
                              backgroundColor: InstitutionUi.accent.withValues(alpha: 0.25),
                              child: Text((t['name']?.toString() ?? 'أ').characters.first,
                                  style: const TextStyle(color: Colors.white, fontSize: 12)),
                            ),
                            label: Text(t['name']?.toString() ?? ''),
                            backgroundColor: InstitutionUi.card,
                            labelStyle: const TextStyle(color: Colors.white),
                            side: BorderSide.none,
                          ),
                      ]),
                    ],
                    const SizedBox(height: 18),
                    _title(Icons.class_outlined, 'الأفواج المفتوحة (${page.cohorts.length})'),
                    if (page.cohorts.isEmpty)
                      InstitutionUi.empty('لا أفواج مفتوحة الآن.')
                    else
                      for (final c in page.cohorts.take(6)) _cohort(c),
                  ]),
                ),
              ]),
        floatingActionButton: page == null || page.cohorts.isEmpty
            ? null
            : FloatingActionButton.extended(
                key: const Key('institution_show_cohorts'),
                backgroundColor: InstitutionUi.accent,
                foregroundColor: Colors.black,
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.how_to_reg_rounded),
                label: const Text('التسجيل في أفواجها'),
              ),
      ),
    );
  }

  Widget _header(InstitutionProfile p, bool hasStories) {
    return SliverAppBar(
      expandedHeight: 250,
      pinned: true,
      backgroundColor: const Color(0xFF0B1220),
      foregroundColor: Colors.white,
      title: Text(p.name, style: const TextStyle(fontSize: 16)),
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.parallax,
        background: Stack(fit: StackFit.expand, children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F766E), Color(0xFF312E81), Color(0xFF7C2D12)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
            ),
          ),
          if (p.coverUrl != null)
            Image.network(p.coverUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.transparent, Color(0xEE070B14)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          PositionedDirectional(
            start: 16,
            bottom: 14,
            end: 16,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              GestureDetector(
                key: const Key('institution_public_logo'),
                onTap: hasStories ? _openStories : null,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: hasStories
                        ? const SweepGradient(colors: [
                            Color(0xFFF59E0B),
                            Color(0xFFEC4899),
                            Color(0xFF8B5CF6),
                            Color(0xFF2DD4BF),
                            Color(0xFFF59E0B),
                          ])
                        : null,
                    color: hasStories ? null : Colors.white24,
                  ),
                  child: CircleAvatar(
                    radius: 38,
                    backgroundColor: const Color(0xFF1E293B),
                    backgroundImage: p.logoUrl != null ? NetworkImage(p.logoUrl!) : null,
                    child: p.logoUrl == null
                        ? Icon(p.isLanguageSchool ? Icons.translate_rounded : Icons.school_rounded,
                            color: InstitutionUi.accent, size: 32)
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, shadows: LanguageArt.textShadows)),
                  if ((p.headline ?? '').isNotEmpty)
                    Text(p.headline!,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            shadows: LanguageArt.textShadows)),
                  if (hasStories)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text('اضغط على الشعار لمشاهدة القصص',
                          style: TextStyle(
                              color: Color(0xFFFBBF24),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              shadows: LanguageArt.textShadows)),
                    ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _about(InstitutionProfile p) {
    final place = [
      if (p.wilaya != null) AlgerianEducationConstants.wilayas[p.wilaya] ?? '',
      if ((p.city ?? '').isNotEmpty) p.city!,
    ].where((e) => e.isNotEmpty).join('، ');
    final links = <(String?, IconData, String)>[
      (p.websiteUrl, Icons.language_rounded, 'الموقع'),
      (p.facebookUrl, Icons.facebook_rounded, 'فيسبوك'),
      (p.instagramUrl, Icons.camera_alt_outlined, 'إنستغرام'),
      (p.youtubeUrl, Icons.smart_display_outlined, 'يوتيوب'),
      (p.telegramUrl, Icons.send_rounded, 'تيليغرام'),
    ].where((l) => (l.$1 ?? '').isNotEmpty).toList();

    return InstitutionUi.box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          InstitutionUi.chip(p.typeLabel, InstitutionUi.accent),
          if (place.isNotEmpty) InstitutionUi.chip(place, const Color(0xFF38BDF8)),
          if ((p.yearsOfExperience ?? 0) > 0)
            InstitutionUi.chip('${p.yearsOfExperience} سنة خبرة', const Color(0xFFF59E0B)),
        ]),
        if (p.specialties.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(p.isLanguageSchool ? 'ما ندرّسه' : 'تخصصاتنا',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          InstitutionUi.specialties(p.specialties, key: const Key('public_specialties')),
        ],
        if ((p.description ?? '').isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(p.description!, style: const TextStyle(color: Colors.white70, height: 1.6)),
        ],
        if ((p.address ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.place_outlined, size: 16, color: Colors.white38),
            const SizedBox(width: 4),
            Expanded(child: Text(p.address!, style: InstitutionUi.muted)),
          ]),
        ],
        if ((p.phone ?? '').isNotEmpty)
          TextButton.icon(
            onPressed: () => _open('tel:${p.phone}'),
            icon: const Icon(Icons.phone_rounded, size: 18),
            label: Text(p.phone!, textDirection: TextDirection.ltr),
          ),
        if (links.isNotEmpty)
          Wrap(spacing: 4, children: [
            for (final l in links)
              IconButton(
                tooltip: l.$3,
                onPressed: () => _open(l.$1),
                icon: Icon(l.$2, color: InstitutionUi.accent),
              ),
          ]),
      ]),
    ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.06);
  }

  Widget _title(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Icon(icon, color: InstitutionUi.accent, size: 20),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
        ]),
      );

  Widget _result(Map<String, dynamic> r) {
    final grade = (r['grade_label'] ?? r['mark'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(colors: [const Color(0xFFF59E0B).withValues(alpha: 0.14), InstitutionUi.card]),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
      ),
      child: Row(children: [
        const Icon(Icons.workspace_premium_rounded, color: Color(0xFFF59E0B)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r['student_name']?.toString() ?? '',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            Text(r['exam']?.toString() ?? '', style: InstitutionUi.muted),
            if ((r['testimonial'] ?? '').toString().isNotEmpty)
              Text('« ${r['testimonial']} »', style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.5)),
            if (ResultPhotos.of(r).isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: ResultPhotos(urls: ResultPhotos.of(r))),
          ]),
        ),
        if (grade.isNotEmpty)
          Text(grade, style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 18, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _gallery(List<Map<String, dynamic>> items) => GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (final g in items)
            GestureDetector(
              onTap: () => _open(g['media_url']?.toString()),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: (g['file_name']?.toString().toLowerCase().endsWith('.pdf') ?? false)
                    ? Container(
                        color: const Color(0xFF1E293B),
                        alignment: Alignment.center,
                        child: const Icon(Icons.picture_as_pdf_rounded, color: Colors.redAccent, size: 34),
                      )
                    : Image.network(g['media_url']?.toString() ?? '',
                        fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xFF1E293B))),
              ),
            ),
        ],
      );

  Widget _cohort(InstitutionCohortEntry c) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: InstitutionUi.card, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          const Icon(Icons.class_rounded, color: Color(0xFFA78BFA)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              Text([c.levelSummary, if (c.teacherName != null) c.teacherName!].where((e) => e.isNotEmpty).join(' • '),
                  style: InstitutionUi.muted),
            ]),
          ),
          Text('${c.monthlyPrice.toStringAsFixed(0)} دج',
              style: const TextStyle(color: InstitutionUi.accent, fontWeight: FontWeight.bold)),
        ]),
      );
}
