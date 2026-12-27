import 'package:flutter/material.dart';

import '../../../cohorts/data/free_cohort_api.dart';
import '../../../cohorts/domain/entities/cohort_offers.dart';
import '../../../cohorts/presentation/widgets/free/free_review_box.dart';
import '../../../cohorts/presentation/widgets/cohort_offers_editor.dart';
import '../../../classroom/presentation/widgets/speaking_report_dialog.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import '../screens/institution_cohort_detail_screen.dart';
import 'institution_ui.dart';

/// Cohorts of the institution: open a cohort for one of its teachers (language and CEFR level,
/// or academy field and free level), edit it, pause it, and read its speaking report.
class InstitutionCohortsTab extends StatefulWidget {
  final InstitutionRemoteDataSource api;
  final InstitutionProfile institution;
  final VoidCallback? onChanged;

  const InstitutionCohortsTab({super.key, required this.api, required this.institution, this.onChanged});

  @override
  State<InstitutionCohortsTab> createState() => _InstitutionCohortsTabState();
}

class _InstitutionCohortsTabState extends State<InstitutionCohortsTab> {
  List<InstitutionCohortEntry> _cohorts = const [];
  List<InstitutionMemberEntry> _teachers = const [];
  TracksCatalog _catalog = TracksCatalog.fallback;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.api.fetchCohorts(),
        widget.api.fetchMembers(),
        widget.api.fetchCatalog(),
      ]);
      if (!mounted) return;
      setState(() {
        _cohorts = results[0] as List<InstitutionCohortEntry>;
        _teachers = (results[1] as List<InstitutionMemberEntry>).where((m) => m.isActive).toList();
        _catalog = results[2] as TracksCatalog;
      });
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm([InstitutionCohortEntry? cohort]) async {
    if (_teachers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ادعُ أستاذاً واحداً على الأقل وانتظر قبوله الدعوة قبل فتح فوج.')),
      );
      return;
    }
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: InstitutionCohortForm(
          api: widget.api,
          isLanguageSchool: widget.institution.isLanguageSchool,
          teachers: _teachers,
          catalog: _catalog,
          cohort: cohort,
        ),
      ),
    );
    if (saved == true) {
      await _load();
      widget.onChanged?.call();
    }
  }

  Future<void> _toggleActive(InstitutionCohortEntry c) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.api.updateCohort(c.id, {'is_active': !c.isActive});
      messenger.showSnackBar(SnackBar(content: Text(c.isActive ? 'أُوقف الفوج.' : 'أُعيد تفعيل الفوج.')));
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: widget.institution.isApproved
          ? FloatingActionButton.extended(
              key: const Key('cohort_create'),
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add),
              label: const Text('فوج جديد'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
          children: [
            if (!widget.institution.isApproved)
              InstitutionUi.empty('تفتح الأفواج بعد قبول الإدارة للمؤسسة.')
            else if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
            else if (_error != null)
              InstitutionUi.empty(_error!)
            else if (_cohorts.isEmpty)
              InstitutionUi.empty('لا أفواج بعد. افتح أول فوج وأسنده لأحد أساتذتك.')
            else
              ..._cohorts.map(_cohortCard),
          ],
        ),
      ),
    );
  }

  Widget _cohortCard(InstitutionCohortEntry c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InstitutionUi.box(
        key: Key('cohort_${c.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(c.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15))),
              InstitutionUi.chip(c.isActive ? 'نشط' : 'موقوف', InstitutionUi.statusColor(c.isActive ? 'active' : 'suspended')),
            ]),
            const SizedBox(height: 4),
            Text(c.levelSummary.isEmpty ? c.subject : '${c.subject} • ${c.levelSummary}', style: InstitutionUi.muted),
            Text(
              'الأستاذ: ${c.teacherName ?? '-'} • التلاميذ: ${c.enrolledCount}/${c.maxStudents} • ${c.offers.isFree ? 'مجاني' : '${c.offers.priceLabel} شهرياً'}',
              style: InstitutionUi.muted,
            ),
            FreeReviewBox(
              cohortId: c.id,
              review: c.freeReview,
              waitingRequests: c.waitingRequests,
              api: FreeCohortApi(apiClient: widget.api.apiClient, tokenProvider: widget.api.tokenProvider),
              onChanged: _load,
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              FilledButton.tonalIcon(
                key: Key('cohort_open_${c.id}'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => InstitutionCohortDetailScreen(api: widget.api, cohortId: c.id, title: c.name),
                )),
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('التلاميذ والحصص'),
              ),
              OutlinedButton.icon(
                key: Key('cohort_edit_${c.id}'),
                onPressed: () => _openForm(c),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('تعديل'),
              ),
              OutlinedButton.icon(
                key: Key('cohort_speaking_${c.id}'),
                onPressed: () => SpeakingReportDialog.show(
                  context,
                  heading: 'تقرير التحدث: ${c.name}',
                  load: () => widget.api.fetchCohortSpeakingReport(c.id),
                ),
                icon: const Icon(Icons.record_voice_over_outlined, size: 16),
                label: const Text('تقرير التحدث'),
              ),
              TextButton(
                onPressed: () => _toggleActive(c),
                child: Text(c.isActive ? 'إيقاف الفوج' : 'إعادة التفعيل'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Create or edit an institution cohort.
class InstitutionCohortForm extends StatefulWidget {
  final InstitutionRemoteDataSource api;
  final bool isLanguageSchool;
  final List<InstitutionMemberEntry> teachers;
  final TracksCatalog catalog;
  final InstitutionCohortEntry? cohort;

  const InstitutionCohortForm({
    super.key,
    required this.api,
    required this.isLanguageSchool,
    required this.teachers,
    required this.catalog,
    this.cohort,
  });

  /// Request body for POST/PATCH /institution/cohorts (fields the server accepts).
  static Map<String, dynamic> buildBody({
    required bool isLanguageSchool,
    required String name,
    required String subject,
    required int teacherId,
    String? language,
    String? cefrLevel,
    String? field,
    String? levelLabel,
    required Map<String, dynamic> offers,
    required int maxStudents,
    required int includedSessions,
    String? description,
  }) {
    return {
      'name': name,
      'subject': subject,
      'teacher_id': teacherId,
      if (isLanguageSchool) ...{'language': language, 'cefr_level': cefrLevel} else 'field': field,
      if (levelLabel != null && levelLabel.isNotEmpty) 'level_label': levelLabel,
      ...offers,
      'max_students': maxStudents,
      'included_sessions_count': includedSessions,
      if (description != null && description.isNotEmpty) 'description': description,
    };
  }

  @override
  State<InstitutionCohortForm> createState() => _InstitutionCohortFormState();
}

class _InstitutionCohortFormState extends State<InstitutionCohortForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.cohort?.name);
  late final _subject = TextEditingController(text: widget.cohort?.subject);
  late final _levelLabel = TextEditingController(text: widget.cohort?.levelLabel);
  late final _offers = widget.cohort == null
      ? CohortOffersController(offers: const CohortOffers(live: 3000))
      : CohortOffersController(
          offers: widget.cohort!.offers,
          extraIsPaid: widget.cohort!.extraSessionsIsPaid,
          extraPriceDzd: widget.cohort!.extraSessionPrice,
        );
  late final _max = TextEditingController(text: '${widget.cohort?.maxStudents ?? 30}');
  late final _sessions = TextEditingController(text: '${widget.cohort?.includedSessions ?? 8}');
  late final _description = TextEditingController(text: widget.cohort?.description);
  late int? _teacherId = widget.cohort?.teacherId ?? widget.teachers.firstOrNull?.teacherUserId;
  late String? _language = widget.cohort?.language ?? widget.catalog.languages.firstOrNull?.value;
  late String? _cefr = widget.cohort?.cefrLevel ?? 'A1';
  late String? _field = widget.cohort?.field ?? widget.catalog.academyFields.firstOrNull?.value;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _subject, _levelLabel, _max, _sessions, _description]) {
      c.dispose();
    }
    _offers.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _teacherId == null) return;
    if (_offers.error != null || _offers.extraError != null) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final body = InstitutionCohortForm.buildBody(
      isLanguageSchool: widget.isLanguageSchool,
      name: _name.text.trim(),
      subject: _subject.text.trim(),
      teacherId: _teacherId!,
      language: _language,
      cefrLevel: _cefr,
      field: _field,
      levelLabel: _levelLabel.text.trim(),
      offers: {..._offers.toPayload(), ..._offers.extraPayload()},
      maxStudents: int.tryParse(_max.text.trim()) ?? 30,
      includedSessions: int.tryParse(_sessions.text.trim()) ?? 8,
      description: _description.text.trim(),
    );
    try {
      if (widget.cohort == null) {
        await widget.api.createCohort(body);
      } else {
        await widget.api.updateCohort(widget.cohort!.id, body);
      }
      messenger.showSnackBar(SnackBar(
          content: Text(_offers.someFree
              ? 'تم الحفظ. العرض المجاني يُفتح للتلاميذ بموافقة الإدارة.'
              : (widget.cohort == null ? 'تم إنشاء الفوج وإسناده للأستاذ.' : 'تم حفظ الفوج.'))));
      navigator.pop(true);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60),
        enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
        border: const OutlineInputBorder(),
        isDense: true,
      );

  Widget _text(TextEditingController c, String label, {bool number = false, bool required = true, Key? key, int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          key: key,
          controller: c,
          maxLines: lines,
          style: const TextStyle(color: Colors.white),
          keyboardType: number ? TextInputType.number : TextInputType.text,
          decoration: _dec(label),
          validator: (v) {
            if (!required) return null;
            if (v == null || v.trim().isEmpty) return 'مطلوب';
            if (number && double.tryParse(v.trim()) == null) return 'أدخل رقماً';
            return null;
          },
        ),
      );

  Widget _dropdown<T>(String label, T? value, List<DropdownMenuItem<T>> items, ValueChanged<T?> onChanged, {Key? key}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DropdownButtonFormField<T>(
          key: key,
          initialValue: value,
          isExpanded: true,
          dropdownColor: const Color(0xFF1E293B),
          style: const TextStyle(color: Colors.white),
          decoration: _dec(label),
          items: items,
          onChanged: onChanged,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.cohort == null ? 'فوج جديد' : 'تعديل الفوج',
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              _text(_name, 'اسم الفوج', key: const Key('cohort_form_name')),
              _text(_subject, widget.isLanguageSchool ? 'عنوان الدرس (مثال: محادثة)' : 'المادة أو الدورة',
                  key: const Key('cohort_form_subject')),
              _dropdown<int>(
                'الأستاذ',
                _teacherId,
                widget.teachers.map((t) => DropdownMenuItem(value: t.teacherUserId, child: Text(t.teacherName))).toList(),
                (v) => setState(() => _teacherId = v),
                key: const Key('cohort_form_teacher'),
              ),
              if (widget.isLanguageSchool) ...[
                _dropdown<String>(
                  'اللغة',
                  _language,
                  widget.catalog.languages.map((o) => DropdownMenuItem(value: o.value, child: Text(o.label))).toList(),
                  (v) => setState(() => _language = v),
                ),
                _dropdown<String>(
                  'المستوى',
                  _cefr,
                  widget.catalog.cefrLevels.map((o) => DropdownMenuItem(value: o.value, child: Text(o.label))).toList(),
                  (v) => setState(() => _cefr = v),
                ),
              ] else ...[
                _dropdown<String>(
                  'المجال',
                  _field,
                  widget.catalog.academyFields.map((o) => DropdownMenuItem(value: o.value, child: Text(o.label))).toList(),
                  (v) => setState(() => _field = v),
                ),
                _text(_levelLabel, 'المستوى (مثال: مبتدئ)', required: false),
              ],
              Row(children: [
                Expanded(child: _text(_max, 'أقصى عدد', number: true)),
                const SizedBox(width: 8),
                Expanded(child: _text(_sessions, 'حصص شهرياً', number: true)),
              ]),
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('ماذا تبيعون في هذا الفوج، وبكم؟',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
              CohortOffersEditor(controller: _offers, withExtraSessions: true, netLabel: 'للمؤسسة'),
              const SizedBox(height: 8),
              _text(_description, 'وصف (اختياري)', required: false, lines: 3),
              const Text('مال الفوج يدخل رصيد المؤسسة بعد عمولة المنصة (15% للحصص و10% للمكتبة).',
                  style: InstitutionUi.muted),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('cohort_form_save'),
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
