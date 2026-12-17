import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/profile_showcase/data/profile_showcase_api.dart';
import 'package:pindo_future_mobile/features/profile_showcase/domain/story_feed.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/widgets/tabs/teacher_account_tab.dart';

/// Records every request and answers with [reply].
class _FakeServer {
  final List<http.Request> requests = [];
  final List<String> multipartBodies = [];
  Map<String, dynamic> Function(http.BaseRequest request) reply = (_) => {'status': 'success', 'data': {}};

  ProfileShowcaseApi api() => ProfileShowcaseApi(
        apiClient: ApiClient(client: MockClient(_handle), baseUrl: 'http://api.test/api/v1'),
        tokenProvider: () async => 'token',
      );

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    if ((request.headers['content-type'] ?? '').startsWith('multipart/')) {
      multipartBodies.add(latin1.decode(request.bodyBytes));
    }
    return http.Response.bytes(utf8.encode(jsonEncode(reply(request))), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});
  }
}

void main() {
  group('ProfileShowcaseApi', () {
    test('a text story is sent as JSON and a video story as a multipart upload', () async {
      final server = _FakeServer()
        ..reply = (_) => {
              'status': 'success',
              'data': {'id': 7, 'media_type': 'video', 'video_url': 'https://cdn.test/v.mp4', 'text': ''}
            };
      final api = server.api();

      await api.addStory(mediaType: 'text', text: '  مرحباً  ', isLiveAlert: true);
      final textRequest = server.requests.single;
      expect(textRequest.url.path, '/api/v1/profile/stories');
      final body = jsonDecode(textRequest.body) as Map<String, dynamic>;
      expect(body['media_type'], 'text');
      expect(body['text'], 'مرحباً');
      expect(body['is_live_alert'], true);

      final saved = await api.addStory(
        mediaType: 'video',
        media: Uint8List.fromList([1, 2, 3, 4]),
        filename: 'clip.mp4',
        linkUrl: 'https://example.com',
      );
      expect(server.requests.last.headers['content-type'], startsWith('multipart/form-data'));
      expect(server.multipartBodies.single, contains('name="media"; filename="clip.mp4"'));
      expect(server.multipartBodies.single, contains('name="link_url"'));
      expect(saved['video_url'], 'https://cdn.test/v.mp4');
    });

    test('photo, cover and items go to their endpoints', () async {
      final server = _FakeServer()
        ..reply = (r) => {
              'status': 'success',
              'data': r.url.path.endsWith('/images') ? {'url': 'https://cdn.test/a.jpg'} : {'id': 3, 'name': 'Lycée'}
            };
      final api = server.api();

      expect(await api.uploadImage('cover', Uint8List.fromList([0xFF, 0xD8, 1]), 'cover.jpg'), 'https://cdn.test/a.jpg');
      expect(server.multipartBodies.single, contains('name="slot"'));
      expect(server.multipartBodies.single, contains('cover'));

      await api.addItem('workplace', {'name': 'Lycée', 'is_current': true});
      expect(jsonDecode(server.requests.last.body), {'kind': 'workplace', 'name': 'Lycée', 'is_current': true});

      await api.deleteItem('3');
      expect(server.requests.last.method, 'DELETE');
      expect(server.requests.last.url.path, '/api/v1/profile/items/3');
    });

    test('the feed keeps groups that have stories', () async {
      final server = _FakeServer()
        ..reply = (_) => {
              'status': 'success',
              'data': [
                {
                  'owner_type': 'institution',
                  'owner_id': 4,
                  'name': 'Lingua',
                  'slug': 'lingua',
                  'is_mine': true,
                  'has_live_alert': false,
                  'stories': [
                    {'id': 9, 'media_type': 'image', 'image_url': 'https://cdn.test/s.jpg', 'text': 'DELF'}
                  ],
                },
                {'owner_type': 'teacher', 'owner_id': 2, 'name': 'Empty', 'stories': []},
              ],
            };

      final feed = await server.api().fetchFeed();

      expect(feed, hasLength(1));
      final group = feed.single;
      expect(group.isInstitution, isTrue);
      expect(group.isMine, isTrue);
      expect(group.stories.single.imageUrl, 'https://cdn.test/s.jpg');
      final profile = group.toProfile();
      expect(profile.name, 'Lingua');
      expect(profile.stories, hasLength(1));
    });
  });

  group('StoryFeedGroup', () {
    test('parses a teacher group', () {
      final group = StoryFeedGroup.fromJson({
        'owner_type': 'teacher',
        'owner_id': 5,
        'name': 'أ. سمير',
        'teacher_id': 'TCH_ONE',
        'has_live_alert': true,
        'stories': [
          {'id': 1, 'media_type': 'file', 'file_name': 'دروس.pdf', 'file_url': 'https://cdn.test/f.pdf'}
        ],
      });
      expect(group.isInstitution, isFalse);
      expect(group.hasLiveAlert, isTrue);
      expect(group.teacherId, 'TCH_ONE');
      expect(group.stories.single.fileUrl, 'https://cdn.test/f.pdf');
    });
  });

  testWidgets('deleting a saved workplace in the account tab deletes it on the server', (tester) async {
    final server = _FakeServer();
    final base = TeacherDashboardModel.mockFallback();
    final dashboard = base.copyWith(
      teacherProfile: base.teacherProfile.copyWith(workplaces: const [
        TeacherWorkplaceItem(
          id: '42',
          name: 'ثانوية الحرية',
          type: 'ثانوية',
          wilaya: 'قسنطينة',
          role: 'أستاذ',
          period: '2020',
          isCurrent: true,
        ),
      ]),
    );

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: Scaffold(
        body: TeacherAccountTab(
          dashboard: dashboard,
          onEditProfile: () {},
          onOpenAccountSettings: () {},
          onSignOut: () {},
          onPreviewShowcase: () {},
          showcaseApi: server.api(),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('ثانوية الحرية'), findsOneWidget);
    final deleteButton = find.descendant(
      of: find.ancestor(of: find.text('ثانوية الحرية'), matching: find.byType(Container)).first,
      matching: find.byIcon(Icons.delete_outline_rounded),
    );
    await tester.ensureVisible(deleteButton);
    await tester.tap(deleteButton);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('ثانوية الحرية'), findsNothing);
    expect(server.requests.single.method, 'DELETE');
    expect(server.requests.single.url.path, '/api/v1/profile/items/42');
  });
}
