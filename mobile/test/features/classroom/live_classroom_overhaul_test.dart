import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/security/anti_piracy_shield.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/classroom_controls_bar.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';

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

      expect(find.text('LIVE_VIDEO_STREAM'), findsNothing);
      expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    });
  });
}
