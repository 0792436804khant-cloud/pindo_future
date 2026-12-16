import 'speaking_mode_state.dart';

class StreamingPolicy {
  final String provider;
  final List<String> preferredCodecs;

  const StreamingPolicy({
    this.provider = 'livekit',
    this.preferredCodecs = const ['h264', 'vp8', 'vp9', 'av1', 'h265'],
  });
}

/// Whether this participant's connection is measured during the class, as decided by the server.
class TelemetryPolicy {
  final bool enabled;
  final Duration interval;
  final Duration flushPeriod;

  const TelemetryPolicy({
    this.enabled = false,
    this.interval = const Duration(seconds: 5),
    this.flushPeriod = const Duration(seconds: 30),
  });
}

class RoomConnectionDetails {
  final String serverUrl;
  final String token;
  final String sessionId;
  final int? cohortId;
  final bool recordingEnabled;

  /// LiveKit records this class on its servers: the teacher's device does not record it.
  final bool serverRecording;
  final String role;
  final String identity;
  final bool canPublish;
  final bool canSubscribe;
  final int expiresIn;
  final String? watermarkText;
  final StreamingPolicy streamingPolicy;
  final TelemetryPolicy telemetry;

  /// Speaking mode limits for this session (the teacher opens students' microphones).
  final SpeakingSettings speaking;

  const RoomConnectionDetails({
    required this.serverUrl,
    required this.token,
    required this.sessionId,
    this.cohortId,
    this.recordingEnabled = false,
    this.serverRecording = false,
    required this.role,
    required this.identity,
    required this.canPublish,
    required this.canSubscribe,
    required this.expiresIn,
    this.watermarkText,
    this.streamingPolicy = const StreamingPolicy(),
    this.telemetry = const TelemetryPolicy(),
    this.speaking = const SpeakingSettings(),
  });

  bool get isPublisher => canPublish;
  bool get isSubscriberOnly => !canPublish;
  bool get isTeacher => role == 'teacher';
}
