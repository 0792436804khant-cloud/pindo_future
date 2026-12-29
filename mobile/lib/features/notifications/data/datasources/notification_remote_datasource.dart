import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/core/notifications/web_push/web_push_subscription.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/notifications/data/models/app_notification_model.dart';

/// One page of the notification center as returned by GET /notifications.
class NotificationPage {
  final List<AppNotificationModel> items;
  final int unreadCount;
  final int latestId;

  const NotificationPage({required this.items, required this.unreadCount, required this.latestId});
}

abstract class NotificationRemoteDataSource {
  /// Newest first. With [afterId], only notifications created after it (incremental polling).
  Future<NotificationPage> fetch({int? afterId});
  Future<int?> markAsRead(int id);
  Future<void> markAllAsRead();
  Future<int?> dismiss(int id);
  Future<void> clearRead();
  Future<bool> registerDevice(String fcmToken, String platform);
  Future<void> unregisterDevice(String fcmToken);

  /// iPhone home-screen app and browsers: the server's key, then this browser's address.
  Future<String?> webPushKey();
  Future<void> registerBrowser(WebPushSubscription subscription);
  Future<void> unregisterBrowser(String endpoint);
  Future<int> broadcastSessionLive(String sessionId);
}

class NotificationRemoteDataSourceImpl implements NotificationRemoteDataSource {
  final ApiClient apiClient;
  final AuthLocalDataSource authLocalDataSource;

  NotificationRemoteDataSourceImpl({
    required this.apiClient,
    required this.authLocalDataSource,
  });

  Future<String?> _token() => authLocalDataSource.getToken();

  @override
  Future<NotificationPage> fetch({int? afterId}) async {
    final query = (afterId != null && afterId > 0) ? '?after_id=$afterId' : '';
    final response = await apiClient.get('/notifications$query', token: await _token());
    if (response is! Map<String, dynamic>) {
      return const NotificationPage(items: [], unreadCount: 0, latestId: 0);
    }
    final raw = response['data'] is List ? response['data'] as List : const [];
    return NotificationPage(
      items: raw
          .whereType<Map>()
          .map((item) => AppNotificationModel.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      unreadCount: (response['unread_count'] as num?)?.toInt() ?? 0,
      latestId: (response['latest_id'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<int?> markAsRead(int id) async {
    final response = await apiClient.post('/notifications/$id/read', body: {}, token: await _token());
    return response is Map ? (response['unread_count'] as num?)?.toInt() : null;
  }

  @override
  Future<void> markAllAsRead() async {
    await apiClient.post('/notifications/read-all', body: {}, token: await _token());
  }

  @override
  Future<int?> dismiss(int id) async {
    final response = await apiClient.delete('/notifications/$id', token: await _token());
    return response is Map ? (response['unread_count'] as num?)?.toInt() : null;
  }

  @override
  Future<void> clearRead() async {
    await apiClient.delete('/notifications/read', token: await _token());
  }

  @override
  Future<bool> registerDevice(String fcmToken, String platform) async {
    final response = await apiClient.post(
      '/devices',
      body: {'token': fcmToken, 'platform': platform},
      token: await _token(),
    );
    return response is Map && response['push_enabled'] == true;
  }

  @override
  Future<void> unregisterDevice(String fcmToken) async {
    await apiClient.post('/devices/unregister', body: {'token': fcmToken}, token: await _token());
  }

  @override
  Future<String?> webPushKey() async {
    final response = await apiClient.get('/devices/web-key', token: await _token());
    return response is Map ? response['public_key'] as String? : null;
  }

  @override
  Future<void> registerBrowser(WebPushSubscription subscription) async {
    await apiClient.post(
      '/devices/web',
      body: {'endpoint': subscription.endpoint, 'p256dh': subscription.p256dh, 'auth': subscription.auth},
      token: await _token(),
    );
  }

  @override
  Future<void> unregisterBrowser(String endpoint) async {
    await apiClient.post('/devices/web/unregister', body: {'endpoint': endpoint}, token: await _token());
  }

  @override
  Future<int> broadcastSessionLive(String sessionId) async {
    try {
      final response = await apiClient.post(
        '/sessions/$sessionId/notify-live',
        body: {},
        token: await _token(),
      );
      if (response is Map<String, dynamic> && response['recipients_count'] is int) {
        return response['recipients_count'] as int;
      }
      return 0;
    } catch (_) {
      return 0;
    }
  }
}
