import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';
import '../../institutions/data/institution_remote_datasource.dart';
import '../domain/story_feed.dart';

/// Arabic message for a failed showcase request.
String showcaseErrorMessage(Object error) => institutionErrorMessage(error);

/// The signed-in teacher's or institution's public showcase, saved on the server
/// (/profile/*): profile photo, cover, 24-hour stories and profile items.
class ProfileShowcaseApi {
  final ApiClient apiClient;
  final Future<String?> Function() tokenProvider;

  ProfileShowcaseApi({ApiClient? apiClient, Future<String?> Function()? tokenProvider})
      : apiClient = apiClient ?? ApiClient(),
        tokenProvider = tokenProvider ?? (() => AuthLocalDataSourceImpl().getToken());

  static Map<String, dynamic> _map(dynamic v) => v is Map<String, dynamic> ? v : const <String, dynamic>{};

  Future<Map<String, dynamic>> fetchShowcase() async {
    final res = await apiClient.get('/profile/showcase', token: await tokenProvider());
    return _map(_map(res)['data']);
  }

  /// slot: "avatar" (profile photo / logo) or "cover". Returns the saved image URL.
  Future<String> uploadImage(String slot, Uint8List bytes, String filename) async {
    final res = await apiClient.postMultipartBytes(
      '/profile/images',
      fileField: 'image',
      bytes: bytes,
      filename: filename,
      fields: {'slot': slot},
      token: await tokenProvider(),
      timeout: const Duration(minutes: 2),
    );
    return _map(_map(res)['data'])['url']?.toString() ?? '';
  }

  Future<void> removeImage(String slot) async {
    await apiClient.delete('/profile/images/$slot', token: await tokenProvider());
  }

  /// Publishes a story. [mediaType] is text, image, video or file; media is required except for text.
  Future<Map<String, dynamic>> addStory({
    required String mediaType,
    String? text,
    Uint8List? media,
    String? filename,
    String? tag,
    String? linkUrl,
    String? linkTitle,
    bool isLiveAlert = false,
  }) async {
    final fields = <String, String>{
      'media_type': mediaType,
      if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
      if (tag != null && tag.isNotEmpty) 'tag': tag,
      if (linkUrl != null && linkUrl.isNotEmpty) 'link_url': linkUrl,
      if (linkTitle != null && linkTitle.isNotEmpty) 'link_title': linkTitle,
      'is_live_alert': isLiveAlert ? '1' : '0',
    };
    final token = await tokenProvider();
    final dynamic res;
    if (media != null && media.isNotEmpty && mediaType != 'text') {
      res = await apiClient.postMultipartBytes(
        '/profile/stories',
        fileField: 'media',
        bytes: media,
        filename: filename ?? 'story',
        fields: fields,
        token: token,
        timeout: const Duration(minutes: 5),
      );
    } else {
      res = await apiClient.post('/profile/stories', body: {...fields, 'is_live_alert': isLiveAlert}, token: token);
    }
    return _map(_map(res)['data']);
  }

  Future<void> deleteStory(String id) async {
    await apiClient.delete('/profile/stories/$id', token: await tokenProvider());
  }

  /// kind: workplace, student_result, cohort_schedule or gallery (gallery needs a file).
  /// Adds an entry. [photos] are several pictures of one student's result (at most 6).
  Future<Map<String, dynamic>> addItem(
    String kind,
    Map<String, dynamic> fields, {
    Uint8List? media,
    String? filename,
    List<({Uint8List bytes, String filename})> photos = const [],
  }) async {
    final token = await tokenProvider();
    final dynamic res;
    if (photos.isNotEmpty) {
      res = await apiClient.postMultipartFiles(
        '/profile/items',
        files: [for (final p in photos) (field: 'photos[]', bytes: p.bytes, filename: p.filename)],
        fields: {
          'kind': kind,
          for (final e in fields.entries)
            if (e.value != null) e.key: e.value is bool ? ((e.value as bool) ? '1' : '0') : e.value.toString(),
        },
        token: token,
        timeout: const Duration(minutes: 3),
      );
    } else if (media != null && media.isNotEmpty) {
      res = await apiClient.postMultipartBytes(
        '/profile/items',
        fileField: 'media',
        bytes: media,
        filename: filename ?? 'file',
        fields: {
          'kind': kind,
          for (final e in fields.entries)
            if (e.value != null) e.key: e.value is bool ? ((e.value as bool) ? '1' : '0') : e.value.toString(),
        },
        token: token,
        timeout: const Duration(minutes: 3),
      );
    } else {
      res = await apiClient.post('/profile/items', body: {'kind': kind, ...fields}, token: token);
    }
    return _map(_map(res)['data']);
  }

  Future<void> deleteItem(String id) async {
    await apiClient.delete('/profile/items/$id', token: await tokenProvider());
  }

  /// Stories bar of the students' home: the viewer's own teachers and schools first.
  Future<List<StoryFeedGroup>> fetchFeed() async {
    final res = await apiClient.get('/stories/feed', token: await tokenProvider());
    final data = _map(res)['data'];
    return (data is List ? data : const [])
        .whereType<Map<String, dynamic>>()
        .map(StoryFeedGroup.fromJson)
        .where((g) => g.stories.isNotEmpty)
        .toList();
  }

  /// Counts a view of someone's story (public).
  Future<void> recordView(String storyId) async {
    try {
      await apiClient.post('/stories/$storyId/view', body: const {});
    } catch (_) {
      // Views are a hint only.
    }
  }

  /// Sets a ready-made cover picture (teacher presets) through the platform settings.
  Future<void> setTeacherCoverUrl(String url) async {
    await apiClient.put('/teacher/platform', body: {
      'settings': {'cover_image_url': url}
    }, token: await tokenProvider());
  }
}
