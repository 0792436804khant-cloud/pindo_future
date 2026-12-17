import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/algerian_education_constants.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/data/datasources/auth_local_datasource.dart';
import '../../../auth/domain/entities/user.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import '../widgets/institution_cohorts_tab.dart';
import '../widgets/institution_money_tab.dart';
import '../widgets/institution_teachers_tab.dart';
import '../widgets/institution_ui.dart';

/// Home of a language school / academy owner: review status and ID card, teachers,
/// cohorts (with speaking reports), money and the public profile.
class InstitutionDashboardScreen extends StatefulWidget {
  final User user;
  final AuthController authController;
  final InstitutionRemoteDataSource? dataSource;

  const InstitutionDashboardScreen({super.key, required this.user, required this.authController, this.dataSource});

  @override
  State<InstitutionDashboardScreen> createState() => _InstitutionDashboardScreenState();
}

class _InstitutionDashboardScreenState extends State<InstitutionDashboardScreen> {
  late final InstitutionRemoteDataSource _api = widget.dataSource ??
      InstitutionRemoteDataSource(apiClient: ApiClient(), tokenProvider: () => AuthLocalDataSourceImpl().getToken());

  InstitutionProfile? _profile;
  String? _error;
  bool _loading = true;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _load();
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 5,
        child: Scaffold(
          backgroundColor: InstitutionUi.bg,
          appBar: AppBar(
            backgroundColor: const Color(0xFF0F172A),
            foregroundColor: Colors.white,
            title: Text(p?.name ?? 'لوحة المؤسسة'),
            actions: [
              IconButton(tooltip: 'تحديث', onPressed: _load, icon: const Icon(Icons.refresh)),
              IconButton(tooltip: 'خروج', onPressed: () => widget.authController.logout(), icon: const Icon(Icons.logout)),
            ],
            bottom: p == null
                ? null
                : const TabBar(
                    isScrollable: true,
                    labelColor: InstitutionUi.accent,
                    unselectedLabelColor: Colors.white60,
                    indicatorColor: InstitutionUi.accent,
                    tabs: [
                      Tab(text: 'الرئيسية', icon: Icon(Icons.home_outlined, size: 18)),
                      Tab(key: Key('tab_teachers'), text: 'الأساتذة', icon: Icon(Icons.groups_outlined, size: 18)),
                      Tab(key: Key('tab_cohorts'), text: 'الأفواج', icon: Icon(Icons.class_outlined, size: 18)),
                      Tab(key: Key('tab_money'), text: 'المال', icon: Icon(Icons.account_balance_wallet_outlined, size: 18)),
                      Tab(key: Key('tab_profile'), text: 'الملف', icon: Icon(Icons.storefront_outlined, size: 18)),
                    ],
                  ),
          ),
          body: _loading && p == null
              ? const Center(child: CircularProgressIndicator())
              : p == null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error ?? 'تعذر تحميل المؤسسة.', style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 8),
                        FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                      ]),
                    )
                  : TabBarView(children: [
                      RefreshIndicator(onRefresh: _load, child: _overview(p)),
                      p.isApproved
                          ? InstitutionTeachersTab(api: _api, onChanged: () => _load(quiet: true))
                          : _locked(p),
                      InstitutionCohortsTab(api: _api, institution: p, onChanged: () => _load(quiet: true)),
                      p.isApproved ? InstitutionMoneyTab(api: _api) : _locked(p),
                      InstitutionProfileForm(
                        api: _api,
                        profile: p,
                        onSaved: (updated) => setState(() => _profile = updated),
                      ),
                    ]),
        ),
      ),
    );
  }

  Widget _locked(InstitutionProfile p) => ListView(children: [
        InstitutionUi.empty(p.isSuspended
            ? 'المؤسسة موقوفة من الإدارة، فلا يمكن إدارة الأساتذة والمال الآن.'
            : 'يفتح هذا القسم بعد قبول الإدارة للمؤسسة.'),
      ]);

  Widget _overview(InstitutionProfile p) {
    const text = TextStyle(color: Colors.white70, height: 1.6);
    final statusColor = InstitutionUi.statusColor(p.status);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        InstitutionUi.box(
          border: statusColor.withValues(alpha: 0.4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p.typeLabel} • ${p.statusLabel}',
                key: const Key('institution_status'),
                style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            if (p.isPending && !p.hasIdDocument)
              const Text('الخطوة التالية: ارفع صورة بطاقة هوية المالك لتبدأ الإدارة مراجعة المؤسسة.', style: text),
            if (p.isPending && p.hasIdDocument) const Text('بطاقة الهوية عند الإدارة للمراجعة. سنعلمك بالنتيجة.', style: text),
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
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: [
          _stat('الأساتذة', '${p.stats.teachers}'),
          _stat('دعوات معلّقة', '${p.stats.pendingInvitations}'),
          _stat('الأفواج النشطة', '${p.stats.activeCohorts}'),
          _stat('التلاميذ', '${p.stats.students}'),
          _stat('الرصيد المتاح', '${p.stats.availableBalance.toStringAsFixed(0)} دج'),
        ]),
      ],
    );
  }

  Widget _stat(String label, String value) => Container(
        width: 150,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: InstitutionUi.card, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        ]),
      );
}

