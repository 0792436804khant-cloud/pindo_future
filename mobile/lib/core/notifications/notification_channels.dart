/// Android notification channels. IDs and the live sound name must match the backend
/// (backend/config/notifications.php) so pushes received while the app is closed use them.
class NotificationChannels {
  NotificationChannels._();

  static const String liveId = 'pindo_live';
  static const String liveName = 'بدء الحصص المباشرة';
  static const String liveDescription = 'تنبيه عالي الصوت عند بدء حصة مباشرة للانضمام فوراً';

  /// Raw resource android/app/src/main/res/raw/live_alert.wav
  static const String liveSound = 'live_alert';

  static const String sessionsId = 'pindo_sessions';
  static const String sessionsName = 'تذكيرات ومواعيد الحصص';
  static const String sessionsDescription = 'تذكيرات قبل الحصص، تغيير المواعيد والإلغاء';

  static const String generalId = 'pindo_general';
  static const String generalName = 'إشعارات عامة';
  static const String generalDescription = 'المدفوعات، المكتبة، الرسائل وغيرها';

  static String idFor(String channel) {
    switch (channel) {
      case 'live':
        return liveId;
      case 'sessions':
        return sessionsId;
      default:
        return generalId;
    }
  }
}
