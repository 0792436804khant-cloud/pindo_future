import '../../domain/entities/room_connection_details.dart';
import '../../domain/entities/speaking_mode_state.dart';

class RoomConnectionDetailsModel extends RoomConnectionDetails {
  const RoomConnectionDetailsModel({
    required super.serverUrl,
    required super.token,
    required super.sessionId,
    super.cohortId,
    super.recordingEnabled = false,
    super.serverRecording = false,
    required super.role,
    required super.identity,
    required super.canPublish,
    required super.canSubscribe,
    required super.expiresIn,
    super.watermarkText,
    super.streamingPolicy = const StreamingPolicy(),
    super.telemetry = const TelemetryPolicy(),
    super.speaking = const SpeakingSettings(),
  });

  factory RoomConnectionDetailsModel.fromJson(Map<String, dynamic> json) {
    final session = json['session'] as Map<String, dynamic>? ?? {};
    final participant = json['participant'] as Map<String, dynamic>? ?? {};
    final policyRaw = json['streaming_policy'] as Map<String, dynamic>? ?? const {};
    final telemetryRaw = json['telemetry'] as Map<String, dynamic>? ?? const {};

    final policy = StreamingPolicy(
      provider: policyRaw['provider']?.toString() ?? 'livekit',
      preferredCodecs: (policyRaw['preferred_codecs'] as List<dynamic>?)
              ?.map((e) => e.toString().toLowerCase())
              .toList() ??
          const ['h264', 'vp8', 'vp9', 'av1', 'h265'],
    );

    return RoomConnectionDetailsModel(
      serverUrl: json['server_url'] as String? ?? 'wss://livekit.pindofuture.com',
      token: json['token'] as String? ?? '',
      sessionId: session['session_id'] as String? ?? '',
      cohortId: (session['cohort_id'] as num?)?.toInt(),
      recordingEnabled: session['recording_enabled'] == true,
      serverRecording: session['server_recording'] == true,
      role: participant['role'] as String? ?? 'attendee',
      identity: participant['identity'] as String? ?? '',
      canPublish: participant['can_publish'] as bool? ?? false,
      canSubscribe: participant['can_subscribe'] as bool? ?? true,
      expiresIn: participant['expires_in'] as int? ?? 21600,
      watermarkText: participant['watermark_text'] as String?,
      streamingPolicy: policy,
      telemetry: TelemetryPolicy(
        enabled: telemetryRaw['enabled'] == true,
        interval: _seconds(telemetryRaw['interval_seconds'], 5),
        flushPeriod: _seconds(telemetryRaw['flush_seconds'], 30),
      ),
      speaking: SpeakingSettings.fromJson(
        session['speaking'] is Map<String, dynamic> ? session['speaking'] as Map<String, dynamic> : null,
      ),
    );
  }

  static Duration _seconds(Object? raw, int fallback) =>
      Duration(seconds: raw is num && raw >= 1 ? raw.toInt() : fallback);

  Map<String, dynamic> toJson() {
    return {
      'server_url': serverUrl,
      'token': token,
      'session': {
        'session_id': sessionId,
      },
      'participant': {
        'role': role,
        'identity': identity,
        'can_publish': canPublish,
        'can_subscribe': canSubscribe,
        'expires_in': expiresIn,
      },
    };
  }
}
