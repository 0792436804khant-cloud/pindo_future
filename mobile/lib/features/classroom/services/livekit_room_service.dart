import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';
import '../domain/entities/classroom_chat_message.dart';
import '../domain/entities/classroom_stage_mode.dart';
import '../domain/entities/hand_raise_request.dart';
import '../domain/entities/room_connection_details.dart';
import '../domain/entities/whiteboard_stroke_entity.dart';
import '../domain/participant_roles.dart';
import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';
import 'adaptive_publishing.dart';
import 'capture_devices.dart';
import 'rejoin_policy.dart';
import 'codec_capability_helper.dart';
import 'live_upload_speed_test.dart';
import 'screen_capture_foreground_service.dart';
import 'screen_capture_support.dart';
import 'telemetry/live_quality_sample.dart';
import 'telemetry/live_quality_telemetry.dart';
import 'telemetry/live_telemetry_uploader.dart';
import 'telemetry/livekit_room_reader.dart';
import 'whiteboard_session.dart';

enum ScreenShareErrorKind { cancelled, systemBlocked, unsupported, network, unknown }

enum ClassroomConnectionStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

/// How much video the teacher publishes.
///
/// The teacher's upload is the bottleneck of the whole class, and home lines in Algeria often give
/// 1 to 4 Mbps of it, so the ladder stays well under that: what students receive without
/// interruption is worth more than a resolution most phones cannot even show.
///
/// Upload needed with every layer on (camera alone / camera thumbnail + shared screen):
///   highHd     about 2.1 / 3.0 Mbps
///   balanced   about 0.8 / 2.1 Mbps
///   dataSaver  about 0.5 / 0.8 Mbps
enum LiveStreamQualityPreset {
  // Retired: 4K and 1080p cameras needed 5 to 30 Mbps of upload and froze real classes. The names
  // stay because saved settings and older servers may still send them; they act as [highHd].
  smart4k,
  full4k,
  ultraMax,
  highHd,
  balanced,
  dataSaver;

  /// What the teacher can choose.
  static const List<LiveStreamQualityPreset> selectable = [highHd, balanced, dataSaver];

  /// The preset really used.
  LiveStreamQualityPreset get effective => switch (this) {
        smart4k || full4k || ultraMax => highHd,
        _ => this,
      };

  String get arabicLabel => switch (effective) {
        balanced => 'متوازنة (كاميرا 480p وشاشة 1080p)',
        dataSaver => 'إنترنت ضعيف (كاميرا 360p وشاشة 720p)',
        _ => 'عالية (كاميرا 720p وشاشة 1080p)',
      };

  String get shortBadge => switch (effective) {
        balanced => 'SD 480p',
        dataSaver => 'ECO 360p',
        _ => 'HD 720p',
      };

  VideoParameters get cameraParameters => switch (effective) {
        balanced => const VideoParameters(
            dimensions: VideoDimensions(854, 480),
            encoding: VideoEncoding(maxBitrate: 600 * 1000, maxFramerate: 24),
          ),
        dataSaver => const VideoParameters(
            dimensions: VideoDimensionsPresets.h360_169,
            encoding: VideoEncoding(maxBitrate: 350 * 1000, maxFramerate: 20),
          ),
        _ => const VideoParameters(
            dimensions: VideoDimensionsPresets.h720_169,
            encoding: VideoEncoding(maxBitrate: 1500 * 1000, maxFramerate: 30),
          ),
      };

  /// Slides and formulas need sharpness, not motion: 1080p with few frames per second.
  VideoParameters get screenShareParameters => switch (effective) {
        balanced => const VideoParameters(
            dimensions: VideoDimensionsPresets.h1080_169,
            encoding: VideoEncoding(maxBitrate: 1200 * 1000, maxFramerate: 10),
          ),
        dataSaver => const VideoParameters(
            dimensions: VideoDimensionsPresets.h720_169,
            encoding: VideoEncoding(maxBitrate: 500 * 1000, maxFramerate: 5),
          ),
        _ => const VideoParameters(
            dimensions: VideoDimensionsPresets.h1080_169,
            encoding: VideoEncoding(maxBitrate: 2000 * 1000, maxFramerate: 15),
          ),
      };

  // Lighter copies of the video the SFU can send to students on a weak connection, lowest first.
  // LiveKit uses the lowest one (plus the next one when the video is 960px or wider) under the
  // main video. Each layer must be clearly smaller than the main video: a same-size layer is
  // encoded and uploaded twice for nothing and leaves weak connections nothing light to fall
  // back to, which is what made ECO 480p stutter.
  static const VideoParameters _camera180 = VideoParameters(
    dimensions: VideoDimensionsPresets.h180_169,
    encoding: VideoEncoding(maxBitrate: 150 * 1000, maxFramerate: 15),
  );
  static const VideoParameters _camera360 = VideoParameters(
    dimensions: VideoDimensionsPresets.h360_169,
    encoding: VideoEncoding(maxBitrate: 450 * 1000, maxFramerate: 24),
  );
  // What a weak connection reads the lesson on: few pictures per second, so that the small bitrate
  // goes into sharp letters. At 360p formulas could not be read.
  static const VideoParameters _screen540 = VideoParameters(
    dimensions: VideoDimensionsPresets.h540_169,
    encoding: VideoEncoding(maxBitrate: 200 * 1000, maxFramerate: 4),
  );
  static const VideoParameters _screen720 = VideoParameters(
    dimensions: VideoDimensionsPresets.h720_169,
    encoding: VideoEncoding(maxBitrate: 600 * 1000, maxFramerate: 8),
  );

  List<VideoParameters> get cameraSimulcastLayers => switch (effective) {
        balanced || dataSaver => const [_camera180],
        _ => const [_camera180, _camera360],
      };

  List<VideoParameters> get screenShareSimulcastLayers => switch (effective) {
        dataSaver => const [_screen540],
        _ => const [_screen540, _screen720],
      };

  static LiveStreamQualityPreset fromName(String name) =>
      (values.asNameMap()[name] ?? LiveStreamQualityPreset.highHd).effective;
}

enum StudentPlaybackQuality {
  autoAbr,
  ultra4k, // Retired with the 4K presets: acts as [fhd1080].
  fhd1080,
  hd720,
  eco480,

  /// The teacher's voice, the whiteboard and the chat: tens of megabytes per hour instead of
  /// hundreds.
  voiceOnly;

  /// What the student can choose.
  static const List<StudentPlaybackQuality> selectable = [autoAbr, fhd1080, hd720, eco480, voiceOnly];

  String get arabicLabel => switch (this) {
        autoAbr => 'تلقائي حسب سرعة الإنترنت (موصى به)',
        ultra4k || fhd1080 => 'الأعلى (شاشة الدرس 1080p)',
        hd720 => 'متوازن (720p)',
        eco480 => 'توفير الباقة (360p)',
        voiceOnly => 'صوت وسبورة فقط (إنترنت ضعيف جداً)',
      };

  String get shortBadge => switch (this) {
        autoAbr => 'AUTO',
        ultra4k || fhd1080 => '1080p',
        hd720 => '720p',
        eco480 => '360p',
        voiceOnly => 'صوت',
      };
}

/// A notice the platform administration pushed into the class from the control center.
class AdminRoomMessage {
  final int id;
  final String text;
  final bool critical;

  const AdminRoomMessage({required this.id, required this.text, required this.critical});
}

class LiveKitRoomService extends ChangeNotifier {
  /// LiveKit data topic used by the control center (sent by the server, never by a participant).
  static const String adminMessageTopic = 'admin_message';

  Room? _room;
  AdminRoomMessage? _adminMessage;
  int _adminMessageSeq = 0;

  /// The latest message from the administration, until dismissed.
  AdminRoomMessage? get adminMessage => _adminMessage;

  void dismissAdminMessage() {
    if (_adminMessage == null) return;
    _adminMessage = null;
    notifyListeners();
  }

