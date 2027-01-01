import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/chat/presentation/widgets/cohort_chat_room_modal.dart';
import 'package:pindo_future_mobile/features/library/presentation/screens/protected_recording_player_screen.dart';

class CohortSessionHistoryView extends StatefulWidget {
  final String cohortId;
  final String cohortName;
  final String teacherName;
  final String subject;
  final String studentName;
  final String studentEmail;
  final int remainingCredits;
  final bool unlimitedSessions;
  final Function(String sessionId) onJoinLiveClassroom;

  /// Replaces the server in tests.
  final Future<Map<String, dynamic>> Function(int cohortId)? loadSessions;

  const CohortSessionHistoryView({
    super.key,
    required this.cohortId,
    required this.cohortName,
    required this.teacherName,
    required this.subject,
    required this.studentName,
    required this.studentEmail,
    required this.remainingCredits,
    this.unlimitedSessions = false,
    required this.onJoinLiveClassroom,
    this.loadSessions,
  });

  static void open(
    BuildContext context, {
    required String cohortId,
    required String cohortName,
    required String teacherName,
    required String subject,
    required String studentName,
    required String studentEmail,
    required int remainingCredits,
    bool unlimitedSessions = false,
    required Function(String sessionId) onJoinLiveClassroom,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CohortSessionHistoryView(
          cohortId: cohortId,
          cohortName: cohortName,
          teacherName: teacherName,
          subject: subject,
          studentName: studentName,
          studentEmail: studentEmail,
          remainingCredits: remainingCredits,
          unlimitedSessions: unlimitedSessions,
          onJoinLiveClassroom: onJoinLiveClassroom,
        ),
      ),
    );
  }

  @override
  State<CohortSessionHistoryView> createState() => _CohortSessionHistoryViewState();
}

class _CohortSessionHistoryViewState extends State<CohortSessionHistoryView> {
  int _selectedFilterIndex = 0; // 0: الكل, 1: السابقة, 2: القادمة

  bool _isLoadingSessions = false;

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _deepIndigo = Color(0xFF070B14);

  List<Map<String, dynamic>> _allSessions = [];

