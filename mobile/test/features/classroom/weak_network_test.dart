import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' show DisconnectReason;
import 'package:pindo_future_mobile/core/errors/failures.dart';
import 'package:pindo_future_mobile/features/classroom/domain/entities/room_connection_details.dart';
import 'package:pindo_future_mobile/features/classroom/domain/repositories/classroom_repository.dart';
import 'package:pindo_future_mobile/features/classroom/domain/usecases/get_room_token_usecase.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/controllers/classroom_controller.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/weak_network_widgets.dart';
import 'package:pindo_future_mobile/features/classroom/services/adaptive_publishing.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';
import 'package:pindo_future_mobile/features/classroom/services/rejoin_policy.dart';
import 'package:pindo_future_mobile/features/classroom/services/telemetry/live_quality_sample.dart';
import 'package:pindo_future_mobile/features/classroom/services/telemetry/webrtc_stats_parser.dart';

RoomConnectionDetails details({String role = 'student', String server = 'wss://one.test'}) => RoomConnectionDetails(
      serverUrl: server,
      token: 'jwt',
      sessionId: 'SES_1',
      role: role,
      identity: '${role}_1',
      canPublish: role == 'teacher',
      canSubscribe: true,
      expiresIn: 3600,
    );

class FakeTokens implements ClassroomRepository {
  int calls = 0;

  /// What the API answers on each call; the last one repeats.
  List<Object> answers = [details()];

  @override
  Future<RoomConnectionDetails> getRoomToken({required String sessionId, String? participantName}) async {
    final answer = answers[calls < answers.length ? calls : answers.length - 1];
    calls++;
    if (answer is RoomConnectionDetails) return answer;
    throw answer;
  }
}

class FakeRoom extends LiveKitRoomService {
  final List<({String server, bool resuming})> connects = [];
  bool Function(int call) succeeds = (_) => true;
  int disconnects = 0;

  @override
  Future<bool> connect(RoomConnectionDetails details, {bool resuming = false}) async {
    connects.add((server: details.serverUrl, resuming: resuming));
    return succeeds(connects.length);
  }

  @override
  Future<void> disconnect({bool notify = true}) async => disconnects++;
}