  /// Accepts an administration notice. Returns false for anything a participant sent.
  @visibleForTesting
  bool handleAdminData(List<int> bytes, {required bool fromServer}) {
    if (!fromServer) return false;
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Map) return false;
      final text = (data['text'] ?? '').toString().trim();
      if (text.isEmpty) return false;
      _adminMessage = AdminRoomMessage(
        id: ++_adminMessageSeq,
        text: text.length > 300 ? text.substring(0, 300) : text,
        critical: data['severity'] == 'critical',
      );
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }
  EventsListener<RoomEvent>? _listener;
  bool _isDisposed = false;

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    super.notifyListeners();
  }

  ClassroomConnectionStatus _status = ClassroomConnectionStatus.disconnected;
  RoomConnectionDetails? _connectionDetails;
  String? _errorMessage;

  bool _isCameraEnabled = false;
  bool _isMicrophoneEnabled = false;
  bool _isScreenShareEnabled = false;

  // Speaking mode (students): the teacher opened this student's microphone on the server.
  bool _speakingGranted = false;
  final StreamController<bool> _speakingGrantChanges = StreamController<bool>.broadcast();
  final StreamController<HandRaiseRequest> _handRaises = StreamController<HandRaiseRequest>.broadcast();

  // The teacher's device is recording the class (announced to everyone over the data channel).
  bool _deviceRecordingAnnounced = false;
  bool _announcingDeviceRecording = false;

  /// Called after LiveKit reconnects on its own (network change), so the app can re-sync.
  void Function()? onReconnected;

  /// Called when a running class was cut off for good by accident (not by leaving or being
  /// removed): the class state is kept, and [connect] with `resuming` brings it back.
  void Function()? onConnectionLost;
  bool _lostWhileConnecting = false;

  // What the teacher had chosen, to come back with the same: a microphone closed on purpose must
  // not open by itself after a cut.
  bool _wantsCamera = true;
  bool _wantsMicrophone = true;
  bool _isScreenAnnotationEnabled = false;
  bool _isNoiseFilterStrict = true;
  bool _isAutoGainEnabled = false;
  bool _usedRelayFallback = false;
  CameraPosition _cameraPosition = CameraPosition.front;
  LiveStreamQualityPreset _qualityPreset = LiveStreamQualityPreset.highHd;
  StudentPlaybackQuality _studentPlaybackQuality = StudentPlaybackQuality.autoAbr;
  UploadSpeedTestResult? _uploadTestResult;
  CodecSelectionResult _codecSelection = const CodecSelectionResult(
    primaryCodec: 'h264',
    backupCodec: 'vp8',
    hardwareAccelerated: true,
  );

  ClassroomStageMode _currentStageMode = ClassroomStageMode.camera;
  /// Live whiteboard state and its sync protocol (pages, undo/redo, live strokes).
  late final WhiteboardSession whiteboard = WhiteboardSession(sender: _sendWhiteboardMessage);

  Future<void> _sendWhiteboardMessage(
    Map<String, dynamic> payload, {
    required bool reliable,
    List<String>? to,
  }) async {
    final local = _room?.localParticipant;
    if (local == null || !canPublish) return;
    await local.publishData(
      utf8.encode(jsonEncode(payload)),
      reliable: reliable,
      topic: 'whiteboard',
      destinationIdentities: to,
    );
  }

  ClassroomConnectionStatus get status => _status;
  Room? get room => _room;
  RoomConnectionDetails? get connectionDetails => _connectionDetails;
  String? get errorMessage => _errorMessage;

  bool get isConnected => _status == ClassroomConnectionStatus.connected && _room != null;
  bool get isReconnecting => _status == ClassroomConnectionStatus.reconnecting && _room != null;
  bool get isConnectedOrReconnecting => isConnected || isReconnecting;
  bool get usedRelayFallback => _usedRelayFallback;
  bool get isCameraEnabled => _isCameraEnabled;
  bool get isMicrophoneEnabled => _isMicrophoneEnabled;
  bool get isScreenShareEnabled => _isScreenShareEnabled;
  bool get isScreenAnnotationEnabled => _isScreenAnnotationEnabled;
  bool get isNoiseFilterStrict => _isNoiseFilterStrict;
  bool get isAutoGainEnabled => _isAutoGainEnabled;
  bool get canPlaybackAudio => _room?.canPlaybackAudio ?? true;
  CameraPosition get cameraPosition => _cameraPosition;
  ConnectionQuality get connectionQuality =>
      _room?.localParticipant?.connectionQuality ?? ConnectionQuality.unknown;
  LiveStreamQualityPreset get qualityPreset => _qualityPreset;
  StudentPlaybackQuality get studentPlaybackQuality => _studentPlaybackQuality;
  UploadSpeedTestResult? get uploadTestResult => _uploadTestResult;
  double? get measuredUploadMbps => _uploadTestResult?.measuredUploadMbps;
  String? get uploadWarningMessage => _uploadTestResult?.warningMessage;
  CodecSelectionResult get activeCodecSelection => _codecSelection;
  String get activeCodecLabel => switch (_codecSelection.primaryCodec.toLowerCase()) {
        'h265' => 'HEVC H.265',
        'av1' => 'AV1',
        'vp9' => 'VP9',
        'vp8' => 'VP8',
        _ => 'H.264 HW',
      };
  bool get canPublish => _connectionDetails?.canPublish ?? false;

  /// Speaking mode: the teacher let this student speak (their token stays listen-only).
  bool get isSpeakingGranted => _speakingGranted;

  /// Emits true when the teacher opens this student's microphone, false when they close it.
  Stream<bool> get speakingGrantChanges => _speakingGrantChanges.stream;

  /// Whether this participant may turn their microphone on: the teacher, or a student given the word.
  bool get canUseMicrophone => canPublish || _speakingGranted;

  /// The class is being recorded, on LiveKit's servers or on the teacher's device.
  bool get isClassRecorded => (_room?.isRecording ?? false) || _deviceRecordingAnnounced || _announcingDeviceRecording;

  ClassroomStageMode get currentStageMode => _currentStageMode;
  List<WhiteboardStrokeEntity> get whiteboardStrokes => whiteboard.strokes;

  LocalParticipant? get localParticipant => _room?.localParticipant;
  List<RemoteParticipant> get remoteParticipants =>
      _room?.remoteParticipants.values.toList() ?? [];

  final List<ClassroomChatMessage> _messages = [];
  final List<HandRaiseRequest> _raisedHands = [];
  bool _isHandRaised = false;

  List<ClassroomChatMessage> get messages => List.unmodifiable(_messages);
  List<HandRaiseRequest> get raisedHands => List.unmodifiable(_raisedHands);

  /// Each hand as it goes up (drives the teacher's ring).
  Stream<HandRaiseRequest> get handRaises => _handRaises.stream;
  bool get isHandRaised => _isHandRaised;
  int get raisedHandsCount => _raisedHands.length;

  /// Returns active screen share publication if anyone is presenting their screen
  TrackPublication? get activeScreenSharePublication {
    final local = _room?.localParticipant?.videoTrackPublications
        .where((p) => p.source == TrackSource.screenShareVideo)
        .firstOrNull;
    if (local != null) return local;

    for (final remote in remoteParticipants) {
      final pub = remote.videoTrackPublications
          .where((p) => p.source == TrackSource.screenShareVideo)
          .firstOrNull;
      if (pub != null) return pub;
    }
    return null;
  }

  VideoTrack? cameraTrackFor(Participant? participant) {
    if (participant == null) return null;
    final camPub = participant.videoTrackPublications
        .where((p) => p.source == TrackSource.camera && p.track != null)
        .firstOrNull;
    if (camPub?.track is VideoTrack) {
      return camPub!.track as VideoTrack;
    }
    final anyNonShare = participant.videoTrackPublications
        .where((p) => p.source != TrackSource.screenShareVideo && p.track != null)
        .firstOrNull;
    return anyNonShare?.track as VideoTrack?;
  }

  VideoTrack? screenShareTrackFor(Participant? participant) {
    if (participant == null) return null;
    final sharePub = participant.videoTrackPublications
        .where((p) => p.source == TrackSource.screenShareVideo && p.track != null)
        .firstOrNull;
    return sharePub?.track as VideoTrack?;
  }

  CameraCaptureOptions _buildCameraOptions([LiveStreamQualityPreset? preset]) {
    final p = preset ?? _qualityPreset;
    return CameraCaptureOptions(
      cameraPosition: _cameraPosition,
      deviceId: captureDevices.idFor(CaptureKind.camera),
      params: p.cameraParameters,
      maxFrameRate: (p.cameraParameters.encoding?.maxFramerate ?? 30).toDouble(),
    );
  }

  /// Computers have several cameras and microphones to choose from. Phones pick the headset by
  /// themselves and have their own button for the front and back cameras.
  static bool get canChooseDevices => kIsWeb && browserCanCaptureScreen();

  late final CaptureDevices captureDevices = CaptureDevices(
    enumerate: () => Hardware.instance.enumerateDevices(),
    changes: () => Hardware.instance.onDeviceChange.stream,
    open: _openCaptureDevice,
    openedId: _openedDeviceId,
  );

  LocalTrack? _localTrack(TrackSource source) {
    final track = _room?.localParticipant?.getTrackPublicationBySource(source)?.track;
    return track is LocalTrack ? track : null;
  }

  static TrackSource _sourceOf(CaptureKind kind) =>
      kind == CaptureKind.camera ? TrackSource.camera : TrackSource.microphone;

  String? _openedDeviceId(CaptureKind kind) {
    final track = _localTrack(_sourceOf(kind));
    if (track == null || track.muted) return null;
    try {
      return track.mediaStreamTrack.getSettings()['deviceId'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Uses the device chosen in [captureDevices]. Never turns on what the teacher turned off.
  Future<void> _openCaptureDevice(CaptureKind kind) async {
    final local = _room?.localParticipant;
    if (local == null || !canPublish) return;
    final isCamera = kind == CaptureKind.camera;
    final track = _localTrack(_sourceOf(kind));
    final options = isCamera ? _buildCameraOptions() : _buildAudioOptions();
    if (track != null) {
      // Switched off: only remembered, for when it is switched on again.
      track.muted ? track.currentOptions = options : await track.restartTrack(options);
    } else if (isCamera && _wantsCamera) {
      await local.setCameraEnabled(true, cameraCaptureOptions: _buildCameraOptions());
    } else if (!isCamera && _wantsMicrophone) {
      await local.setMicrophoneEnabled(true, audioCaptureOptions: _buildAudioOptions());
    }
    notifyListeners(); // The recording follows the new track.
  }

  AudioCaptureOptions _buildAudioOptions() {
    return AudioCaptureOptions(
      deviceId: captureDevices.idFor(CaptureKind.microphone),
      echoCancellation: true,
      noiseSuppression: _isNoiseFilterStrict,
      autoGainControl: _isAutoGainEnabled,
      highPassFilter: _isNoiseFilterStrict,
      voiceIsolation: _isNoiseFilterStrict,
      typingNoiseDetection: _isNoiseFilterStrict,
      // Experimental in livekit_client, pinned in pubspec.lock: re-check on every SDK upgrade.
      // ignore: experimental_member_use
      echoCancellationMode: AudioProcessingMode.automatic,
      // ignore: experimental_member_use
      noiseSuppressionMode: AudioProcessingMode.automatic,
      // ignore: experimental_member_use
      autoGainControlMode: AudioProcessingMode.automatic,
      // ignore: experimental_member_use
      highPassFilterMode: AudioProcessingMode.automatic,
    );
  }

  ScreenShareCaptureOptions _buildScreenShareOptions([LiveStreamQualityPreset? preset]) {
    final p = preset ?? _qualityPreset;
    return ScreenShareCaptureOptions(
      // iOS: capture the whole screen through the ReplayKit extension in ios/BroadcastExtension.
      // LiveKit also uses these defaults when the teacher starts the broadcast from Control Center.
      useiOSBroadcastExtension: true,
      captureScreenAudio: true,
      preferCurrentTab: false,
      selfBrowserSurface: 'exclude',
      maxFrameRate: (p.screenShareParameters.encoding?.maxFramerate ?? 30).toDouble(),
      params: p.screenShareParameters,
    );
  }

  @visibleForTesting
  VideoPublishOptions buildVideoPublishOptionsForTest([LiveStreamQualityPreset? preset]) =>
      _buildVideoPublishOptions(preset);

  VideoPublishOptions _buildVideoPublishOptions([LiveStreamQualityPreset? preset]) {
    final p = preset ?? _qualityPreset;
    return VideoPublishOptions(
      simulcast: true,
      videoCodec: _codecSelection.primaryCodec,
      backupVideoCodec: BackupVideoCodec(
        enabled: true,
        codec: _codecSelection.backupCodec,
        simulcast: true,
      ),
      videoEncoding: p.cameraParameters.encoding,
      screenShareEncoding: p.screenShareParameters.encoding,
      videoSimulcastLayers: p.cameraSimulcastLayers,
      screenShareSimulcastLayers: p.screenShareSimulcastLayers,
      // Left unset on purpose: LiveKit then keeps the camera's frame rate under pressure (motion
      // stays smooth, sharpness drops a little) and the shared screen's resolution (text stays
      // readable). Forcing "balanced" made the teacher's camera drop frames and look choppy.
    );
  }

  /// Attempt 1 tries direct STUN/UDP + TURN (`all`). If blocked by mobile carrier CGNAT/UDP firewall
  /// (common on 3G/4G networks), Attempt 2 forces TURN relay over TCP/TLS 443 (`relay`).
  @visibleForTesting
  static ConnectOptions buildConnectOptionsForAttempt(
    int attempt, {
    required Timeouts timeouts,
  }) {
    final useRelayOnly = attempt >= 2;
    return ConnectOptions(
      autoSubscribe: true,
      timeouts: timeouts,
      rtcConfiguration: RTCConfiguration(
        iceCandidatePoolSize: 4,
        iceTransportPolicy: useRelayOnly ? RTCIceTransportPolicy.relay : RTCIceTransportPolicy.all,
      ),
    );
  }

  /// Measures the teacher's upload before the class and starts with a preset it can sustain.
  Future<UploadSpeedTestResult> runPreLiveUploadCheck({
    String? authToken,
    LiveUploadSpeedTestService? probeService,
    bool applyRecommendation = true,
  }) async {
    final service = probeService ?? LiveUploadSpeedTestService();
    final result = await service.measureUpload(authToken: authToken);
    _uploadTestResult = result;
    if (applyRecommendation) {
      _qualityPreset = LiveStreamQualityPreset.fromName(result.recommendedPresetName);
    }
    notifyListeners();
    return result;
  }

  /// Connect to the LiveKit SFU cluster using signed RoomConnectionDetails.
  ///
  /// [resuming] continues a class that was cut off: the whiteboard, the chat and the teacher's
  /// camera and microphone choices stay as they were, whether this attempt succeeds or not.
  Future<bool> connect(RoomConnectionDetails details, {bool resuming = false}) async {
    if (_room != null) await _releaseRoom();
    _status = ClassroomConnectionStatus.connecting;
    _errorMessage = null;
    _connectionDetails = details;
    _codecSelection = resolveOptimalVideoCodecs(
      preferredOrder: details.streamingPolicy.preferredCodecs,
    );
    notifyListeners();

    try {
      // 1. Request Hardware Permissions if user has Publisher permissions
      if (details.canPublish && !kIsWeb) {
        await _requestMediaPermissions();
      }

      final chooseDevices = details.canPublish && canChooseDevices;
      if (chooseDevices) {
        try {
          await captureDevices.prepare().timeout(const Duration(seconds: 3));
        } catch (e) {
          debugPrint('Saved camera and microphone skipped: $e');
        }
      }

      // Route remote audio cleanly to loudspeaker on mobile devices
      if (!kIsWeb) {
        try {
          await AudioManager.instance.setSpeakerOutputPreferred(true);
        } catch (e) {
          debugPrint('Speaker output preference warning: $e');
        }
      }

      // 2. Configure Room with H.264/VP8 universal simulcast ABR ladder + Smart Split.
      // adaptiveStream: each student receives the layer that fits their screen and connection.
      // dynacast: the teacher's device stops encoding and uploading layers no student is
      // watching, which frees the (often mobile) upload link the live video depends on.
      final roomOptions = RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        fastPublish: true,
        defaultAudioCaptureOptions: _buildAudioOptions(),
        defaultAudioPublishOptions: const AudioPublishOptions(
          // Speech encoding: half the bitrate of the music one with no audible difference for a
          // voice, sent before video when the upload is short. The voice matters most.
          encoding: AudioEncoding(
            maxBitrate: 24 * 1000, // AudioEncoding.presetSpeech
            bitratePriority: Priority.high,
            networkPriority: Priority.high,
          ),
          dtx: false, // Prevents choppy gating noise bursts on Safari/iOS WebRTC
          red: true,
        ),
        defaultCameraCaptureOptions: _buildCameraOptions(),
        defaultScreenShareCaptureOptions: _buildScreenShareOptions(),
        defaultVideoPublishOptions: _buildVideoPublishOptions(),
      );

      // Extended mobile/Algeria-friendly timeouts (30s instead of LiveKit's default 10s)
      const connectTimeouts = Timeouts(
        connection: Duration(seconds: 30),
        debounce: Duration(milliseconds: 50),
        publish: Duration(seconds: 25),
        subscribe: Duration(seconds: 25),
        peerConnection: Duration(seconds: 30),
        iceRestart: Duration(seconds: 25),
      );

      // 3. Connect to the LiveKit Cloud SFU Edge Cluster:
      // Attempt 1 uses direct STUN/UDP + TURN (`all`).
      // Attempt 2 automatically enforces TURN Relay over TCP/TLS 443 (`relay`) to bypass strict
      // mobile carrier CGNAT or UDP throttling on Algerian 3G/4G networks.
      _usedRelayFallback = false;
      const maxAttempts = 2;
      for (int attempt = 1; attempt <= maxAttempts; attempt++) {
        if (attempt >= 2) {
          _usedRelayFallback = true;
          notifyListeners();
        }
        _room = Room(roomOptions: roomOptions);
        _listener = _room!.createListener();
        _setupRoomEventListeners(_listener!);
        _lostWhileConnecting = false; // What the attempt before went through does not count.

        try {
          await _room!.connect(
            details.serverUrl,
            details.token,
            connectOptions: buildConnectOptionsForAttempt(
              attempt,
              timeouts: connectTimeouts,
            ),
          );
          break;
        } catch (err) {
          await _listener?.dispose();
          await _room?.disconnect();
          await _room?.dispose();
          _listener = null;
          _room = null;

          if (attempt >= maxAttempts) {
            rethrow;
          }
          debugPrint('LiveKit connect attempt $attempt failed ($err); retrying via TURN/TLS relay...');
          await Future<void>.delayed(const Duration(milliseconds: 900));
        }
      }

      // The teacher may already be sharing the screen when the student joins.
      for (final remote in remoteParticipants) {
        for (final pub in remote.videoTrackPublications) {
          if (pub.source == TrackSource.screenShareVideo && pub.track != null) {
            _currentStageMode = ClassroomStageMode.screenShare;
          }
        }
      }

      // Trigger browser WebAudio context unlock immediately if allowed
      if (kIsWeb) {
        try {
          await _room!.startAudio();
        } catch (_) {}
      }

      // 4. If publisher (teacher), initialize camera (with safe fallback) and clean microphone
      if (details.canPublish && (!resuming || _wantsCamera)) {
        try {
          await _room!.localParticipant?.setCameraEnabled(
            true,
            cameraCaptureOptions: _buildCameraOptions(),
          );
          _isCameraEnabled = true;
        } catch (e) {
          debugPrint('Primary camera init failed, retrying safe 540p fallback: $e');
          captureDevices.useDefault(CaptureKind.camera);
          try {
            await _room!.localParticipant?.setCameraEnabled(
              true,
              cameraCaptureOptions: CameraCaptureOptions(
                cameraPosition: _cameraPosition,
                params: VideoParametersPresets.h540_169,
              ),
            );
            _isCameraEnabled = true;
          } catch (fallbackErr) {
            debugPrint('Warning: Camera could not be initialized automatically: $fallbackErr');
          }
        }
      }

      if (details.canPublish && (!resuming || _wantsMicrophone)) {
        try {
          await _room!.localParticipant?.setMicrophoneEnabled(
            true,
            audioCaptureOptions: _buildAudioOptions(),
          );
          _isMicrophoneEnabled = true;
        } catch (e) {
          debugPrint('Warning: Microphone could not be initialized automatically: $e');
          if (captureDevices.idFor(CaptureKind.microphone) != null) {
            // The chosen one is busy or broken: any other microphone is better than silence.
            captureDevices.useDefault(CaptureKind.microphone);
            try {
              await _room!.localParticipant?.setMicrophoneEnabled(true, audioCaptureOptions: _buildAudioOptions());
              _isMicrophoneEnabled = true;
            } catch (e) {
              debugPrint('Warning: Default microphone failed too: $e');
            }
          }
        }
      }

      if (_lostWhileConnecting) throw StateError('The connection was lost while entering the class.');
      _startTelemetry(details, resuming: resuming);
      if (chooseDevices) unawaited(captureDevices.started());
      // A grant re-applied by the server before we listened would otherwise be missed.
      final local = _room!.localParticipant;
      if (local != null) applyLocalPermissions(local.permissions);
      _status = ClassroomConnectionStatus.connected;
      notifyListeners();
      // Students who came back first, or who never left, may have missed something meanwhile.
      if (resuming && details.canPublish) unawaited(_broadcastClassState());
      return true;
    } catch (e) {
      _status = ClassroomConnectionStatus.error;
      final isTimeout = e is TimeoutException || e.toString().contains('TimeoutException');
      _errorMessage = isTimeout
          ? 'انتهت مهلة الاتصال بخادم البث المباشر (بطء أو انقطاع مؤقت في الشبكة). تأكد من اتصال الإنترنت ثم اضغط "إعادة الاتصال".'
          : 'تعذر الاتصال بقاعة البث المباشر: $e';
      notifyListeners();
      if (resuming) {
        await _releaseRoom();
        _status = ClassroomConnectionStatus.disconnected;
        notifyListeners();
      } else {
        await disconnect();
      }
      return false;
    }
  }

  LiveQualityTelemetry? _telemetry;

  /// Set by the classroom screen: recording makes the teacher's device encode a second video, so
  /// each quality sample says whether it was running.
  bool Function()? isRecordingProbe;

  /// Measures the connection during the class: the teacher's video adapts to it, and so does what
  /// each student receives. Samples are sent for `live:quality-report` only in debug builds or when
  /// the server asks.
  void _startTelemetry(RoomConnectionDetails details, {required bool resuming}) {
    _telemetry?.stop();
    _telemetry = null;
    final report = (kDebugMode || details.telemetry.enabled) && details.sessionId.isNotEmpty;
    if (!report && _isRecorder) return;

    if (!resuming) {
      _governor.reset(_monitorClock.elapsed);
      _downlink.reset(_monitorClock.elapsed);
    }
    _telemetry = LiveQualityTelemetry(
      readRoom: () => _readRoomQuality(details),
      onSample: _onQualityMeasured,
      now: () => _monitorClock.elapsed,
      interval: details.telemetry.interval,
      uploader: report
          ? LiveTelemetryUploader(
              apiClient: ApiClient(),
              authToken: AuthLocalDataSourceImpl().getToken,
              sessionId: details.sessionId,
              platform: kIsWeb
                  ? 'web'
                  : switch (defaultTargetPlatform) {
                      TargetPlatform.android => 'android',
                      TargetPlatform.iOS => 'ios',
                      _ => 'other',
                    },
              now: () => _monitorClock.elapsed,
            )
          : null,
    )..start(details.telemetry.flushPeriod);
  }

  Future<RoomReading?> _readRoomQuality(RoomConnectionDetails details) async {
    final room = _room;
    if (room == null) return null;
    return RoomReading(
      serverHost: Uri.tryParse(details.serverUrl)?.host,
      quality: connectionQuality.name,
      preset: details.canPublish ? _qualityPreset.name : null,
      recording: isRecordingProbe?.call() ?? false,
      screenShare: activeScreenSharePublication != null,
      relayFallback: _usedRelayFallback,
      reconnecting: isReconnecting,
      outgoing: await LiveKitRoomReader.outgoing(room),
      incoming: await LiveKitRoomReader.incoming(room),
    );
  }

  /// Request runtime camera & microphone permissions
  Future<void> _requestMediaPermissions() async {
    try {
      await [
        Permission.camera,
        Permission.microphone,
      ].request();
    } catch (e) {
      debugPrint('Permission request error: $e');
    }
  }

  /// Wire internal LiveKit Room events
  void _setupRoomEventListeners(EventsListener<RoomEvent> listener) {
    listener
      ..on<RoomReconnectingEvent>((_) {
        _status = ClassroomConnectionStatus.reconnecting;
        notifyListeners();
      })
      ..on<RoomReconnectedEvent>((_) {
        _status = ClassroomConnectionStatus.connected;
        notifyListeners();
        onReconnected?.call();
      })
      ..on<ParticipantPermissionsUpdatedEvent>((event) {
        if (event.participant is LocalParticipant) applyLocalPermissions(event.permissions);
      })
      ..on<RoomRecordingStatusChanged>((_) {
        notifyListeners();
      })
      ..on<RoomDisconnectedEvent>((event) {
        final wasInClass =
            _status == ClassroomConnectionStatus.connected || _status == ClassroomConnectionStatus.reconnecting;
        if (_status == ClassroomConnectionStatus.connecting) _lostWhileConnecting = true;
        _status = ClassroomConnectionStatus.disconnected;
        notifyListeners();
        if (wasInClass && RejoinPolicy.shouldRejoin(event.reason)) onConnectionLost?.call();
      })
      ..on<ParticipantConnectedEvent>((event) {
        // When new student joins, teacher auto-syncs whiteboard state and stage mode
        if (canPublish) {
          _broadcastClassState(to: [event.participant.identity]);
        }
        notifyListeners();
      })
      ..on<ParticipantDisconnectedEvent>((event) {
        notifyListeners();
      })
      ..on<LocalTrackPublishedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo) {
          _isScreenShareEnabled = true;
          if (_currentStageMode != ClassroomStageMode.screenShare) {
            // Also tells the students (needed on iOS, where sharing starts outside our button).
            unawaited(setStageMode(ClassroomStageMode.screenShare));
          }
        } else if (event.publication.source == TrackSource.camera) {
          _isCameraEnabled = true;
        } else if (event.publication.source == TrackSource.microphone) {
          _isMicrophoneEnabled = true;
        }
        unawaited(_applyVideoLimits());
        notifyListeners();
      })
      ..on<LocalTrackUnpublishedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo) {
          // Also reached when the teacher presses the browser's own "Stop sharing" bar.
          _isScreenShareEnabled = false;
          unawaited(ScreenCaptureForegroundService.stop());
          if (_currentStageMode == ClassroomStageMode.screenShare) {
            unawaited(setStageMode(ClassroomStageMode.camera));
          }
        } else if (event.publication.source == TrackSource.camera) {
          _isCameraEnabled = false;
        } else if (event.publication.source == TrackSource.microphone) {
          _isMicrophoneEnabled = false;
        }
        unawaited(_applyVideoLimits());
        notifyListeners();
      })
      ..on<TrackPublishedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo) {
          _currentStageMode = ClassroomStageMode.screenShare;
        }
        unawaited(_syncVideoSubscriptions());
        notifyListeners();
      })
      ..on<TrackUnpublishedEvent>((event) {
        _videoHeldBack.remove(event.publication.sid);
        unawaited(_syncVideoSubscriptions());
        if (event.publication.source == TrackSource.screenShareVideo &&
            activeScreenSharePublication == null &&
            _currentStageMode == ClassroomStageMode.screenShare) {
          _currentStageMode = ClassroomStageMode.camera;
        }
        notifyListeners();
      })
      ..on<TrackMutedEvent>((event) {
        notifyListeners();
      })
      ..on<TrackUnmutedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo) {
          _currentStageMode = ClassroomStageMode.screenShare;
        }
        notifyListeners();
      })
      ..on<TrackStreamStateUpdatedEvent>((event) {
        notifyListeners();
      })
      ..on<TrackSubscribedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo && !_videoComingBack) {
          _currentStageMode = ClassroomStageMode.screenShare;
        }
        if (event.track is VideoTrack) {
          _applyPlaybackQualityToPublication(event.publication, _studentPlaybackQuality);
          // LiveKit subscribes to everything by itself: give back what this student cannot carry.
          unawaited(_syncVideoSubscriptions());
        }
        notifyListeners();
      })
      ..on<TrackUnsubscribedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo &&
            !_videoHeldBack.contains(event.publication.sid)) {
          if (_currentStageMode == ClassroomStageMode.screenShare) {
            _currentStageMode = ClassroomStageMode.camera;
          }
        }
        notifyListeners();
      })
      ..on<ActiveSpeakersChangedEvent>((event) {
        notifyListeners();
      })
      ..on<AudioPlaybackStatusChanged>((event) {
        notifyListeners();
      })
      ..on<ParticipantConnectionQualityUpdatedEvent>((event) {
        // Only this device's own quality is shown; in a big class the others' change all the time.
        if (event.participant is LocalParticipant) notifyListeners();
      })
      ..on<DataReceivedEvent>((event) {
        if (event.topic == adminMessageTopic) {
          // Only the LiveKit server (no participant) may speak for the administration.
          handleAdminData(event.data, fromServer: event.participant == null);
          return;
        }
        try {
          final jsonString = utf8.decode(event.data);
          final data = jsonDecode(jsonString) as Map<String, dynamic>;
          final type = data['type'] as String?;

          // Board, stage, annotation and recording commands are only accepted from the host. A student
          // whose microphone is open may publish too, so publishing rights alone do not count.
          final isControl = type == 'stage_mode' ||
              type == 'screen_annotation' ||
              type == recordingStateMessage ||
              (type?.startsWith('whiteboard') ?? false);
          final sender = event.participant;
          if (isControl &&
              sender != null &&
              !isHostParticipant(sender.identity, canPublish: sender.permissions.canPublish)) {
            return;
          }
          if (whiteboard.handleMessage(data)) return;

          if (type == 'chat_message') {
            final chatMsg = ClassroomChatMessage.fromJson(data);
            _messages.add(chatMsg);
            notifyListeners();
          } else if (type == 'hand_raise' || type == 'raise_hand') {
            final identity = data['participant_identity'] as String? ?? '';
            // A student who left with a raised hand and came back may ask again.
            final hand = HandRaiseRequest.fromJson(data);
            _raisedHands
              ..removeWhere((h) => h.participantIdentity == identity)
              ..add(hand);
            if (!_handRaises.isClosed) _handRaises.add(hand);
            notifyListeners();
          } else if (type == 'lower_hand') {
            final identity = data['participant_identity'] as String? ?? '';
            _raisedHands.removeWhere((h) => h.participantIdentity == identity);
            if (identity == _room?.localParticipant?.identity) {
              _isHandRaised = false;
            }
            notifyListeners();
          } else if (type == 'stage_mode') {
            // Synchronize active classroom spotlight view mode
            final modeStr = data['mode'] as String?;
            _currentStageMode = ClassroomStageModeExtension.fromString(modeStr);
            _hasClassState = true;
            notifyListeners();
          } else if (type == 'screen_annotation') {
            _isScreenAnnotationEnabled = data['enabled'] == true;
            notifyListeners();
          } else if (type == recordingStateMessage) {
            _deviceRecordingAnnounced = data['active'] == true;
            notifyListeners();
          } else if (type == recorderSyncRequest && canPublish) {
            // LiveKit's recorder is hidden, so its arrival is never announced: it asks instead.
            final identity = data['identity'] as String? ?? '';
            if (identity.startsWith('recorder_')) unawaited(_broadcastClassState(to: [identity]));
          }
        } catch (e) {
          debugPrint('Error parsing WebRTC data payload: $e');
        }
      });
  }

  /// Toggle local camera track with active quality options
  Future<void> toggleCamera() async {
    if (_room == null || !canPublish) return;

    final nextState = !_isCameraEnabled;
    try {
      await _room!.localParticipant?.setCameraEnabled(
        nextState,
        cameraCaptureOptions: _buildCameraOptions(),
      );
      _isCameraEnabled = _wantsCamera = nextState;
      notifyListeners();
    } catch (e) {
      debugPrint('Error toggling camera: $e');
    }
  }

  /// Switch between front and rear camera seamlessly
  Future<void> switchCamera() async {
    if (_room == null || !canPublish) return;
    _cameraPosition = _cameraPosition.switched();
    notifyListeners();

    if (!_isCameraEnabled) return;
    try {
      final camTrack = cameraTrackFor(_room!.localParticipant);
      if (camTrack is LocalVideoTrack) {
        await camTrack.setCameraPosition(_cameraPosition);
      } else {
        await _room!.localParticipant?.setCameraEnabled(false);
        await _room!.localParticipant?.setCameraEnabled(
          true,
          cameraCaptureOptions: _buildCameraOptions(),
        );
      }
    } catch (e) {
      debugPrint('Camera switch warning, re-opening track: $e');
      try {
        await _room!.localParticipant?.setCameraEnabled(false);
        await _room!.localParticipant?.setCameraEnabled(
          true,
          cameraCaptureOptions: _buildCameraOptions(),
        );
      } catch (_) {}
    }
  }

  /// Switches the quality preset during the class. The camera is republished, because its size is
  /// fixed when it is captured; the shared screen only gets new limits, so it never blinks.
  Future<void> setQualityPreset(LiveStreamQualityPreset preset) async {
    _qualityPreset = preset.effective;
    _governor.reset(_monitorClock.elapsed);
    notifyListeners();

    final local = _room?.localParticipant;
    if (local == null || !canPublish) return;

    if (_isCameraEnabled) {
      try {
        final camPub = local.getTrackPublicationBySource(TrackSource.camera);
        if (camPub != null) {
          await local.removePublishedTrack(camPub.sid);
        }
        final freshCam = await LocalVideoTrack.createCameraTrack(_buildCameraOptions());
        await local.publishVideoTrack(freshCam, publishOptions: _buildVideoPublishOptions());
      } catch (e) {
        debugPrint('Quality preset camera republish warning: $e');
      }
    }
    await _applyVideoLimits();
  }

  final LiveQualityGovernor _governor = LiveQualityGovernor();
  final Stopwatch _monitorClock = Stopwatch()..start();

  /// Layers switched off here, by sender and layer name. Dynacast switches layers off too, and
  /// those must not be turned back on.
  final Set<String> _layersHeldBack = {};

  /// True while the video is lighter than the chosen preset because of the network or the device.
  bool get isQualityReduced => canPublish && _governor.level > 0;

  /// Student side: what this device can receive. Level 1 is the lightest video, without the camera
  /// while the screen is shared; level 2 is the voice and the whiteboard.
  final LiveQualityGovernor _downlink = LiveQualityGovernor(floor: LiveQualityGovernor.voiceOnly);

  /// LiveKit's recorder films the class for everyone: it never gives anything up.
  bool get _isRecorder => _connectionDetails?.identity.startsWith('recorder_') ?? false;

  int get _downlinkLevel =>
      canPublish || _isRecorder || _studentPlaybackQuality != StudentPlaybackQuality.autoAbr ? 0 : _downlink.level;

  /// The student follows with the voice and the whiteboard, by choice or because the line is weak.
  bool get isVoiceOnly =>
      !canPublish &&
      (_studentPlaybackQuality == StudentPlaybackQuality.voiceOnly || _downlinkLevel >= LiveQualityGovernor.voiceOnly);

  /// The app itself lightened the video because this student's line is weak.
  bool get isDownlinkReduced => _downlinkLevel > 0;

  void _measureDownlink(LiveQualitySample sample) {
    if (_isRecorder || _studentPlaybackQuality != StudentPlaybackQuality.autoAbr) return;
    final changed = _downlink.update(
      at: _monitorClock.elapsed,
      quality: sample.struggling ? 'poor' : sample.quality,
      // Nothing is received in the background, so there is nothing to judge.
      reconnecting: isReconnecting || _isVideoPaused,
    );
    if (!changed) return;
    unawaited(_applyDownlink());
    notifyListeners();
  }

  @visibleForTesting
  void measureDownlinkForTest(LiveQualitySample sample) => _measureDownlink(sample);

  void _onQualityMeasured(LiveQualitySample sample) {
    if (!canPublish) return _measureDownlink(sample);
    final changed = _governor.update(
      at: _monitorClock.elapsed,
      quality: sample.quality,
      limit: sample.videoLimit,
      reconnecting: isReconnecting,
    );
    // Also on every other measurement: dynacast may have switched a held layer on again.
    unawaited(_applyVideoLimits());
    if (changed) notifyListeners();
  }

  /// Applies the current level to the published video without republishing it: no black flash and
  /// no renegotiation.
  Future<void> _applyVideoLimits() async {
    final local = _room?.localParticipant;
    if (local == null || !canPublish) return;
    final sharing = local.getTrackPublicationBySource(TrackSource.screenShareVideo) != null;
    for (final pub in local.videoTrackPublications.toList()) {
      final track = pub.track;
      if (track == null) continue;
      final isScreen = pub.source == TrackSource.screenShareVideo;
      if (!isScreen && pub.source != TrackSource.camera) continue;

      for (final sender in [track.sender, ...track.simulcastCodecs.values.map((c) => c.sender)]) {
        if (sender == null) continue;
        try {
          final params = sender.parameters;
          // Smallest layer first, as in the plans.
          final encodings = [...?params.encodings]
            ..sort((a, b) => (b.scaleResolutionDownBy ?? 1).compareTo(a.scaleResolutionDownBy ?? 1));
          final plans = isScreen
              ? planScreenLayers(
                  main: _qualityPreset.screenShareParameters,
                  layers: _qualityPreset.screenShareSimulcastLayers,
                  count: encodings.length,
                  level: _governor.level,
                )
              : planCameraLayers(
                  main: _qualityPreset.cameraParameters,
                  layers: _qualityPreset.cameraSimulcastLayers,
                  count: encodings.length,
                  level: _governor.level,
                  screenShared: sharing,
                );
          if (plans.length != encodings.length) continue;

          var changed = false;
          for (final (index, encoding) in encodings.indexed) {
            final plan = plans[index];
            final key = '${sender.senderId}/${encoding.rid ?? index}';
            if (!plan.active && encoding.active) {
              encoding.active = false;
              _layersHeldBack.add(key);
              changed = true;
            } else if (plan.active && _layersHeldBack.remove(key) && !encoding.active) {
              encoding.active = true;
              changed = true;
            }
            if (encoding.maxBitrate != plan.maxBitrate || encoding.maxFramerate != plan.maxFramerate) {
              encoding.maxBitrate = plan.maxBitrate;
              encoding.maxFramerate = plan.maxFramerate;
              changed = true;
            }
          }
          if (changed) await sender.setParameters(params);
        } catch (e) {
          debugPrint('Video limits not applied: $e');
        }
      }
    }
  }

  bool _isVideoPaused = false;

  /// Videos this device gave back on purpose, by track id.
  final Set<String> _videoHeldBack = {};
  bool _videoComingBack = false;
  Timer? _videoComingBackTimer;

  /// Stops receiving video while the student's app is in the background and takes it back on
  /// return; the teacher's voice goes on. Saves the student's data and battery.
  Future<void> setVideoPaused(bool paused) async {
    if (canPublish || paused == _isVideoPaused) return;
    _isVideoPaused = paused;
    await _syncVideoSubscriptions();
  }

  bool _wantsVideo(RemoteTrackPublication pub) {
    if (_isVideoPaused || isVoiceOnly) return false;
    // The lesson is on the shared screen: the camera thumbnail is the first thing to give up.
    return _downlinkLevel == 0 || pub.source != TrackSource.camera || activeScreenSharePublication == null;
  }

  /// Receives only the videos this student wants and can carry.
  Future<void> _syncVideoSubscriptions() async {
    if (canPublish || _isRecorder || _room == null) return;
    for (final participant in remoteParticipants) {
      for (final pub in participant.videoTrackPublications.toList()) {
        try {
          if (!_wantsVideo(pub)) {
            if (!pub.subscribed) continue;
            _videoHeldBack.add(pub.sid); // Before: the event below must already know.
            await pub.unsubscribe();
          } else if (_videoHeldBack.remove(pub.sid)) {
            // The track comes back a moment later: until then it must not change the teacher's view.
            _videoComingBack = true;
            _videoComingBackTimer?.cancel();
            _videoComingBackTimer = Timer(const Duration(seconds: 5), () => _videoComingBack = false);
            await pub.subscribe();
          }
        } catch (e) {
          debugPrint('Video subscription change failed: $e');
        }
      }
    }
  }

  Future<void> _applyDownlink() async {
    await _syncVideoSubscriptions();
    for (final participant in remoteParticipants) {
      for (final pub in participant.videoTrackPublications.toList()) {
        if (pub.subscribed) await _applyPlaybackQualityToPublication(pub, _studentPlaybackQuality);
      }
    }
  }

  /// The student asks for the video again; it is given up once more if the line cannot carry it.
  Future<void> resumeVideo() => setStudentPlaybackQuality(StudentPlaybackQuality.autoAbr);

  /// Set student-side ABR or manual quality layer preference across subscribed remote video tracks.
  Future<void> setStudentPlaybackQuality(StudentPlaybackQuality quality) async {
    _studentPlaybackQuality = quality;
    _downlink.reset(_monitorClock.elapsed);
    notifyListeners();
    await _applyDownlink();
  }

  Future<void> _applyPlaybackQualityToPublication(
    RemoteTrackPublication pub,
    StudentPlaybackQuality quality,
  ) async {
    try {
      // Never pub.enable(): it overrides adaptive stream, so a video the student does not see (a
      // camera behind the whiteboard) would keep being downloaded at its best quality.
      switch (quality) {
        case StudentPlaybackQuality.autoAbr:
          // No limit of its own on a good line: the size of the view decides.
          await pub.setVideoQuality(_downlinkLevel == 0 ? VideoQuality.HIGH : VideoQuality.LOW);
          break;
        case StudentPlaybackQuality.voiceOnly:
          break;
        case StudentPlaybackQuality.ultra4k:
        case StudentPlaybackQuality.fhd1080:
          await pub.setVideoDimensions(VideoDimensionsPresets.h1080_169);
          break;
        case StudentPlaybackQuality.hd720:
          await pub.setVideoDimensions(VideoDimensionsPresets.h720_169);
          break;
        case StudentPlaybackQuality.eco480:
          // The middle layer (about 360p); the lowest one is kept for very weak connections.
          await pub.setVideoQuality(VideoQuality.MEDIUM);
          break;
      }
    } catch (e) {
      debugPrint('Student playback quality apply warning: $e');
    }
  }

  /// Toggle local microphone track with clean noise-suppression options
  Future<void> toggleMicrophone() async {
    if (_room == null || !canUseMicrophone) return;

    final nextState = !_isMicrophoneEnabled;
    try {
      await _room!.localParticipant?.setMicrophoneEnabled(
        nextState,
        audioCaptureOptions: _buildAudioOptions(),
      );
      _isMicrophoneEnabled = _wantsMicrophone = nextState;
      notifyListeners();
    } catch (e) {
      debugPrint('Error toggling microphone: $e');
    }
  }

  /// Toggle strict noise suppression + high-pass filter and re-apply to active mic
  Future<void> toggleNoiseFilter() async {
    _isNoiseFilterStrict = !_isNoiseFilterStrict;
    notifyListeners();
    await _reapplyMicrophoneAudioOptions();
  }

  /// Toggle automatic gain control (disable in noisy rooms to eliminate background hiss)
  Future<void> toggleAutoGain() async {
    _isAutoGainEnabled = !_isAutoGainEnabled;
    notifyListeners();
    await _reapplyMicrophoneAudioOptions();
  }

  Future<void> _reapplyMicrophoneAudioOptions() async {
    if (_room == null || !canPublish || !_isMicrophoneEnabled) return;
    try {
      final micPub = _room!.localParticipant?.audioTrackPublications
          .where((p) => p.source == TrackSource.microphone)
          .firstOrNull;
      final track = micPub?.track;
      if (track is LocalAudioTrack) {
        // Live toggle of noise filters without republishing the mic (experimental SDK API).
        // ignore: experimental_member_use
        await track.setAudioProcessingOptions(_buildAudioOptions().processing);
      } else {
        await _room!.localParticipant?.setMicrophoneEnabled(false);
        await _room!.localParticipant?.setMicrophoneEnabled(
          true,
          audioCaptureOptions: _buildAudioOptions(),
        );
      }
    } catch (e) {
      debugPrint('Audio processing update fallback: $e');
      try {
        await _room!.localParticipant?.setMicrophoneEnabled(false);
        await _room!.localParticipant?.setMicrophoneEnabled(
          true,
          audioCaptureOptions: _buildAudioOptions(),
        );
      } catch (_) {}
    }
  }

  /// Explicit user-gesture WebAudio unlock for iOS Safari / mobile browsers
  Future<void> unlockAudioPlayback() async {
    try {
      await _room?.startAudio();
      if (!kIsWeb) {
        await AudioManager.instance.setSpeakerOutputPreferred(true);
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Audio playback unlock warning: $e');
    }
  }

  bool _screenShareBusy = false;

  /// Browsers on phones/tablets have no getDisplayMedia: only the Android app or a computer can
  /// share. Checked on the browser itself rather than guessed from the platform, so an iPad in
  /// "desktop mode" is caught and a mobile browser that gains the feature just works.
  static bool get isScreenShareSupported => !kIsWeb || browserCanCaptureScreen();

  static bool get _isAndroidApp => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _isIOSApp => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Starts or stops sharing the teacher's screen. Returns an Arabic error for the user, or null.
  Future<String?> toggleScreenShare() async {
    if (_room?.localParticipant == null || !canPublish) {
      return 'غير مصرح لك بمشاركة الشاشة في هذه الغرفة.';
    }
    if (_screenShareBusy) return null;
    _screenShareBusy = true;
    try {
      final existing = _room!.localParticipant!.getTrackPublicationBySource(TrackSource.screenShareVideo);
      if (_isScreenShareEnabled || existing != null) {
        await stopScreenShare();
        return null;
      }
      return await _startScreenShare();
    } finally {
      _screenShareBusy = false;
    }
  }

  Future<String?> _startScreenShare() async {
    if (!isScreenShareSupported) {
      return 'مشاركة الشاشة غير متاحة في متصفح الهاتف. استعمل تطبيق Pindo على Android أو متصفح الحاسوب (Chrome / Edge).';
    }
    final local = _room!.localParticipant!;

    if (_isAndroidApp) {
      // 1) System consent dialog, 2) foreground service, 3) capture: Android 14 requires this order.
      bool granted = false;
      try {
        // Experimental in livekit_client, pinned in pubspec.lock: re-check on every SDK upgrade.
        // ignore: experimental_member_use
        granted = await Hardware.instance.requestCapturePermission();
      } catch (e) {
        debugPrint('Screen capture permission request failed: $e');
      }
      if (!granted) return 'تم إلغاء مشاركة الشاشة: لم تتم الموافقة على تسجيل الشاشة.';
      final serviceStarted = await ScreenCaptureForegroundService.start();
      if (!serviceStarted) {
        return 'تعذر تشغيل خدمة مشاركة الشاشة على هذا الجهاز. أعد المحاولة.';
      }
    }

    // First try the selected quality (with tab/system audio on desktop browsers), then a lighter
    // 1080p video-only capture: some browsers reject audio or very large capture constraints.
    if (_isIOSApp) {
      // iOS shows Apple's "Start Broadcast" sheet and returns at once. Sharing really starts when
      // the teacher taps it: LiveKit then publishes the track and LocalTrackPublishedEvent below
      // switches the class to the shared screen. Cancelling the sheet simply changes nothing.
      try {
        await local.setScreenShareEnabled(true, screenShareCaptureOptions: _buildScreenShareOptions());
      } catch (e) {
        debugPrint('iOS broadcast picker failed: $e');
        return screenShareErrorMessage(e);
      }
      return null;
    }

    final attempts = <(ScreenShareCaptureOptions, bool)>[
      if (_isAndroidApp)
        (_buildScreenShareOptions().copyWith(captureScreenAudio: false), false)
      else ...[
        (_buildScreenShareOptions(), kIsWeb),
        (_safeScreenShareOptions(), false),
      ],
    ];

    Object? lastError;
    for (final (options, withAudio) in attempts) {
      try {
        final pub = await local.setScreenShareEnabled(
          true,
          captureScreenAudio: withAudio,
          screenShareCaptureOptions: options,
        );
        final published = pub ?? local.getTrackPublicationBySource(TrackSource.screenShareVideo);
        if (published == null) {
          await _cleanupFailedScreenShare();
          return 'لم يتم اختيار نافذة أو شاشة للمشاركة.';
        }
        _isScreenShareEnabled = true;
        await setStageMode(ClassroomStageMode.screenShare);
        notifyListeners();
        return null;
      } catch (e) {
        lastError = e;
        debugPrint('Screen share attempt failed: $e');
        await _cleanupFailedScreenShare(stopService: false);
        final kind = classifyScreenShareError(e);
        // The user closed the picker / denied: never re-open it on their behalf. Anything else
        // (e.g. Safari or Firefox refusing tab/system audio) falls back to the video-only capture.
        if (kind == ScreenShareErrorKind.cancelled || kind == ScreenShareErrorKind.systemBlocked) break;
      }
    }

    await _cleanupFailedScreenShare();
    return screenShareErrorMessage(lastError);
  }

  ScreenShareCaptureOptions _safeScreenShareOptions() {
    return const ScreenShareCaptureOptions(
      captureScreenAudio: false,
      preferCurrentTab: false,
      selfBrowserSurface: 'exclude',
      maxFrameRate: 15,
      params: VideoParametersPresets.screenShareH1080FPS15,
    );
  }

  Future<void> _cleanupFailedScreenShare({bool stopService = true}) async {
    try {
      final local = _room?.localParticipant;
      final pub = local?.getTrackPublicationBySource(TrackSource.screenShareVideo);
      if (pub != null) await local!.removePublishedTrack(pub.sid);
      final audio = local?.getTrackPublicationBySource(TrackSource.screenShareAudio);
      if (audio != null) await local!.removePublishedTrack(audio.sid);
    } catch (_) {}
    _isScreenShareEnabled = false;
    if (stopService) await ScreenCaptureForegroundService.stop();
    notifyListeners();
  }

  /// Stops sharing, releases the Android capture service and brings everyone back to the camera.
  Future<void> stopScreenShare() async {
    try {
      await _room?.localParticipant?.setScreenShareEnabled(false);
    } catch (e) {
      debugPrint('Error stopping screen share: $e');
    }
    await _cleanupFailedScreenShare();
    if (_currentStageMode == ClassroomStageMode.screenShare) {
      await setStageMode(ClassroomStageMode.camera);
    }
  }

  @visibleForTesting
  static ScreenShareErrorKind classifyScreenShareError(Object? error) {
    final text = '$error'.toLowerCase();
    if (text.contains('by system') || text.contains('system denied')) return ScreenShareErrorKind.systemBlocked;
    if (text.contains('notallowed') ||
        text.contains('permission') ||
        text.contains('abort') ||
        text.contains('cancel') ||
        text.contains("didn't give")) {
      return ScreenShareErrorKind.cancelled;
    }
    if (text.contains('notsupported') || text.contains('not supported') || text.contains('notfound')) {
      return ScreenShareErrorKind.unsupported;
    }
    if (text.contains('timeout') || text.contains('timed out') || text.contains('publish') || text.contains('negotiat')) {
      return ScreenShareErrorKind.network;
    }
    return ScreenShareErrorKind.unknown;
  }

  @visibleForTesting
  static String screenShareErrorMessage(Object? error) {
    return switch (classifyScreenShareError(error)) {
      ScreenShareErrorKind.cancelled => 'تم إلغاء مشاركة الشاشة (لم تُختر نافذة أو رُفض الإذن).',
      ScreenShareErrorKind.systemBlocked =>
        'نظام التشغيل يمنع المتصفح من تسجيل الشاشة. فعّل إذن «تسجيل الشاشة» للمتصفح من إعدادات النظام ثم أعد المحاولة.',
      ScreenShareErrorKind.unsupported =>
        'هذا الجهاز أو المتصفح لا يدعم مشاركة الشاشة. استعمل Chrome أو Edge على الحاسوب أو تطبيق Android.',
      ScreenShareErrorKind.network => 'تعذر إرسال الشاشة للتلاميذ بسبب ضعف الاتصال. تحقق من الإنترنت ثم أعد المحاولة.',
      ScreenShareErrorKind.unknown => 'تعذر بدء مشاركة الشاشة. أعد المحاولة، وإن تكرر الخطأ أعد الدخول إلى الحصة.',
    };
  }

  /// Toggle transparent live annotation overlay on top of Camera / Screen Share
  Future<void> toggleScreenAnnotation({bool? enabled}) async {
    final nextState = enabled ?? !_isScreenAnnotationEnabled;
    _isScreenAnnotationEnabled = nextState;
    notifyListeners();

    if (canPublish && _room?.localParticipant != null) {
      try {
        final payload = {
          'type': 'screen_annotation',
          'enabled': nextState,
          'timestamp': DateTime.now().toIso8601String(),
        };
        await _room!.localParticipant!.publishData(
          utf8.encode(jsonEncode(payload)),
          reliable: true,
          topic: 'whiteboard',
        );
      } catch (e) {
        debugPrint('Error broadcasting screen annotation state: $e');
      }
    }
  }

  /// Change and broadcast active classroom stage mode (Camera | Whiteboard | ScreenShare)
  Future<void> setStageMode(ClassroomStageMode mode, {bool broadcast = true}) async {
    _currentStageMode = mode;
    notifyListeners();

    if (broadcast && canPublish && _room?.localParticipant != null) {
      try {
        final payload = {
          'type': 'stage_mode',
          'mode': mode.name,
          'timestamp': DateTime.now().toIso8601String(),
        };
        final bytes = utf8.encode(jsonEncode(payload));
        await _room!.localParticipant!.publishData(
          bytes,
          reliable: true,
          topic: 'stage_mode',
        );
      } catch (e) {
        debugPrint('Error broadcasting stage mode change: $e');
      }
    }
  }

  /// Whiteboard edits: thin wrappers kept for callers of the previous API.
  Future<void> addWhiteboardStroke(WhiteboardStrokeEntity stroke) => whiteboard.commitStroke(stroke);
  Future<void> undoWhiteboardStroke({bool annotation = false}) => whiteboard.undo(annotation: annotation);
  Future<void> clearWhiteboard({int? page}) => whiteboard.clearPage(page: page);
  Future<void> setWhiteboardStrokes(List<WhiteboardStrokeEntity> strokes) => whiteboard.replaceAll(strokes);

  /// Asked by LiveKit's recorder page to receive the state of the class (stage, board, pen).
  static const String recorderSyncRequest = 'recorder_sync_request';

  bool _hasClassState = false;

  /// True once the teacher has sent the stage mode (the recorder waits for it).
  bool get hasClassState => _hasClassState;

  /// Recorder page only: asks the teacher's app for the current stage, whiteboard and pen.
  Future<void> requestClassState() async {
    final local = _room?.localParticipant;
    if (local == null) return;
    try {
      await local.publishData(
        utf8.encode(jsonEncode({'type': recorderSyncRequest, 'identity': local.identity})),
        reliable: true,
        topic: 'stage_mode',
      );
    } catch (e) {
      debugPrint('Recorder: state request failed: $e');
    }
  }

  /// Data message: the teacher's device started or stopped recording the class.
  static const String recordingStateMessage = 'recording_state';

  /// Speaking mode: applies the permissions the server set for this participant.
  @visibleForTesting
  void applyLocalPermissions(ParticipantPermissions permissions) {
    if (canPublish) return; // The teacher's rights come from the token.
    final allowed = microphoneAllowedBy(
      canPublish: permissions.canPublish,
      sources: permissions.canPublishSources.map((s) => s.value),
    );
    if (allowed == _speakingGranted) return;
    _speakingGranted = allowed;
    if (!allowed && _isMicrophoneEnabled) {
      // LiveKit already stopped forwarding it; also release the device's microphone.
      _isMicrophoneEnabled = false;
      unawaited(_room?.localParticipant?.setMicrophoneEnabled(false).catchError((Object e) {
        debugPrint('Speaking: closing the microphone failed: $e');
        return null;
      }));
    }
    if (!_speakingGrantChanges.isClosed) _speakingGrantChanges.add(allowed);
    notifyListeners();
  }

  /// A student turns their own microphone on or off while the teacher lets them speak.
  /// Returns a message for the student when it fails.
  Future<String?> setStudentMicrophone(bool enabled) async {
    final local = _room?.localParticipant;
    if (local == null) return 'لست متصلاً بالحصة.';
    if (enabled && !_speakingGranted) return 'لم يسمح لك الأستاذ بالكلام بعد.';
    if (enabled && !kIsWeb) {
      // Phones ask once; browsers ask by themselves when the microphone opens.
      try {
        final status = await Permission.microphone.request();
        if (!status.isGranted) {
          return 'اسمح للتطبيق باستعمال المايكروفون من إعدادات الهاتف ثم أعد المحاولة.';
        }
      } catch (e) {
        debugPrint('Speaking: microphone permission request failed: $e');
      }
    }
    try {
      await local.setMicrophoneEnabled(enabled, audioCaptureOptions: _buildAudioOptions());
      _isMicrophoneEnabled = enabled;
      notifyListeners();
      return null;
    } catch (e) {
      debugPrint('Speaking: microphone change failed: $e');
      return enabled
          ? 'تعذّر تشغيل المايك. اسمح للتطبيق باستعمال المايكروفون من إعدادات الجهاز أو المتصفح.'
          : null;
    }
  }

  /// Teacher: tells everyone in the room that this device records the class (or stopped).
  Future<void> announceDeviceRecording(bool active) async {
    if (!canPublish) return;
    _announcingDeviceRecording = active;
    notifyListeners();
    try {
      await _room?.localParticipant?.publishData(
        utf8.encode(jsonEncode({'type': recordingStateMessage, 'active': active})),
        reliable: true,
        topic: 'stage_mode',
      );
    } catch (e) {
      debugPrint('Recording announcement failed: $e');
    }
  }

  /// Sends the stage mode, the whole whiteboard and the annotation state to a student who just
  /// joined, or to everyone when [to] is null.
  Future<void> _broadcastClassState({List<String>? to}) async {
    final local = _room?.localParticipant;
    if (local == null) return;
    try {
      await local.publishData(
        utf8.encode(jsonEncode({'type': 'stage_mode', 'mode': _currentStageMode.name})),
        reliable: true,
        topic: 'stage_mode',
        destinationIdentities: to,
      );
      await whiteboard.broadcastFullState(to: to);
      if (_announcingDeviceRecording) {
        await local.publishData(
          utf8.encode(jsonEncode({'type': recordingStateMessage, 'active': true})),
          reliable: true,
          topic: 'stage_mode',
          destinationIdentities: to,
        );
      }
      if (_isScreenAnnotationEnabled) {
        await local.publishData(
          utf8.encode(jsonEncode({'type': 'screen_annotation', 'enabled': true})),
          reliable: true,
          topic: 'whiteboard',
          destinationIdentities: to,
        );
      }
    } catch (e) {
      debugPrint('Error synchronizing room state to attendee: $e');
    }
  }

  /// Broadcast real-time chat message over ultra-low latency WebRTC Data Channel
  Future<void> sendChatMessage({
    required String message,
    required String senderName,
    required String senderRole,
  }) async {
    if (_room == null || _room!.localParticipant == null) return;

    final chatMsg = ClassroomChatMessage(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      sessionId: _connectionDetails?.sessionId ?? '',
      senderName: senderName,
      senderRole: senderRole,
      message: message,
      timestamp: DateTime.now(),
      isMine: true,
    );

    _messages.add(chatMsg);
    notifyListeners();

    try {
      final jsonPayload = jsonEncode(chatMsg.toJson());
      final bytes = utf8.encode(jsonPayload);
      await _room!.localParticipant!.publishData(
        bytes,
        reliable: true,
        topic: 'chat',
      );
    } catch (e) {
      debugPrint('Error publishing chat message over WebRTC data channel: $e');
    }
  }

  /// Toggle Hand Raise state and notify instructor
  Future<void> toggleRaiseHand({
    required String participantIdentity,
    required String participantName,
  }) async {
    if (_room == null || _room!.localParticipant == null) return;

    _isHandRaised = !_isHandRaised;
    notifyListeners();

    try {
      final payload = {
        'type': _isHandRaised ? 'raise_hand' : 'lower_hand',
        'participant_identity': participantIdentity,
        'participant_name': participantName,
        'timestamp': DateTime.now().toIso8601String(),
      };
      final bytes = utf8.encode(jsonEncode(payload));
      await _room!.localParticipant!.publishData(
        bytes,
        reliable: true,
        topic: 'hand_raise',
      );
    } catch (e) {
      debugPrint('Error publishing hand raise signal: $e');
    }
  }

  /// Lower hand of a participant (Instructor dismissal)
  Future<void> lowerHand(String participantIdentity) async {
    _raisedHands.removeWhere((h) => h.participantIdentity == participantIdentity);
    notifyListeners();

    try {
      final payload = {
        'type': 'lower_hand',
        'participant_identity': participantIdentity,
        'timestamp': DateTime.now().toIso8601String(),
      };
      final bytes = utf8.encode(jsonEncode(payload));
      await _room?.localParticipant?.publishData(
        bytes,
        reliable: true,
        topic: 'hand_raise',
      );
    } catch (e) {
      debugPrint('Error broadcasting lower hand signal: $e');
    }
  }

  /// Leaves the room but keeps the class itself: whiteboard, chat, raised hands and choices.
  Future<void> _releaseRoom() async {
    if (_isScreenShareEnabled) unawaited(ScreenCaptureForegroundService.stop());
    _telemetry?.stop();
    _telemetry = null;
    captureDevices.stop();
    try {
      await _listener?.dispose();
      await _room?.disconnect();
      await _room?.dispose();
    } catch (e) {
      debugPrint('Error disposing LiveKit room: $e');
    } finally {
      _room = null;
      _listener = null;
      _layersHeldBack.clear();
      _videoHeldBack.clear();
      _videoComingBackTimer?.cancel();
      _videoComingBack = false;
      _isCameraEnabled = false;
      _isMicrophoneEnabled = false;
      _speakingGranted = false;
      // A shared screen needs the teacher's consent again, so it cannot come back by itself.
      if (canPublish && _currentStageMode == ClassroomStageMode.screenShare) {
        _currentStageMode = ClassroomStageMode.camera;
      }
      _isScreenShareEnabled = false;
    }
  }

  /// Disconnect and release room resources
  Future<void> disconnect({bool notify = true}) async {
    try {
      await _releaseRoom();
    } finally {
      _isVideoPaused = false;
      _wantsCamera = _wantsMicrophone = true;
      _status = ClassroomConnectionStatus.disconnected;
      _connectionDetails = null;
      _isScreenAnnotationEnabled = false;
      _deviceRecordingAnnounced = false;
      _announcingDeviceRecording = false;
      _hasClassState = false;
      _currentStageMode = ClassroomStageMode.camera;
      whiteboard.reset();
      _messages.clear();
      _raisedHands.clear();
      _isHandRaised = false;
      if (notify && !_isDisposed) {
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    disconnect(notify: false);
    unawaited(_speakingGrantChanges.close());
    unawaited(_handRaises.close());
    whiteboard.dispose();
    captureDevices.dispose();
    super.dispose();
  }
}
