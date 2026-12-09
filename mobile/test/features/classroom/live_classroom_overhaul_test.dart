import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:pindo_future_mobile/core/security/anti_piracy_shield.dart';
import 'package:pindo_future_mobile/features/classroom/data/models/room_connection_details_model.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/classroom_controls_bar.dart';
import 'package:pindo_future_mobile/features/classroom/services/codec_capability_helper.dart';
import 'package:pindo_future_mobile/features/classroom/services/live_upload_speed_test.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';
import 'package:pindo_future_mobile/features/library/presentation/screens/protected_recording_player_screen.dart';

void main() {
  group('Live Classroom Role Separation, Fullscreen, Audio & Anti-Piracy Tests', () {
    testWidgets('Student ClassroomControlsBar hides all teacher publishing tools', (tester) async {
      bool fullscreenTapped = false;
      bool rotationTapped = false;
      bool fitTapped = false;
      bool handRaisedTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ClassroomControlsBar(
                canPublish: false,
                isMicEnabled: false,
                isCameraEnabled: false,
                onToggleMic: () {},
                onToggleCamera: () {},
                onSwitchCamera: () {},
                onToggleScreenShare: () {},
                onToggleWhiteboard: () {},
                onToggleScreenAnnotation: () {},
                onOpenRecordingSheet: () {},
                onOpenRaisedHandsQueue: () {},
                onRaiseHand: () => handRaisedTapped = true,
                onToggleFullScreen: () => fullscreenTapped = true,
                onToggleVideoFit: () => fitTapped = true,
                onToggleRotation: () => rotationTapped = true,
                onLeaveSession: () {},
                onToggleChat: () {},
                participantsCount: 5,
              ),
            ),
          ),
        ),
      );

      // Student must NOT see teacher-only icons
      expect(find.byIcon(Icons.mic), findsNothing);
      expect(find.byIcon(Icons.mic_off), findsNothing);
      expect(find.byIcon(Icons.videocam), findsNothing);
      expect(find.byIcon(Icons.videocam_off), findsNothing);
      expect(find.byIcon(Icons.cameraswitch_rounded), findsNothing);
      expect(find.byIcon(Icons.screen_share), findsNothing);
      expect(find.byIcon(Icons.draw), findsNothing);
      expect(find.byIcon(Icons.gesture_rounded), findsNothing);
      expect(find.byIcon(Icons.fiber_manual_record_rounded), findsNothing);

      // Student MUST see student + viewport controls
      expect(find.byIcon(Icons.front_hand), findsOneWidget);
      expect(find.byIcon(Icons.chat_bubble_outline), findsOneWidget);
      expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
      expect(find.byIcon(Icons.screen_rotation_rounded), findsOneWidget);
      expect(find.byIcon(Icons.fit_screen_rounded), findsOneWidget);
      expect(find.byIcon(Icons.call_end), findsOneWidget);

      await tester.tap(find.byIcon(Icons.front_hand));
      await tester.tap(find.byIcon(Icons.fullscreen_rounded));
      await tester.tap(find.byIcon(Icons.screen_rotation_rounded));
      await tester.tap(find.byIcon(Icons.fit_screen_rounded));
      await tester.pump();

      expect(handRaisedTapped, isTrue);
      expect(fullscreenTapped, isTrue);
      expect(rotationTapped, isTrue);
      expect(fitTapped, isTrue);
    });

    testWidgets('Teacher ClassroomControlsBar shows full studio controls including camera switch', (tester) async {
      bool switchCamTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ClassroomControlsBar(
                canPublish: true,
                isMicEnabled: true,
                isCameraEnabled: true,
                onToggleMic: () {},
                onToggleCamera: () {},
                onSwitchCamera: () => switchCamTapped = true,
                onToggleScreenShare: () {},
                onToggleWhiteboard: () {},
                onToggleScreenAnnotation: () {},
                onOpenRecordingSheet: () {},
                onOpenRaisedHandsQueue: () {},
                onToggleFullScreen: () {},
                onLeaveSession: () {},
                onToggleChat: () {},
                participantsCount: 2,
              ),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.mic), findsOneWidget);
      expect(find.byIcon(Icons.videocam), findsOneWidget);
      expect(find.byIcon(Icons.cameraswitch_rounded), findsOneWidget);
      expect(find.byIcon(Icons.screen_share), findsOneWidget);
      expect(find.byIcon(Icons.draw), findsOneWidget);
      expect(find.byIcon(Icons.gesture_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.cameraswitch_rounded));
      await tester.pump();
      expect(switchCamTapped, isTrue);
    });

    test('LiveKitRoomService defaults to balanced low-latency 720p preset and strict noise filtering', () {
      final service = LiveKitRoomService();
      expect(service.qualityPreset, LiveStreamQualityPreset.highHd);
      expect(service.qualityPreset.cameraParameters.encoding?.maxFramerate, 30);
      expect(service.isNoiseFilterStrict, isTrue);
      expect(service.isAutoGainEnabled, isFalse);
      service.dispose();
    });

    testWidgets('AntiPiracyShield blacks out child content on app switcher / lifecycle pause', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AntiPiracyShield(
            studentName: 'Student Test',
            studentId: 'STU_99',
            studentEmail: 'stu@test.dz',
            autoEnable: false,
            child: Scaffold(body: Text('LIVE_VIDEO_STREAM')),
          ),
        ),
      );

      expect(find.text('LIVE_VIDEO_STREAM'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();

      // The curtain covers the stream while the live views stay mounted underneath.
      expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
      expect(find.text('LIVE_VIDEO_STREAM'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
    });

    testWidgets('AntiPiracyShield turns itself off for the teacher so the screen stays shareable', (tester) async {
      Widget shield({required bool enabled}) => MaterialApp(
            home: AntiPiracyShield(
              studentName: 'Teacher',
              studentId: 'T_1',
              studentEmail: 't@test.dz',
              autoEnable: false,
              enabled: enabled,
              child: const Scaffold(body: Text('STAGE')),
            ),
          );

      await tester.pumpWidget(shield(enabled: true));
      await tester.pumpWidget(shield(enabled: false));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    });

    test('RoomConnectionDetailsModel parses cohort_id and recording_enabled for auto-recording', () {
      final model = RoomConnectionDetailsModel.fromJson({
        'server_url': 'wss://livekit.example.com',
        'token': 'jwt_abc',
        'session': {
          'session_id': 'SES_123',
          'cohort_id': 42,
          'recording_enabled': true,
        },
        'participant': {
          'role': 'teacher',
          'identity': 'teacher_7',
          'can_publish': true,
          'can_subscribe': true,
          'expires_in': 21600,
        },
      });

      expect(model.sessionId, 'SES_123');
      expect(model.cohortId, 42);
      expect(model.recordingEnabled, isTrue);
    });

    testWidgets('ProtectedRecordingPlayerScreen uses real playback controls and removes fake static timer', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ProtectedRecordingPlayerScreen(
            title: 'درس الدوال الأسية',
            streamUrl: 'https://pindofuture-production.up.railway.app/api/v1/media/recordings/REC_ABC/stream?uid=1&expires=9999999999&sig=abc',
            watermarkText: 'أحمد • STU-1',
          ),
        ),
      );

      // Shown in the app bar and again above the description.
      expect(find.text('درس الدوال الأسية'), findsWidgets);
      expect(find.text('23:45 / 90:00'), findsNothing);
      expect(find.text('0:00 / 0:00'), findsOneWidget);
      expect(find.text('1x'), findsOneWidget);
      expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
      expect(find.byKey(const ValueKey('player_progress')), findsOneWidget);
    });

    test('Smart 4K split configures 720p camera + 2160p@15fps screen share and ABR simulcast layers', () {
      const smart = LiveStreamQualityPreset.smart4k;
      expect(smart.cameraParameters.dimensions.width, 1280);
      expect(smart.cameraParameters.dimensions.height, 720);
      expect(smart.cameraParameters.encoding?.maxFramerate, 30);
      expect(smart.screenShareParameters.dimensions.width, 3840);
      expect(smart.screenShareParameters.dimensions.height, 2160);
      expect(smart.screenShareParameters.encoding?.maxFramerate, 15);
      expect(smart.screenShareParameters.encoding?.maxBitrate, 12000 * 1000);
      expect(smart.screenShareSimulcastLayers.length, 2);

      const full = LiveStreamQualityPreset.full4k;
      expect(full.cameraParameters.dimensions.width, 3840);
      expect(full.cameraParameters.dimensions.height, 2160);
      expect(full.cameraParameters.encoding?.maxBitrate, 15000 * 1000);
      expect(full.cameraSimulcastLayers.length, 2);

      final codec = resolveOptimalVideoCodecs(preferredOrder: const ['h265', 'av1', 'vp9', 'h264']);
      expect(codec.primaryCodec, 'h265');
      expect(codec.backupCodec, 'h264');
      expect(codec.hardwareAccelerated, isTrue);
    });

    test('camera keeps its frame rate and the shared screen its sharpness under pressure', () {
      final options = LiveKitRoomService().buildVideoPublishOptionsForTest();
      // Unset = LiveKit's per-source default, not one setting for both.
      expect(options.degradationPreference, isNull);
      expect(getDefaultDegradationPreference(TrackSource.camera), DegradationPreference.maintainFramerate);
      expect(getDefaultDegradationPreference(TrackSource.screenShareVideo), DegradationPreference.maintainResolution);
    });

    test('every simulcast layer is lighter than the main video (no duplicate encodes)', () {
      for (final preset in LiveStreamQualityPreset.values) {
        for (final (main, layers, kind) in [
          (preset.cameraParameters, preset.cameraSimulcastLayers, 'camera'),
          (preset.screenShareParameters, preset.screenShareSimulcastLayers, 'screen'),
        ]) {
          final reason = '${preset.name} $kind';
          expect(layers, isNotEmpty, reason: reason);
          expect(layers.length, lessThanOrEqualTo(2), reason: reason);
          for (var i = 0; i < layers.length; i++) {
            expect(layers[i].dimensions.max(), lessThan(main.dimensions.max()), reason: '$reason layer $i');
            expect(layers[i].encoding!.maxBitrate, lessThan(main.encoding!.maxBitrate), reason: '$reason layer $i');
            if (i > 0) {
              expect(layers[i].dimensions.max(), greaterThan(layers[i - 1].dimensions.max()), reason: '$reason order');
            }
          }
        }
      }
    });

    test('UploadSpeedTestResult auto-falls back from 4K when upload < 15 Mbps and probes endpoint', () async {
      final fiber = UploadSpeedTestResult.fromMeasuredMbps(28.5);
      expect(fiber.meets4kRequirement, isTrue);
      expect(fiber.recommendedPresetName, 'smart4k');
      expect(fiber.warningMessage, isNull);

      final vdsl = UploadSpeedTestResult.fromMeasuredMbps(10.2);
      expect(vdsl.meets4kRequirement, isFalse);
      expect(vdsl.recommendedPresetName, 'ultraMax');
      expect(vdsl.warningMessage, contains('1080p'));

      final weak4g = UploadSpeedTestResult.fromMeasuredMbps(3.5);
      expect(weak4g.recommendedPresetName, 'highHd');

      final critical = UploadSpeedTestResult.fromMeasuredMbps(1.4);
      expect(critical.recommendedPresetName, 'dataSaver');

      final mockClient = MockClient((req) async {
        expect(req.url.path, endsWith('/sessions/network-probe'));
        return http.Response('{"status":"success"}', 200);
      });
      final service = LiveKitRoomService();
      final res = await service.runPreLiveUploadCheck(
        authToken: 'tok_123',
        probeService: LiveUploadSpeedTestService(client: mockClient, baseUrl: 'https://example.test/api/v1'),
        applyRecommendation: true,
      );
      expect(res.probeFailed, isFalse);
      expect(res.measuredUploadMbps, isNotNull);
      expect(service.studentPlaybackQuality, StudentPlaybackQuality.autoAbr);
      service.dispose();
    });

    test('Default video codec prioritizes universal H.264 with VP8 backup across Web/iOS/Android', () {
      final defaultCodec = resolveOptimalVideoCodecs();
      expect(defaultCodec.primaryCodec, 'h264');
      expect(defaultCodec.backupCodec, 'vp8');
      expect(defaultCodec.hardwareAccelerated, isTrue);
    });

    testWidgets('ClassroomControlsBar shows uncropped contain toggle when isVideoFillCover is false', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClassroomControlsBar(
              canPublish: false,
              isMicEnabled: false,
              isCameraEnabled: false,
              isVideoFillCover: false,
              onToggleMic: () {},
              onToggleCamera: () {},
              onToggleVideoFit: () {},
              onLeaveSession: () {},
              onToggleChat: () {},
            ),
          ),
        ),
      );

      expect(VideoViewFit.contain, isNot(VideoViewFit.cover));
      expect(find.byIcon(Icons.aspect_ratio_rounded), findsOneWidget);
      expect(find.byTooltip('تمديد البث لملء الأطراف'), findsOneWidget);
    });
  });
}
