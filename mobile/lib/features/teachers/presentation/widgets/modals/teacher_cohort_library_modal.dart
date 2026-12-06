import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/data/datasources/auth_local_datasource.dart';
import '../../../../library/presentation/screens/protected_recording_player_screen.dart';

class TeacherCohortLibraryModal extends StatefulWidget {
  final int? cohortId;
  final String? cohortName;

  const TeacherCohortLibraryModal({
    super.key,
    this.cohortId,
    this.cohortName,
  });

  static Future<void> show(
    BuildContext context, {
    int? cohortId,
    String? cohortName,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TeacherCohortLibraryModal(
        cohortId: cohortId,
        cohortName: cohortName,
      ),
    );
  }

  @override
  State<TeacherCohortLibraryModal> createState() => _TeacherCohortLibraryModalState();
}

class _TeacherCohortLibraryModalState extends State<TeacherCohortLibraryModal>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _titleController = TextEditingController();
  final _urlController = TextEditingController();

  bool _isLoading = true;
  bool _isUploading = false;
  double _uploadProgress = 0.0;
  double _libraryTotalGb = 0.0;
  String? _statusMsg;

  List<Map<String, dynamic>> _cohorts = [];
  List<Map<String, dynamic>> _recordings = [];
  List<Map<String, dynamic>> _materials = [];
  int? _activeCohortFilterId;
  int? _uploadTargetCohortId;

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _activeCohortFilterId = widget.cohortId;
    _uploadTargetCohortId = widget.cohortId;
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _titleController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      if (token == null || token.isEmpty) return;
      final api = ApiClient();

      final cohortsRes = await api.get('/teacher/cohorts', token: token);
      final cohortsList = (cohortsRes['data'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();

      List<Map<String, dynamic>> recordingsList = [];
      List<Map<String, dynamic>> materialsList = [];
      double computedGb = 0.0;

      if (_activeCohortFilterId != null) {
        final recRes = await api.get('/teacher/cohorts/$_activeCohortFilterId/recordings', token: token);
        final matRes = await api.get('/teacher/cohorts/$_activeCohortFilterId/materials', token: token);
        recordingsList = (recRes['recordings'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        materialsList = (matRes['materials'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        final bytes = recordingsList.fold<int>(0, (s, r) => s + ((r['file_size_bytes'] as num?)?.toInt() ?? 0)) +
            materialsList.fold<int>(0, (s, m) => s + ((m['file_size_bytes'] as num?)?.toInt() ?? 0));
        computedGb = bytes / (1024 * 1024 * 1024);
      } else {
        final allRes = await api.get('/teacher/recordings', token: token);
        recordingsList = (allRes['recordings'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        materialsList = (allRes['materials'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        final info = allRes['storage_info'] as Map<String, dynamic>?;
        computedGb = (info?['total_size_gb'] as num?)?.toDouble() ?? 0.0;
      }

      if (!mounted) return;
      int? targetCohort = _uploadTargetCohortId ?? _activeCohortFilterId;
      if (targetCohort == null && cohortsList.isNotEmpty) {
        targetCohort = (cohortsList.first['id'] as num?)?.toInt();
      }

      setState(() {
        _cohorts = cohortsList;
        _recordings = recordingsList;
        _materials = materialsList;
        _libraryTotalGb = computedGb;
        _uploadTargetCohortId = targetCohort;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMsg = 'تعذر تحميل بيانات المكتبة: $e';
        });
      }
    }
  }

  Future<void> _uploadVideoFile() async {
    final targetCohort = _uploadTargetCohortId ?? _activeCohortFilterId;
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.video,
        withData: false,
        withReadStream: true,
      );
      if (picked == null || picked.files.isEmpty) return;

      final file = picked.files.first;
      setState(() {
        _isUploading = true;
        _uploadProgress = 0.0;
        _statusMsg = 'جارٍ تجهيز الرفع السحابي المتقطع (${(file.size / (1024 * 1024)).toStringAsFixed(1)} MB)...';
      });

      final token = await AuthLocalDataSourceImpl().getToken();
      if (token == null || token.isEmpty) return;

      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      final sessionKey = 'LIB_${targetCohort ?? 0}_${DateTime.now().millisecondsSinceEpoch}';
      final mime = file.name.toLowerCase().endsWith('.webm') ? 'video/webm' : 'video/mp4';

      if (file.readStream != null && file.size > 0) {
        await ApiClient().uploadChunkedFileStream(
          sessionId: sessionKey,
          filename: file.name,
          mimeType: mime,
          totalSizeBytes: file.size,
          stream: file.readStream!,
          title: title,
          cohortId: targetCohort,
          saveMode: 'uploaded_file',
          isPublished: true,
          token: token,
          onProgress: (p, sent, total) {
            if (!mounted) return;
            final pct = (p * 100).round();
            final sentMb = (sent / (1024 * 1024)).toStringAsFixed(1);
            final totMb = (total / (1024 * 1024)).toStringAsFixed(1);
            setState(() {
              _uploadProgress = p;
              _statusMsg = 'جارٍ رفع الحصة إلى المكتبة: $pct% ($sentMb / $totMb MB)';
            });
          },
        );
      } else if (file.bytes != null && file.bytes!.isNotEmpty) {
        final b = file.bytes!;
        await ApiClient().uploadChunkedRecording(
          sessionId: sessionKey,
          filename: file.name,
          mimeType: mime,
          totalSizeBytes: b.length,
          readChunk: (s, e) async => Uint8List.fromList(b.sublist(s, e)),
          title: title,
          cohortId: targetCohort,
          saveMode: 'uploaded_file',
          isPublished: true,
          token: token,
        );
      } else {
        setState(() {
          _isUploading = false;
          _statusMsg = 'تعذر قراءة ملف الفيديو المختار.';
        });
        return;
      }

      _titleController.clear();
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _uploadProgress = 0.0;
        _statusMsg = '✅ تم رفع التسجيل ونشره في المكتبة وإشعار التلاميذ.';
      });
      await _loadData();
    } catch (e) {
      if (mounted) {
        final cleanErr = e
            .toString()
            .replaceFirst(RegExp(r'^(ServerException|NetworkException|Exception):\s*'), '');
        setState(() {
          _isUploading = false;
          _statusMsg = 'فشل رفع الفيديو: $cleanErr';
        });
      }
    }
  }

  Future<void> _uploadMaterialFile() async {
    final targetCohort = _uploadTargetCohortId ?? _activeCohortFilterId;
    if (targetCohort == null) {
      setState(() => _statusMsg = 'يرجى اختيار الفوج الدراسي أو إنشاء فوج أولاً لرفع الملخص.');
      return;
    }

    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'doc', 'docx', 'ppt', 'pptx', 'png', 'jpg', 'jpeg'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;

      final file = picked.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        setState(() => _statusMsg = 'تعذر قراءة الملف المختار.');
        return;
      }

      setState(() {
        _isUploading = true;
        _statusMsg = 'جارٍ رفع الملف التعليمي إلى مكتبة الفوج...';
      });

      final token = await AuthLocalDataSourceImpl().getToken();
      if (token == null || token.isEmpty) return;

      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : file.name.replaceAll(RegExp(r'\.[^.]+$'), '');

      await ApiClient().postMultipartBytes(
        '/teacher/cohorts/$targetCohort/materials/upload',
        fileField: 'file',
        bytes: bytes,
        filename: file.name,
        fields: {
          'title': title,
          'file_type': file.name.toLowerCase().endsWith('.pdf') ? 'pdf' : 'summary',
          'is_published': '1',
        },
        token: token,
      );

      _titleController.clear();
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _statusMsg = '✅ تم رفع الملف بنجاح وإضافته إلى مكتبة الفوج.';
      });
      await _loadData();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _statusMsg = 'فشل رفع الملف: ${e.toString().replaceFirst("Exception: ", "")}';
        });
      }
    }
  }

  Future<void> _toggleRecordingPublish(Map<String, dynamic> rec) async {
    final nextPublished = rec['is_published'] != true;
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      if (token == null || token.isEmpty) return;
      await ApiClient().put(
        '/teacher/recordings/${rec['id']}',
        body: {'is_published': nextPublished},
        token: token,
      );
      if (!mounted) return;
      setState(() {
        _statusMsg = nextPublished
            ? '✅ تم نشر التسجيل في المكتبة وإتاحته للتلاميذ.'
            : '⏸️ تم إخفاء التسجيل مؤقتاً كمسودة خاصة بالأستاذ.';
      });
      await _loadData();
    } catch (e) {
      if (mounted) {
        setState(() => _statusMsg = 'تعذر تغيير حالة النشر: $e');
      }
    }
  }

  Future<void> _showEditRecordingDialog(Map<String, dynamic> rec) async {
    final titleCtrl = TextEditingController(text: rec['title']?.toString() ?? '');
    final descCtrl = TextEditingController(text: rec['description']?.toString() ?? '');
    int? cohortId = (rec['cohort_id'] as num?)?.toInt();
    bool isPublished = rec['is_published'] != false;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: _brightCyan.withValues(alpha: 0.45)),
          ),
          title: const Row(
            children: [
              Icon(Icons.edit_note_rounded, color: _brightCyan, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'تعديل بيانات التسجيل في المكتبة',
                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'عنوان الدرس / التسجيل',
                    labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  decoration: InputDecoration(
                    labelText: 'وصف ومحتوى الحصة (اختياري)',
                    labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                if (_cohorts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int?>(
                        value: _cohorts.any((c) => (c['id'] as num?)?.toInt() == cohortId) ? cohortId : null,
                        isExpanded: true,
                        dropdownColor: const Color(0xFF0F172A),
                        style: const TextStyle(color: Colors.white, fontSize: 12.5),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('جلسة عامة (غير مرتبطة بفوج)'),
                          ),
                          ..._cohorts.map(
                            (c) => DropdownMenuItem<int?>(
                              value: (c['id'] as num).toInt(),
                              child: Text('الفوج: ${c['name']}'),
                            ),
                          ),
                        ],
                        onChanged: (v) => setDialogState(() => cohortId = v),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: const Color(0xFF10B981),
                  title: const Text(
                    'منشور وظاهر للتلاميذ المشتركين',
                    style: TextStyle(color: Colors.white, fontSize: 12.5),
                  ),
                  value: isPublished,
                  onChanged: (v) => setDialogState(() => isPublished = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      setDialogState(() => saving = true);
                      try {
                        final token = await AuthLocalDataSourceImpl().getToken();
                        await ApiClient().put(
                          '/teacher/recordings/${rec['id']}',
                          body: {
                            'title': titleCtrl.text.trim(),
                            'description': descCtrl.text.trim(),
                            'cohort_id': cohortId,
                            'is_published': isPublished,
                          },
                          token: token,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) {
                          setState(() => _statusMsg = '✅ تم حفظ التعديلات على التسجيل بنجاح.');
                          await _loadData();
                        }
                      } catch (e) {
                        if (ctx.mounted) setDialogState(() => saving = false);
                        if (mounted) setState(() => _statusMsg = 'تعذر حفظ التعديلات: $e');
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: _brightCyan,
                foregroundColor: Colors.black,
              ),
              child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ التعديلات', style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );

    titleCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _showEditMaterialDialog(Map<String, dynamic> mat) async {
    final titleCtrl = TextEditingController(text: mat['title']?.toString() ?? '');
    final descCtrl = TextEditingController(text: mat['description']?.toString() ?? '');
    String fileType = mat['file_type']?.toString() ?? 'pdf';
    if (!['pdf', 'summary', 'exercise', 'exam'].contains(fileType)) {
      fileType = 'pdf';
    }
    bool isPublished = mat['is_published'] != false;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: _electricPurple.withValues(alpha: 0.5)),
          ),
          title: const Text(
            'تعديل بيانات الملف التعليمي',
            style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'عنوان الملف / الملخص',
                    labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  decoration: InputDecoration(
                    labelText: 'وصف مختصر',
                    labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: fileType,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF0F172A),
                      style: const TextStyle(color: Colors.white, fontSize: 12.5),
                      items: const [
                        DropdownMenuItem(value: 'pdf', child: Text('ملف PDF')),
                        DropdownMenuItem(value: 'summary', child: Text('ملخص درس')),
                        DropdownMenuItem(value: 'exercise', child: Text('سلسلة تمارين')),
                        DropdownMenuItem(value: 'exam', child: Text('اختبار / موضوع')),
                      ],
                      onChanged: (v) => setDialogState(() => fileType = v ?? 'pdf'),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: const Color(0xFF10B981),
                  title: const Text(
                    'منشور في مكتبة التلاميذ',
                    style: TextStyle(color: Colors.white, fontSize: 12.5),
                  ),
                  value: isPublished,
                  onChanged: (v) => setDialogState(() => isPublished = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      setDialogState(() => saving = true);
                      try {
                        final token = await AuthLocalDataSourceImpl().getToken();
                        await ApiClient().put(
                          '/teacher/materials/${mat['id']}',
                          body: {
                            'title': titleCtrl.text.trim(),
                            'description': descCtrl.text.trim(),
                            'file_type': fileType,
                            'is_published': isPublished,
                          },
                          token: token,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) {
                          setState(() => _statusMsg = '✅ تم تحديث الملف التعليمي بنجاح.');
                          await _loadData();
                        }
                      } catch (e) {
                        if (ctx.mounted) setDialogState(() => saving = false);
                        if (mounted) setState(() => _statusMsg = 'تعذر تحديث الملف: $e');
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: _electricPurple,
                foregroundColor: Colors.white,
              ),
              child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ', style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );

    titleCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _previewRecording(Map<String, dynamic> rec) async {
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      if (token == null || token.isEmpty) return;
      final res = await ApiClient().get('/teacher/recordings/${rec['id']}/stream', token: token);
      final url = res['stream_url']?.toString() ?? '';
      if (url.isNotEmpty && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ProtectedRecordingPlayerScreen(
              title: rec['title']?.toString() ?? 'معاينة التسجيل',
              description: rec['description']?.toString(),
              streamUrl: url,
              watermarkText: 'معاينة الأستاذ',
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _deleteRecording(int id) async {
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      await ApiClient().delete('/teacher/recordings/$id', token: token);
      if (mounted) {
        setState(() => _statusMsg = '🗑️ تم حذف التسجيل من المكتبة.');
      }
      await _loadData();
    } catch (_) {}
  }

  Future<void> _deleteMaterial(int id) async {
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      await ApiClient().delete('/teacher/materials/$id', token: token);
      if (mounted) {
        setState(() => _statusMsg = '🗑️ تم حذف الملف التعليمي.');
      }
      await _loadData();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final headerTitle = widget.cohortName != null && widget.cohortName!.trim().isNotEmpty
        ? 'مكتبة الفوج: ${widget.cohortName}'
        : 'مكتبتي التعليمية وإدارة التسجيلات 📚';

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(context).viewInsets.bottom + 20),
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: Colors.white24, width: 1.2)),
      ),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.video_library_rounded, color: _brightCyan, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  headerTitle,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.white60),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          if (_cohorts.isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int?>(
                  value: _cohorts.any((c) => (c['id'] as num?)?.toInt() == _activeCohortFilterId)
                      ? _activeCohortFilterId
                      : null,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('عرض كل أفواج المكتبة (الكل)'),
                    ),
                    ..._cohorts.map(
                      (c) => DropdownMenuItem<int?>(
                        value: (c['id'] as num).toInt(),
                        child: Text('فوج: ${c['name']} (${c['subject'] ?? ''})'),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    setState(() {
                      _activeCohortFilterId = val;
                      if (val != null) _uploadTargetCohortId = val;
                    });
                    _loadData();
                  },
                ),
              ),
            ),
          ],
          if (_statusMsg != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _brightCyan.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _brightCyan.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_statusMsg!, style: const TextStyle(color: Colors.white, fontSize: 12)),
                  if (_isUploading && _uploadProgress > 0) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _uploadProgress,
                        minHeight: 5,
                        backgroundColor: Colors.white12,
                        color: _brightCyan,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (!_isLoading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(Icons.cloud_done_rounded, color: Color(0xFF10B981), size: 15),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'الحجم المستخدم في المكتبة: ${_libraryTotalGb.toStringAsFixed(2)} GB • يدعم رفع ملفات متعددة الجيجابايت وبثوث +5 ساعات',
                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          TextField(
            controller: _titleController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'عنوان التسجيل أو الملخص الجديد قبل الرفع (اختياري)',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.06),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          TabBar(
            controller: _tabController,
            indicatorColor: _brightCyan,
            labelColor: _brightCyan,
            unselectedLabelColor: Colors.white54,
            tabs: [
              Tab(text: 'الحصص المسجلة (${_recordings.length})'),
              Tab(text: 'الملخصات PDF (${_materials.length})'),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: _brightCyan))
                : TabBarView(
                    controller: _tabController,
                    children: [
                      // Tab 1: Recordings
                      ListView(
                        children: [
                          ElevatedButton.icon(
                            onPressed: _isUploading ? null : _uploadVideoFile,
                            icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                            label: Text(
                              _isUploading ? 'جارٍ رفع الفيديو...' : 'رفع حصة مسجلة (MP4 / WebM) إلى المكتبة',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _brightCyan,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_recordings.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'لا توجد تسجيلات في المكتبة بعد.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54, fontSize: 12.5),
                              ),
                            )
                          else
                            ..._recordings.map((r) {
                              final sizeBytes = (r['file_size_bytes'] as num?)?.toInt() ?? 0;
                              final sizeStr = sizeBytes > 0 ? ' • ${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB' : '';
                              final cohortLabel = r['cohort_name']?.toString() ?? '';
                              final isPublished = r['is_published'] != false;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isPublished
                                        ? const Color(0xFF10B981).withValues(alpha: 0.35)
                                        : Colors.amber.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.play_circle_filled_rounded, color: _brightCyan, size: 26),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                r['title']?.toString() ?? 'تسجيل',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13.5,
                                                ),
                                              ),
                                              Text(
                                                '${cohortLabel.isNotEmpty ? '$cohortLabel • ' : ''}${r['views_count'] ?? 0} مشاهدة$sizeStr',
                                                style: const TextStyle(color: Colors.white54, fontSize: 11),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: (isPublished ? const Color(0xFF10B981) : Colors.amber)
                                                .withValues(alpha: 0.16),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            isPublished ? 'منشور للتلاميذ' : 'مسودة مخفية',
                                            style: TextStyle(
                                              color: isPublished ? const Color(0xFF34D399) : Colors.amberAccent,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (r['description'] != null && r['description'].toString().trim().isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        r['description'].toString(),
                                        style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        TextButton.icon(
                                          onPressed: () => _toggleRecordingPublish(r),
                                          icon: Icon(
                                            isPublished ? Icons.visibility_off_outlined : Icons.publish_rounded,
                                            size: 16,
                                            color: isPublished ? Colors.amberAccent : const Color(0xFF10B981),
                                          ),
                                          label: Text(
                                            isPublished ? 'إخفاء' : 'نشر',
                                            style: TextStyle(
                                              color: isPublished ? Colors.amberAccent : const Color(0xFF10B981),
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => _showEditRecordingDialog(r),
                                          icon: const Icon(Icons.edit_rounded, size: 16, color: _brightCyan),
                                          label: const Text('تعديل', style: TextStyle(color: _brightCyan, fontSize: 11.5)),
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          tooltip: 'معاينة الفيديو',
                                          icon: const Icon(Icons.visibility_rounded, color: _brightCyan, size: 19),
                                          onPressed: () => _previewRecording(r),
                                        ),
                                        IconButton(
                                          tooltip: 'حذف التسجيل',
                                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 19),
                                          onPressed: () => _deleteRecording((r['id'] as num).toInt()),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                        ],
                      ),

                      // Tab 2: Materials
                      ListView(
                        children: [
                          ElevatedButton.icon(
                            onPressed: _isUploading ? null : _uploadMaterialFile,
                            icon: const Icon(Icons.upload_file_rounded, size: 18),
                            label: Text(
                              _isUploading ? 'جارٍ رفع الملف...' : 'رفع ملخص أو سلسلة تمارين (PDF / Word / صور)',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _electricPurple,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_materials.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'لا توجد ملفات أو ملخصات منشورة بعد.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54, fontSize: 12.5),
                              ),
                            )
                          else
                            ..._materials.map((m) {
                              final isPublished = m['is_published'] != false;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.white10),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.picture_as_pdf_rounded, color: _electricPurple, size: 26),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            m['title']?.toString() ?? 'ملف',
                                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                          ),
                                          Text(
                                            '${(m['file_type'] ?? 'pdf').toString().toUpperCase()} • ${m['downloads_count'] ?? 0} قراءة • ${isPublished ? 'منشور' : 'مخفي'}',
                                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'تعديل الملف',
                                      icon: const Icon(Icons.edit_rounded, color: _brightCyan, size: 19),
                                      onPressed: () => _showEditMaterialDialog(m),
                                    ),
                                    IconButton(
                                      tooltip: 'حذف الملف',
                                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 19),
                                      onPressed: () => _deleteMaterial((m['id'] as num).toInt()),
                                    ),
                                  ],
                                ),
                              );
                            }),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
