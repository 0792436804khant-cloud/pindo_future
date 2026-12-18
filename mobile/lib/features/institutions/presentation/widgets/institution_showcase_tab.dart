import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../profile_showcase/data/profile_showcase_api.dart';
import '../../../teachers/data/models/teacher_dashboard_model.dart';
import '../../../teachers/presentation/widgets/modals/add_teacher_story_modal.dart';
import '../../../teachers/presentation/widgets/modals/teacher_story_viewer_modal.dart';
import '../../data/institution_remote_datasource.dart';
import '../../domain/institution_entities.dart';
import 'art_backdrop.dart';
import 'institution_profile_form.dart';
import 'institution_ui.dart';
import 'result_photos.dart';
import 'specialties_editor.dart';

/// «واجهتي»: what students see of the school or academy — cover, logo, 24-hour stories,
/// students' results, a gallery of photos and files, and the profile details. Everything is
/// saved on the server.
class InstitutionShowcaseTab extends StatefulWidget {
  final InstitutionRemoteDataSource api;
  final ProfileShowcaseApi showcaseApi;
  final InstitutionProfile profile;
  final ValueChanged<InstitutionProfile> onProfileChanged;

  const InstitutionShowcaseTab({
    super.key,
    required this.api,
    required this.showcaseApi,
    required this.profile,
    required this.onProfileChanged,
  });

  @override
  State<InstitutionShowcaseTab> createState() => _InstitutionShowcaseTabState();
}

class _InstitutionShowcaseTabState extends State<InstitutionShowcaseTab> {
  List<TeacherStoryItem> _stories = [];
  List<Map<String, dynamic>> _results = [];
  List<Map<String, dynamic>> _gallery = [];
  bool _loading = true;
  bool _editingSpecialties = false;
  String? _busySlot;

