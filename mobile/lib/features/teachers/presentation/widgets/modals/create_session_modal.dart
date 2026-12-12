import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';

class CreateSessionModal extends StatefulWidget {
  final List<TeacherCohortItem> cohorts;
  final DateTime? initialDate;
  final TeacherScheduleItem? initialSession;
  final Future<void> Function(Map<String, dynamic> payload)? onSave;

  const CreateSessionModal({
    super.key,
    required this.cohorts,
    this.initialDate,
    this.initialSession,
    this.onSave,
  });

  static Future<void> show(
    BuildContext context, {
    required List<TeacherCohortItem> cohorts,
    DateTime? initialDate,
    TeacherScheduleItem? initialSession,
    Future<void> Function(Map<String, dynamic> payload)? onSave,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreateSessionModal(
        cohorts: cohorts,
        initialDate: initialDate,
        initialSession: initialSession,
        onSave: onSave,
      ),
    );
  }

  @override
  State<CreateSessionModal> createState() => _CreateSessionModalState();
}

class _CreateSessionModalState extends State<CreateSessionModal> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _durationController = TextEditingController(text: '120');
  final _sessionNumberController = TextEditingController();
  final _extraPriceController = TextEditingController(text: '500');

  late int _selectedCohortId;
  late DateTime _selectedDate;
  TimeOfDay _selectedTime = const TimeOfDay(hour: 18, minute: 0);
  String _sessionCategory = 'regular';

  bool _allowChat = true;
  bool _recordSession = true;
  bool _muteOnEntry = true;
  bool _isSubmitting = false;

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);

  @override
  void initState() {
    super.initState();
    final edit = widget.initialSession;
    _selectedCohortId = widget.cohorts.isNotEmpty ? widget.cohorts.first.id : 0;

    if (edit != null) {
      _titleController.text = edit.title;
      _durationController.text = edit.durationMinutes.toString();
      if (edit.cohortId != null && widget.cohorts.any((c) => c.id == edit.cohortId)) {
        _selectedCohortId = edit.cohortId!;
      }
      final localDt = edit.scheduledAt?.toLocal() ?? widget.initialDate ?? DateTime.now();
      _selectedDate = DateTime(localDt.year, localDt.month, localDt.day);
      _selectedTime = TimeOfDay(hour: localDt.hour, minute: localDt.minute);
      _sessionCategory = edit.sessionCategory;
      if (edit.sessionNumber != null) {
        _sessionNumberController.text = edit.sessionNumber.toString();
      }
      if (edit.extraPriceDzd > 0) {
        _extraPriceController.text = edit.extraPriceDzd.toStringAsFixed(0);
      }
      _allowChat = edit.allowChat;
      _recordSession = edit.recordSession;
      _muteOnEntry = edit.muteOnEntry;
    } else {
      _selectedDate = widget.initialDate ?? DateTime.now();
      if (widget.cohorts.isNotEmpty && widget.cohorts.first.extraSessionPriceDzd > 0) {
        _extraPriceController.text = widget.cohorts.first.extraSessionPriceDzd.toStringAsFixed(0);
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _durationController.dispose();
    _sessionNumberController.dispose();
    _extraPriceController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (widget.cohorts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يجب إنشاء فوج تعليمي أولاً قبل برمجة حصة.'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);
    final scheduledDateTime = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedTime.hour,
      _selectedTime.minute,
    );

    final extraPrice = _sessionCategory == 'extra_paid'
        ? (double.tryParse(_extraPriceController.text.trim()) ?? 0.0)
        : 0.0;
    final parsedNum = int.tryParse(_sessionNumberController.text.trim());

    final payload = {
      'cohort_id': _selectedCohortId,
      'title': _titleController.text.trim(),
      'scheduled_at': scheduledDateTime.toUtc().toIso8601String(),
      'timezone_offset_minutes': scheduledDateTime.timeZoneOffset.inMinutes,
      'duration_minutes': int.tryParse(_durationController.text) ?? 120,
      'allow_chat': _allowChat,
      'record_session': _recordSession,
      'mute_on_entry': _muteOnEntry,
      'session_category': _sessionCategory,
      if (parsedNum != null && parsedNum > 0) 'session_number': parsedNum,
      if (_sessionCategory == 'extra_paid') 'extra_price_dzd': extraPrice,
    };

    try {
      if (widget.onSave == null) {
        throw Exception('خدمة حفظ الحصة غير متصلة بالخادم.');
      }
      await widget.onSave!(payload);

      if (mounted) {
        final isEditing = widget.initialSession != null;
        setState(() => _isSubmitting = false);
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEditing
                  ? 'تم تحديث تفاصيل وموعد الحصة وإشعار التلاميذ بنجاح.'
                  : 'تمت جدولة الحصة بنجاح وإرسال إشعار للطلاب المشتركين.',
            ),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تعذر حفظ الحصة: ${e.toString().replaceFirst("Exception: ", "")}'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: Colors.white24, width: 1.2)),
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white30,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.video_call_rounded, color: _brightCyan, size: 24),
                  const SizedBox(width: 8),
                  Text(
                    widget.initialSession != null ? 'تعديل تفاصيل وموعد الحصة' : 'برمجة حصة مباشرة جديدة',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // عنوان الحصة
              _buildLabel('عنوان الحصة أو موضوع الدرس *'),
              TextFormField(
                controller: _titleController,
                style: const TextStyle(color: Colors.white),
                decoration: _inputDecoration(hint: 'مثال: حل النموذج الشامل لمسائل الاحتمالات'),
                validator: (val) => val == null || val.trim().isEmpty ? 'يرجى كتابة عنوان الحصة' : null,
              ),
              const SizedBox(height: 14),

              // الفوج الموجه إليه
              _buildLabel('الفوج الدراسي المرتبط *'),
              if (widget.cohorts.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'لا تملك أي فوج حالياً. يرجى إنشاء فوج أولاً من قسم «أفواجي» ثم برمجة الحصة.',
                          style: TextStyle(color: Color(0xFFFDE68A), fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: _selectedCohortId,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF0F172A),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      icon: const Icon(Icons.arrow_drop_down, color: _brightCyan),
                      items: widget.cohorts
                          .map((c) => DropdownMenuItem<int>(value: c.id, child: Text(c.name)))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _selectedCohortId = val;
                            final found = widget.cohorts.where((c) => c.id == val).firstOrNull;
                            if (found != null && found.extraSessionPriceDzd > 0) {
                              _extraPriceController.text = found.extraSessionPriceDzd.toStringAsFixed(0);
                            }
                          });
                        }
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 14),

              // نوع الحصة وترتيبها (أساسية ضمن الاشتراك أم إضافية مجانية/مدفوعة)
              _buildLabel('تصنيف الحصة ضمن نظام الاشتراك'),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _sessionCategory,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF0F172A),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    icon: const Icon(Icons.arrow_drop_down, color: _brightCyan),
                    items: const [
                      DropdownMenuItem(value: 'regular', child: Text('حصة أساسية ضمن رصيد الاشتراك (1 .. N)')),
                      DropdownMenuItem(value: 'extra_free', child: Text('حصة إضافية مجانية للمشتركين 🎁')),
                      DropdownMenuItem(value: 'extra_paid', child: Text('حصة إضافية مدفوعة الأجر 💳')),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _sessionCategory = val);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('رقم الحصة (اتركه فارغاً للترقيم الآلي)'),
                        TextFormField(
                          controller: _sessionNumberController,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(color: Colors.white),
                          decoration: _inputDecoration(hint: 'تلقائي (1، 2، 3...)'),
                        ),
                      ],
                    ),
                  ),
                  if (_sessionCategory == 'extra_paid') ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildLabel('سعر الحصة الإضافية (دج) *'),
                          TextFormField(
                            controller: _extraPriceController,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDecoration(hint: '500'),
                            validator: (val) {
                              if (_sessionCategory != 'extra_paid') return null;
                              final n = double.tryParse(val?.trim() ?? '');
                              if (n == null || n <= 0) return 'أدخل السعر';
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),

              // التاريخ والوقت
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('تاريخ الحصة'),
                        InkWell(
                          onTap: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate: _selectedDate,
                              firstDate: DateTime.now().subtract(const Duration(days: 1)),
                              lastDate: DateTime.now().add(const Duration(days: 90)),
                            );
                            if (d != null) setState(() => _selectedDate = d);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_today, size: 16, color: _brightCyan),
                                const SizedBox(width: 8),
                                Text(
                                  '${_selectedDate.year}/${_selectedDate.month}/${_selectedDate.day}',
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('توقيت البداية'),
                        InkWell(
                          onTap: () async {
                            final t = await showTimePicker(
                              context: context,
                              initialTime: _selectedTime,
                            );
                            if (t != null) setState(() => _selectedTime = t);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.access_time_rounded, size: 16, color: _brightCyan),
                                const SizedBox(width: 8),
                                Text(
                                  _selectedTime.format(context),
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // المدة المتوقعة (تدعم حتى 8 ساعات = 480 دقيقة للبثوث المكثفة)
              _buildLabel('المدة المتوقعة (بالدقائق — حتى 480 د / 8 ساعات)'),
              TextFormField(
                controller: _durationController,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: _inputDecoration(hint: '120 دقيقة (أو 240 لـ 4 ساعات / 300 لـ 5 ساعات)'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in const [
                    (90, '90د'),
                    (120, '2 ساعة'),
                    (180, '3 ساعات'),
                    (240, '4 ساعات'),
                    (300, '5 ساعات'),
                  ])
                    ChoiceChip(
                      label: Text(preset.$2, style: const TextStyle(fontSize: 11)),
                      selected: int.tryParse(_durationController.text) == preset.$1,
                      selectedColor: _brightCyan.withValues(alpha: 0.25),
                      backgroundColor: Colors.white.withValues(alpha: 0.06),
                      labelStyle: TextStyle(
                        color: int.tryParse(_durationController.text) == preset.$1
                            ? _brightCyan
                            : Colors.white70,
                        fontWeight: FontWeight.bold,
                      ),
                      onSelected: (_) {
                        setState(() {
                          _durationController.text = preset.$1.toString();
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),

              // خيارات الغرفة التفاعلية والتسجيل للمكتبة
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: _recordSession
                      ? _brightCyan.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _recordSession
                        ? _brightCyan.withValues(alpha: 0.45)
                        : Colors.white12,
                  ),
                ),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: _brightCyan,
                  title: const Text(
                    'تسجيل البث تلقائياً ونشره في المكتبة للتلاميذ',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  subtitle: Text(
                    _recordSession
                        ? 'نعم: يُسجَّل الدرس تلقائياً من داخل التطبيق بنفس جودة البث، وعند الإغلاق تختار وضعه في مكتبتك أو حفظه في هاتفك.'
                        : 'لا: بث مباشر تفاعلي فقط بدون تسجيل تلقائي.',
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                  value: _recordSession,
                  onChanged: (val) => setState(() => _recordSession = val),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: _brightCyan,
                title: const Text('السماح بالمحادثة النصية أثناء الشرح', style: TextStyle(color: Colors.white, fontSize: 13)),
                value: _allowChat,
                onChanged: (val) => setState(() => _allowChat = val),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: _brightCyan,
                title: const Text('كتم ميكروفونات الطلاب تلقائياً عند الدخول', style: TextStyle(color: Colors.white, fontSize: 13)),
                value: _muteOnEntry,
                onChanged: (val) => setState(() => _muteOnEntry = val),
              ),
              const SizedBox(height: 20),

              // زر الحفظ
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: _electricPurple,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(
                          widget.initialSession != null ? 'حفظ التعديلات وإشعار التلاميذ' : 'جدولة الحصة وإرسال التنبيه',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600)),
    );
  }

  InputDecoration _inputDecoration({required String hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.06),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _brightCyan),
      ),
    );
  }
}