void main() {
  group('rejoin policy', () {
    test('comes back after an accident, never after a choice', () {
      for (final reason in [
        null,
        DisconnectReason.serverShutdown,
        DisconnectReason.reconnectAttemptsExceeded,
        DisconnectReason.signalingConnectionFailure,
        DisconnectReason.disconnected,
      ]) {
        expect(RejoinPolicy.shouldRejoin(reason), isTrue, reason: '$reason');
      }
      for (final reason in [
        DisconnectReason.clientInitiated,
        DisconnectReason.duplicateIdentity,
        DisconnectReason.participantRemoved,
        DisconnectReason.roomDeleted,
      ]) {
        expect(RejoinPolicy.shouldRejoin(reason), isFalse, reason: '$reason');
      }
    });

    test('waits longer each time, but never more than twelve seconds', () {
      final waits = [for (var i = 0; i < 8; i++) RejoinPolicy.delayBefore(i).inSeconds];
      expect(waits, [1, 2, 4, 8, 12, 12, 12, 12]);
    });
  });

  group('automatic rejoin', () {
    late FakeTokens tokens;
    late FakeRoom room;
    late ClassroomController controller;
    late Completer<void>? gate;

    setUp(() async {
      tokens = FakeTokens();
      room = FakeRoom();
      gate = null;
      controller = ClassroomController(
        getRoomTokenUseCase: GetRoomTokenUseCase(tokens),
        roomService: room,
        wait: (_) => gate?.future ?? Future<void>.value(),
      );
      expect(await controller.joinClassroom(sessionId: 'SES_1'), isTrue);
    });

    test('keeps trying by itself and follows the class to another server', () async {
      tokens.answers = [
        details(),
        const NetworkFailure(),
        const ServerFailure('restarting', 503),
        details(server: 'wss://two.test'),
      ];
      room.succeeds = (call) => call != 2; // The first attempt on the new server fails too.
      room.onConnectionLost!();
      expect(controller.isRejoining, isTrue);
      await pumpEventQueue();

      expect(controller.isRejoining, isFalse);
      expect(controller.state, ClassroomUiState.connected);
      expect(room.connects.last, (server: 'wss://two.test', resuming: true));
      expect(room.connects.first.resuming, isFalse);
      expect(room.disconnects, 0, reason: 'the whiteboard and the chat must survive');
    });

    test('stops with the reason when the server refuses', () async {
      tokens.answers = [details(), const ServerFailure('انتهت الحصة', 422)];
      room.onConnectionLost!();
      await pumpEventQueue();

      expect(controller.isRejoining, isFalse);
      expect(controller.state, ClassroomUiState.error);
      expect(controller.errorMessage, 'انتهت الحصة');
      expect(tokens.calls, 1 + RejoinPolicy.maxRefusals);
    });

    test('leaving while waiting cancels the return', () async {
      gate = Completer<void>();
      room.onConnectionLost!();
      await pumpEventQueue();
      await controller.leaveClassroom();
      gate!.complete();
      await pumpEventQueue();

      expect(room.connects, hasLength(1));
      expect(controller.isRejoining, isFalse);
    });

    test('closing the screen while waiting is harmless', () async {
      gate = Completer<void>();
      room.onConnectionLost!();
      controller.dispose();
      gate!.complete();
      await pumpEventQueue();
      expect(room.connects, hasLength(1));
    });

    test('the retry button after giving up continues the same class', () async {
      tokens.answers = [details(), const ServerFailure('no', 403)];
      room.onConnectionLost!();
      await pumpEventQueue();
      tokens.answers = [details()];
      expect(await controller.joinClassroom(sessionId: 'SES_1'), isTrue);
      expect(room.connects.last.resuming, isTrue);
    });
  });

  group('student on a weak line', () {
    test('goes to light video then to the voice alone, and back one step at a time', () {
      final governor = LiveQualityGovernor(floor: LiveQualityGovernor.voiceOnly)..reset(Duration.zero);
      final levels = <int>[];
      for (var s = 5; s <= 400; s += 5) {
        if (governor.update(at: Duration(seconds: s), quality: s <= 90 ? 'poor' : 'good')) levels.add(governor.level);
      }
      expect(levels, [1, 2, 1, 0]);
    });

    test('a broken voice counts, a muted microphone or a still screen does not', () {
      bool struggling(IncomingTrackStats track) => LiveQualitySample.isStruggling([track]);
      expect(struggling(const IncomingTrackStats(source: 'microphone', kbps: 24, concealedPct: 15)), isTrue);
      expect(struggling(const IncomingTrackStats(source: 'microphone', kbps: 24, lossPct: 20)), isTrue);
      expect(struggling(const IncomingTrackStats(source: 'microphone', kbps: 24, concealedPct: 2)), isFalse);
      expect(struggling(const IncomingTrackStats(source: 'microphone', kbps: 0, concealedPct: 100)), isFalse);
      expect(struggling(const IncomingTrackStats(source: 'camera', kbps: 100, freezeMs: 2500)), isTrue);
      expect(struggling(const IncomingTrackStats(source: 'screen_share', kbps: 5, freezeMs: 4000)), isFalse);
    });

    test('the voice-only choice is offered and can be undone', () async {
      final service = LiveKitRoomService();
      expect(StudentPlaybackQuality.selectable, contains(StudentPlaybackQuality.voiceOnly));
      await service.setStudentPlaybackQuality(StudentPlaybackQuality.voiceOnly);
      expect(service.isVoiceOnly, isTrue);
      expect(service.isDownlinkReduced, isFalse, reason: 'the student chose it');
      await service.resumeVideo();
      expect(service.isVoiceOnly, isFalse);
      service.dispose();
    });
  });

  group('widgets', () {
    Future<void> show(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(320, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: child)),
      ));
    }

    testWidgets('voice only says why and offers the video back', (tester) async {
      var resumed = 0;
      await show(tester, VoiceOnlyStage(automatic: true, onResumeVideo: () => resumed++));
      expect(find.textContaining('إنترنتك ضعيف'), findsOneWidget);
      await tester.tap(find.byKey(const Key('voice-only-resume')));
      expect(resumed, 1);

      await show(tester, VoiceOnlyStage(automatic: false, onResumeVideo: () {}));
      expect(find.textContaining('إنترنتك ضعيف'), findsNothing);
    });

    testWidgets('the return view fits a small phone and lets people leave', (tester) async {
      var left = false;
      await show(tester, RejoiningView(isTeacher: true, onLeave: () => left = true));
      await tester.ensureVisible(find.byKey(const Key('rejoin-leave')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('rejoin-leave')));
      expect(left, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
