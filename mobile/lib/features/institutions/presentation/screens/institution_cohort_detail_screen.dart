import 'package:flutter/material.dart';

import '../../data/institution_remote_datasource.dart';
import '../widgets/institution_ui.dart';

/// What the institution follows in one of its cohorts, read-only: the teacher, the students and
/// their subscriptions, the sessions the teacher planned (attendance, recordings), and the money.
/// The teacher keeps scheduling and running the sessions.
class InstitutionCohortDetailScreen extends StatefulWidget {
  final InstitutionRemoteDataSource api;
  final int cohortId;
  final String title;

  const InstitutionCohortDetailScreen({super.key, required this.api, required this.cohortId, required this.title});

  @override
  State<InstitutionCohortDetailScreen> createState() => _InstitutionCohortDetailScreenState();
}

class _InstitutionCohortDetailScreenState extends State<InstitutionCohortDetailScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = true;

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
      final d = await widget.api.fetchCohortDetail(widget.cohortId);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = institutionErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static List<Map<String, dynamic>> _list(Object? v) =>
      (v is List ? v : const []).whereType<Map<String, dynamic>>().toList();

  static double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  static String _date(Object? iso, {bool time = false}) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (d == null) return '-';
    String two(int n) => n.toString().padLeft(2, '0');
    final day = '${d.year}/${two(d.month)}/${two(d.day)}';
    return time ? '$day ${two(d.hour)}:${two(d.minute)}' : day;
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          backgroundColor: InstitutionUi.bg,
          appBar: AppBar(
            backgroundColor: const Color(0xFF0B1220),
            foregroundColor: Colors.white,
            title: Text(widget.title),
            actions: [IconButton(tooltip: 'تحديث', onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
            bottom: const TabBar(
              indicatorColor: InstitutionUi.accent,
              labelColor: InstitutionUi.accent,
              unselectedLabelColor: Colors.white60,
              tabs: [
                Tab(key: Key('cohort_detail_students'), text: 'التلاميذ'),
                Tab(key: Key('cohort_detail_sessions'), text: 'الحصص'),
                Tab(key: Key('cohort_detail_money'), text: 'المال'),
              ],
            ),
          ),
          body: _loading && _data == null
              ? const Center(child: CircularProgressIndicator())
              : _data == null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error ?? 'تعذر التحميل.', style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 8),
                        FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                      ]),
                    )
                  : TabBarView(children: [_students(), _sessions(), _money()]),
        ),
      ),
    );
  }

  Widget _teacherHeader() {
    final t = _data!['teacher'] as Map<String, dynamic>?;
    final contact = _data!['teacher_contact'] as Map<String, dynamic>?;
    return InstitutionUi.box(
      child: Row(children: [
        const CircleAvatar(
          backgroundColor: Color(0x332DD4BF),
          child: Icon(Icons.person_rounded, color: InstitutionUi.accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('الأستاذ: ${t?['name'] ?? '-'}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            if ((contact?['phone'] ?? contact?['email']) != null)
              Text([contact?['phone'], contact?['email']].whereType<String>().join(' • '), style: InstitutionUi.muted),
          ]),
        ),
      ]),
    );
  }

  Widget _students() {
    final students = _list(_data!['students']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        _teacherHeader(),
        const SizedBox(height: 12),
        Text('${students.length} تلميذ في الفوج',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (students.isEmpty) InstitutionUi.empty('لا تلاميذ في هذا الفوج بعد.'),
        for (final s in students)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InstitutionUi.box(
              key: Key('cohort_student_${s['id']}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text('${s['name']}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  ),
                  InstitutionUi.chip(
                    s['status'] == 'active' ? 'نشط' : '${s['status'] ?? '-'}',
                    InstitutionUi.statusColor(s['status'] == 'active' ? 'active' : 'pending'),
                  ),
                ]),
                if ((s['phone'] ?? s['email']) != null)
                  Text([s['phone'], s['email']].whereType<String>().join(' • '), style: InstitutionUi.muted),
                Text(
                  s['unlimited_sessions'] == true
                      ? 'عضو مجاني • حضر ${s['sessions_attended'] ?? 0} من الحصص'
                      : 'الحصص: ${s['sessions_attended'] ?? 0}/${s['sessions_quota'] ?? 0} • '
                  'دفع ${_num(s['price_paid_dzd']).toStringAsFixed(0)} دج • '
                  'حتى ${_date(s['ends_at'])}',
                  style: InstitutionUi.muted,
                ),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _sessions() {
    final sessions = _list(_data!['sessions']);
    final now = DateTime.now();
    String label(Map<String, dynamic> s) {
      final status = s['status']?.toString();
      if (status == 'cancelled') return 'ملغاة';
      if (status == 'ended') return 'انتهت';
      if (status == 'active') return 'مباشرة الآن';
      final at = DateTime.tryParse('${s['scheduled_at'] ?? ''}');
      return at != null && at.isAfter(now) ? 'مبرمجة' : 'فاتت';
    }

    Color color(String l) => switch (l) {
          'مبرمجة' => InstitutionUi.accent,
          'مباشرة الآن' => const Color(0xFFEF4444),
          'انتهت' => const Color(0xFF22C55E),
          _ => const Color(0xFFF59E0B),
        };

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('الأستاذ هو من يبرمج الحصص؛ تتابعها هنا مع الحضور والتسجيلات.', style: InstitutionUi.muted),
        const SizedBox(height: 6),
        if (sessions.isEmpty) InstitutionUi.empty('لم يبرمج الأستاذ حصصاً لهذا الفوج بعد.'),
        for (final s in sessions)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InstitutionUi.box(
              key: Key('cohort_session_${s['id']}'),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      [if (s['session_number'] != null) 'الحصة ${s['session_number']}', '${s['title'] ?? ''}']
                          .where((e) => e.isNotEmpty)
                          .join(' • '),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                    Text('${_date(s['scheduled_at'], time: true)} • ${s['duration_minutes'] ?? '-'} دقيقة',
                        style: InstitutionUi.muted),
                    Text('حضر ${s['attended_students'] ?? 0} تلميذ • ${s['recordings_count'] ?? 0} تسجيل',
                        style: InstitutionUi.muted),
                  ]),
                ),
                Builder(builder: (_) {
                  final l = label(s);
                  return InstitutionUi.chip(l, color(l));
                }),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _money() {
    final m = (_data!['money'] as Map<String, dynamic>?) ?? const {};
    Widget row(String label, String value, {Color color = Colors.white}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white70))),
            Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold)),
          ]),
        );
    final offers = _list(_data!['offers']);
    final free = offers.isNotEmpty && offers.every((o) => _num(o['price_dzd']) == 0);
    if (free && _num(m['payments_count']) == 0) {
      return InstitutionUi.empty('هذا الفوج مجاني: يدخله التلاميذ بطلب تقبله، ولا يدفعون شيئاً.');
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      InstitutionUi.box(
        key: const Key('cohort_money'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          row('عدد الاشتراكات المدفوعة', '${m['payments_count'] ?? 0}'),
          row('ما دفعه التلاميذ', '${_num(m['gross_amount']).toStringAsFixed(0)} دج'),
          row('عمولة المنصة', '${_num(m['platform_fee']).toStringAsFixed(0)} دج', color: Colors.white60),
          const Divider(color: Colors.white12),
          row('الصافي للمؤسسة', '${_num(m['net_amount']).toStringAsFixed(0)} دج', color: const Color(0xFF22C55E)),
        ]),
      ),
      const SizedBox(height: 10),
      const Text(
        'مال هذا الفوج يُدفع للمؤسسة، وهي التي تعطي الأستاذ نصيبه.',
        style: InstitutionUi.muted,
      ),
    ]);
  }
}
