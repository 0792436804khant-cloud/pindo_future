import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/data/datasources/auth_local_datasource.dart';
import '../../../../library/presentation/screens/protected_recording_player_screen.dart';

class TeacherCohortLibraryModal extends StatefulWidget {
  final int cohortId;
  final String cohortName;

  const TeacherCohortLibraryModal({
    super.key,
    required this.cohortId,
    required this.cohortName,
  });

  static Future<void> show(
    BuildContext context, {
    required int cohortId,
    required String cohortName,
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
  String? _statusMsg;

  List<Map<String, dynamic>> _recordings = [];
  List<Map<String, dynamic>> _materials = [];

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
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
      final recRes = await api.get('/teacher/cohorts/${widget.cohortId}/recordings', token: token);
      final matRes = await api.get('/teacher/cohorts/${widget.cohortId}/materials', token: token);

      if (!mounted) return;
      setState(() {
        _recordings = (recRes['recordings'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _materials = (matRes['materials'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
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
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.video,
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;

      final file = picked.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        setState(() => _statusMsg = 'تعذر قراءة ملف الفيديو المختار.');
        return;
      }

      setState(() {
        _isUploading = true;
        _statusMsg = 'جارٍ رفع الفيديو وحفظه في مكتبة ${widget.cohortName}...';
      });

      final token = await AuthLocalDataSourceImpl().getToken();
      if (token == null || token.isEmpty) return;

      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      final sessionKey = 'LIB_${widget.cohortId}_${DateTime.now().millisecondsSinceEpoch}';

      await ApiClient().postMultipartBytes(
        '/teacher/sessions/$sessionKey/recordings/upload',
        fileField: 'video_file',
        bytes: bytes,
        filename: file.name,
        fields: {
          'title': title,
          'cohort_id': widget.cohortId.toString(),
          'save_mode': 'uploaded_file',
          'is_published': '1',
        },
        token: token,
      );

      _titleController.clear();
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _statusMsg = '✅ تم رفع التسجيل ونشره في مكتبة الفوج وإشعار التلاميذ.';
      });
      await _loadData();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _statusMsg = 'فشل رفع الفيديو: ${e.toString().replaceFirst("Exception: ", "")}';
        });
      }
    }
  }

  Future<void> _uploadMaterialFile() async {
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
        _statusMsg = 'جارٍ رفع الملف التعليمي إلى مكتبة ${widget.cohortName}...';
      });

      final token = await AuthLocalDataSourceImpl().getToken();
      if (token == null || token.isEmpty) return;

      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : file.name.replaceAll(RegExp(r'\.[^.]+$'), '');

      await ApiClient().postMultipartBytes(
        '/teacher/cohorts/${widget.cohortId}/materials/upload',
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
      await _loadData();
    } catch (_) {}
  }

  Future<void> _deleteMaterial(int id) async {
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      await ApiClient().delete('/teacher/materials/$id', token: token);
      await _loadData();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.90),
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
                  'مكتبة الفوج: ${widget.cohortName}',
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
              child: Text(_statusMsg!, style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
          TextField(
            controller: _titleController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'عنوان التسجيل أو الملخص (اختياري)',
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
                                'لا توجد تسجيلات في مكتبة هذا الفوج بعد.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54, fontSize: 12.5),
                              ),
                            )
                          else
                            ..._recordings.map((r) {
                              final sizeBytes = (r['file_size_bytes'] as num?)?.toInt() ?? 0;
                              final sizeStr = sizeBytes > 0 ? ' • ${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB' : '';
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
                                    const Icon(Icons.play_circle_filled_rounded, color: _brightCyan, size: 26),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            r['title']?.toString() ?? 'تسجيل',
                                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                          ),
                                          Text(
                                            '${r['views_count'] ?? 0} مشاهدة$sizeStr',
                                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.visibility_rounded, color: _brightCyan, size: 19),
                                      onPressed: () => _previewRecording(r),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 19),
                                      onPressed: () => _deleteRecording((r['id'] as num).toInt()),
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
                                'لا توجد ملفات أو ملخصات منشورة لهذا الفوج بعد.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54, fontSize: 12.5),
                              ),
                            )
                          else
                            ..._materials.map((m) {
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
                                            '${(m['file_type'] ?? 'pdf').toString().toUpperCase()} • ${m['downloads_count'] ?? 0} قراءة',
                                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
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
