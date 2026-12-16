import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../auth/data/datasources/auth_local_datasource.dart';
import '../../../auth/domain/entities/user.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';

/// Home of a language school / academy owner: review status, ID card and numbers.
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final p = await _api.fetchInstitution();
      if (mounted) setState(() => _profile = p);
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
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
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e))));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF070B14),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
          title: Text(_profile?.name ?? 'لوحة المؤسسة'),
          actions: [
            IconButton(tooltip: 'تحديث', onPressed: _load, icon: const Icon(Icons.refresh)),
            IconButton(tooltip: 'خروج', onPressed: () => widget.authController.logout(), icon: const Icon(Icons.logout)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!, style: const TextStyle(color: Colors.white70)))
                : RefreshIndicator(onRefresh: _load, child: _body(_profile!)),
      ),
    );
  }

  Widget _body(InstitutionProfile p) {
    final statusColor = p.isApproved
        ? const Color(0xFF22C55E)
        : p.isRejected || p.isSuspended
            ? const Color(0xFFEF4444)
            : const Color(0xFFF59E0B);
    const text = TextStyle(color: Colors.white70, height: 1.6);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: const Color(0xFF111827),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${p.typeLabel} • ${p.statusLabel}',
                  key: const Key('institution_status'),
                  style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              if (p.isPending && !p.hasIdDocument)
                Text('ارفع صورة بطاقة هوية المالك لتبدأ الإدارة مراجعة المؤسسة.', style: text),
              if (p.isPending && p.hasIdDocument) Text('بطاقة الهوية عند الإدارة للمراجعة. سنعلمك بالنتيجة.', style: text),
              if (p.isRejected) Text('رُفض الطلب: ${p.reviewNote ?? ''}\nيمكنك إرسال بطاقة جديدة.', style: text),
              if (p.isSuspended) Text('المؤسسة موقوفة من الإدارة: ${p.reviewNote ?? ''}', style: text),
              if (p.isApproved) Text('المؤسسة مقبولة. ادعُ أساتذتك وافتح أفواجك.', style: text),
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
        decoration: BoxDecoration(color: const Color(0xFF111827), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        ]),
      );
}