  ProfileShowcaseApi get _api => widget.showcaseApi;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await _api.fetchShowcase();
      if (!mounted) return;
      List<Map<String, dynamic>> list(String key) =>
          (data[key] as List? ?? const []).whereType<Map<String, dynamic>>().toList();
      setState(() {
        _stories = list('stories').map(TeacherStoryItem.fromJson).toList();
        _results = list('student_results');
        _gallery = list('gallery');
      });
    } catch (e) {
      _toast(showcaseErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? Colors.redAccent : const Color(0xFF10B981),
    ));
  }

  TeacherProfileInfo get _storyHeader => TeacherProfileInfo(
        id: widget.profile.id,
        name: widget.profile.name,
        email: '',
        teacherId: '',
        avatarUrl: widget.profile.logoUrl,
        isVerified: widget.profile.isApproved,
        yearsOfExperience: widget.profile.yearsOfExperience ?? 0,
        headline: widget.profile.headline ?? '',
        subjects: const [],
        levels: const [],
        stories: _stories,
      );

  // ---------------------------------------------------------------- logo and cover

  Future<void> _pickImage(String slot) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    final file = picked?.files.firstOrNull;
    if (file?.bytes == null) return;
    setState(() => _busySlot = slot);
    try {
      final url = await _api.uploadImage(slot, file!.bytes!, file.name);
      widget.onProfileChanged(
          slot == 'avatar' ? widget.profile.withImages(logoUrl: url) : widget.profile.withImages(coverUrl: url));
      _toast(slot == 'avatar' ? 'حُفظ شعار المؤسسة.' : 'حُفظت صورة الغلاف.');
    } catch (e) {
      _toast(showcaseErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busySlot = null);
    }
  }

  // ---------------------------------------------------------------- stories

  void _addStory() {
    AddTeacherStoryModal.show(context, onStoryAdded: (story) {
      setState(() => _stories.insert(0, story));
      _saveStory(story);
    });
  }

  Future<void> _saveStory(TeacherStoryItem local) async {
    final type = local.mediaType;
    final Uint8List? bytes = type == 'image' ? local.imageBytes : local.mediaBytes;
    if (type != 'text' && (bytes == null || bytes.isEmpty)) {
      setState(() => _stories.remove(local));
      _toast('تعذر قراءة الملف المختار، اختره مرة أخرى.', error: true);
      return;
    }
    try {
      final data = await _api.addStory(
        mediaType: type,
        text: local.text,
        media: type == 'text' ? null : bytes,
        filename: local.fileName ?? local.videoUrl ?? (type == 'image' ? 'story.jpg' : 'story'),
        tag: local.tag,
        linkUrl: local.customLinkUrl ?? local.actionLink,
        linkTitle: local.customLinkTitle ?? local.actionButtonText,
        isLiveAlert: local.isLiveAlert,
      );
      if (!mounted) return;
      setState(() {
        final i = _stories.indexOf(local);
        if (i >= 0) _stories[i] = TeacherStoryItem.fromJson(data);
      });
      _toast('نُشرت القصة، وتبقى ظاهرة 24 ساعة.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _stories.remove(local));
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  void _openStories([int index = 0]) {
    if (_stories.isEmpty) {
      _addStory();
      return;
    }
    TeacherStoryViewerModal.show(
      context,
      stories: _stories,
      teacherProfile: _storyHeader,
      initialIndex: index,
      onDelete: _deleteStory,
    );
  }

  Future<void> _deleteStory(TeacherStoryItem story) async {
    final index = _stories.indexOf(story);
    setState(() => _stories.remove(story));
    try {
      if (int.tryParse(story.id) != null) await _api.deleteStory(story.id);
      _toast('حُذفت القصة.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _stories.insert(index.clamp(0, _stories.length), story));
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  // ---------------------------------------------------------------- results and gallery

  Future<void> _addResult() async {
    final result = await showDialog<_ResultInput>(
      context: context,
      builder: (_) => _ResultDialog(languages: widget.profile.isLanguageSchool),
    );
    if (result == null) return;
    if (result.photos.isNotEmpty) _toast('جارٍ رفع الصور...');
    try {
      final saved = await _api.addItem('student_result', result.fields, photos: result.photos);
      if (mounted) setState(() => _results.insert(0, saved));
      _toast('أُضيفت النتيجة إلى واجهتك.');
    } catch (e) {
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  Future<void> _addGallery() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
      withData: true,
    );
    final file = picked?.files.firstOrNull;
    if (file?.bytes == null) return;
    setState(() => _busySlot = 'gallery');
    try {
      final saved = await _api.addItem('gallery', const {}, media: file!.bytes!, filename: file.name);
      if (mounted) setState(() => _gallery.add(saved));
      _toast('أُضيف إلى المعرض.');
    } catch (e) {
      _toast(showcaseErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busySlot = null);
    }
  }

  Future<void> _deleteItem(List<Map<String, dynamic>> list, Map<String, dynamic> item) async {
    final ok = await InstitutionUi.confirm(context, 'حذف', 'حذف هذا العنصر من واجهتك؟');
    if (!ok) return;
    final index = list.indexOf(item);
    setState(() => list.remove(item));
    try {
      await _api.deleteItem(item['id'].toString());
    } catch (e) {
      if (!mounted) return;
      setState(() => list.insert(index.clamp(0, list.length), item));
      _toast(showcaseErrorMessage(e), error: true);
    }
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _hero(p),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _storiesBar().animate().fadeIn(duration: 350.ms).slideY(begin: 0.08),
              const SizedBox(height: 18),
              _section(
                icon: Icons.auto_awesome_rounded,
                title: p.isLanguageSchool ? 'ما ندرّسه' : 'تخصصاتنا',
                action: _editingSpecialties || p.specialties.isEmpty
                    ? null
                    : TextButton.icon(
                        key: const Key('showcase_edit_specialties'),
                        onPressed: () => setState(() => _editingSpecialties = true),
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        label: const Text('تعديل'),
                      ),
                child: _editingSpecialties || p.specialties.isEmpty
                    ? SpecialtiesEditor(
                        api: widget.api,
                        profile: p,
                        onCancel: p.specialties.isEmpty ? null : () => setState(() => _editingSpecialties = false),
                        onSaved: (updated) {
                          setState(() => _editingSpecialties = false);
                          widget.onProfileChanged(updated);
                        },
                      )
                    : InstitutionUi.specialties(p.specialties, key: const Key('showcase_specialties')),
              ),
              const SizedBox(height: 18),
              _section(
                icon: Icons.emoji_events_outlined,
                title: p.isLanguageSchool ? 'نتائج طلابنا وشهاداتهم' : 'نجاحات طلابنا',
                action: TextButton.icon(
                  key: const Key('showcase_add_result'),
                  onPressed: _addResult,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('إضافة'),
                ),
                child: _loading
                    ? const LinearProgressIndicator(minHeight: 2)
                    : _results.isEmpty
                        ? _emptyArt('أضف أول نتيجة لطالب: شهادة DELF أو IELTS، أو مستوى أنهاه بنجاح.')
                        : Column(children: [for (final r in _results) _resultCard(r)]),
              ),
              const SizedBox(height: 18),
              _section(
                icon: Icons.photo_library_outlined,
                title: 'المعرض: صور القاعات والأنشطة والملفات',
                action: TextButton.icon(
                  key: const Key('showcase_add_gallery'),
                  onPressed: _busySlot == 'gallery' ? null : _addGallery,
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  label: Text(_busySlot == 'gallery' ? 'جارٍ الرفع...' : 'إضافة'),
                ),
                child: _gallery.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('صور القاعات والأنشطة تطمئن الأولياء وتجذب التلاميذ. يقبل صوراً وملفات PDF.',
                            style: InstitutionUi.muted),
                      )
                    : _galleryGrid(),
              ),
              const SizedBox(height: 18),
              _section(
                icon: Icons.edit_note_rounded,
                title: 'معلومات الواجهة',
                child: InstitutionProfileForm(
                  api: widget.api,
                  profile: p,
                  onSaved: widget.onProfileChanged,
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _hero(InstitutionProfile p) {
    final hasStories = _stories.isNotEmpty;
    return SizedBox(
      height: 250,
      child: Stack(clipBehavior: Clip.none, children: [
        // Cover
        Positioned.fill(
          bottom: 60,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F766E), Color(0xFF312E81), Color(0xFF7C2D12)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
            ),
            child: Stack(fit: StackFit.expand, children: [
              // The profile shows only what the school uploads: its cover, or a plain color until then.
              if (p.coverUrl != null)
                Image.network(p.coverUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())
              else
                const Center(
                  child: Text('أضف صورة غلاف لمؤسستك',
                      style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              Positioned(
                top: 10,
                left: 10,
                child: _glassButton(
                  key: const Key('showcase_change_cover'),
                  icon: Icons.photo_camera_outlined,
                  label: _busySlot == 'cover' ? 'جارٍ الرفع...' : 'الغلاف',
                  onTap: _busySlot == null ? () => _pickImage('cover') : null,
                ),
              ),
            ]),
          ),
        ),
        // Logo with the story ring
        PositionedDirectional(
          start: 16,
          bottom: 0,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            GestureDetector(
              key: const Key('showcase_logo'),
              onTap: hasStories ? () => _openStories() : () => _pickImage('avatar'),
              child: Stack(clipBehavior: Clip.none, children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: hasStories
                        ? const SweepGradient(colors: [
                            Color(0xFFF59E0B),
                            Color(0xFFEC4899),
                            Color(0xFF8B5CF6),
                            Color(0xFF2DD4BF),
                            Color(0xFFF59E0B),
                          ])
                        : null,
                    color: hasStories ? null : InstitutionUi.bg,
                  ),
                  child: CircleAvatar(
                    radius: 44,
                    backgroundColor: const Color(0xFF1E293B),
                    backgroundImage: p.logoUrl != null ? NetworkImage(p.logoUrl!) : null,
                    child: p.logoUrl == null
                        ? Icon(p.isLanguageSchool ? Icons.translate_rounded : Icons.school_rounded,
                            color: InstitutionUi.accent, size: 36)
                        : null,
                  ),
                ),
                Positioned(
                  bottom: 2,
                  right: 2,
                  child: InkWell(
                    key: const Key('showcase_change_logo'),
                    onTap: _busySlot == null ? () => _pickImage('avatar') : null,
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: InstitutionUi.accent,
                      child: _busySlot == 'avatar'
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                          : const Icon(Icons.photo_camera, size: 15, color: Colors.black),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        shadows: LanguageArt.textShadows)),
                const SizedBox(height: 4),
                Wrap(spacing: 6, children: [
                  InstitutionUi.chip(p.typeLabel, InstitutionUi.accent),
                  if (p.yearsOfExperience != null && p.yearsOfExperience! > 0)
                    InstitutionUi.chip('${p.yearsOfExperience} سنة خبرة', const Color(0xFFF59E0B)),
                ]),
              ]),
            ),
          ]),
        ),
      ]),
    ).animate().fadeIn(duration: 400.ms);
  }

  Widget _glassButton({Key? key, required IconData icon, required String label, VoidCallback? onTap}) => Material(
        key: key,
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );

  Widget _storiesBar() {
    return SizedBox(
      height: 96,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        _storyBubble(
          key: const Key('showcase_add_story'),
          label: 'قصة جديدة',
          onTap: _addStory,
          child: const Icon(Icons.add_rounded, color: InstitutionUi.accent, size: 30),
          ring: false,
        ),
        for (var i = 0; i < _stories.length; i++)
          _storyBubble(
            label: _stories[i].tag ?? _stories[i].timeAgo,
            onTap: () => _openStories(i),
            ring: true,
            live: _stories[i].isLiveAlert,
            child: _stories[i].imageUrl != null
                ? ClipOval(
                    child: Image.network(_stories[i].imageUrl!,
                        width: 56, height: 56, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()))
                : _stories[i].imageBytes != null
                    ? ClipOval(child: Image.memory(_stories[i].imageBytes!, width: 56, height: 56, fit: BoxFit.cover))
                    : Icon(
                        switch (_stories[i].mediaType) {
                          'video' => Icons.play_arrow_rounded,
                          'file' => Icons.description_outlined,
                          _ => Icons.text_fields_rounded,
                        },
                        color: Colors.white),
          ),
      ]),
    );
  }

  Widget _storyBubble({
    Key? key,
    required String label,
    required VoidCallback onTap,
    required Widget child,
    bool ring = true,
    bool live = false,
  }) =>
      Padding(
        key: key,
        padding: const EdgeInsetsDirectional.only(end: 12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(40),
          child: Column(children: [
            Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: ring
                    ? LinearGradient(
                        colors: live
                            ? const [Color(0xFFEF4444), Color(0xFFF59E0B)]
                            : const [Color(0xFFEC4899), Color(0xFF8B5CF6), Color(0xFF2DD4BF)],
                      )
                    : null,
                border: ring ? null : Border.all(color: InstitutionUi.accent.withValues(alpha: 0.6), width: 1.5),
              ),
              child: CircleAvatar(radius: 28, backgroundColor: const Color(0xFF1E293B), child: child),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: 70,
              child: Text(label,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ),
          ]),
        ),
      );

  Widget _section({required IconData icon, required String title, Widget? action, required Widget child}) =>
      InstitutionUi.box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, color: InstitutionUi.accent, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child:
                  Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5)),
            ),
            if (action != null) action,
          ]),
          const SizedBox(height: 8),
          child,
        ]),
      ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.06);

  Widget _emptyArt(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          const Icon(Icons.add_photo_alternate_outlined, color: Colors.white38, size: 30),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: InstitutionUi.muted)),
        ]),
      );

  Widget _resultCard(Map<String, dynamic> r) {
    final grade = (r['grade_label'] ?? r['mark'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(colors: [
          const Color(0xFFF59E0B).withValues(alpha: 0.14),
          InstitutionUi.card,
        ]),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
      ),
      child: Row(children: [
        const CircleAvatar(
          radius: 20,
          backgroundColor: Color(0x33F59E0B),
          child: Icon(Icons.workspace_premium_rounded, color: Color(0xFFF59E0B)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r['student_name']?.toString() ?? '',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            Text(r['exam']?.toString() ?? '', style: InstitutionUi.muted),
            if ((r['testimonial'] ?? '').toString().isNotEmpty)
              Text('« ${r['testimonial']} »', style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.5)),
            if (ResultPhotos.of(r).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ResultPhotos(urls: ResultPhotos.of(r)),
              ),
          ]),
        ),
        if (grade.isNotEmpty)
          Text(grade, style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 18, fontWeight: FontWeight.w800)),
        IconButton(
          tooltip: 'حذف',
          onPressed: () => _deleteItem(_results, r),
          icon: const Icon(Icons.delete_outline_rounded, color: Colors.white38, size: 20),
        ),
      ]),
    );
  }

  Widget _galleryGrid() {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        for (final g in _gallery)
          GestureDetector(
            onTap: () async {
              final url = g['media_url']?.toString();
              final uri = url == null ? null : Uri.tryParse(url);
              if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
            onLongPress: () => _deleteItem(_gallery, g),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(fit: StackFit.expand, children: [
                (g['file_name']?.toString().toLowerCase().endsWith('.pdf') ?? false)
                    ? Container(
                        color: const Color(0xFF1E293B),
                        alignment: Alignment.center,
                        child: const Icon(Icons.picture_as_pdf_rounded, color: Colors.redAccent, size: 34),
                      )
                    : Image.network(g['media_url']?.toString() ?? '',
                        fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xFF1E293B))),
                Positioned(
                  top: 4,
                  left: 4,
                  child: InkWell(
                    onTap: () => _deleteItem(_gallery, g),
                    child: const CircleAvatar(
                      radius: 11,
                      backgroundColor: Colors.black54,
                      child: Icon(Icons.close, size: 13, color: Colors.white),
                    ),
                  ),
                ),
              ]),
            ),
          ),
      ],
    );
  }
}

