import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/widgets/protected_web_video_player.dart';
import 'package:video_player/video_player.dart';

/// Stands in for ExoPlayer / AVPlayer: records commands, reports state like the real one.
class _FakePlayer extends VideoPlayerController {
  _FakePlayer(super.url, {this.failToOpen = false}) : super.networkUrl();

  final bool failToOpen;
  final calls = <String>[];

  @override
  Future<void> initialize() async {
    if (failToOpen) throw Exception('404');
    value = value.copyWith(
      isInitialized: true,
      duration: const Duration(minutes: 45),
      size: const Size(1280, 720),
    );
  }

  @override
  Future<void> play() async {
    calls.add('play');
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    calls.add('seek:${position.inSeconds}');
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');

  @override
  Future<void> setPlaybackSpeed(double speed) async => calls.add('speed:$speed');

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    await super.dispose();
  }
}

void main() {
  const url = 'https://example.test/api/v1/media/recordings/REC_1/stream?uid=1&expires=9&sig=x';
  _FakePlayer? fake;
  var failToOpen = false;

  setUp(() {
    failToOpen = false;
    fake = null;
    ProtectedWebVideoPlayer.createPlayerForTest = (uri) => fake = _FakePlayer(uri, failToOpen: failToOpen);
  });
  tearDown(() => ProtectedWebVideoPlayer.createPlayerForTest = null);

  Future<ProtectedVideoController> pump(WidgetTester tester, {String streamUrl = url}) async {
    final controller = ProtectedVideoController();
    await tester.pumpWidget(
      MaterialApp(home: ProtectedWebVideoPlayer(streamUrl: streamUrl, controller: controller)),
    );
    await tester.pump();
    return controller;
  }

  testWidgets('opens the signed stream, starts playing and reports the duration', (tester) async {
    final c = await pump(tester);
    expect(fake!.dataSource, url);
    expect(fake!.calls, contains('play'));
    expect(c.durationSeconds, 45 * 60);
    expect(c.isPlaying, isTrue);
    expect(c.hasError, isFalse);
  });

  testWidgets('the player controls drive the platform player', (tester) async {
    final c = await pump(tester);
    c.pause();
    c.seekTo(600);
    c.setSpeed(1.5);
    c.toggleMute();
    await tester.pump();
    expect(fake!.calls, containsAll(['pause', 'seek:600', 'speed:1.5', 'volume:0.0']));
    expect(c.positionSeconds, 600);
    expect(c.isPlaying, isFalse);
  });

  testWidgets('a stream that cannot be opened shows the error instead of spinning forever', (tester) async {
    failToOpen = true;
    final c = await pump(tester);
    expect(c.hasError, isTrue);
    expect(c.isBuffering, isFalse);
    expect(c.errorMessage, contains('تعذر تحميل الفيديو'));
  });

  testWidgets('leaving the screen releases the player', (tester) async {
    await pump(tester);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    expect(fake!.calls.last, 'dispose');
  });

  testWidgets('no player is created for a broken link', (tester) async {
    await pump(tester, streamUrl: 'not-a-url');
    expect(fake, isNull);
    expect(find.text('رابط الفيديو غير متاح حالياً.'), findsOneWidget);
  });
}
