import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../auth/data/datasources/auth_local_datasource.dart';
import '../../../auth/domain/entities/user.dart';
import '../../../cohorts/data/free_cohort_api.dart';
import '../../../cohorts/presentation/widgets/free/free_join_sheet.dart';
import '../../../search/presentation/open_search.dart';
import '../../../student/presentation/widgets/modals/subscription_package_modal.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import '../widgets/institution_ui.dart';
import '../widgets/art_backdrop.dart';
import 'institution_public_screen.dart';

/// Student: the «اللغات والأكاديميات» branch. Language cohorts by language and CEFR level,
/// academy cohorts by field, from independent teachers and approved institutions.
class LanguagesAcademiesScreen extends StatefulWidget {
  final User student;
  final InstitutionRemoteDataSource? api;
  final String initialTrack;

  /// Shows only this institution's cohorts at first.
  final String? initialInstitutionSlug;

  const LanguagesAcademiesScreen({super.key, required this.student, this.api, this.initialTrack = 'languages', this.initialInstitutionSlug});

  @override
  State<LanguagesAcademiesScreen> createState() => _LanguagesAcademiesScreenState();
}

class _LanguagesAcademiesScreenState extends State<LanguagesAcademiesScreen> {
  late final InstitutionRemoteDataSource _api = widget.api ??
      InstitutionRemoteDataSource(apiClient: ApiClient(), tokenProvider: () => AuthLocalDataSourceImpl().getToken());