/// A student's result: name, exam or certificate, level/mark, and a short testimonial.
/// What the result dialog returns: the text fields and the chosen photos.
class _ResultInput {
  final Map<String, dynamic> fields;
  final List<({Uint8List bytes, String filename})> photos;
  const _ResultInput(this.fields, this.photos);
}

class _ResultDialog extends StatefulWidget {
  final bool languages;
  const _ResultDialog({required this.languages});

  @override
  State<_ResultDialog> createState() => _ResultDialogState();
}

class _ResultDialogState extends State<_ResultDialog> {
  final _name = TextEditingController();
  final _exam = TextEditingController();
  final _grade = TextEditingController();
  final _testimonial = TextEditingController();
  final List<({Uint8List bytes, String filename})> _photos = [];
  static const _maxPhotos = 6;

  Future<void> _pickPhotos() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      allowMultiple: true,
      withData: true,
    );
    if (picked == null) return;
    setState(() {
      for (final f in picked.files) {
        if (_photos.length >= _maxPhotos) break;
        if (f.bytes != null) _photos.add((bytes: f.bytes!, filename: f.name));
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _exam, _grade, _testimonial]) {
      c.dispose();
    }
    super.dispose();
  }

  InputDecoration _dec(String label, [String? hint]) => InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(color: Colors.white60),
        hintStyle: const TextStyle(color: Colors.white30),
        enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
        border: const OutlineInputBorder(),
        isDense: true,
      );

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Colors.white);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: const Color(0xFF111827),
        title: const Text('نتيجة طالب', style: TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(key: const Key('result_name'), controller: _name, style: style, decoration: _dec('اسم الطالب')),
            const SizedBox(height: 10),
            TextField(
              key: const Key('result_exam'),
              controller: _exam,
              style: style,
              decoration: _dec(widget.languages ? 'الشهادة أو الامتحان' : 'الدورة أو المسابقة',
                  widget.languages ? 'DELF، IELTS، TCF...' : 'دورة البرمجة، مسابقة التجويد...'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('result_grade'),
              controller: _grade,
              style: style,
              decoration:
                  _dec(widget.languages ? 'المستوى أو النقطة' : 'النتيجة', widget.languages ? 'B2، 7.5...' : ''),
            ),
            const SizedBox(height: 10),
            TextField(controller: _testimonial, style: style, maxLines: 3, decoration: _dec('كلمة الطالب (اختياري)')),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('صور الشهادة أو الحفل (${_photos.length}/$_maxPhotos)',
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < _photos.length; i++)
                Stack(clipBehavior: Clip.none, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(_photos[i].bytes, width: 64, height: 64, fit: BoxFit.cover),
                  ),
                  Positioned(
                    top: -6,
                    left: -6,
                    child: InkWell(
                      key: Key('result_photo_remove_$i'),
                      onTap: () => setState(() => _photos.removeAt(i)),
                      child: const CircleAvatar(
                          radius: 10,
                          backgroundColor: Colors.redAccent,
                          child: Icon(Icons.close, size: 12, color: Colors.white)),
                    ),
                  ),
                ]),
              if (_photos.length < _maxPhotos)
                InkWell(
                  key: const Key('result_add_photos'),
                  onTap: _pickPhotos,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Icon(Icons.add_photo_alternate_outlined, color: Colors.white54),
                  ),
                ),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
          FilledButton(
            key: const Key('result_save'),
            onPressed: () {
              if (_name.text.trim().isEmpty || _exam.text.trim().isEmpty) return;
              Navigator.of(context).pop(_ResultInput(<String, dynamic>{
                'student_name': _name.text.trim(),
                'exam': _exam.text.trim(),
                if (_grade.text.trim().isNotEmpty) 'grade_label': _grade.text.trim(),
                if (_testimonial.text.trim().isNotEmpty) 'testimonial': _testimonial.text.trim(),
              }, List.of(_photos)));
            },
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
  }
}