  /// The server did not answer: say so instead of showing an empty list.
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    final numericCohortId = int.tryParse(widget.cohortId);
    if (numericCohortId != null) {
      _isLoadingSessions = true;
      _loadRealSessions(numericCohortId);
    } else {
      _loadFailed = true;
    }
  }

  static Future<Map<String, dynamic>> _fetchSessions(int cohortId) async {
    final token = await AuthLocalDataSourceImpl().getToken();
    return Map<String, dynamic>.from(await ApiClient().get('/student/cohorts/$cohortId/sessions', token: token) as Map);
  }

  Future<void> _loadRealSessions(int cohortId) async {
    try {
      final res = await (widget.loadSessions ?? _fetchSessions)(cohortId);
      final rawList = (res['sessions'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();

      if (!mounted) return;
      setState(() {
        _allSessions = rawList.map((s) {
          final dur = (s['duration_minutes'] as num?)?.toInt() ?? 90;
          return <String, dynamic>{
            'index': (s['session_number'] as num?)?.toInt() ?? 1,
            'sessionId': s['session_id']?.toString() ?? widget.cohortId,
            'title': s['title']?.toString() ?? 'حصة دراسية',
            'date': s['date']?.toString() ?? '',
            'time': s['time']?.toString() ?? '',
            'status': s['status']?.toString() ?? 'قادمة',
            'duration': '$dur دقيقة',
            'isLive': s['is_live'] == true,
            'isPast': s['is_past'] == true,
            'recordingId': (s['recording_id'] as num?)?.toInt(),
            'hasRecording': s['has_recording'] == true,
          };
        }).toList();
        _isLoadingSessions = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingSessions = false;
          _loadFailed = true;
        });
      }
    }
  }

  Future<void> _openRecording(int recordingId, String title) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: _brightCyan),
      ),
    );
    try {
      final token = await AuthLocalDataSourceImpl().getToken();
      final res = await ApiClient().get('/student/recordings/$recordingId/stream', token: token);
      final signedUrl = res['stream_url']?.toString() ?? '';
      if (signedUrl.isEmpty) {
        throw Exception(res['message']?.toString() ?? 'رابط التسجيل غير متاح حالياً.');
      }
      final watermarkInfo = res['watermark'] as Map<String, dynamic>? ?? {};

      if (!mounted) return;
      Navigator.of(context).pop();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProtectedRecordingPlayerScreen(
            title: title,
            description: 'تسجيل حصة تفاعلية محمية ببصمة التلميذ: ${widget.studentName}.',
            streamUrl: signedUrl,
            watermarkText: watermarkInfo['watermark_text']?.toString() ??
                '${widget.studentName} • ${widget.studentEmail}',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredSessions = _allSessions.where((s) {
      if (_selectedFilterIndex == 1) return s['isPast'] == true;
      if (_selectedFilterIndex == 2) return s['isPast'] == false;
      return true;
    }).toList();

    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      backgroundColor: _deepIndigo,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.95),
        elevation: 0,
        title: Text(
          widget.cohortName,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          // Cohort Chat direct access button
          TextButton.icon(
            onPressed: () => CohortChatRoomModal.show(
              context,
              cohortId: widget.cohortId,
              cohortName: widget.cohortName,
              currentUserName: widget.studentName,
              currentUserRole: 'student',
            ),
            icon: const Icon(Icons.forum_outlined, color: _brightCyan, size: 18),
            label: const Text(
              'محادثة الفوج 💬',
              style: TextStyle(color: _brightCyan, fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Enrollment Header Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E1B4B), Color(0xFF0F172A)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: _electricPurple.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'المادة: ${widget.subject}',
                            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'الأستاذ المشرف: ${widget.teacherName}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      )),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _brightCyan.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _brightCyan),
                        ),
                        child: Text(
                          widget.unlimitedSessions ? 'فوج مجاني' : 'الرصيد: ${widget.remainingCredits} حصص متبقية',
                          style: const TextStyle(color: _brightCyan, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(color: Colors.white12, height: 1),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      _statPill('كل الحصص:', '${_allSessions.length}'),
                      _statPill('حضرت:', '$_attended'),
                      if (_absent > 0) _statPill('غبت:', '$_absent'),
                      if (_notHeld > 0) _statPill('لم تُعقد:', '$_notHeld'),
                    ],
                  ),
                  if (!widget.unlimitedSessions) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'الحصة التي تغيب عنها تُحسب من رصيدك. وإذا غاب الأستاذ فلا تُحسب عليك.',
                      style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.45),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Section Title & Filter Chips
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(child: Text(
                  'كل حصص الفوج',
                  style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                )),
                Text(
                  '${filteredSessions.length} حصة',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Filter Tabs
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  _filterButton(0, 'جميع الحصص (${_allSessions.length})'),
                  _filterButton(1, 'الحصص السابقة (${_allSessions.where((s) => s['isPast'] == true).length})'),
                  _filterButton(2, 'الحالية والقادمة (${_allSessions.where((s) => s['isPast'] != true).length})'),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Chronological Session Table Cards
            if (_isLoadingSessions)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator(color: _brightCyan)),
              )
            else if (_loadFailed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(children: [
                  const Text('تعذّر تحميل حصص الفوج. تحقّق من اتصال الإنترنت.',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 13.5)),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _loadFailed = false;
                        _isLoadingSessions = true;
                      });
                      _loadRealSessions(int.tryParse(widget.cohortId) ?? 0);
                    },
                    icon: const Icon(Icons.refresh_rounded, color: _brightCyan),
                    label: const Text('إعادة المحاولة', style: TextStyle(color: _brightCyan, fontWeight: FontWeight.bold)),
                  ),
                ]),
              )
            else if (filteredSessions.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white10),
                ),
                child: const Text(
                  'لا توجد حصص مجدولة في هذا الفلتر حالياً.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
              )
            else
              ...filteredSessions.map((session) => _sessionCard(session)),
          ],
        ),
      ),
    ));
  }

  // Only what the roll call and the live class recorded.
  int get _attended => _allSessions.where((s) => s['status'] == 'حاضر' || s['status'] == 'متأخر').length;
  int get _absent => _allSessions.where((s) => s['status'] == 'غائب').length;
  int get _notHeld => _allSessions.where((s) => s['status'] == 'لم تُعقد').length;

  Widget _statPill(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
        const SizedBox(width: 4),
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _filterButton(int index, String label) {
    final isSelected = _selectedFilterIndex == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedFilterIndex = index),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: isSelected ? _electricPurple : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isSelected ? Colors.white : Colors.white60,
              fontSize: 10.5,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }

  Widget _sessionCard(Map<String, dynamic> session) {
    final index = session['index'] as int;
    final title = session['title'] as String;
    final date = session['date'] as String;
    final time = session['time'] as String;
    final status = session['status'] as String;
    final duration = session['duration'] as String;
    final isLive = session['isLive'] as bool;
    final isPast = session['isPast'] as bool;
    final recordingId = session['recordingId'] as int?;

    Color statusColor;
    if (isLive) {
      statusColor = const Color(0xFFEF4444);
    } else if (status.contains('حاضر')) {
      statusColor = const Color(0xFF10B981);
    } else if (status.contains('متأخر')) {
      statusColor = const Color(0xFFF59E0B);
    } else if (status.contains('غائب')) {
      statusColor = const Color(0xFFF87171);
    } else if (status.contains('لم تُعقد')) {
      statusColor = Colors.white54;
    } else {
      statusColor = _brightCyan;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isLive ? const Color(0xFF1E1B4B) : const Color(0xFF0F172A).withValues(alpha: 0.70),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isLive ? const Color(0xFFEF4444) : Colors.white.withValues(alpha: 0.10),
          width: isLive ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: session number, date and status; the status goes below on a narrow phone.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _electricPurple.withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _electricPurple.withValues(alpha: 0.5)),
                ),
                child: Text(
                  'الحصة #$index',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '$date • $time',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: statusColor),
                ),
                child: Text(
                  status,
                  style: TextStyle(color: statusColor, fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Title
          Text(
            title,
            style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),

          // Duration / Info
          Row(
            children: [
              const Icon(Icons.timelapse_outlined, color: Colors.white54, size: 14),
              const SizedBox(width: 4),
              Text(
                'مدة الحصة: $duration',
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Action Button based on state
          if (isLive)
            SizedBox(
              width: double.infinity,
              height: 38,
              child: ElevatedButton.icon(
                onPressed: () => widget.onJoinLiveClassroom(
                  (session['sessionId']?.toString().isNotEmpty == true)
                      ? session['sessionId'].toString()
                      : widget.cohortId,
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.sensors, size: 16),
                label: const Text('ادخل الحصة فوراً 🔴 (بث مباشر)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
            )
          else if (isPast && recordingId != null)
            SizedBox(
              width: double.infinity,
              height: 38,
              child: OutlinedButton.icon(
                onPressed: () => _openRecording(recordingId, title),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: _brightCyan),
                  backgroundColor: _brightCyan.withValues(alpha: 0.08),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.play_circle_outline, size: 16, color: _brightCyan),
                label: const Text('مشاهدة التسجيل المحمي 🎬', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
            )
          else
            Text(
              !isPast
                  ? 'يصلك تذكير قبل الحصة.'
                  : session['hasRecording'] == true
                      ? 'تسجيل هذه الحصة غير مشمول في اشتراكك.'
                      : 'لا يوجد تسجيل لهذه الحصة.',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
        ],
      ),
    );
  }
}
