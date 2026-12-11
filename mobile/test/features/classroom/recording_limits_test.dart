import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/services/live_session_recorder_types.dart';

void main() {
  test('recordings never exceed 720p, 25 fps and 1 Mbps whatever the live quality', () {
    // A 4K screen share at 15 Mbps…
    expect(RecordingLimits.width(3840), 1280);
    expect(RecordingLimits.height(2160), 720);
    expect(RecordingLimits.fps(30), 25);
    expect(RecordingLimits.bitrate(15000000), 1000000);
    // …while lower requests are kept as they are.
    expect(RecordingLimits.width(854), 854);
    expect(RecordingLimits.bitrate(750000), 750000);
    expect(RecordingLimits.bitrate(null), 1000000);
    expect(RecordingLimits.label, 'HD 720p');
  });
}