  late String _track = widget.initialTrack;
  TracksCatalog _catalog = TracksCatalog.fallback;
  String? _language;
  String? _cefr;
  String? _field;
  InstitutionSummary? _institution;
  List<InstitutionSummary> _institutions = const [];
  List<TrackCohort> _cohorts = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _api.fetchCatalog().then((c) {
      if (mounted) setState(() => _catalog = c);
    });
    _start();
  }

  Future<void> _start() async {
    final slug = widget.initialInstitutionSlug;
    if (slug != null) {
      final all = await _api.fetchDirectory(type: _institutionType).catchError((_) => <InstitutionSummary>[]);
      if (!mounted) return;
      _institution = all.where((i) => i.slug == slug).firstOrNull;
    }
    _load();
  }

  String get _institutionType => _track == 'languages' ? 'language_school' : 'academy';

  late final FreeCohortApi _free = FreeCohortApi(apiClient: _api.apiClient, tokenProvider: _api.tokenProvider);

  /// Free cohorts this student already asked to enter.
  Set<int> _waiting = const {};

  Future<void> _loadRequests() async {
    try {
      final mine = await _free.mine();
      if (mounted) setState(() => _waiting = {for (final r in mine) if (r.isWaiting) r.cohortId});
    } catch (_) {
      // The button then says «طلب الدخول», and the sheet shows the request that waits.
    }
  }

  Future<void> _load() async {
    _loadRequests();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _api.fetchTrackCohorts(
          track: _track,
          language: _track == 'languages' ? _language : null,
          cefrLevel: _track == 'languages' ? _cefr : null,
          field: _track == 'academy' ? _field : null,
          institutionId: _institution?.id,
        ),
        _api.fetchDirectory(type: _institutionType).catchError((_) => <InstitutionSummary>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _cohorts = results[0] as List<TrackCohort>;
        _institutions = results[1] as List<InstitutionSummary>;
      });
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _switchTrack(String track) {
    if (track == _track) return;
    setState(() {
      _track = track;
      _language = null;
      _cefr = null;
      _field = null;
      _institution = null;
    });
    _load();
  }

  Future<void> _subscribe(TrackCohort item) async {
    final c = item.cohort;
    if (c.isFree) {
      await FreeJoinSheet.show(
        context,
        api: _free,
        cohortId: c.id,
        cohortName: c.name,
        ownerName: item.institutionName ?? c.teacherName ?? 'الأستاذ',
        packages: FreeJoinSheet.packagesOf(c.offers),
      );
      await _loadRequests();
      return;
    }
    await SubscriptionPackageModal.show(
      context,
      cohortId: c.id,
      cohortName: c.name,
      teacherName: item.institutionName ?? c.teacherName ?? 'الأستاذ',
      subject: c.subject,
      offers: c.offers,
      includedSessionsCount: c.includedSessionsCount,
      extraSessionsCount: c.extraSessionsCount,
      extraSessionsIsPaid: c.extraSessionsIsPaid,
      extraSessionPriceDzd: c.extraSessionPriceDzd.toInt(),
      studentToken: widget.student.token,
      studentName: widget.student.name,
      studentEmail: widget.student.email,
      onReceiptSubmitted: _load,
    );
  }

  /// Opens the institution's page; coming back with «التسجيل في أفواجها» shows only its cohorts.
  Future<void> _openInstitution(InstitutionSummary i) async {
    final showCohorts = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => InstitutionPublicScreen(api: _api, slug: i.slug)),
    );
    if (showCohorts == true && mounted) {
      setState(() => _institution = i);
      _load();
    }
  }

  /// Greeting people for languages, floating skill symbols for academies.
  Widget _banner() {
    final languages = _track == 'languages';
    return ClipRRect(
      key: const Key('languages_banner'),
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        height: 190,
        child: Stack(fit: StackFit.expand, children: [
          ArtBackdrop(
            key: ValueKey('banner_$_track'),
            images: LanguageArt.forTrack(languages),
            languages: languages,
            dim: 0.3,
            scrim: true,
            fadeTo: Alignment.bottomRight,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ShimmerText(
                    languages ? 'تكلّم لغة جديدة بثقة' : 'تعلّم مهارة تفتح لك الأبواب',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      shadows: LanguageArt.textShadows,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(languages ? 'مدارس لغات وأساتذة معتمدون، من A1 إلى C2' : 'برمجة، تصميم، قرآن، موسيقى وأكثر',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          shadows: LanguageArt.textShadows)),
                ]),
          ),
        ]),
      ),
    );
  }

  Widget _institutionCard(InstitutionSummary i) {
    final selected = _institution?.id == i.id;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: InkWell(
        key: Key('institution_filter_${i.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openInstitution(i),
        child: Container(
          width: 128,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: InstitutionUi.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? InstitutionUi.accent : Colors.white12, width: selected ? 1.5 : 1),
          ),
          child: Column(children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: InstitutionUi.accent.withValues(alpha: 0.18),
              backgroundImage: i.logoUrl != null ? NetworkImage(i.logoUrl!) : null,
              child: i.logoUrl == null
                  ? Icon(i.track == 'languages' ? Icons.translate_rounded : Icons.school_rounded,
                      color: InstitutionUi.accent, size: 22)
                  : null,
            ),
            const SizedBox(height: 6),
            Text(i.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12.5)),
            Text('${i.activeCohorts} فوج', style: const TextStyle(color: Colors.white54, fontSize: 11)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Stack(children: [
        Positioned.fill(
          child: ArtBackdrop(
            images: LanguageArt.forTrack(_track == 'languages'),
            languages: _track == 'languages',
            dim: 0.85,
            bubbleOpacity: 0.35,
            slide: const Duration(seconds: 10),
          ),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: const Color(0xCC0F172A),
            surfaceTintColor: Colors.transparent,
            foregroundColor: Colors.white,
            title: const Text('اللغات والأكاديميات'),
            actions: [
              IconButton(
                key: const Key('languages_search'),
                tooltip: 'بحث',
                icon: const Icon(Icons.search_rounded),
                onPressed: () => openSearch(context, user: widget.student, type: _track == 'languages' ? 'school' : 'academy'),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _banner(),
                const SizedBox(height: 14),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'languages', label: Text('مدارس اللغات'), icon: Icon(Icons.translate_rounded)),
                    ButtonSegment(
                        value: 'academy', label: Text('الأكاديميات'), icon: Icon(Icons.workspace_premium_outlined)),
                  ],
                  selected: {_track},
                  onSelectionChanged: (s) => _switchTrack(s.first),
                ),
                const SizedBox(height: 12),
                _filters(),
                if (_institutions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(_track == 'languages' ? 'مدارس اللغات' : 'الأكاديميات',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15, shadows: LanguageArt.textShadows)),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 118,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: _institutions.map(_institutionCard).toList(),
                    ),
                  ),
                  if (_institution != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: InputChip(
                        key: const Key('institution_filter_clear'),
                        label: Text('أفواج ${_institution!.name} فقط'),
                        onDeleted: () {
                          setState(() => _institution = null);
                          _load();
                        },
                      ),
                    ),
                ],
                const SizedBox(height: 16),
                if (_loading)
                  const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                else if (_error != null)
                  InstitutionUi.empty(_error!)
                else if (_cohorts.isEmpty)
                  InstitutionUi.empty('لا أفواج تطابق اختيارك الآن. جرّب مستوى أو مجالاً آخر.')
                else
                  ..._cohorts.map(_card),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _dropdown(String hint, String? value, List<CatalogOption> options, ValueChanged<String?> onChanged,
      {Key? key}) {
    return Expanded(
      child: DropdownButtonFormField<String?>(
        key: key,
        initialValue: value,
        isExpanded: true,
        dropdownColor: const Color(0xFF1E293B),
        style: const TextStyle(color: Colors.white, fontSize: 13),
        decoration: InputDecoration(
          labelText: hint,
          labelStyle: const TextStyle(color: Colors.white60),
          isDense: true,
          enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
          border: const OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('الكل')),
          ...options.map((o) => DropdownMenuItem<String?>(value: o.value, child: Text(o.label))),
        ],
        onChanged: (v) {
          onChanged(v);
          _load();
        },
      ),
    );
  }

  Widget _filters() {
    if (_track == 'languages') {
      return Row(children: [
        _dropdown('اللغة', _language, _catalog.languages, (v) => setState(() => _language = v),
            key: const Key('filter_language')),
        const SizedBox(width: 8),
        _dropdown('المستوى', _cefr, _catalog.cefrLevels, (v) => setState(() => _cefr = v),
            key: const Key('filter_cefr')),
      ]);
    }
    return Row(children: [
      _dropdown('المجال', _field, _catalog.academyFields, (v) => setState(() => _field = v),
          key: const Key('filter_field')),
    ]);
  }

  Widget _card(TrackCohort item) {
    final c = item.cohort;
    final d = item.details;
    final level = _track == 'languages'
        ? [_catalog.languageLabel(d.language), if (d.cefrLevel != null) d.cefrLevel!].join(' • ')
        : [_catalog.fieldLabel(d.field), if (d.levelLabel != null) d.levelLabel!].join(' • ');
    final waiting = _waiting.contains(c.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InstitutionUi.box(
        key: Key('track_cohort_${c.id}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(c.name,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15))),
            InstitutionUi.chip(level, InstitutionUi.accent),
          ]),
          const SizedBox(height: 4),
          Text(
            item.institutionName != null
                ? '${item.institutionName} • الأستاذ: ${c.teacherName ?? '-'}'
                : 'أستاذ مستقل: ${c.teacherName ?? '-'}',
            style: InstitutionUi.muted,
          ),
          Text('${c.enrolledCount}/${c.maxStudents} تلميذ • ${c.isFree ? 'الدخول بطلب' : '${c.includedSessionsCount} حصة شهرياً'}',
              style: InstitutionUi.muted),
          if (c.description != null && c.description!.isNotEmpty)
            Text(c.description!, style: InstitutionUi.muted, maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 8),
          Row(children: [
            Text(c.offers.priceLabel,
                style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold)),
            const Spacer(),
            FilledButton.icon(
              key: Key('track_cohort_join_${c.id}'),
              onPressed: c.isFull && !waiting ? null : () => _subscribe(item),
              icon: const Icon(Icons.group_add, size: 16),
              label: Text(waiting ? 'طلبك ينتظر الرد' : (c.isFull ? 'مكتمل' : (c.isFree ? 'طلب الدخول' : 'اشتراك'))),
            ),
          ]),
        ]),
      ),
    );
  }
}
