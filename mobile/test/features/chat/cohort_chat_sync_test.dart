import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/features/chat/services/cohort_chat_service.dart';

/// An open chat asks every 3 seconds: it must not download the whole room each time.
void main() {
  http.Response answer(Map<String, dynamic> data) => http.Response.bytes(
        utf8.encode(jsonEncode({'status': 'success', 'data': data})),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
  Map<String, dynamic> message(int id, String text) =>
      {'id': id, 'text': text, 'sender_id': 7, 'sender_name': 'أستاذ', 'message_type': 'text', 'read_count': 1};

  Future<List<String>> read(String room, MockClient server, {String token = 't'}) => http.runWithClient(
        () async => (await CohortChatService().fetchMessagesFromApi(room, token: token)).map((m) => m.text).toList(),
        () => server,
      );

  test('names the version it has, and keeps its messages when nothing changed', () async {
    final asked = <Map<String, String>>[];
    var unchanged = false;
    final server = MockClient((request) async {
      asked.add(request.url.queryParameters);
      return unchanged
          ? answer({'unchanged': true, 'version': 'v1'})
          : answer({'version': 'v1', 'messages': [message(1, 'سلام')]});
    });

    expect(await read('901', server), ['سلام']);
    unchanged = true;
    expect(await read('901', server), ['سلام']);
    expect(asked.first.containsKey('known_version'), isFalse);
    expect(asked.last, {'receipts': 'counts', 'known_version': 'v1'});

    // Another account on the same phone starts from nothing.
    unchanged = false;
    await read('901', server, token: 'other');
    expect(asked.last.containsKey('known_version'), isFalse);
  });

  test('works with a server that does not know versions', () async {
    final asked = <Map<String, String>>[];
    final server = MockClient((request) async {
      asked.add(request.url.queryParameters);
      return answer({'messages': [message(asked.length, 'م${asked.length}')]});
    });

    expect(await read('902', server), ['م1']);
    expect(await read('902', server), ['م2']);
    expect(asked.last.containsKey('known_version'), isFalse);
  });

  test('asks who has read a message only when the details are opened', () async {
    late Uri address;
    final server = MockClient((request) async {
      address = request.url;
      return answer({
        'read_by': [
          {'user_id': 1, 'name': 'أمين'}
        ],
        'unread_by': <Object>[],
      });
    });

    final readers = await http.runWithClient(() => CohortChatService().fetchReaders('903', '5', token: 't'), () => server);
    expect(address.path, endsWith('/cohorts/903/chat/messages/5/readers'));
    expect(readers.read, hasLength(1));
    expect(readers.unread, isEmpty);
  });
}
