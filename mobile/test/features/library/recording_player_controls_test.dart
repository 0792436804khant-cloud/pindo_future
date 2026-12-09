import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/widgets/dark_filter_chip.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/protected_web_video_player.dart';
import 'package:pindo_future_mobile/features/library/presentation/screens/protected_recording_player_screen.dart';
import 'package:pindo_future_mobile/features/library/presentation/widgets/recording_player_controls.dart';

class _FakeVideo {
  final calls = <String>[];
  double? lastSeek;
  double? lastSpeed;

  ProtectedVideoController attachTo(ProtectedVideoController c) {
    c.attach(
      onPlay: () {
        calls.add('play');
        c.updateState(playing: true, ended: false);
      },
      onPause: () {
        calls.add('pause');
        c.updateState(playing: false);
      },
      onSeek: (s) => lastSeek = s,
      onMute: (m) => calls.add('mute:$m'),
      onSpeed: (s) => lastSpeed = s,
    );
    return c;
  }
}

Future<ProtectedVideoController> _pump(WidgetTester tester, {Size size = const Size(800, 450)}) async {
  final controller = ProtectedVideoController();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: RecordingPlayerControls(
              controller: controller,
              isFullScreen: false,
              onToggleFullScreen: () {},
              autoHideAfter: const Duration(seconds: 3),
            ),
          ),
        ),
      ),
    ),
  );
  return controller;
}

double _opacity(WidgetTester tester) =>
    tester.widget<AnimatedOpacity>(find.byKey(const ValueKey('player_controls'))).opacity;

void main() {
  testWidgets('play / pause, ±10 s buttons and time display work like a normal video player', (tester) async {
    final video = _FakeVideo();
    final c = video.attachTo(await _pump(tester));
    c.updateState(duration: 600, position: 100);
    await tester.pump();

    expect(find.text('1:40 / 10:00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('player_play_pause')));
    await tester.pump();
    expect(video.calls, ['play']);

    await tester.tap(find.byKey(const ValueKey('player_forward_10')));
    await tester.pump();
    expect(video.lastSeek, 110);

    await tester.tap(find.byKey(const ValueKey('player_back_10')));
    await tester.pump();
    expect(video.lastSeek, 100);
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byKey(const ValueKey('player_play_pause')));
    await tester.pump();
    expect(video.calls, ['play', 'pause']);
  });

  testWidgets('seeking never leaves the video', (tester) async {
    final video = _FakeVideo();
    final c = video.attachTo(await _pump(tester));
    c.updateState(duration: 60, position: 55);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('player_forward_10')));
    await tester.pump();
    expect(video.lastSeek, 60);

    c.updateState(position: 3);
    await tester.tap(find.byKey(const ValueKey('player_back_10')));
    await tester.pump();
    expect(video.lastSeek, 0);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('double tap on the right / left half skips forward / back 10 seconds', (tester) async {
    final video = _FakeVideo();
    final c = video.attachTo(await _pump(tester));
    c.updateState(duration: 600, position: 300);
    await tester.pump();
    final area = tester.getRect(find.byKey(const ValueKey('player_gesture_area')));

    // Hide controls first so the taps land on the gesture area, not on a button.
    await tester.tapAt(area.topRight + const Offset(-20, 20));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(area.topRight + const Offset(-20, 20));
    await tester.pump();
    expect(video.lastSeek, 310);
    expect(find.byKey(const ValueKey('player_skip_flash')), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));

    await tester.tapAt(area.topLeft + const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(area.topLeft + const Offset(20, 20));
    await tester.pump();
    expect(video.lastSeek, 300);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('controls hide while playing and come back on tap; they stay while paused', (tester) async {
    final video = _FakeVideo();
    final c = video.attachTo(await _pump(tester));
    c.updateState(duration: 600, position: 0);
    await tester.pump();
    expect(_opacity(tester), 1);

    c.updateState(playing: true);
    await tester.pump(const Duration(seconds: 4));
    expect(_opacity(tester), 0);

    await tester.tap(find.byKey(const ValueKey('player_gesture_area')));
    await tester.pump(const Duration(milliseconds: 400)); // single tap waits for a double tap
    expect(_opacity(tester), 1);

    c.updateState(playing: false);
    await tester.pump(const Duration(seconds: 5));
    expect(_opacity(tester), 1);
  });

  testWidgets('speed menu offers 0.5x to 2x and applies the choice', (tester) async {
    final video = _FakeVideo();
    final c = video.attachTo(await _pump(tester));
    c.updateState(duration: 600);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('player_speed')));
    await tester.pumpAndSettle();
    for (final label in ['0.5x', '0.75x', 'عادي', '1.25x', '1.5x', '1.75x', '2x']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();
    expect(video.lastSpeed, 1.5);
    expect(c.playbackSpeed, 1.5);
  });

  testWidgets('an ended video offers replay from the start', (tester) async {
    final video = _FakeVideo();
    final c = video.attachTo(await _pump(tester));
    c.updateState(duration: 60, position: 60, ended: true);
    await tester.pump();
    expect(find.byIcon(Icons.replay_rounded), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('player_play_pause')));
    await tester.pump();
    expect(video.lastSeek, 0);
    expect(video.calls, ['play']);
  });

  test('time and speed labels read like YouTube', () {
    expect(RecordingPlayerControlsLabels.time(65), '1:05');
    expect(RecordingPlayerControlsLabels.time(3725), '1:02:05');
    expect(RecordingPlayerControlsLabels.speed(2), '2x');
    expect(RecordingPlayerControlsLabels.speed(1.25), '1.25x');
  });

  test('the video area is 16:9 but never pushes the controls off a wide screen', () {
    expect(playerStageHeight(400, 800), closeTo(225, 0.01));
    // 1873 px wide window (the reported screenshot): 16:9 would be 1053 px, taller than 850.
    expect(playerStageHeight(1873, 850), closeTo(552.5, 0.01));
  });

  testWidgets('subject chips always show their names on the dark background', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              DarkFilterChip(label: 'الرياضيات', selected: true, onTap: () {}),
              DarkFilterChip(label: 'الفيزياء', selected: false, onTap: () {}),
            ],
          ),
        ),
      ),
    );
    final unselected = tester.widget<Text>(find.text('الفيزياء'));
    expect(unselected.style!.color, DarkFilterChip.unselectedText);
    final box = tester.widget<AnimatedContainer>(
      find.ancestor(of: find.text('الفيزياء'), matching: find.byType(AnimatedContainer)),
    );
    expect((box.decoration! as BoxDecoration).color, DarkFilterChip.unselectedBackground);
    expect(tester.widget<Text>(find.text('الرياضيات')).style!.color, DarkFilterChip.selectedText);
  });
}
