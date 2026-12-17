import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/errors/exceptions.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/classroom/data/datasources/speaking_mode_remote_datasource.dart';
import 'package:pindo_future_mobile/features/classroom/data/models/room_connection_details_model.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/hand_raise_request.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/speaking_mode_state.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/speaking_report.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/controllers/speaking_mode_controller.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/classroom_controls_bar.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/raised_hands_dialog.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/speaking_panel.dart';

/// Plays the server: keeps the grants, enforces the limit and answers like the real API.
class FakeSpeakingDataSource implements SpeakingModeRemoteDataSource {
  bool enabled = true;
  int max = 6;
  final Map<int, String> grants = {};
  final List<String> calls = [];
  Object? failWith;
  List<int> roomStudents = [];

  SpeakingModeState get _state => SpeakingModeState(
        settings: SpeakingSettings(enabled: enabled, maxOpenMics: max),
        grants: [
          for (final e in grants.entries) SpeakingGrant(studentId: e.key, identity: 'student_${e.key}', name: e.value),
        ],
      );

  void _maybeFail() {
    final f = failWith;
    if (f != null) throw f;
  }

  @override
  Future<SpeakingModeState> fetchState(String sessionId) async {
    calls.add('get');
    _maybeFail();
    return _state;
  }

  @override
  Future<SpeakingModeState> setEnabled(String sessionId, bool value) async {
    calls.add('enabled:$value');
    _maybeFail();
    enabled = value;
    if (!value) grants.clear();
    return _state;
  }

  @override
  Future<SpeakingModeState> grant(String sessionId, int studentId) async {
    calls.add('grant:$studentId');
    _maybeFail();
    if (!grants.containsKey(studentId) && grants.length >= max) {
      throw ServerException(
        message: 'بلغت الحد الأقصى: $max مايكات مفتوحة.',
        statusCode: 409,
        data: const {'code': 'limit_reached'},
      );
    }
    grants[studentId] = 'S$studentId';
    return _state;
  }

  @override
  Future<SpeakingModeState> revoke(String sessionId, int studentId) async {
    calls.add('revoke:$studentId');
    _maybeFail();
    grants.remove(studentId);
    return _state;
  }

  @override
  Future<OpenAllResult> openAll(String sessionId) async {
    calls.add('open-all');
    _maybeFail();
    final opened = <int>[];
    final skipped = <int>[];
    for (final id in roomStudents) {
      if (grants.containsKey(id)) continue;
      if (grants.length < max) {
        grants[id] = 'S$id';
        opened.add(id);
      } else {
        skipped.add(id);
      }
    }
    return OpenAllResult(state: _state, opened: opened, skipped: skipped);
  }

  @override
  Future<SpeakingModeState> closeAll(String sessionId) async {
    calls.add('close-all');
    _maybeFail();
    grants.clear();
    return _state;
  }

  @override
  Future<bool> sync(String sessionId) async {
    calls.add('sync');
    return false;
  }

  final List<Map<int, int>> activity = [];
  Object? failActivityWith;
  SpeakingReport report = const SpeakingReport(title: 'حصة');

  @override
  Future<void> recordActivity(String sessionId, Map<int, int> secondsByStudent) async {
    final f = failActivityWith;
    if (f != null) throw f;
    activity.add(Map.of(secondsByStudent));
  }

  @override
  Future<SpeakingReport> fetchSessionReport(String sessionId) async {
    calls.add('report');
    return report;
  }

  @override
  Future<SpeakingReport> fetchCohortReport(int cohortId) async => report;
}

List<SpeakingStudentRow> _rows(int count, {Set<int> hands = const {}, Set<int> speaking = const {}}) => [
      for (var i = 1; i <= count; i++)
        SpeakingStudentRow(
          identity: 'student_$i',
          name: 'S$i',
          handRaised: hands.contains(i),
          isSpeaking: speaking.contains(i),
          isMicOn: speaking.contains(i),
        ),
    ];

