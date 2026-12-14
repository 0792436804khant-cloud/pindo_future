class StreamingPolicy {
  final String provider;
  final List<String> preferredCodecs;
  final bool hardwareAcceleration;
  final double minUploadMbpsFor4k;
  final double minUploadMbpsFor1080;
  final int cameraWidth;
  final int cameraHeight;
  final int cameraFps;
  final int cameraBitrateKbps;
  final int screenWidth;
  final int screenHeight;
  final int screenFps;
  final int screenBitrateKbps;
  final int full4kBitrateKbps;
  final List<String> abrLayers;
  final bool hlsCdnEnabled;

  const StreamingPolicy({
    this.provider = 'livekit',
    this.preferredCodecs = const ['h264', 'vp8', 'vp9', 'av1', 'h265'],
    this.hardwareAcceleration = true,
    this.minUploadMbpsFor4k = 15.0,
    this.minUploadMbpsFor1080 = 6.0,
    this.cameraWidth = 1280,
    this.cameraHeight = 720,
    this.cameraFps = 30,
    this.cameraBitrateKbps = 1500,
    this.screenWidth = 3840,
    this.screenHeight = 2160,
    this.screenFps = 15,
    this.screenBitrateKbps = 12000,
    this.full4kBitrateKbps = 15000,
    this.abrLayers = const ['2160p', '1080p', '720p', '480p'],
    this.hlsCdnEnabled = false,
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
  final String role;
  final String identity;
  final bool canPublish;
  final bool canSubscribe;
  final int expiresIn;
  final String? watermarkText;
  final StreamingPolicy streamingPolicy;
  final TelemetryPolicy telemetry;

  const RoomConnectionDetails({
    required this.serverUrl,
    required this.token,
    required this.sessionId,
    this.cohortId,
    this.recordingEnabled = false,
    required this.role,
    required this.identity,
    required this.canPublish,
    required this.canSubscribe,
    required this.expiresIn,
    this.watermarkText,
    this.streamingPolicy = const StreamingPolicy(),
    this.telemetry = const TelemetryPolicy(),
  });

  bool get isPublisher => canPublish;
  bool get isSubscriberOnly => !canPublish;
  bool get isTeacher => role == 'teacher';
}
