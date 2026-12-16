import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/classroom/data/datasources/speaking_mode_remote_datasource.dart';
import 'package:pindo_future_mobile/features/classroom/domain/participant_roles.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/classroom_controls_bar.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/student_speaking_widgets.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';
import 'package:pindo_future_mobile/features/classroom/services/recording_scene.dart';

void main() {
  group('who is the host', () {
    test('a student with an open microphone is never taken for the teacher', () {
      expect(isHostParticipant('teacher_3', canPublish: false), isTrue);
      expect(isHostParticipant('teacher_3', canPublish: true), isTrue);
      expect(isHostParticipant('student_7', canPublish: true), isFalse);
      expect(isHostParticipant('student_7', canPublish: false), isFalse);
      expect(isHostParticipant('host_1', canPublish: true), isTrue);
    });

    test('the microphone is allowed only by a grant that includes it', () {
      expect(microphoneAllowedBy(canPublish: true, sources: const [kMicrophoneTrackSource]), isTrue);
      expect(microphoneAllowedBy(canPublish: true, sources: const []), isTrue);
      expect(microphoneAllowedBy(canPublish: true, sources: const [1]), isFalse, reason: 'camera only');
      expect(microphoneAllowedBy(canPublish: false, sources: const [kMicrophoneTrackSource]), isFalse);
    });
  });

  group('room service grant', () {
    test('opening and closing the grant is announced once each', () async {
      final room = LiveKitRoomService();
      addTearDown(room.dispose);
      final changes = <bool>[];
      final sub = room.speakingGrantChanges.listen(changes.add);
      addTearDown(sub.cancel);

      room.applyLocalPermissions(const ParticipantPermissions(canPublish: true));
      room.applyLocalPermissions(const ParticipantPermissions(canPublish: true));
      expect(room.isSpeakingGranted, isTrue);
      expect(room.canUseMicrophone, isTrue);

      room.applyLocalPermissions(const ParticipantPermissions(canPublish: false));
      await Future<void>.delayed(Duration.zero);

      expect(room.isSpeakingGranted, isFalse);
      expect(room.canUseMicrophone, isFalse);
      expect(changes, [true, false]);
    });

    test('a student cannot turn the microphone on without a grant', () async {
      final room = LiveKitRoomService();
      addTearDown(room.dispose);
      expect(await room.setStudentMicrophone(true), isNotNull);
    });
  });

  test('the student sync calls the right endpoint', () async {
    late http.Request seen;
    final api = SpeakingModeRemoteDataSourceImpl(
      apiClient: ApiClient(
        client: MockClient((request) async {
          seen = request;
          return http.Response(
            jsonEncode({
              'status': 'success',
              'speaking': {'enabled': true, 'granted': true},
            }),
            200,
          );
        }),
        baseUrl: 'https://x.test/api/v1',
      ),
      tokenProvider: () async => 'TOKEN',
    );

    expect(await api.sync('SES_1'), isTrue);
    expect(seen.method, 'POST');
    expect(seen.url.path, '/api/v1/sessions/SES_1/speaking/sync');
    expect(seen.headers['Authorization'], 'Bearer TOKEN');
  });

  test('the recording changes when a student starts or stops speaking', () {
    RecordingScene scene(List<dynamic> students) => RecordingScene.resolve(
          canvas: const Size(1280, 720),
          stage: RecordingStage.whiteboard,
          annotating: false,
          studentAudioTracks: students,
        );

    expect(scene(const []).studentAudioTracks, isEmpty);
    // Tracks without a device id still count as a change of the student list.
    expect(scene(const []).signature, isNot(scene([Object()]).signature));
  });

  group('student widgets', () {
    testWidgets('the grant banner asks before turning the microphone on', (tester) async {
      var turnedOn = false;
      var dismissed = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SpeakingGrantBanner(
              recorded: true,
              onTurnOn: () => turnedOn = true,
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      ));

      expect(find.text('سمح لك الأستاذ بالكلام'), findsOneWidget);
      expect(find.textContaining('سماعات الأذن'), findsOneWidget);
      expect(find.text('الحصة مسجلة: صوتك سيدخل التسجيل.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('speaking-turn-on')));
      expect(turnedOn, isTrue);
      await tester.tap(find.byTooltip('لاحقاً'));
      expect(dismissed, isTrue);
    });

    testWidgets('without recording the banner does not mention it', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SpeakingGrantBanner(recorded: false, onTurnOn: () {}, onDismiss: () {}),
        ),
      ));
      expect(find.textContaining('مسجلة'), findsNothing);
    });

    test('speaker names stay short', () {
      expect(SpeakersNowChip.label(['أمينة']), 'أمينة');
      expect(SpeakersNowChip.label(['أ', 'ب', 'ج', 'د', 'ه']), 'أ، ب، ج و2 آخرين');
    });

    testWidgets('speakers and the recorded badge render', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Column(children: [SpeakersNowChip(names: ['أمينة', 'ياسين']), RecordedClassBadge()]),
        ),
      ));
      expect(find.text('يتكلم: أمينة، ياسين'), findsOneWidget);
      expect(find.text('هذه الحصة مسجلة'), findsOneWidget);
    });

    testWidgets('nobody speaking shows nothing', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SpeakersNowChip(names: []))));
      expect(find.byKey(const Key('speakers-now')), findsNothing);
    });

    Future<void> pumpStudentBar(WidgetTester tester, {required bool canSpeak, VoidCallback? onMic}) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: ClassroomControlsBar(
              canPublish: false,
              canSpeak: canSpeak,
              isMicEnabled: false,
              isCameraEnabled: false,
              onToggleMic: onMic ?? () {},
              onToggleCamera: () {},
              onLeaveSession: () {},
              onToggleChat: () {},
              onRaiseHand: () {},
            ),
          ),
        ),
      ));
    }

    testWidgets('a student gets a microphone button only while allowed to speak', (tester) async {
      await pumpStudentBar(tester, canSpeak: false);
      expect(find.byIcon(Icons.mic_off), findsNothing);
      expect(find.byIcon(Icons.videocam), findsNothing);

      var toggled = false;
      await pumpStudentBar(tester, canSpeak: true, onMic: () => toggled = true);
      expect(find.byIcon(Icons.mic_off), findsOneWidget);
      expect(find.byIcon(Icons.videocam), findsNothing, reason: 'microphone only, never the camera');
      await tester.tap(find.byIcon(Icons.mic_off));
      await tester.pump(const Duration(milliseconds: 300));
      expect(toggled, isTrue);
    });
  });
}
