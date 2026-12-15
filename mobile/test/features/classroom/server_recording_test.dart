import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/classroom/data/models/room_connection_details_model.dart';
import 'package:pindo_future_mobile/features/classroom/presentation/screens/class_recorder_screen.dart';
import 'package:pindo_future_mobile/features/classroom/services/recorder_timeline.dart';

void main() {
  final t0 = DateTime(2026, 12, 15, 18);

  group('RecorderTimeline', () {
    test('starts as soon as the teacher has sent the state of the class', () {
      final timeline = RecorderTimeline();
      expect(timeline.update(now: t0, connected: true, teacherPresent: true, hasClassState: false), isNull);
      expect(
        timeline.update(now: t0.add(const Duration(seconds: 2)), connected: true, teacherPresent: true, hasClassState: true),
        startRecordingSignal,
      );
      expect(
        timeline.update(now: t0.add(const Duration(seconds: 3)), connected: true, teacherPresent: true, hasClassState: true),
        isNull,
      );
    });

    test('starts anyway after the wait, so a class is never left unrecorded', () {
      final timeline = RecorderTimeline(startWait: const Duration(seconds: 8));
      expect(timeline.update(now: t0, connected: true, teacherPresent: false, hasClassState: false), isNull);
      expect(
        timeline.update(now: t0.add(const Duration(seconds: 8)), connected: true, teacherPresent: false, hasClassState: false),
        startRecordingSignal,
      );
    });

    test('does nothing before the room is joined', () {
      final timeline = RecorderTimeline();
      expect(
        timeline.update(now: t0.add(const Duration(minutes: 5)), connected: false, teacherPresent: false, hasClassState: false),
        isNull,
      );
      expect(timeline.started, isFalse);
    });

    test('ends when the room closes', () {
      final timeline = RecorderTimeline()..update(now: t0, connected: true, teacherPresent: true, hasClassState: true);
      expect(timeline.update(now: t0.add(const Duration(minutes: 50)), connected: false, teacherPresent: false, hasClassState: true),
          endRecordingSignal);
      expect(timeline.update(now: t0.add(const Duration(minutes: 51)), connected: false, teacherPresent: false, hasClassState: true),
          isNull);
    });

    test('a short teacher drop keeps recording, a long absence ends it', () {
      final timeline = RecorderTimeline(teacherGone: const Duration(minutes: 10))
        ..update(now: t0, connected: true, teacherPresent: true, hasClassState: true);
      expect(timeline.update(now: t0.add(const Duration(minutes: 20)), connected: true, teacherPresent: false, hasClassState: true),
          isNull);
      expect(timeline.update(now: t0.add(const Duration(minutes: 25)), connected: true, teacherPresent: true, hasClassState: true),
          isNull);
      expect(timeline.update(now: t0.add(const Duration(minutes: 30)), connected: true, teacherPresent: false, hasClassState: true),
          isNull);
      expect(timeline.update(now: t0.add(const Duration(minutes: 40)), connected: true, teacherPresent: false, hasClassState: true),
          endRecordingSignal);
      expect(timeline.ended, isTrue);
    });
  });

  group('recorder address', () {
    test('uses our token, which may ask the teacher for the whiteboard', () {
      final app = ClassRecorderApp.fromAddress(
        Uri.parse('https://pindo.test/app/?recorder=1&rtoken=OURS&url=wss%3A%2F%2Flk.test&token=LIVEKITS&layout='),
      );
      expect(app, isNotNull);
      expect(app!.serverUrl, 'wss://lk.test');
      expect(app.token, 'OURS');
    });

    test('falls back to the token LiveKit adds', () {
      final app = ClassRecorderApp.fromAddress(Uri.parse('https://pindo.test/app/?recorder=1&url=wss%3A%2F%2Flk.test&token=LK'));
      expect(app?.token, 'LK');
    });

    test('ordinary addresses open the normal app', () {
      expect(ClassRecorderApp.fromAddress(Uri.parse('https://pindo.test/app/')), isNull);
      expect(ClassRecorderApp.fromAddress(Uri.parse('https://pindo.test/app/?recorder=1')), isNull);
    });
  });

  test('room token says whether the server records the class', () {
    final details = RoomConnectionDetailsModel.fromJson({
      'server_url': 'wss://lk.test',
      'token': 't',
      'session': {'session_id': 'SES_1', 'recording_enabled': false, 'server_recording': true},
      'participant': {'identity': 'teacher_1', 'role': 'teacher', 'can_publish': true},
    });
    expect(details.serverRecording, isTrue);
    expect(details.recordingEnabled, isFalse);

    final older = RoomConnectionDetailsModel.fromJson({
      'session': {'session_id': 'SES_1', 'recording_enabled': true},
      'participant': {'identity': 'teacher_1'},
    });
    expect(older.serverRecording, isFalse);
    expect(older.recordingEnabled, isTrue);
  });
}