void main() {
  group('speaking state from the server', () {
    test('parses the state and the student id in an identity', () {
      final state = SpeakingModeState.fromJson({
        'enabled': true,
        'max_open_mics': 6,
        'open_all_max_students': 30,
        'open_count': 1,
        'grants': [
          {'student_id': 7, 'identity': 'student_7', 'name': 'Amina', 'granted_at': '2026-12-16T10:00:00+00:00'},
        ],
      });

      expect(state.openCount, 1);
      expect(state.isGranted('student_7'), isTrue);
      expect(state.grants.single.name, 'Amina');
      expect(studentIdFromIdentity('student_42'), 42);
      expect(studentIdFromIdentity('teacher_3'), isNull);
      expect(studentIdFromIdentity('student_x'), isNull);
    });

    test('the room token carries the speaking settings, with defaults for older servers', () {
      final details = RoomConnectionDetailsModel.fromJson({
        'session': {
          'session_id': 'SES',
          'speaking': {'enabled': false, 'max_open_mics': 4, 'open_all_max_students': 20},
        },
        'participant': {'role': 'teacher', 'identity': 'teacher_1', 'can_publish': true},
      });
      expect(details.speaking.enabled, isFalse);
      expect(details.speaking.maxOpenMics, 4);
      expect(details.speaking.openAllMaxStudents, 20);

      final older = RoomConnectionDetailsModel.fromJson({'session': <String, dynamic>{}, 'participant': <String, dynamic>{}});
      expect(older.speaking.enabled, isTrue);
      expect(older.speaking.maxOpenMics, 6);
    });
  });

  group('API calls', () {
    test('each action uses the right method, path and body with the bearer token', () async {
      final seen = <String>[];
      final client = MockClient((request) async {
        seen.add('${request.method} ${request.url.path} ${request.body} ${request.headers['Authorization']}');
        final speaking = <String, dynamic>{
          'enabled': true,
          'max_open_mics': 6,
          'open_all_max_students': 30,
          'grants': [],
          if (request.url.path.endsWith('open-all')) ...{'opened': [5], 'skipped': [9]},
        };
        return http.Response(jsonEncode({'status': 'success', 'speaking': speaking}), 200,
            headers: {'content-type': 'application/json'});
      });
      final api = SpeakingModeRemoteDataSourceImpl(
        apiClient: ApiClient(client: client, baseUrl: 'https://x.test/api/v1'),
        tokenProvider: () async => 'TOKEN',
      );

      await api.fetchState('SES_1');
      await api.setEnabled('SES_1', false);
      await api.grant('SES_1', 5);
      await api.revoke('SES_1', 5);
      final all = await api.openAll('SES_1');
      await api.closeAll('SES_1');

      const base = '/api/v1/teacher/sessions/SES_1/speaking';
      expect(seen, [
        'GET $base  Bearer TOKEN',
        'PATCH $base {"enabled":false} Bearer TOKEN',
        'POST $base/grants {"student_id":5} Bearer TOKEN',
        'DELETE $base/grants/5  Bearer TOKEN',
        'POST $base/open-all  Bearer TOKEN',
        'POST $base/close-all  Bearer TOKEN',
      ]);
      expect(all.opened, [5]);
      expect(all.skipped, [9]);
    });
  });

  group('SpeakingModeController', () {
    late FakeSpeakingDataSource server;
    late SpeakingModeController speaking;

    setUp(() {
      server = FakeSpeakingDataSource();
      speaking = SpeakingModeController(dataSource: server, sessionId: 'SES');
    });

    test('toggle opens then closes a microphone', () async {
      expect(await speaking.toggle('student_3'), isNull);
      expect(speaking.isGranted('student_3'), isTrue);
      expect(speaking.openCount, 1);

      expect(await speaking.toggle('student_3'), isNull);
      expect(speaking.openCount, 0);
      expect(server.calls, ['grant:3', 'revoke:3']);
    });

    test('the server refusal is shown in Arabic and the state is kept', () async {
      server.max = 1;
      await speaking.grant(1);

      final message = await speaking.grant(2);

      expect(message, contains('بلغت الحد الأقصى'));
      expect(speaking.openCount, 1);
      expect(speaking.isFull, isTrue);
      expect(speaking.isPending(2), isFalse);
    });

    test('a refused account hides the panel', () async {
      server.failWith = const ServerException(message: 'This action is unauthorized.', statusCode: 403);

      final message = await speaking.refresh();

      expect(message, 'لا تملك صلاحية التحكم في مايكات هذه الحصة.');
      expect(speaking.isAvailable, isFalse);
    });

    test('a network failure gives a clear message', () async {
      server.failWith = const NetworkException(message: 'offline');
      expect(await speaking.grant(1), contains('تعذّر الاتصال بالخادم'));
    });

    test('a student id is required', () async {
      expect(await speaking.toggle('teacher_1'), isNotNull);
      expect(server.calls, isEmpty);
    });

    test('open all reports who did not fit', () async {
      server.roomStudents = List.generate(8, (i) => i + 1);

      final message = await speaking.openAll();

      expect(message, 'فُتح المايك لـ 6 تلميذ، ولم يتّسع الحد (6) لـ 2.');
      expect(speaking.openCount, 6);
    });

    test('open all is offered only up to the class size limit', () {
      expect(speaking.canOpenAll(0), isFalse);
      expect(speaking.canOpenAll(30), isTrue);
      expect(speaking.canOpenAll(31), isFalse);
    });

    test('turning the mode off closes every microphone', () async {
      await speaking.grant(1);
      await speaking.setEnabled(false);

      expect(speaking.isEnabled, isFalse);
      expect(speaking.openCount, 0);
      expect(speaking.canOpenAll(5), isFalse);
    });
  });

  group('teacher panel', () {
    late FakeSpeakingDataSource server;
    late SpeakingModeController speaking;
    late ValueNotifier<List<SpeakingStudentRow>> room;

    setUp(() {
      server = FakeSpeakingDataSource();
      speaking = SpeakingModeController(dataSource: server, sessionId: 'SES');
      room = ValueNotifier(_rows(3));
    });

    Future<void> pumpPanel(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
        home: Scaffold(body: SpeakingPanel(speaking: speaking, room: room, students: () => room.value)),
      ));
    }

    testWidgets('shows the counter and opens a microphone from the list', (tester) async {
      await pumpPanel(tester);
      expect(find.text('0/6'), findsOneWidget);
      expect(find.text('يستمع'), findsNWidgets(3));

      await tester.tap(find.byKey(const Key('speaking-toggle-student_2')));
      await tester.pumpAndSettle();

      expect(server.calls, ['grant:2']);
      expect(find.text('1/6'), findsOneWidget);
      expect(find.text('مسموح له بالكلام • المايك صامت'), findsOneWidget);

      room.value = _rows(3, speaking: {2});
      await tester.pump();
      expect(find.text('يتكلم الآن'), findsOneWidget);
    });

    testWidgets('a full room disables new microphones but not closing', (tester) async {
      server.max = 1;
      await speaking.grant(1);
      await pumpPanel(tester);

      expect(find.text('1/1'), findsOneWidget);
      final open = tester.widget<TextButton>(find.byKey(const Key('speaking-toggle-student_2')));
      final close = tester.widget<TextButton>(find.byKey(const Key('speaking-toggle-student_1')));
      expect(open.onPressed, isNull);
      expect(close.onPressed, isNotNull);
    });

    testWidgets('open all is hidden above 30 students, close all needs an open mic', (tester) async {
      room.value = _rows(31);
      await pumpPanel(tester);

      expect(find.byKey(const Key('speaking-open-all')), findsNothing);
      expect(find.textContaining('غير متاح فوق 30'), findsOneWidget);
      final closeAll = tester.widget<OutlinedButton>(find.byKey(const Key('speaking-close-all')));
      expect(closeAll.onPressed, isNull);
    });

    testWidgets('open all, then close all', (tester) async {
      server.roomStudents = [1, 2, 3];
      await pumpPanel(tester);

      await tester.tap(find.byKey(const Key('speaking-open-all')));
      await tester.pumpAndSettle();
      expect(find.text('3/6'), findsOneWidget);
      expect(find.text('فُتح المايك لـ 3 تلميذ.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('speaking-close-all')));
      await tester.pumpAndSettle();
      expect(find.text('0/6'), findsOneWidget);
    });

    testWidgets('switching the mode off hides the bulk buttons and disables opening', (tester) async {
      await pumpPanel(tester);

      await tester.tap(find.byKey(const Key('speaking-enabled-switch')));
      await tester.pumpAndSettle();

      expect(server.calls, ['enabled:false']);
      expect(find.text('التلاميذ يستمعون فقط في هذه الحصة'), findsOneWidget);
      expect(find.byKey(const Key('speaking-close-all')), findsNothing);
      final open = tester.widget<TextButton>(find.byKey(const Key('speaking-toggle-student_1')));
      expect(open.onPressed, isNull);
    });

    testWidgets('a microphone left open for a student who left can still be closed', (tester) async {
      await speaking.grant(9);
      await pumpPanel(tester);

      expect(find.textContaining('خرجوا من الحصة'), findsOneWidget);
      await tester.tap(find.byKey(const Key('speaking-toggle-student_9')));
      await tester.pumpAndSettle();
      expect(server.calls.last, 'revoke:9');
      expect(find.textContaining('خرجوا من الحصة'), findsNothing);
    });
  });

  group('raised hands', () {
    testWidgets('opening the microphone answers the hand', (tester) async {
      final server = FakeSpeakingDataSource();
      final speaking = SpeakingModeController(dataSource: server, sessionId: 'SES');
      final hands = ValueNotifier<List<HandRaiseRequest>>([
        HandRaiseRequest(participantIdentity: 'student_4', participantName: 'Yacine', timestamp: DateTime(2026, 12, 16, 9, 5)),
      ]);
      final lowered = <String>[];

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RaisedHandsDialog(
            listenable: hands,
            raisedHands: () => hands.value,
            onLowerHand: (id) {
              lowered.add(id);
              hands.value = [];
            },
            speaking: speaking,
          ),
        ),
      ));
      expect(find.text('1 تلميذ يطلب الكلام'), findsOneWidget);

      await tester.tap(find.byKey(const Key('hand-open-mic-student_4')));
      await tester.pumpAndSettle();

      expect(server.calls, ['grant:4']);
      expect(lowered, ['student_4']);
      expect(find.text('لا أحد يطلب الكلام الآن'), findsOneWidget);
    });

    testWidgets('without speaking mode only lowering the hand is offered', (tester) async {
      final hands = ValueNotifier<List<HandRaiseRequest>>([
        HandRaiseRequest(participantIdentity: 'student_4', participantName: 'Yacine', timestamp: DateTime(2026)),
      ]);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RaisedHandsDialog(listenable: hands, raisedHands: () => hands.value, onLowerHand: (_) {}),
        ),
      ));

      expect(find.byKey(const Key('hand-open-mic-student_4')), findsNothing);
      expect(find.byKey(const Key('hand-lower-student_4')), findsOneWidget);
    });
  });

  testWidgets('the controls bar shows the open microphones', (tester) async {
    var opened = false;
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: ClassroomControlsBar(
            canPublish: true,
            isMicEnabled: true,
            isCameraEnabled: true,
            onToggleMic: () {},
            onToggleCamera: () {},
            onLeaveSession: () {},
            onToggleChat: () {},
            onOpenSpeakingPanel: () => opened = true,
            openMicsCount: 3,
            maxOpenMics: 6,
          ),
        ),
      ),
    ));

    expect(find.text('3/6'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.record_voice_over_rounded));
    await tester.pump(const Duration(milliseconds: 300));
    expect(opened, isTrue);
  });
}
