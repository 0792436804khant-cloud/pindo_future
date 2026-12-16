import 'package:flutter/material.dart';

import '../../../../core/errors/exceptions.dart';
import '../../domain/entities/speaking_report.dart';

const _bg = Color(0xFF1E293B);
const _card = Color(0xFF0F172A);
const _border = Color(0xFF334155);
const _green = Color(0xFF10B981);

/// Speaking mode report for the teacher: how long each student was allowed to speak and how long
/// they were heard, for one class or for a whole cohort.
class SpeakingReportDialog extends StatefulWidget {
  final String heading;
  final Future<SpeakingReport> Function() load;

  const SpeakingReportDialog({super.key, required this.heading, required this.load});

  static Future<void> show(
    BuildContext context, {
    required String heading,
    required Future<SpeakingReport> Function() load,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => SpeakingReportDialog(heading: heading, load: load),
    );
  }

  @override
  State<SpeakingReportDialog> createState() => _SpeakingReportDialogState();
}

class _SpeakingReportDialogState extends State<SpeakingReportDialog> {
  late Future<SpeakingReport> _report = widget.load();

  String _errorText(Object? error) {
    if (error is ServerException && (error.statusCode == 403 || error.statusCode == 401)) {
      return 'لا تملك صلاحية رؤية هذا التقرير.';
    }
    if (error is NetworkException) return 'تعذّر الاتصال بالخادم. تحقق من الإنترنت.';
    if (error is ServerException) return error.message;
    return 'تعذّر تحميل التقرير.';
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: _bg,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.insights_rounded, color: _green, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.heading,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                  IconButton(
                    tooltip: 'تحديث',
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white60, size: 20),
                    onPressed: () => setState(() => _report = widget.load()),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    icon: const Icon(Icons.close, color: Colors.white60, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: FutureBuilder<SpeakingReport>(
                  future: _report,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (snapshot.hasError) {
                      return Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _errorText(snapshot.error),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      );
                    }
                    return _body(snapshot.requireData);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(SpeakingReport report) {
    final cohort = report.sessionsCount != null;
    if (report.lines.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Text(
          'لم يُفتح المايك لأي تلميذ بعد.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
      );
    }
    final longest = report.lines.fold<int>(1, (m, l) => l.allowedSeconds > m ? l.allowedSeconds : m);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            if (cohort) '${report.sessionsCount} حصة',
            'تكلّم ${report.studentsWhoSpoke} من ${report.lines.length} تلميذ',
            'المجموع ${formatSpeakingDuration(report.spokenSeconds)}',
          ].join(' • '),
          key: const Key('speaking-report-summary'),
          style: const TextStyle(color: Colors.white60, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: report.lines.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) => _line(report.lines[i], longest, cohort),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'وقت الكلام يقيسه جهاز الأستاذ أثناء الحصة، ولا يتجاوز الوقت الذي كان فيه المايك مفتوحاً.',
          style: TextStyle(color: Colors.white38, fontSize: 10.5),
        ),
      ],
    );
  }

  Widget _line(SpeakingReportLine line, int longest, bool cohort) {
    final details = <String>[
      if (line.grantsCount == 0) 'لم يُفتح له المايك' else 'فُتح المايك ${line.grantsCount} مرة',
      if (cohort && (line.sessionsWithMic ?? 0) > 0) 'في ${line.sessionsWithMic} حصة',
      if (line.allowedSeconds > 0) 'مسموح ${formatSpeakingDuration(line.allowedSeconds)}',
    ];
    return Container(
      key: Key('speaking-report-${line.studentId}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  line.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              Text(
                line.spokenSeconds > 0 ? formatSpeakingDuration(line.spokenSeconds) : 'لم يتكلم',
                style: TextStyle(
                  color: line.spokenSeconds > 0 ? _green : Colors.white38,
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // The open-microphone time in grey, the time actually heard in green.
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 6,
              child: Stack(
                children: [
                  Container(color: _border),
                  FractionallySizedBox(
                    widthFactor: (line.allowedSeconds / longest).clamp(0.0, 1.0),
                    child: Container(color: Colors.white24),
                  ),
                  FractionallySizedBox(
                    widthFactor: (line.spokenSeconds / longest).clamp(0.0, 1.0),
                    child: Container(color: _green),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(details.join(' • '), style: const TextStyle(color: Colors.white54, fontSize: 11)),
        ],
      ),
    );
  }
}
