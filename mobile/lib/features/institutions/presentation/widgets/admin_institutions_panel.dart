import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/algerian_education_constants.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import 'institution_ui.dart';

/// Administration: review language schools and academies (approve, reject, suspend,
/// reinstate) and open the owner's ID card through its short-lived signed link.
class AdminInstitutionsPanel extends StatefulWidget {
  final InstitutionRemoteDataSource api;

  const AdminInstitutionsPanel({super.key, required this.api});

  @override
  State<AdminInstitutionsPanel> createState() => _AdminInstitutionsPanelState();
}

class _AdminInstitutionsPanelState extends State<AdminInstitutionsPanel> {
  static const _filters = <String?, String>{
    'pending': 'قيد المراجعة',
    'approved': 'مقبولة',
    'rejected': 'مرفوضة',
    'suspended': 'موقوفة',
    null: 'الكل',
  };

  String? _status = 'pending';
  List<AdminInstitutionEntry> _items = const [];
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
      final items = await widget.api.fetchAdminInstitutions(status: _status);
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _decide(AdminInstitutionEntry entry, String action) async {
    final messenger = ScaffoldMessenger.of(context);
    String? reason;
    if (action == 'reject' || action == 'suspend') {
      reason = await InstitutionUi.askReason(
        context,
        title: action == 'reject' ? 'سبب رفض ${entry.profile.name}' : 'سبب إيقاف ${entry.profile.name}',
        hint: 'يصل هذا السبب إلى صاحب المؤسسة (5 أحرف على الأقل)',
      );
      if (reason == null) return;
    } else if (action == 'approve') {
      final ok = await InstitutionUi.confirm(
          context, 'قبول ${entry.profile.name}', 'هل راجعت بطاقة هوية المالك؟ بعد القبول تظهر المؤسسة للتلاميذ وتدعو أساتذتها.');
      if (!ok) return;
    }
    setState(() => _busyId = entry.profile.id);
    try {
      final msg = await widget.api.decide(entry.profile.id, action, reason: reason);
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _openIdCard(AdminInstitutionEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    // Signed links expire after 30 minutes: reload to get a fresh one before opening.
    String? url = entry.profile.idDocumentUrl;
    try {
      final fresh = await widget.api.fetchAdminInstitutions(status: entry.profile.status);
      url = fresh.where((e) => e.profile.id == entry.profile.id).firstOrNull?.profile.idDocumentUrl ?? url;
    } catch (_) {}
    if (url == null) {
      messenger.showSnackBar(const SnackBar(content: Text('لم ترسل المؤسسة بطاقة الهوية بعد.')));
      return;
    }
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text('تعذر فتح بطاقة الهوية.')));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('🏫 المدارس والأكاديميات',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
          const SizedBox(height: 4),
          const Text('راجع بطاقة هوية المالك ثم اقبل المؤسسة أو ارفضها. يمكنك إيقاف مؤسسة مقبولة ورفع الإيقاف.',
              style: InstitutionUi.muted),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _filters.entries
                .map((f) => ChoiceChip(
                      key: Key('admin_institutions_filter_${f.key ?? 'all'}'),
                      label: Text(f.value),
                      selected: _status == f.key,
                      onSelected: (_) {
                        setState(() => _status = f.key);
                        _load();
                      },
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            InstitutionUi.empty(_error!)
          else if (_items.isEmpty)
            InstitutionUi.empty('لا توجد مؤسسات في هذه القائمة.')
          else
            ..._items.map(_card),
        ],
      ),
    );
  }

  Widget _card(AdminInstitutionEntry e) {
    final p = e.profile;
    final busy = _busyId == p.id;
    final wilaya = p.wilaya == null ? null : AlgerianEducationConstants.getWilayaName(p.wilaya);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InstitutionUi.box(
        key: Key('admin_institution_${p.id}'),
        border: InstitutionUi.statusColor(p.status).withValues(alpha: 0.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(p.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
              ),
              InstitutionUi.chip(p.statusLabel, InstitutionUi.statusColor(p.status)),
            ]),
            const SizedBox(height: 4),
            Text(
              [p.typeLabel, if (wilaya != null) wilaya, if (p.city != null) p.city!].join(' • '),
              style: InstitutionUi.muted,
            ),
            Text(
              'المالك: ${e.ownerName}${e.ownerEmail != null ? ' • ${e.ownerEmail}' : ''}${e.ownerPhone != null ? ' • ${e.ownerPhone}' : ''}',
              style: InstitutionUi.muted,
            ),
            if (p.reviewNote != null) Text('ملاحظة المراجعة: ${p.reviewNote}', style: InstitutionUi.muted),
            if (p.isApproved)
              Text('أساتذة: ${p.stats.teachers} • أفواج نشطة: ${p.stats.activeCohorts} • تلاميذ: ${p.stats.students}',
                  style: InstitutionUi.muted),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                key: Key('admin_institution_id_${p.id}'),
                onPressed: p.hasIdDocument ? () => _openIdCard(e) : null,
                icon: const Icon(Icons.badge_outlined, size: 16),
                label: Text(p.hasIdDocument ? 'بطاقة الهوية' : 'لا توجد بطاقة بعد'),
              ),
              if (e.canApprove)
                FilledButton.icon(
                  key: Key('admin_institution_approve_${p.id}'),
                  onPressed: busy ? null : () => _decide(e, 'approve'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
                  icon: const Icon(Icons.check_circle_outline, size: 16),
                  label: const Text('قبول'),
                ),
              if (e.canReject)
                OutlinedButton(
                  key: Key('admin_institution_reject_${p.id}'),
                  onPressed: busy ? null : () => _decide(e, 'reject'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
                  child: const Text('رفض'),
                ),
              if (e.canSuspend)
                OutlinedButton(
                  key: Key('admin_institution_suspend_${p.id}'),
                  onPressed: busy ? null : () => _decide(e, 'suspend'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.orangeAccent),
                  child: const Text('إيقاف'),
                ),
              if (e.canReinstate)
                FilledButton(
                  key: Key('admin_institution_reinstate_${p.id}'),
                  onPressed: busy ? null : () => _decide(e, 'reinstate'),
                  child: const Text('رفع الإيقاف'),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
