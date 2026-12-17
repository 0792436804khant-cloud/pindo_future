import 'package:flutter/material.dart';

import '../controllers/speaking_mode_controller.dart';
import 'speaking_report_dialog.dart';

const _bg = Color(0xFF1E293B);
const _card = Color(0xFF0F172A);
const _border = Color(0xFF334155);
const _green = Color(0xFF10B981);
const _amber = Color(0xFFF59E0B);
const _red = Color(0xFFEF4444);

/// The teacher's microphones panel: who is in the room, whose microphone is open (3/6),
/// open or close one, open all (small classes only), close all, and the per-session switch.
class SpeakingPanel extends StatelessWidget {
  final SpeakingModeController speaking;

  /// Rebuilds the panel when the room changes (students join, speak, raise hands).
  final Listenable room;
  final List<SpeakingStudentRow> Function() students;

  const SpeakingPanel({
    super.key,
    required this.speaking,
    required this.room,
    required this.students,
  });

  /// Runs a speaking action and shows the server's answer (or a summary) at the bottom of the screen.
  Future<void> _act(BuildContext context, Future<String?> Function() action) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = await action();
    if (message == null || messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 3)));
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: _bg,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 620),
        child: ListenableBuilder(
          listenable: Listenable.merge([speaking, room]),
          builder: (context, _) {
            final rows = students();
            final inRoom = {for (final r in rows) r.identity};
            final away = speaking.state.grants.where((g) => !inRoom.contains(g.identity)).toList();

            return Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context),
                  const SizedBox(height: 10),
                  _enabledSwitch(context),
                  if (speaking.isEnabled) ...[
                    const SizedBox(height: 10),
                    _bulkActions(context, rows.length),
                  ],
                  const SizedBox(height: 12),
                  const Divider(color: _border, height: 1),
                  const SizedBox(height: 10),
                  Flexible(child: _list(context, rows, away)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final full = speaking.isFull;
    return Row(
      children: [
        const Icon(Icons.record_voice_over_rounded, color: _green, size: 22),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            'مايكات التلاميذ',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
        Container(
          key: const Key('speaking-counter'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: (full ? _amber : _green).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: full ? _amber : _green),
          ),
          // Kept left-to-right so it always reads "3/6".
          child: Text(
            '${speaking.openCount}/${speaking.maxOpenMics}',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: full ? _amber : _green, fontWeight: FontWeight.bold, fontSize: 13),
          ),
        ),
        IconButton(
          key: const Key('speaking-report-button'),
          tooltip: 'تقرير المشاركة في هذه الحصة',
          icon: const Icon(Icons.insights_rounded, color: Colors.white70, size: 20),
          onPressed: () => SpeakingReportDialog.show(
            context,
            heading: 'المشاركة في هذه الحصة',
            load: () async {
              // Send the seconds measured since the last batch first, so the report is current.
              await speaking.uploadSpeakingTime();
              return speaking.dataSource.fetchSessionReport(speaking.sessionId);
            },
          ),
        ),
        IconButton(
          tooltip: 'إغلاق',
          icon: const Icon(Icons.close, color: Colors.white60, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _enabledSwitch(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(10)),
      child: SwitchListTile(
        key: const Key('speaking-enabled-switch'),
        value: speaking.isEnabled,
        onChanged: speaking.isBulkBusy
            ? null
            : (value) => _act(context, () => speaking.setEnabled(value)),
        activeThumbColor: _green,
        dense: true,
        title: const Text('وضع التحدث', style: TextStyle(color: Colors.white, fontSize: 14)),
        subtitle: Text(
          speaking.isEnabled
              ? 'يمكنك فتح المايك لـ ${speaking.maxOpenMics} تلاميذ في نفس الوقت'
              : 'التلاميذ يستمعون فقط في هذه الحصة',
          style: const TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ),
    );
  }

  Widget _bulkActions(BuildContext context, int studentsInRoom) {
    final busy = speaking.isBulkBusy;
    final canOpenAll = speaking.canOpenAll(studentsInRoom);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (canOpenAll) ...[
              Expanded(
                child: FilledButton.icon(
                  key: const Key('speaking-open-all'),
                  onPressed: busy || speaking.isFull ? null : () => _act(context, speaking.openAll),
                  icon: const Icon(Icons.mic, size: 16),
                  label: const Text('فتح للجميع'),
                  style: FilledButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('speaking-close-all'),
                onPressed: busy || speaking.openCount == 0
                    ? null
                    : () => _act(context, speaking.closeAll),
                icon: const Icon(Icons.mic_off, size: 16),
                label: const Text('إغلاق الكل'),
                style: OutlinedButton.styleFrom(foregroundColor: _red, side: const BorderSide(color: _red)),
              ),
            ),
          ],
        ),
        if (!canOpenAll && studentsInRoom > speaking.settings.openAllMaxStudents)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'فتح المايك للجميع غير متاح فوق ${speaking.settings.openAllMaxStudents} تلميذاً. افتحه لكل تلميذ على حدة.',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
      ],
    );
  }

  Widget _list(BuildContext context, List<SpeakingStudentRow> rows, List away) {
    if (rows.isEmpty && away.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Text(
          'لا يوجد تلاميذ في الحصة الآن.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
      );
    }
    return ListView(
      shrinkWrap: true,
      children: [
        for (final row in rows) ...[_studentTile(context, row), const SizedBox(height: 6)],
        if (away.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: 8, bottom: 6),
            child: Text(
              'مايكات مفتوحة لتلاميذ خرجوا من الحصة (تعود لهم إن رجعوا)',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          for (final grant in away) ...[
            _studentTile(context, SpeakingStudentRow(identity: grant.identity, name: grant.name), away: true),
            const SizedBox(height: 6),
          ],
        ],
      ],
    );
  }

  Widget _studentTile(BuildContext context, SpeakingStudentRow row, {bool away = false}) {
    final granted = speaking.isGranted(row.identity);
    final id = row.studentId;
    final pending = id != null && speaking.isPending(id);
    final blockedByLimit = !granted && speaking.isFull;
    final canAct = id != null && !pending && !speaking.isBulkBusy && (granted || (speaking.isEnabled && !blockedByLimit));

    String status;
    Color statusColor;
    if (granted && row.isSpeaking) {
      status = 'يتكلم الآن';
      statusColor = _green;
    } else if (granted && row.isMicOn) {
      status = 'المايك مفتوح';
      statusColor = _green;
    } else if (granted) {
      status = away ? 'خارج الحصة' : 'مسموح له بالكلام • المايك صامت';
      statusColor = Colors.white54;
    } else if (row.handRaised) {
      status = 'رفع يده';
      statusColor = _amber;
    } else {
      status = 'يستمع';
      statusColor = Colors.white38;
    }

    return Container(
      key: Key('speaking-row-${row.identity}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: granted && row.isSpeaking ? _green : _border, width: granted && row.isSpeaking ? 1.6 : 1),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: (granted ? _green : _border).withValues(alpha: 0.3),
            child: row.handRaised
                ? const Icon(Icons.front_hand, color: _amber, size: 16)
                : Text(
                    row.name.isNotEmpty ? row.name.characters.first : '?',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                Text(status, style: TextStyle(color: statusColor, fontSize: 11)),
              ],
            ),
          ),
          if (pending)
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          else
            Tooltip(
              message: blockedByLimit ? 'بلغت الحد الأقصى (${speaking.maxOpenMics}). أغلق مايكاً أولاً.' : '',
              child: TextButton.icon(
                key: Key('speaking-toggle-${row.identity}'),
                onPressed: canAct ? () => _act(context, () => speaking.toggle(row.identity)) : null,
                icon: Icon(granted ? Icons.mic_off : Icons.mic, size: 15),
                label: Text(granted ? 'إغلاق' : 'فتح المايك', style: const TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: granted ? _red.withValues(alpha: 0.85) : _green.withValues(alpha: 0.85),
                  disabledForegroundColor: Colors.white38,
                  disabledBackgroundColor: _border,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
