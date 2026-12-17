import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../auth/data/datasources/auth_local_datasource.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import '../widgets/institution_ui.dart';

InstitutionRemoteDataSource _defaultApi() =>
    InstitutionRemoteDataSource(apiClient: ApiClient(), tokenProvider: () => AuthLocalDataSourceImpl().getToken());

/// Teacher: invitations from language schools / academies and the institutions they work with.
class TeacherInstitutionsScreen extends StatefulWidget {
  final InstitutionRemoteDataSource? api;

  const TeacherInstitutionsScreen({super.key, this.api});

  @override
  State<TeacherInstitutionsScreen> createState() => _TeacherInstitutionsScreenState();
}

class _TeacherInstitutionsScreenState extends State<TeacherInstitutionsScreen> {
  late final InstitutionRemoteDataSource _api = widget.api ?? _defaultApi();
  List<TeacherMembership> _items = const [];
  bool _loading = true;
  String? _error;
  int? _busyId;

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
      final items = await _api.fetchTeacherMemberships();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _respond(TeacherMembership m, String action) async {
    final messenger = ScaffoldMessenger.of(context);
    if (action == 'leave') {
      final ok = await InstitutionUi.confirm(
        context,
        'مغادرة ${m.institution.name}',
        m.activeCohorts > 0
            ? 'لديك ${m.activeCohorts} فوج نشط في هذه المؤسسة. اطلب منها إسناده لأستاذ آخر أولاً.'
            : 'لن تبقى عضواً في المؤسسة. أفواجك الخاصة لا تتأثر.',
      );
      if (!ok) return;
    }
    setState(() => _busyId = m.id);
    try {
      final items = await _api.respond(m.id, action);
      if (!mounted) return;
      setState(() => _items = items);
      messenger.showSnackBar(SnackBar(
        content: Text(switch (action) {
          'accept' => 'انضممت إلى ${m.institution.name}. ستظهر أفواجها التي تُسند إليك مع أفواجك.',
          'decline' => 'تم رفض الدعوة.',
          _ => 'غادرت المؤسسة. أفواجك الخاصة لم تتأثر.',
        }),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: InstitutionUi.bg,
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
          title: const Text('مؤسساتي'),
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'مدارس اللغات والأكاديميات التي دعتك أو تعمل معها. أفواج المؤسسة يحدد سعرها ومالها للمؤسسة، وأفواجك الخاصة تبقى لك.',
                style: InstitutionUi.muted,
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
              else if (_error != null)
                InstitutionUi.empty(_error!)
              else if (_items.isEmpty)
                InstitutionUi.empty('لا دعوات ولا مؤسسات بعد. عندما تدعوك مدرسة لغات أو أكاديمية تظهر الدعوة هنا.')
              else
                ..._items.map(_card),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(TeacherMembership m) {
    final busy = _busyId == m.id;
    final i = m.institution;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InstitutionUi.box(
        key: Key('membership_${m.id}'),
        border: m.isInvitation ? Colors.amber.withValues(alpha: 0.5) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(i.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15))),
            InstitutionUi.chip(m.isInvitation ? 'دعوة جديدة' : (m.isManager ? 'مدير' : 'أستاذ'),
                m.isInvitation ? Colors.amber : const Color(0xFF22C55E)),
          ]),
          const SizedBox(height: 4),
          Text([i.typeLabel, if (i.city != null) i.city!].join(' • '), style: InstitutionUi.muted),
          if (i.description != null) Text(i.description!, style: InstitutionUi.muted, maxLines: 3, overflow: TextOverflow.ellipsis),
          if (!m.isInvitation) Text('أفواجك النشطة فيها: ${m.activeCohorts}', style: InstitutionUi.muted),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            if (m.isInvitation) ...[
              FilledButton(
                key: Key('membership_accept_${m.id}'),
                onPressed: busy ? null : () => _respond(m, 'accept'),
                child: const Text('قبول الدعوة'),
              ),
              OutlinedButton(
                key: Key('membership_decline_${m.id}'),
                onPressed: busy ? null : () => _respond(m, 'decline'),
                child: const Text('رفض'),
              ),
            ] else
              TextButton(
                key: Key('membership_leave_${m.id}'),
                onPressed: busy ? null : () => _respond(m, 'leave'),
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                child: const Text('مغادرة المؤسسة'),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// App bar button of the teacher dashboard with the number of pending invitations.
class TeacherInstitutionsButton extends StatefulWidget {
  final InstitutionRemoteDataSource? api;

  const TeacherInstitutionsButton({super.key, this.api});

  @override
  State<TeacherInstitutionsButton> createState() => _TeacherInstitutionsButtonState();
}

class _TeacherInstitutionsButtonState extends State<TeacherInstitutionsButton> {
  late final InstitutionRemoteDataSource _api = widget.api ?? _defaultApi();
  int _pending = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final items = await _api.fetchTeacherMemberships();
      if (mounted) setState(() => _pending = items.where((m) => m.isInvitation).length);
    } catch (_) {
      // The badge is a hint only; the screen shows errors.
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const Key('teacher_institutions_button'),
      tooltip: 'مؤسساتي (مدارس اللغات والأكاديميات)',
      onPressed: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TeacherInstitutionsScreen(api: widget.api)));
        _refresh();
      },
      icon: Badge(
        isLabelVisible: _pending > 0,
        label: Text('$_pending'),
        child: const Icon(Icons.apartment_rounded, color: Colors.white70, size: 20),
      ),
    );
  }
}
