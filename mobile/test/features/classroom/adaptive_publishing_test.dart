import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' show VideoParameters;
import 'package:pindo_future_mobile/features/classroom/services/adaptive_publishing.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';

void main() {
  late LiveQualityGovernor governor;
  late int clock;

  setUp(() {
    governor = LiveQualityGovernor()..reset(Duration.zero);
    clock = 0;
  });

  /// Feeds the same observation every 5 seconds and returns the second of each change.
  List<int> run(int seconds, {String quality = 'excellent', String? limit, bool reconnecting = false}) {
    final changes = <int>[];
    for (final end = clock + seconds; clock < end;) {
      clock += 5;
      if (governor.update(
        at: Duration(seconds: clock),
        quality: quality,
        limit: limit,
        reconnecting: reconnecting,
      )) {
        changes.add(clock);
      }
    }
    return changes;
  }

  group('governor', () {
    test('a good connection keeps full quality', () {
      expect(run(600), isEmpty);
      expect(governor.level, 0);
    });

    test('goes down after about ten bad seconds, one step at a time', () {
      run(30);
      final changes = run(90, quality: 'poor');
      expect(changes, hasLength(LiveQualityGovernor.lightest));
      expect(changes.first - 30, inInclusiveRange(10, 15));
      expect(changes[1] - changes.first, greaterThanOrEqualTo(20), reason: 'each step gets time to work');
      expect(governor.level, LiveQualityGovernor.lightest);
    });

    test('a busy device counts as much as a weak network', () {
      run(30);
      run(15, quality: 'good', limit: 'cpu');
      expect(governor.level, 1);
    });

    test('a short hiccup changes nothing', () {
      run(30);
      expect(run(5, quality: 'poor'), isEmpty);
      expect(run(30), isEmpty);
      expect(run(5, quality: 'lost'), isEmpty);
    });

    test('the first seconds of publishing are not judged', () {
      expect(run(5, quality: 'poor', limit: 'bandwidth'), isEmpty);
      expect(run(60), isEmpty);
    });

    test('goes up only after a minute of good connection', () {
      run(30);
      final down = run(15, quality: 'poor').single;
      final up = run(120).single;
      expect(up - down, greaterThanOrEqualTo(60));
      expect(governor.level, 0);
    });

    test('our own lower limits never hold the quality down for good', () {
      run(30);
      run(15, limit: 'bandwidth');
      expect(governor.level, 1);
      expect(run(80, limit: 'bandwidth'), hasLength(1));
      expect(governor.level, 0, reason: 'full quality is tried again');
    });

    test('a connection that cannot carry the best quality does not flap', () {
      // Full quality always fails, the lighter one always works.
      final changes = <int>[];
      while (clock < 3600) {
        changes.addAll(run(5, quality: governor.level == 0 ? 'poor' : 'excellent'));
      }
      final lateChanges = changes.where((at) => at > 1800);
      expect(changes.length, lessThan(20), reason: 'one hour');
      expect(lateChanges.length, lessThan(8), reason: 'the second half hour');
    });

    test('a reconnect is not a reason to change', () {
      run(30);
      expect(run(60, quality: 'lost', reconnecting: true), isEmpty);
    });
  });

  group('layers', () {
    const preset = LiveStreamQualityPreset.highHd;
    final VideoParameters camera = preset.cameraParameters;
    final VideoParameters screen = preset.screenShareParameters;

    List<bool> cameraOn({int level = 0, bool screenShared = false, int count = 3}) => [
          for (final plan in planCameraLayers(
            main: camera,
            layers: preset.cameraSimulcastLayers,
            count: count,
            level: level,
            screenShared: screenShared,
          ))
            plan.active,
        ];

    test('the camera loses its heaviest layer at each step and never stops', () {
      expect(cameraOn(), [true, true, true]);
      expect(cameraOn(level: 1), [true, true, false]);
      expect(cameraOn(level: 2), [true, false, false]);
      expect(cameraOn(level: 2, count: 1), [true]);
      expect(cameraOn(level: 3), [true, false, false]);
    });

    test('the camera is only a thumbnail while the screen is shared', () {
      expect(cameraOn(screenShared: true), [true, false, false]);
    });

    test('a small camera publishes its lightest copy and the full video', () {
      final plans = planCameraLayers(
        main: camera,
        layers: preset.cameraSimulcastLayers,
        count: 2,
        level: 0,
        screenShared: false,
      );
      expect(plans.map((p) => p.maxBitrate), [
        preset.cameraSimulcastLayers.first.encoding!.maxBitrate,
        camera.encoding!.maxBitrate,
      ]);
    });

    List<LayerPlan> screenAt(int level) => planScreenLayers(
          main: screen,
          layers: preset.screenShareSimulcastLayers,
          count: 3,
          level: level,
        );

    test('the shared screen gives up motion first, then its heaviest copies', () {
      expect([for (var l = 0; l <= 3; l++) screenAt(l).where((p) => p.active).length], [3, 3, 2, 1]);
      for (var level = 1; level <= 3; level++) {
        expect(screenAt(level).last.maxFramerate, lessThan(screenAt(level - 1).last.maxFramerate));
      }
    });

    test('the copy that weak connections read never gets blurrier', () {
      for (var level = 0; level <= 3; level++) {
        expect(screenAt(level).first.active, isTrue);
        expect(screenAt(level).first.maxBitrate, preset.screenShareSimulcastLayers.first.encoding!.maxBitrate);
      }
      expect(preset.screenShareSimulcastLayers.first.dimensions.height, greaterThanOrEqualTo(540));
    });

    test('on the last step a whole class fits in about 300 kbps of upload', () {
      final cameraPlans = planCameraLayers(
        main: camera,
        layers: preset.cameraSimulcastLayers,
        count: 3,
        level: LiveQualityGovernor.lightest,
        screenShared: true,
      );
      final sent = [...cameraPlans, ...screenAt(LiveQualityGovernor.lightest)]
          .where((p) => p.active)
          .fold<int>(0, (sum, p) => sum + p.maxBitrate);
      expect(sent, lessThanOrEqualTo(300 * 1000));
    });
  });
}
