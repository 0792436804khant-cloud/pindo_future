import 'package:flutter/material.dart';

import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import 'institution_ui.dart';

/// What the institution teaches, edited at the top of «واجهتي»: typed one by one or picked from
/// suggestions, shown as removable tags, and saved on their own.
class SpecialtiesEditor extends StatefulWidget {
  final InstitutionRemoteDataSource api;
  final InstitutionProfile profile;
  final ValueChanged<InstitutionProfile> onSaved;
  final VoidCallback? onCancel;

  const SpecialtiesEditor({super.key, required this.api, required this.profile, required this.onSaved, this.onCancel});

  @override
  State<SpecialtiesEditor> createState() => _SpecialtiesEditorState();
}

class _SpecialtiesEditorState extends State<SpecialtiesEditor> {
  late final List<String> _specialties = [...widget.profile.specialties];
  final _specialty = TextEditingController();

  static const maxSpecialties = 20;

  /// Ready-made specialties to tap, by track. Anything else can be typed.
  static const _academySuggestions = [
    'AutoCAD والرسم المعماري',
    'المحاسبة',
    'التسيير والمناجمنت',
    'المونتاج وتعديل الفيديو',
    'الميكانيك',
    'الأوتوماتيك (PLC)',
    'الطبخ والحلويات',
    'الكهرباء',
    'التصميم الغرافيكي',
    'البرمجة',
    'الإعلام الآلي و Excel',
    'الخياطة',
    'الحلاقة والتجميل',
    'التسويق الرقمي',
    'التصوير الفوتوغرافي',
  ];
  static const _languageSuggestions = [
    'الفرنسية',
    'الإنجليزية',
    'الإسبانية',
    'الألمانية',
    'الإيطالية',
    'التركية',
    'الصينية',
    'تحضير DELF / DALF',
    'تحضير IELTS / TOEFL',
    'المحادثة',
  ];

  void _addSpecialty(String raw) {
    final name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    final messenger = ScaffoldMessenger.of(context);
    if (name.length < 2) return;
    if (name.length > 60) {
      messenger.showSnackBar(const SnackBar(content: Text('اسم التخصص طويل جداً (60 حرفاً على الأكثر).')));
      return;
    }
    if (_specialties.any((s) => s.toLowerCase() == name.toLowerCase())) {
      _specialty.clear();
      return;
    }
    if (_specialties.length >= maxSpecialties) {
      messenger.showSnackBar(const SnackBar(content: Text('يمكنك إضافة 20 تخصصاً على الأكثر.')));
      return;
    }
    setState(() => _specialties.add(name));
    _specialty.clear();
  }

  bool _saving = false;

  @override
  void dispose() {
    _specialty.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    // A name still in the box counts too.
    if (_specialty.text.trim().length >= 2) _addSpecialty(_specialty.text);
    setState(() => _saving = true);
    try {
      final updated = await widget.api.updateProfile({'specialties': _specialties});
      widget.onSaved(updated);
      messenger.showSnackBar(const SnackBar(content: Text('تم حفظ التخصصات.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(institutionErrorMessage(e)), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(color: Colors.white60),
        hintStyle: const TextStyle(color: Colors.white24),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.white24),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: InstitutionUi.accent),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        isDense: true,
      );

  /// The specialties: typed one by one or picked from suggestions, shown as removable tags.
  @override
  Widget build(BuildContext context) {
    final suggestions = (widget.profile.isLanguageSchool ? _languageSuggestions : _academySuggestions)
        .where((s) => !_specialties.contains(s))
        .toList();
    return Container(
      key: const Key('profile_specialties'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: InstitutionUi.accent.withValues(alpha: 0.5)),
        color: InstitutionUi.accent.withValues(alpha: 0.06),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.auto_awesome_rounded, color: InstitutionUi.accent, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              widget.profile.isLanguageSchool ? 'اللغات والتخصصات التي تدرّسها' : 'التخصصات التي تدرّسها',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
          Text('${_specialties.length}/$maxSpecialties', style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ]),
        const SizedBox(height: 4),
        const Text('اكتب ما تدرّسه أو اختره، ثم احفظ. يظهر في صفحتك للتلاميذ.', style: InstitutionUi.muted),
        const SizedBox(height: 10),
        if (_specialties.isNotEmpty) ...[
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < _specialties.length; i++)
              InputChip(
                key: Key('profile_specialty_$i'),
                label: Text(_specialties[i]),
                labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                backgroundColor: InstitutionUi.accent.withValues(alpha: 0.22),
                side: BorderSide.none,
                deleteIcon: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
                deleteButtonTooltipMessage: 'حذف',
                onDeleted: () => setState(() => _specialties.removeAt(i)),
              ),
          ]),
          const SizedBox(height: 10),
        ],
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('profile_specialty_input'),
              controller: _specialty,
              style: const TextStyle(color: Colors.white),
              maxLength: 60,
              textInputAction: TextInputAction.done,
              onSubmitted: _addSpecialty,
              decoration: _dec('اكتب تخصصاً', hint: 'مثال: AutoCAD، المحاسبة، الطبخ').copyWith(counterText: ''),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            key: const Key('profile_specialty_add'),
            tooltip: 'إضافة',
            onPressed: () => _addSpecialty(_specialty.text),
            icon: const Icon(Icons.add_rounded),
          ),
        ]),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text('أو اختر بسرعة:', style: TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final s in suggestions)
              ActionChip(
                key: Key('profile_specialty_suggest_$s'),
                avatar: const Icon(Icons.add_rounded, size: 16, color: InstitutionUi.accent),
                label: Text(s),
                labelStyle: const TextStyle(color: Colors.white70, fontSize: 12),
                backgroundColor: Colors.white.withValues(alpha: 0.05),
                side: const BorderSide(color: Colors.white24),
                onPressed: () => _addSpecialty(s),
              ),
          ]),
        ],
        const SizedBox(height: 12),
        Row(children: [
          if (widget.onCancel != null)
            TextButton(onPressed: _saving ? null : widget.onCancel, child: const Text('إلغاء')),
          const Spacer(),
          FilledButton.icon(
            key: const Key('specialties_save'),
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.check_rounded),
            label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ التخصصات'),
          ),
        ]),
      ]),
    );
  }
}
