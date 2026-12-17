import 'package:flutter/material.dart';

import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import 'institution_ui.dart';

/// Teachers of the institution: invite by email or teacher code, change role, remove.
class InstitutionTeachersTab extends StatefulWidget {
  final InstitutionRemoteDataSource api;

  /// Only the owner may invite or appoint managers (backend manageManagers).
  final bool isOwner;
  final VoidCallback? onChanged;

  const InstitutionTeachersTab({super.key, required this.api, this.isOwner = true, this.onChanged});

  @override
  State<InstitutionTeachersTab> createState() => _InstitutionTeachersTabState();
}

class _InstitutionTeachersTabState extends State<InstitutionTeachersTab> {
  final _identifier = TextEditingController();
  String _role = 'teacher';
  List<InstitutionMemberEntry> _members = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _identifier.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final m = await widget.api.fetchMembers();
      if (mounted) setState(() => _members = m);
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<String> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final msg = await action();
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
    }
  }

  Future<void> _invite() async {
    final id = _identifier.text.trim();
    if (id.length < 3) return;
    setState(() => _sending = true);
    await _run(() => widget.api.invite(id, role: _role));
    if (mounted) {
      setState(() => _sending = false);
      _identifier.clear();
    }
  }

  Future<void> _remove(InstitutionMemberEntry m) async {
    final ok = await InstitutionUi.confirm(
      context,
      m.isInvited ? 'إلغاء دعوة ${m.teacherName}' : 'إزالة ${m.teacherName}',
      m.activeCohorts > 0
          ? 'لهذا الأستاذ ${m.activeCohorts} فوج نشط. أسند أفواجه لأستاذ آخر أولاً.'
          : 'لن يتمكن من الوصول إلى أفواج المؤسسة بعد الآن.',
    );
    if (!ok) return;
    await _run(() async {
      await widget.api.removeMember(m.id);
      return m.isInvited ? 'أُلغيت الدعوة.' : 'تمت إزالة الأستاذ من المؤسسة.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InstitutionUi.box(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('دعوة أستاذ', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('اكتب بريد الأستاذ أو رمزه في المنصة. يصله إشعار ويقبل الدعوة من حسابه.', style: InstitutionUi.muted),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('invite_identifier'),
                  controller: _identifier,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    hintText: 'teacher@mail.com أو TCH_...',
                    hintStyle: TextStyle(color: Colors.white38),
                    prefixIcon: Icon(Icons.person_add_alt_1, color: Colors.white54),
                  ),
                  onSubmitted: (_) => _invite(),
                ),
                if (widget.isOwner) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, children: [
                    ChoiceChip(label: const Text('أستاذ'), selected: _role == 'teacher', onSelected: (_) => setState(() => _role = 'teacher')),
                    ChoiceChip(
                        key: const Key('invite_as_manager'),
                        label: const Text('مدير (يدير الأساتذة والأفواج)'),
                        selected: _role == 'manager',
                        onSelected: (_) => setState(() => _role = 'manager')),
                  ]),
                ],
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const Key('invite_send'),
                  onPressed: _sending ? null : _invite,
                  icon: const Icon(Icons.send_rounded, size: 16),
                  label: Text(_sending ? 'جارٍ الإرسال...' : 'إرسال الدعوة'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else if (_error != null)
            InstitutionUi.empty(_error!)
          else if (_members.isEmpty)
            InstitutionUi.empty('لا أساتذة بعد. ادعُ أول أستاذ من الأعلى.')
          else
            ..._members.map(_memberCard),
        ],
      ),
    );
  }

  Widget _memberCard(InstitutionMemberEntry m) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InstitutionUi.box(
        key: Key('member_${m.id}'),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: InstitutionUi.accent.withValues(alpha: 0.2),
              child: Text(m.teacherName.isEmpty ? '?' : m.teacherName.characters.first,
                  style: const TextStyle(color: InstitutionUi.accent)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                    child: Text(m.teacherName,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
                  ),
                  if (m.isVerified) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.verified, size: 14, color: Colors.lightBlueAccent)),
                ]),
                Text([if (m.teacherEmail != null) m.teacherEmail!, if (m.teacherCode != null) m.teacherCode!].join(' • '),
                    style: InstitutionUi.muted, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Wrap(spacing: 6, children: [
                  InstitutionUi.chip(m.isInvited ? 'دعوة معلّقة' : 'نشط', InstitutionUi.statusColor(m.isInvited ? 'pending' : 'active')),
                  InstitutionUi.chip(m.isManager ? 'مدير' : 'أستاذ', Colors.lightBlueAccent),
                  if (m.activeCohorts > 0) InstitutionUi.chip('${m.activeCohorts} فوج', Colors.purpleAccent),
                ]),
              ]),
            ),
            PopupMenuButton<String>(
              key: Key('member_menu_${m.id}'),
              iconColor: Colors.white70,
              onSelected: (v) {
                if (v == 'remove') _remove(m);
                if (v == 'manager' || v == 'teacher') {
                  _run(() async {
                    await widget.api.changeRole(m.id, v);
                    return 'تم تغيير الدور.';
                  });
                }
              },
              itemBuilder: (_) => [
                if (widget.isOwner && m.isActive && !m.isManager) const PopupMenuItem(value: 'manager', child: Text('تعيينه مديراً')),
                if (widget.isOwner && m.isActive && m.isManager) const PopupMenuItem(value: 'teacher', child: Text('إرجاعه أستاذاً')),
                PopupMenuItem(value: 'remove', child: Text(m.isInvited ? 'إلغاء الدعوة' : 'إزالة من المؤسسة')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
