enum BroadcastWindowState { tooEarly, open, expired }

class SessionWindowHelper {
  static const int earlyLeadMinutes = 15;
  static const int graceEndMinutes = 30;

  static BroadcastWindowState evaluateWindow(
    DateTime? scheduledAt, {
    int durationMinutes = 120,
    DateTime? now,
  }) {
    if (scheduledAt == null) {
      return BroadcastWindowState.open;
    }

    final current = now ?? DateTime.now();
    final opensAt = scheduledAt.subtract(const Duration(minutes: earlyLeadMinutes));
    final closesAt = scheduledAt.add(Duration(minutes: (durationMinutes > 0 ? durationMinutes : 120) + graceEndMinutes));

    if (current.isBefore(opensAt)) {
      return BroadcastWindowState.tooEarly;
    }
    if (current.isAfter(closesAt)) {
      return BroadcastWindowState.expired;
    }
    return BroadcastWindowState.open;
  }

  static BroadcastWindowState evaluateFromRaw(
    String? rawScheduledAt, {
    int durationMinutes = 120,
    DateTime? now,
  }) {
    final dt = parseScheduledAt(rawScheduledAt);
    return evaluateWindow(dt, durationMinutes: durationMinutes, now: now);
  }

  static DateTime? parseScheduledAt(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw.trim())?.toLocal();
  }

  static String formatArabicSchedule(String? rawScheduledAt, {DateTime? now}) {
    final dt = parseScheduledAt(rawScheduledAt);
    if (dt == null) return rawScheduledAt ?? '';
    return formatDateTimeArabic(dt, now: now);
  }

  static String formatDateTimeArabic(DateTime dt, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final timeStr = '$hh:$mm';

    if (target == today) return 'اليوم $timeStr';
    if (target == today.add(const Duration(days: 1))) return 'غداً $timeStr';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} • $timeStr';
  }
}
