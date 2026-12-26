import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/institutions/data/institution_remote_datasource.dart' show institutionErrorMessage;

/// The secret code a guardian needs, and the guardians who follow this student. The student can
/// remove one they do not know; the code then changes so that person cannot come back with it.
class GuardiansCard extends StatefulWidget {
  final String? initialCode;

  /// Replaces the server in tests: `GET` lists the guardians, `DELETE` removes [guardianId].
  final Future<Map<String, dynamic>> Function(String method, int? guardianId)? request;

  const GuardiansCard({super.key, this.initialCode, this.request});

  @override
  State<GuardiansCard> createState() => _GuardiansCardState();
}

class _GuardiansCardState extends State<GuardiansCard> {
  static const Color _cyan = Color(0xFF00E5FF);

  late String? _code = widget.initialCode;
  List<Map<String, dynamic>> _guardians = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _run('GET', null);
  }

  @override
  void didUpdateWidget(GuardiansCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCode != oldWidget.initialCode && widget.initialCode != null) _code = widget.initialCode;
  }

  Future<Map<String, dynamic>> _send(String method, int? guardianId) async {
    if (widget.request != null) return widget.request!(method, guardianId);
    final token = await AuthLocalDataSourceImpl().getToken();
    if (token == null || token.isEmpty) return const {};
    final api = ApiClient();
    final response = method == 'DELETE'
        ? await api.delete('/student/guardians/$guardianId', token: token)
        : await api.get('/student/guardians', token: token);
    return (response as Map<String, dynamic>?)?['data'] as Map<String, dynamic>? ?? const {};
  }

  Future<void> _run(String method, int? guardianId) async {
    setState(() => _busy = true);
    try {
      final data = await _send(method, guardianId);
      if (!mounted) return;
      setState(() {
        _code = data['guardian_link_code']?.toString() ?? _code;
        _guardians = (data['guardians'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();
      });
      if (method == 'DELETE') _tell('تم حذف الولي وتغيير رمز الربط.');
    } catch (e) {
      if (mounted && method == 'DELETE') _tell(institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _tell(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _confirmRemoval(Map<String, dynamic> guardian) async {
    final id = (guardian['id'] as num?)?.toInt();
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: Text('حذف ${guardian['name']}؟', style: const TextStyle(color: Colors.white, fontSize: 15)),
        content: const Text(
          'لن يرى حضورك واشتراكاتك بعد الآن، وسيتغير رمز الربط.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('حذف الولي', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _run('DELETE', id);
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _cyan.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.family_restroom, color: _cyan, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('رمز ربط ولي الأمر (سري):', style: TextStyle(color: Colors.white70, fontSize: 11)),
                    const SizedBox(height: 2),
                    Text(
                      code == null || code.isEmpty ? 'يظهر عند الاتصال بالإنترنت' : code,
                      textDirection: code == null || code.isEmpty ? null : TextDirection.ltr,
                      style: const TextStyle(color: _cyan, fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              if (code != null && code.isNotEmpty)
                IconButton(
                  tooltip: 'نسخ',
                  icon: const Icon(Icons.copy, color: _cyan, size: 16),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    _tell('تم نسخ الرمز. أعطه لوليك فقط.');
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'من يملك هذا الرمز يرى حضورك واشتراكاتك. لا تعطه إلا لوليك.',
            style: TextStyle(color: Colors.white54, fontSize: 10.5, height: 1.4),
          ),
          if (_guardians.isNotEmpty) ...[
            const Divider(color: Colors.white12, height: 18),
            const Text('أوليائي', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
            for (final g in _guardians)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [g['name'], g['relationship']].where((v) => v != null && '$v'.isNotEmpty).join(' • '),
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _confirmRemoval(g),
                    child: const Text('حذف', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}
