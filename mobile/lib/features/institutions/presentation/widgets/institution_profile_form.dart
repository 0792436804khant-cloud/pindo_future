import 'package:flutter/material.dart';

import '../../../../core/constants/algerian_education_constants.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import 'institution_ui.dart';

/// Profile details shown to students: name, headline, description, experience, place, phone
/// and social links. Used inside «واجهتي» (the specialties are edited at the top of the page).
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
  late final _headline = TextEditingController(text: widget.profile.headline);
  late final _description = TextEditingController(text: widget.profile.description);
  late final _years = TextEditingController(text: widget.profile.yearsOfExperience?.toString());
  late final _city = TextEditingController(text: widget.profile.city);
  late final _address = TextEditingController(text: widget.profile.address);
  late final _phone = TextEditingController(text: widget.profile.phone);
  late final _website = TextEditingController(text: widget.profile.websiteUrl);
  late final _facebook = TextEditingController(text: widget.profile.facebookUrl);
  late final _instagram = TextEditingController(text: widget.profile.instagramUrl);
  late final _youtube = TextEditingController(text: widget.profile.youtubeUrl);
  late final _telegram = TextEditingController(text: widget.profile.telegramUrl);
  late int? _wilaya = widget.profile.wilaya;
  bool _saving = false;

  List<TextEditingController> get _all => [
        _name,
        _headline,
        _description,
        _years,
        _city,
        _address,
        _phone,
        _website,
        _facebook,
        _instagram,
        _youtube,
        _telegram
      ];

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  InputDecoration _dec(String label, {IconData? icon, String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: icon == null ? null : Icon(icon, size: 18, color: Colors.white38),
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

  String? _v(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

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
        'headline': _v(_headline),
        'description': _v(_description),
        'years_of_experience': int.tryParse(_years.text.trim()),
        'wilaya': _wilaya,
        'city': _v(_city),
        'address': _v(_address),
        'phone': _v(_phone),
        'website_url': _v(_website),
        'facebook_url': _v(_facebook),
        'instagram_url': _v(_instagram),
        'youtube_url': _v(_youtube),
        'telegram_url': _v(_telegram),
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
    const gap = SizedBox(height: 10);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('هذه المعلومات تظهر للتلاميذ في صفحة المؤسسة.', style: InstitutionUi.muted),
      const SizedBox(height: 12),
      TextField(key: const Key('profile_name'), controller: _name, style: style, decoration: _dec('اسم المؤسسة')),
      gap,
      TextField(
        key: const Key('profile_headline'),
        controller: _headline,
        style: style,
        maxLength: 160,
        decoration: _dec('شعار قصير', hint: 'مثال: تعلّم الفرنسية بثقة من A1 إلى C1'),
      ),
      TextField(controller: _description, style: style, maxLines: 4, decoration: _dec('تعريف بالمؤسسة وما تقدمه')),
      gap,
      TextField(
        key: const Key('profile_years'),
        controller: _years,
        style: style,
        keyboardType: TextInputType.number,
        decoration: _dec('سنوات الخبرة', icon: Icons.workspace_premium_outlined),
      ),
      gap,
      DropdownButtonFormField<int>(
        initialValue: _wilaya,
        isExpanded: true,
        dropdownColor: const Color(0xFF1E293B),
        style: style,
        decoration: _dec('الولاية'),
        items: AlgerianEducationConstants.wilayas.entries
            .map((e) =>
                DropdownMenuItem(value: e.key, child: Text('${e.key} - ${e.value}', overflow: TextOverflow.ellipsis)))
            .toList(),
        onChanged: (v) => setState(() => _wilaya = v),
      ),
      gap,
      TextField(controller: _city, style: style, decoration: _dec('المدينة')),
      gap,
      TextField(controller: _address, style: style, decoration: _dec('العنوان', icon: Icons.place_outlined)),
      gap,
      TextField(
        controller: _phone,
        style: style,
        keyboardType: TextInputType.phone,
        decoration: _dec('هاتف المؤسسة', icon: Icons.phone_outlined),
      ),
      const SizedBox(height: 14),
      const Text('روابط التواصل', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
      gap,
      for (final (c, label, icon) in [
        (_website, 'الموقع', Icons.language_rounded),
        (_facebook, 'فيسبوك', Icons.facebook_rounded),
        (_instagram, 'إنستغرام', Icons.camera_alt_outlined),
        (_youtube, 'يوتيوب', Icons.smart_display_outlined),
        (_telegram, 'تيليغرام', Icons.send_rounded),
      ]) ...[
        TextField(
          controller: c,
          style: style,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          decoration: _dec(label, icon: icon, hint: 'https://'),
        ),
        gap,
      ],
      const SizedBox(height: 4),
      FilledButton.icon(
        key: const Key('profile_save'),
        onPressed: _saving ? null : _save,
        icon: const Icon(Icons.save_rounded),
        label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ المعلومات'),
      ),
    ]);
  }
}