/// Public profile of the institution: name, description, wilaya, city, phone.
class InstitutionProfileForm extends StatefulWidget {
  final InstitutionRemoteDataSource api;
  final InstitutionProfile profile;
  final ValueChanged<InstitutionProfile> onSaved;

  const InstitutionProfileForm({super.key, required this.api, required this.profile, required this.onSaved});

  @override
  State<InstitutionProfileForm> createState() => _InstitutionProfileFormState();
}

class _InstitutionProfileFormState extends State<InstitutionProfileForm> {
  late final _name = TextEditingController(text: widget.profile.name);
  late final _description = TextEditingController(text: widget.profile.description);
  late final _city = TextEditingController(text: widget.profile.city);
  late final _phone = TextEditingController(text: widget.profile.phone);
  late int? _wilaya = widget.profile.wilaya;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _description, _city, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60),
        enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
        border: const OutlineInputBorder(),
        isDense: true,
      );

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_name.text.trim().length < 2) {
      messenger.showSnackBar(const SnackBar(content: Text('اكتب اسم المؤسسة.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final updated = await widget.api.updateProfile({
        'name': _name.text.trim(),
        'description': _description.text.trim().isEmpty ? null : _description.text.trim(),
        'wilaya': _wilaya,
        'city': _city.text.trim().isEmpty ? null : _city.text.trim(),
        'phone': _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      });
      widget.onSaved(updated);
      messenger.showSnackBar(const SnackBar(content: Text('تم حفظ ملف المؤسسة.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Colors.white);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('هذه المعلومات تظهر للتلاميذ في صفحة المؤسسة.', style: InstitutionUi.muted),
        const SizedBox(height: 12),
        TextField(key: const Key('profile_name'), controller: _name, style: style, decoration: _dec('اسم المؤسسة')),
        const SizedBox(height: 10),
        TextField(controller: _description, style: style, maxLines: 4, decoration: _dec('تعريف قصير')),
        const SizedBox(height: 10),
        DropdownButtonFormField<int>(
          initialValue: _wilaya,
          isExpanded: true,
          dropdownColor: const Color(0xFF1E293B),
          style: style,
          decoration: _dec('الولاية'),
          items: AlgerianEducationConstants.wilayas.entries
              .map((e) => DropdownMenuItem(value: e.key, child: Text('${e.key} - ${e.value}', overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: (v) => setState(() => _wilaya = v),
        ),
        const SizedBox(height: 10),
        TextField(controller: _city, style: style, decoration: _dec('المدينة')),
        const SizedBox(height: 10),
        TextField(controller: _phone, style: style, keyboardType: TextInputType.phone, decoration: _dec('هاتف المؤسسة')),
        const SizedBox(height: 14),
        FilledButton(
          key: const Key('profile_save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
        ),
      ],
    );
  }
}
