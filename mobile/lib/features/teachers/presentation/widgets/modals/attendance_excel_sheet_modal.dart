import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';

class AttendanceExcelSheetModal extends StatefulWidget {
  final int cohortId;
  final String cohortName;
  final VoidCallback? onSessionsChanged;

  const AttendanceExcelSheetModal({
    super.key,
    required this.cohortId,
    required this.cohortName,
    this.onSessionsChanged,
  });

  static void show(
    BuildContext context, {
    required int cohortId,
    required String cohortName,
    VoidCallback? onSessionsChanged,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AttendanceExcelSheetModal(
        cohortId: cohortId,
        cohortName: cohortName,
        onSessionsChanged: onSessionsChanged,
      ),
    );
  }

  @override
  State<AttendanceExcelSheetModal> createState() => _AttendanceExcelSheetModalState();
}

class _AttendanceExcelSheetModalState extends State<AttendanceExcelSheetModal> {
  final ApiClient _apiClient = ApiClient();

  late List<Map<String, String>> _monthOptions;
  String _selectedMonthKey = 'all';

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isTableView = true; // Default: Excel Grid Table matching structured register
  String? _error;

  int _includedSessionsCount = 8;
  bool _extraSessionsIsPaid = false;
  double _extraSessionPriceDzd = 0;

  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _sessions = [];
  Map<String, String> _recordsMap = {};
  final Set<String> _dirtyKeys = {};

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);

  static const Map<int, String> _arabicMonthNames = {
    1: 'جانفي',
    2: 'فيفري',
    3: 'مارس',
    4: 'أفريل',
    5: 'ماي',
    6: 'جوان',
    7: 'جويلية',
    8: 'أوت',
    9: 'سبتمبر',
    10: 'أكتوبر',
    11: 'نوفمبر',
    12: 'ديسمبر',
  };

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _monthOptions = [
      {'key': 'all', 'label': 'كل الحصص (مرتبة زمنياً)'},
      ...List.generate(6, (idx) {
        final dt = DateTime(now.year, now.month - 1 + idx, 1);
        final key = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
        final label = '${_arabicMonthNames[dt.month] ?? dt.month} ${dt.year}';
        return {'key': key, 'label': label};
      }),
    ];
    _loadAttendance();
  }

  Future<void> _loadAttendance() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      final response = await _apiClient.get(
        '/teacher/cohorts/${widget.cohortId}/attendance?month=$_selectedMonthKey',
        token: token,
      );

      final data = (response is Map<String, dynamic> ? response['data'] : null) as Map<String, dynamic>? ?? {};
      final quotaMap = data['cohort_quota'] is Map
          ? Map<String, dynamic>.from(data['cohort_quota'] as Map)
          : <String, dynamic>{};

      final rawStudents = (data['students'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final rawSessions = (data['sessions'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList()
        ..sort((a, b) {
          final da = DateTime.tryParse(a['scheduled_at']?.toString() ?? '') ??
              DateTime.tryParse(a['session_date']?.toString() ?? '') ??
              DateTime(2099);
          final db = DateTime.tryParse(b['scheduled_at']?.toString() ?? '') ??
              DateTime.tryParse(b['session_date']?.toString() ?? '') ??
              DateTime(2099);
          return da.compareTo(db);
        });

      final rawRecords = data['records'] is Map ? Map<String, dynamic>.from(data['records'] as Map) : {};
      final parsedRecords = <String, String>{};
      rawRecords.forEach((k, v) {
        parsedRecords[k.toString()] = v.toString();
      });

      if (mounted) {
        setState(() {
          _includedSessionsCount = (quotaMap['included_sessions_count'] is num)
              ? (quotaMap['included_sessions_count'] as num).toInt().clamp(1, 100)
              : 8;
          _extraSessionsIsPaid = quotaMap['extra_sessions_is_paid'] == true || quotaMap['extra_sessions_is_paid'] == 1;
          _extraSessionPriceDzd = (quotaMap['extra_session_price_dzd'] is num)
              ? (quotaMap['extra_session_price_dzd'] as num).toDouble()
              : 0.0;
          _students = rawStudents;
          _sessions = rawSessions;
          _recordsMap = parsedRecords;
          _dirtyKeys.clear();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'تعذر تحميل سجل الحضور: $e';
        });
      }
    }
  }

  void _cycleStatus(int studentId, int sessionId) {
    const statuses = ['P', 'L', 'A', 'E'];
    final key = '${studentId}_$sessionId';
    final current = _recordsMap[key] ?? 'P';
    final nextIndex = (statuses.indexOf(current) + 1) % statuses.length;

    setState(() {
      _recordsMap[key] = statuses[nextIndex];
      _dirtyKeys.add(key);
    });
  }

  Future<void> _saveChanges({bool closeAfter = false}) async {
    if (_dirtyKeys.isEmpty && closeAfter) {
      Navigator.of(context).pop();
      return;
    }

    if (_dirtyKeys.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لا توجد تعديلات جديدة للحفظ.'),
          backgroundColor: Color(0xFF0F172A),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      final payloadRecords = _dirtyKeys.map((key) {
        final parts = key.split('_');
        return {
          'student_id': int.parse(parts[0]),
          'session_id': int.parse(parts[1]),
          'status': _recordsMap[key] ?? 'P',
        };
      }).toList();

      await _apiClient.post(
        '/teacher/cohorts/${widget.cohortId}/attendance/records',
        body: {'records': payloadRecords},
        token: token,
      );

      if (mounted) {
        setState(() {
          _dirtyKeys.clear();
          _isSaving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم حفظ سجل الحضور في قاعدة البيانات بنجاح ✅'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
        if (closeAfter) {
          Navigator.of(context).pop();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل حفظ الحضور: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _showAddSessionDialog({String? initialLabel}) async {
    final now = DateTime.now();
    DateTime pickedDate = now.add(const Duration(days: 1));
    TimeOfDay pickedTime = const TimeOfDay(hour: 18, minute: 0);
    String selectedCategory = 'regular';
    final labelCtrl = TextEditingController(text: initialLabel ?? 'الحصة ${_sessions.length + 1}');
    final extraPriceCtrl = TextEditingController(
      text: _extraSessionPriceDzd > 0 ? _extraSessionPriceDzd.toStringAsFixed(0) : '500',
    );
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setDlgState) => AlertDialog(
            backgroundColor: const Color(0xFF0F172A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: _brightCyan.withValues(alpha: 0.4)),
            ),
            title: const Row(
              children: [
                Icon(Icons.add_task_rounded, color: _brightCyan, size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'إضافة حصة جديدة (تربط تلقائياً بالرزنامة) 📅',
                    style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('عنوان الحصة / الدرس:', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: labelCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'مثال: درس 5 — الميكانيك',
                      hintStyle: const TextStyle(color: Colors.white30),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('تاريخ وتوقيت الحصة (ترتب تلقائياً حسب الزمن):',
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate: pickedDate,
                              firstDate: now.subtract(const Duration(days: 30)),
                              lastDate: now.add(const Duration(days: 180)),
                            );
                            if (d != null) setDlgState(() => pickedDate = d);
                          },
                          icon: const Icon(Icons.calendar_today, size: 15, color: _brightCyan),
                          label: Text(
                            '${pickedDate.year}-${pickedDate.month.toString().padLeft(2, '0')}-${pickedDate.day.toString().padLeft(2, '0')}',
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Colors.white24),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final t = await showTimePicker(context: ctx, initialTime: pickedTime);
                            if (t != null) setDlgState(() => pickedTime = t);
                          },
                          icon: const Icon(Icons.access_time, size: 15, color: _brightCyan),
                          label: Text(
                            '${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}',
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Colors.white24),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('نوع الحصة ضمن الاشتراك:', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: selectedCategory,
                        isExpanded: true,
                        dropdownColor: const Color(0xFF0F172A),
                        style: const TextStyle(color: Colors.white, fontSize: 12.5),
                        items: const [
                          DropdownMenuItem(value: 'regular', child: Text('حصة أساسية ضمن رصيد الاشتراك')),
                          DropdownMenuItem(value: 'extra_free', child: Text('حصة إضافية مجانية للمشتركين 🎁')),
                          DropdownMenuItem(value: 'extra_paid', child: Text('حصة إضافية مدفوعة الأجر 💳')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDlgState(() => selectedCategory = v);
                        },
                      ),
                    ),
                  ),
                  if (selectedCategory == 'extra_paid') ...[
                    const SizedBox(height: 10),
                    const Text('سعر الحصة الإضافية (دج):', style: TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: extraPriceCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(color: Colors.amber, fontSize: 13),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.06),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء', style: TextStyle(color: Colors.white60)),
              ),
              ElevatedButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        if (labelCtrl.text.trim().isEmpty) return;
                        setDlgState(() => saving = true);
                        try {
                          final token = await AuthLocalDataSourceImpl().getToken();
                          final dateStr =
                              '${pickedDate.year}-${pickedDate.month.toString().padLeft(2, '0')}-${pickedDate.day.toString().padLeft(2, '0')}';
                          final timeStr =
                              '${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}';

                          final localScheduled = DateTime(
                            pickedDate.year,
                            pickedDate.month,
                            pickedDate.day,
                            pickedTime.hour,
                            pickedTime.minute,
                          );
                          await _apiClient.post(
                            '/teacher/cohorts/${widget.cohortId}/attendance/sessions',
                            body: {
                              'label': labelCtrl.text.trim(),
                              'session_date': dateStr,
                              'session_time': timeStr,
                              'scheduled_at': localScheduled.toUtc().toIso8601String(),
                              'timezone_offset_minutes': localScheduled.timeZoneOffset.inMinutes,
                              'session_category': selectedCategory,
                              if (selectedCategory == 'extra_paid')
                                'extra_price_dzd': double.tryParse(extraPriceCtrl.text.trim()) ?? 0.0,
                            },
                            token: token,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          await _loadAttendance();
                          widget.onSessionsChanged?.call();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('تمت إضافة الحصة وترتيبها زمنياً وإرسال الإشعار للتلاميذ ✅'),
                                backgroundColor: Color(0xFF10B981),
                              ),
                            );
                          }
                        } catch (e) {
                          setDlgState(() => saving = false);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('تعذر إضافة الحصة: $e'), backgroundColor: Colors.redAccent),
                            );
                          }
                        }
                      },
                style: ElevatedButton.styleFrom(backgroundColor: _brightCyan, foregroundColor: Colors.black),
                icon: saving
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check, size: 17),
                label: const Text('إضافة وإشعار التلاميذ', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deleteSession(int sessionId, String label) async {
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      await _apiClient.delete(
        '/teacher/cohorts/${widget.cohortId}/attendance/sessions/$sessionId',
        token: token,
      );
      await _loadAttendance();
      widget.onSessionsChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم حذف الحصة «$label».'), backgroundColor: const Color(0xFF0F172A)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حذف الحصة: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  double _calculateAttendanceRate(int studentId) {
    if (_sessions.isEmpty) return 100.0;
    int attended = 0;
    for (final s in _sessions) {
      final sId = s['id'] as int;
      final status = _recordsMap['${studentId}_$sId'] ?? 'P';
      if (status == 'P' || status == 'L' || status == 'E') attended++;
    }
    return (attended / _sessions.length) * 100;
  }

  void _copyCsvExport() {
    if (_students.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لا توجد بيانات طلاب للتصدير حالياً.'),
          backgroundColor: Color(0xFF0F172A),
        ),
      );
      return;
    }

    final headers = ['الرقم', 'اسم التلميذ', 'الحصص المدفوعة', ..._sessions.map((s) => s['label'].toString()), 'نسبة الالتزام'];
    final lines = <String>[headers.join(',')];
    for (var i = 0; i < _students.length; i++) {
      final st = _students[i];
      final stId = st['student_id'] as int;
      final cells = _sessions.map((s) => _recordsMap['${stId}_${s['id']}'] ?? 'P').toList();
      final rate = '${_calculateAttendanceRate(stId).toStringAsFixed(0)}%';
      lines.add(['${i + 1}', st['name'].toString(), '${st['sessions_attended']}/${st['sessions_quota']}', ...cells, rate].join(','));
    }

    Clipboard.setData(ClipboardData(text: lines.join('\n')));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم نسخ جدول الحضور الحقيقي (CSV / Excel) إلى الحافظة بنجاح ✅'),
        backgroundColor: Color(0xFF10B981),
      ),
    );
  }

  List<Map<String, dynamic>> get _regularSessions =>
      _sessions.where((s) => (s['session_category'] ?? 'regular') == 'regular').toList();

  List<Map<String, dynamic>> get _extraSessions =>
      _sessions.where((s) => (s['session_category'] ?? 'regular') != 'regular').toList();

  String _cycleLabel(Map<String, dynamic> s) {
    final category = s['session_category']?.toString() ?? 'regular';
    if (category == 'extra_free') return 'إضافية مجانية';
    if (category == 'extra_paid') {
      final price = (s['extra_price_dzd'] is num) ? (s['extra_price_dzd'] as num).toInt() : 0;
      return price > 0 ? 'إضافية ($price دج)' : 'إضافية مدفوعة';
    }
    final cycle = s['cycle_index'] is num ? (s['cycle_index'] as num).toInt() : 1;
    return 'الدورة $cycle';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.92,
        ),
        decoration: const BoxDecoration(
          color: Color(0xFF0F172A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: Colors.white24, width: 1.2)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 12),

            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.fact_check_rounded, color: Color(0xFF10B981), size: 22),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'سجل الحضور الفعلي وتحديد الحصص',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.cohortName} • ${_students.length} تلميذ حقيقي • الدورة: $_includedSessionsCount حصص',
                        style: const TextStyle(fontSize: 11.5, color: _brightCyan, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedMonthKey,
                      dropdownColor: const Color(0xFF0F172A),
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                      icon: const Icon(Icons.arrow_drop_down, color: _brightCyan, size: 18),
                      items: _monthOptions
                          .map((m) => DropdownMenuItem(value: m['key'], child: Text(m['label']!)))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedMonthKey = val);
                          _loadAttendance();
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Controls bar: Legend + View toggle (List vs Excel Table) + Quick Add Session button
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _buildLegendItem('🟢 حاضر', Colors.green),
                    _buildLegendItem('🟡 متأخر', Colors.amber),
                    _buildLegendItem('🔴 غائب', Colors.redAccent),
                    _buildLegendItem('⚪ مبرر', Colors.white70),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _isTableView = !_isTableView),
                      icon: Icon(
                        _isTableView ? Icons.view_list_rounded : Icons.table_chart_rounded,
                        size: 15,
                        color: _brightCyan,
                      ),
                      label: Text(
                        _isTableView ? 'عرض البطاقات' : 'جدول Excel',
                        style: const TextStyle(fontSize: 11, color: Colors.white),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: _brightCyan.withValues(alpha: 0.45)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _showAddSessionDialog,
                      icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                      label: const Text('إضافة حصة +', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _electricPurple,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ],
                ),
              ],
            ),

            // Chronologically ordered sessions strip (shows tomorrow's "درس 5" + cycle tags)
            if (_sessions.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _sessions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final s = _sessions[idx];
                    final isExtra = (s['session_category'] ?? 'regular') != 'regular';
                    final badgeColor = isExtra ? Colors.amber : _brightCyan;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${s['label']} (${_cycleLabel(s)})',
                                style: TextStyle(color: badgeColor, fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                '${s['session_date']} • ${s['time_formatted'] ?? '18:00'}',
                                style: const TextStyle(color: Colors.white60, fontSize: 9.5),
                              ),
                            ],
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: () => _deleteSession(s['id'] as int, s['label'].toString()),
                            child: const Icon(Icons.close_rounded, color: Colors.redAccent, size: 15),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Body
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: _brightCyan))
                  : _error != null
                      ? Center(child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)))
                      : _students.isEmpty
                          ? _buildNoStudentsState()
                          : (_isTableView
                              ? _buildExcelTableView()
                              : (_sessions.isEmpty ? _buildNoSessionsYetState() : _buildSegmentedRosterListView())),
            ),

            const SizedBox(height: 12),

            // Footer Actions
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _copyCsvExport,
                    icon: const Icon(Icons.download_rounded, size: 18, color: Colors.white),
                    label: const Text('تصدير كـ Excel / CSV', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : () => _saveChanges(closeAfter: true),
                    icon: _isSaving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      _dirtyKeys.isNotEmpty ? 'حفظ التعديلات (${_dirtyKeys.length})' : 'إغلاق وحفظ',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _brightCyan,
                      foregroundColor: const Color(0xFF0F172A),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoStudentsState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.group_off_rounded, color: Colors.white.withValues(alpha: 0.25), size: 52),
          const SizedBox(height: 12),
          const Text(
            'لا يوجد أي تلميذ مسجل في هذا الفوج حالياً (0)',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text(
            'بمجرد انضمام تلميذ فعلي أو تفعيل اشتراكه، سيظهر في القائمة مرقماً (1، 2، 3...) ومقسماً حسب عدد الحصص المدفوعة.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildNoSessionsYetState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'يوجد ${_students.length} تلميذ مسجل في الفوج. أضف أول حصة أو جدولها في الرزنامة وستظهر مرتبة تلقائياً.',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _showAddSessionDialog,
            icon: const Icon(Icons.add_rounded),
            label: const Text('إضافة أول حصة الآن'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _brightCyan,
              foregroundColor: Colors.black,
            ),
          ),
        ],
      ),
    );
  }

  /// Real Student Roster List View divided clearly into Paid Session Cycles (e.g. Cycle 1: 1..8, Cycle 2: 9..16) + Extra Sessions
  Widget _buildSegmentedRosterListView() {
    final regular = _regularSessions;
    final extra = _extraSessions;
    final totalCycles = regular.isEmpty ? 0 : ((regular.length - 1) ~/ _includedSessionsCount) + 1;

    return ListView.separated(
      itemCount: _students.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, studentIdx) {
        final student = _students[studentIdx];
        final studentId = student['student_id'] as int;
        final studentName = student['name'].toString();
        final quota = student['sessions_quota'] is num ? (student['sessions_quota'] as num).toInt() : _includedSessionsCount;
        final attendedCount = student['sessions_attended'] is num ? (student['sessions_attended'] as num).toInt() : 0;
        final rate = _calculateAttendanceRate(studentId);
        final unlimited = student['unlimited_sessions'] == true;
        final quotaExhausted = !unlimited && attendedCount >= quota;

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: quotaExhausted ? Colors.amber.withValues(alpha: 0.45) : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Student Row Header (Real number + Real name + Paid Quota progress + Rate)
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _electricPurple.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _brightCyan.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      '${studentIdx + 1}',
                      style: const TextStyle(color: _brightCyan, fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          studentName,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          unlimited
                              ? 'فوج مجاني • حضر $attendedCount'
                              : quotaExhausted
                              ? 'استهلك الرصيد ($attendedCount / $quota حصص) • يحتاج تجديد'
                              : 'رصيد الاشتراك: $attendedCount / $quota حصص مدفوعة',
                          style: TextStyle(
                            color: quotaExhausted ? Colors.amberAccent : const Color(0xFF34D399),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: rate >= 80 ? Colors.green.withValues(alpha: 0.15) : Colors.orange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${rate.toStringAsFixed(0)}%',
                      style: TextStyle(
                        color: rate >= 80 ? const Color(0xFF10B981) : Colors.orangeAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Divided Cycles according to Teacher's Paid Session Count (_includedSessionsCount)
              for (int cycle = 0; cycle < totalCycles; cycle++) ...[
                Builder(
                  builder: (_) {
                    final startIdx = cycle * _includedSessionsCount;
                    final endIdx = (startIdx + _includedSessionsCount).clamp(0, regular.length);
                    final cycleSessions = regular.sublist(startIdx, endIdx);
                    final cycleStartNum = startIdx + 1;
                    final cycleEndNum = startIdx + _includedSessionsCount;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'الدورة ${cycle + 1} (من الحصة $cycleStartNum إلى $cycleEndNum):',
                            style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: List.generate(cycleSessions.length, (i) {
                            final globalSessionNum = startIdx + i + 1;
                            final s = cycleSessions[i];
                            final sessionId = s['id'] as int;
                            final status = _recordsMap['${studentId}_$sessionId'] ?? 'P';
                            final beyondStudentQuota = !unlimited && globalSessionNum > quota;

                            return InkWell(
                              onTap: () => _cycleStatus(studentId, sessionId),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _getStatusBg(status),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: beyondStudentQuota ? Colors.amber.withValues(alpha: 0.5) : Colors.white12,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(_getStatusSymbol(status), style: const TextStyle(fontSize: 13)),
                                    const SizedBox(width: 6),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'ح$globalSessionNum • ${s['label']}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '${s['session_date']} • ${s['time_formatted'] ?? '18:00'}',
                                          style: const TextStyle(color: Colors.white60, fontSize: 9.5),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ),
                        if (cycle + 1 < totalCycles) const SizedBox(height: 10),
                      ],
                    );
                  },
                ),
              ],

              // Extra sessions group (Free or Paid)
              if (extra.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _extraSessionsIsPaid
                      ? 'حصص إضافية مدفوعة (${_extraSessionPriceDzd.toStringAsFixed(0)} دج):'
                      : 'حصص إضافية مجانية للمشتركين:',
                  style: const TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: extra.map((s) {
                    final sessionId = s['id'] as int;
                    final status = _recordsMap['${studentId}_$sessionId'] ?? 'P';
                    return InkWell(
                      onTap: () => _cycleStatus(studentId, sessionId),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _getStatusBg(status),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_getStatusSymbol(status), style: const TextStyle(fontSize: 13)),
                            const SizedBox(width: 6),
                            Text(
                              '${s['label']} (${s['session_date']} • ${s['time_formatted'] ?? '18:00'})',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildExcelTableView() {
    // Build ordered column slots: all scheduled regular sessions + remaining paid slots up to full cycle(s), then extra sessions
    final regular = _regularSessions;
    final extra = _extraSessions;
    final totalRegularCycles = regular.isEmpty ? 1 : ((regular.length - 1) ~/ _includedSessionsCount) + 1;
    final totalRegularSlots = totalRegularCycles * _includedSessionsCount;

    final List<Map<String, dynamic>> columnsMeta = [];
    for (int i = 0; i < totalRegularSlots; i++) {
      if (i < regular.length) {
        columnsMeta.add({
          'isScheduled': true,
          'slotNumber': i + 1,
          'cycleIndex': (i ~/ _includedSessionsCount) + 1,
          'session': regular[i],
        });
      } else {
        columnsMeta.add({
          'isScheduled': false,
          'slotNumber': i + 1,
          'cycleIndex': (i ~/ _includedSessionsCount) + 1,
          'session': null,
        });
      }
    }
    for (final ex in extra) {
      columnsMeta.add({
        'isScheduled': true,
        'slotNumber': null,
        'cycleIndex': null,
        'session': ex,
      });
    }

    int countAbsencesForSession(int sessionId) {
      int absent = 0;
      for (final st in _students) {
        final sId = st['student_id'] as int;
        if (_recordsMap['${sId}_$sessionId'] == 'A') absent++;
      }
      return absent;
    }

    int countAbsencesForStudent(int studentId) {
      int absent = 0;
      for (final s in _sessions) {
        final sId = s['id'] as int;
        if (_recordsMap['${studentId}_$sId'] == 'A') absent++;
      }
      return absent;
    }

    final int grandTotalAbsences = _students.fold<int>(
      0,
      (sum, st) => sum + countAbsencesForStudent(st['student_id'] as int),
    );

    final Map<int, TableColumnWidth> colWidths = {
      0: const FixedColumnWidth(44), // #
      1: const FixedColumnWidth(165), // اسم الطالب
    };
    for (int c = 0; c < columnsMeta.length; c++) {
      colWidths[2 + c] = const FixedColumnWidth(96);
    }
    colWidths[2 + columnsMeta.length] = const FixedColumnWidth(72); // الغيابات
    colWidths[3 + columnsMeta.length] = const FixedColumnWidth(84); // الالتزام
    colWidths[4 + columnsMeta.length] = const FixedColumnWidth(115); // ملاحظات

    Widget excelCell({
      required Widget child,
      Color? bg,
      EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      Alignment alignment = Alignment.center,
    }) {
      return Container(
        color: bg,
        padding: padding,
        alignment: alignment,
        child: child,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF090F1E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white24),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SingleChildScrollView(
          scrollDirection: Axis.vertical,
          child: Table(
            columnWidths: colWidths,
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: TableBorder.all(color: Colors.white.withValues(alpha: 0.16), width: 1),
            children: [
              // Row 1: Summary Row — "عدد الغائبين" per session & total (matches Excel sheet structure)
              TableRow(
                decoration: BoxDecoration(color: const Color(0xFF10B981).withValues(alpha: 0.16)),
                children: [
                  excelCell(
                    child: const Text('∑', style: TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                  excelCell(
                    alignment: Alignment.centerRight,
                    child: const Text(
                      'عدد الغائبين',
                      style: TextStyle(color: Color(0xFF6EE7B7), fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                  ),
                  ...columnsMeta.map((meta) {
                    final s = meta['session'] as Map<String, dynamic>?;
                    if (s == null) {
                      return excelCell(
                        child: const Text('—', style: TextStyle(color: Colors.white30, fontSize: 11)),
                      );
                    }
                    final absentCount = countAbsencesForSession(s['id'] as int);
                    final isHigh = absentCount >= 3;
                    return excelCell(
                      bg: isHigh ? Colors.red.withValues(alpha: 0.28) : null,
                      child: Text(
                        '$absentCount',
                        style: TextStyle(
                          color: isHigh ? const Color(0xFFFCA5A5) : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    );
                  }),
                  excelCell(
                    bg: grandTotalAbsences > 0 ? const Color(0xFF0F766E).withValues(alpha: 0.5) : null,
                    child: Text(
                      '$grandTotalAbsences',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  excelCell(
                    child: Text(
                      '${_students.length} تلميذ',
                      style: const TextStyle(color: _brightCyan, fontWeight: FontWeight.bold, fontSize: 11),
                    ),
                  ),
                  excelCell(
                    child: Text(
                      'دورة $_includedSessionsCount حصص',
                      style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),

              // Row 2: Column Headers (اسم الطالب + Paid Session Columns 1..N sorted chronologically + الغيابات + ملاحظات)
              TableRow(
                decoration: BoxDecoration(color: const Color(0xFF0E4D64).withValues(alpha: 0.72)),
                children: [
                  excelCell(
                    child: const Text('#', style: TextStyle(color: _brightCyan, fontWeight: FontWeight.bold, fontSize: 12.5)),
                  ),
                  excelCell(
                    alignment: Alignment.centerRight,
                    child: const Text('اسم الطالب', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                  ...columnsMeta.map((meta) {
                    final s = meta['session'] as Map<String, dynamic>?;
                    final slotNum = meta['slotNumber'] as int?;
                    final cycleIndex = meta['cycleIndex'] as int?;
                    if (s == null) {
                      return InkWell(
                        onTap: () => _showAddSessionDialog(initialLabel: 'الحصة $slotNum'),
                        child: excelCell(
                          bg: Colors.white.withValues(alpha: 0.04),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'حصة $slotNum',
                                style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 11),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '+ تعيين (دورة $cycleIndex)',
                                style: const TextStyle(color: _brightCyan, fontSize: 9.5),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final isExtra = (s['session_category'] ?? 'regular') != 'regular';
                    final titleColor = isExtra ? Colors.amberAccent : _brightCyan;
                    return excelCell(
                      bg: isExtra ? Colors.amber.withValues(alpha: 0.10) : null,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text(
                                  slotNum != null ? 'ح$slotNum • ${s['label']}' : s['label'].toString(),
                                  style: TextStyle(color: titleColor, fontWeight: FontWeight.bold, fontSize: 10.5),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              InkWell(
                                onTap: () => _deleteSession(s['id'] as int, s['label'].toString()),
                                child: const Icon(Icons.close, size: 13, color: Colors.redAccent),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s['session_date']}',
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${s['time_formatted'] ?? '18:00'} • ${_cycleLabel(s)}',
                            style: const TextStyle(color: Colors.white70, fontSize: 9),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    );
                  }),
                  excelCell(
                    child: const Text('الغيابات', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                  excelCell(
                    child: const Text('الالتزام', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                  excelCell(
                    child: const Text('ملاحظات', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ],
              ),

              // Student Data Rows (real students 1..N)
              ...List.generate(_students.length, (studentIdx) {
                final student = _students[studentIdx];
                final studentId = student['student_id'] as int;
                final studentName = student['name'].toString();
                final quota = student['sessions_quota'] is num
                    ? (student['sessions_quota'] as num).toInt()
                    : _includedSessionsCount;
                final attended = student['sessions_attended'] is num
                    ? (student['sessions_attended'] as num).toInt()
                    : 0;
                final absences = countAbsencesForStudent(studentId);
                final rate = _calculateAttendanceRate(studentId);
                final hasWarning = absences >= 3;
                final unlimited = student['unlimited_sessions'] == true;
                final quotaExhausted = !unlimited && attended >= quota;
                final rowTint = studentIdx.isEven
                    ? Colors.white.withValues(alpha: 0.02)
                    : const Color(0xFF0F172A).withValues(alpha: 0.7);

                String noteText = 'مواظب ✅';
                Color noteColor = const Color(0xFF34D399);
                Color? noteBg;
                if (hasWarning) {
                  noteText = 'إنذار ⚠️';
                  noteColor = const Color(0xFFFCA5A5);
                  noteBg = Colors.red.withValues(alpha: 0.22);
                } else if (quotaExhausted) {
                  noteText = 'يحتاج تجديد';
                  noteColor = Colors.amberAccent;
                  noteBg = Colors.amber.withValues(alpha: 0.16);
                }

                return TableRow(
                  decoration: BoxDecoration(color: rowTint),
                  children: [
                    excelCell(
                      child: Text(
                        '${studentIdx + 1}',
                        style: const TextStyle(color: _brightCyan, fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                    ),
                    excelCell(
                      alignment: Alignment.centerRight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            studentName,
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            unlimited ? 'فوج مجاني • حضر $attended' : 'الرصيد: $attended / $quota حصص',
                            style: TextStyle(
                              color: quotaExhausted ? Colors.amberAccent : const Color(0xFF6EE7B7),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ...columnsMeta.map((meta) {
                      final s = meta['session'] as Map<String, dynamic>?;
                      final slotNum = meta['slotNumber'] as int?;
                      if (s == null) {
                        return InkWell(
                          onTap: () => _showAddSessionDialog(initialLabel: 'الحصة $slotNum'),
                          child: excelCell(
                            child: const Text('—', style: TextStyle(color: Colors.white24, fontSize: 13)),
                          ),
                        );
                      }

                      final sessionId = s['id'] as int;
                      final status = _recordsMap['${studentId}_$sessionId'] ?? 'P';
                      final statusText = status == 'A' ? '0 🔴' : _getStatusSymbol(status);
                      return InkWell(
                        onTap: () => _cycleStatus(studentId, sessionId),
                        child: excelCell(
                          bg: _getStatusBg(status),
                          child: Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: status == 'A' ? const Color(0xFFFCA5A5) : Colors.white,
                            ),
                          ),
                        ),
                      );
                    }),
                    excelCell(
                      bg: hasWarning ? Colors.red.withValues(alpha: 0.25) : null,
                      child: Text(
                        '$absences',
                        style: TextStyle(
                          color: hasWarning ? const Color(0xFFFCA5A5) : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    excelCell(
                      child: Text(
                        '${rate.toStringAsFixed(0)}%',
                        style: TextStyle(
                          color: rate >= 80 ? const Color(0xFF34D399) : Colors.amberAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    excelCell(
                      bg: noteBg,
                      child: Text(
                        noteText,
                        style: TextStyle(color: noteColor, fontWeight: FontWeight.bold, fontSize: 11.5),
                      ),
                    ),
                  ],
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLegendItem(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
    );
  }

  String _getStatusSymbol(String code) {
    switch (code) {
      case 'P':
        return '🟢';
      case 'L':
        return '🟡';
      case 'A':
        return '🔴';
      case 'E':
        return '⚪';
      default:
        return '🟢';
    }
  }

  Color _getStatusBg(String code) {
    switch (code) {
      case 'P':
        return Colors.green.withValues(alpha: 0.15);
      case 'L':
        return Colors.amber.withValues(alpha: 0.15);
      case 'A':
        return Colors.red.withValues(alpha: 0.15);
      case 'E':
        return Colors.white.withValues(alpha: 0.12);
      default:
        return Colors.transparent;
    }
  }
}
