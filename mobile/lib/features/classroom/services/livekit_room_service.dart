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
import 'codec_capability_helper.dart';
import 'live_upload_speed_test.dart';
import 'screen_capture_foreground_service.dart';

enum ScreenShareErrorKind { cancelled, systemBlocked, unsupported, network, unknown }

enum ClassroomConnectionStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

enum LiveStreamQualityPreset {
  smart4k,
  full4k,
  ultraMax,
  highHd,
  dataSaver;

  static const VideoDimensions h480_169 = VideoDimensions(854, 480);
  static const VideoDimensions h2160_169 = VideoDimensionsPresets.h2160_169;

  bool get is4kPreset => this == LiveStreamQualityPreset.smart4k || this == LiveStreamQualityPreset.full4k;

  String get arabicLabel => switch (this) {
        LiveStreamQualityPreset.smart4k => '4K التعليمي الذكي (شاشة 4K@15fps + كاميرا 720p • موصى به)',
        LiveStreamQualityPreset.full4k => '4K الكامل (3840x2160 @ 30fps • 15Mbps ألياف)',
        LiveStreamQualityPreset.ultraMax => 'جودة فائقة (1080p Full HD • 30fps)',
        LiveStreamQualityPreset.highHd => 'جودة عالية سلسة (720p HD)',
        LiveStreamQualityPreset.dataSaver => 'توفير البيانات للإنترنت الضعيف (480p)',
      };

  String get shortBadge => switch (this) {
        LiveStreamQualityPreset.smart4k => 'Smart 4K',
        LiveStreamQualityPreset.full4k => '4K 2160p',
        LiveStreamQualityPreset.ultraMax => 'FHD 1080p',
        LiveStreamQualityPreset.highHd => 'HD 720p',
        LiveStreamQualityPreset.dataSaver => 'ECO 480p',
      };

  /// Smart Educational Split: keeps teacher's corner camera at crisp 720p@30fps
  /// when Smart 4K is active, saving ~70% bandwidth and preventing overheating.
  VideoParameters get cameraParameters => switch (this) {
        LiveStreamQualityPreset.smart4k => const VideoParameters(
            dimensions: VideoDimensionsPresets.h720_169,
            encoding: VideoEncoding(maxBitrate: 1500 * 1000, maxFramerate: 30),
          ),
        LiveStreamQualityPreset.full4k => const VideoParameters(
            dimensions: h2160_169,
            encoding: VideoEncoding(maxBitrate: 15000 * 1000, maxFramerate: 30),
          ),
        LiveStreamQualityPreset.ultraMax => const VideoParameters(
            dimensions: VideoDimensionsPresets.h1080_169,
            encoding: VideoEncoding(maxBitrate: 3200 * 1000, maxFramerate: 30),
          ),
        LiveStreamQualityPreset.highHd => const VideoParameters(
            dimensions: VideoDimensionsPresets.h720_169,
            encoding: VideoEncoding(maxBitrate: 1500 * 1000, maxFramerate: 30),
          ),
        LiveStreamQualityPreset.dataSaver => const VideoParameters(
            dimensions: h480_169,
            encoding: VideoEncoding(maxBitrate: 750 * 1000, maxFramerate: 24),
          ),
      };

  /// Screen share / slide presentation prioritizes 4K 3840x2160 @ 15fps in Smart 4K & Full 4K
  /// for razor-sharp math formulas and slides while using low framerate to save data.
  VideoParameters get screenShareParameters => switch (this) {
        LiveStreamQualityPreset.smart4k || LiveStreamQualityPreset.full4k => const VideoParameters(
            dimensions: h2160_169,
            encoding: VideoEncoding(maxBitrate: 12000 * 1000, maxFramerate: 15),
          ),
        LiveStreamQualityPreset.ultraMax => const VideoParameters(
            dimensions: VideoDimensionsPresets.h1080_169,
            encoding: VideoEncoding(maxBitrate: 3000 * 1000, maxFramerate: 15),
          ),
        LiveStreamQualityPreset.highHd => VideoParametersPresets.screenShareH1080FPS15,
        LiveStreamQualityPreset.dataSaver => VideoParametersPresets.screenShareH720FPS15,
      };

  List<VideoParameters> get cameraSimulcastLayers => switch (this) {
        LiveStreamQualityPreset.full4k => const [
            VideoParametersPresets.h1080_169,
            VideoParametersPresets.h720_169,
            VideoParameters(dimensions: h480_169, encoding: VideoEncoding(maxBitrate: 700 * 1000, maxFramerate: 24)),
          ],
        LiveStreamQualityPreset.smart4k || LiveStreamQualityPreset.ultraMax => const [
            VideoParametersPresets.h720_169,
            VideoParameters(dimensions: h480_169, encoding: VideoEncoding(maxBitrate: 650 * 1000, maxFramerate: 24)),
          ],
        LiveStreamQualityPreset.highHd || LiveStreamQualityPreset.dataSaver => const [
            VideoParameters(dimensions: h480_169, encoding: VideoEncoding(maxBitrate: 550 * 1000, maxFramerate: 24)),
          ],
      };

  List<VideoParameters> get screenShareSimulcastLayers => switch (this) {
        LiveStreamQualityPreset.smart4k || LiveStreamQualityPreset.full4k => const [
            VideoParametersPresets.screenShareH1080FPS15,
            VideoParametersPresets.screenShareH720FPS15,
            VideoParametersPresets.screenShareH360FPS3,
          ],
        _ => const [
            VideoParametersPresets.screenShareH720FPS15,
            VideoParametersPresets.screenShareH360FPS3,
          ],
      };

  static LiveStreamQualityPreset fromName(String name) => switch (name) {
        'smart4k' => LiveStreamQualityPreset.smart4k,
        'full4k' => LiveStreamQualityPreset.full4k,
        'ultraMax' => LiveStreamQualityPreset.ultraMax,
        'dataSaver' => LiveStreamQualityPreset.dataSaver,
        _ => LiveStreamQualityPreset.highHd,
      };
}

enum StudentPlaybackQuality {
  autoAbr,
  ultra4k,
  fhd1080,
  hd720,
  eco480;

  String get arabicLabel => switch (this) {
        StudentPlaybackQuality.autoAbr => 'تلقائي حسب سرعة الإنترنت (ABR • موصى به)',
        StudentPlaybackQuality.ultra4k => '4K فائق الوضوح (2160p • يحتاج FTTH)',
        StudentPlaybackQuality.fhd1080 => 'عالي جداً (1080p Full HD)',
        StudentPlaybackQuality.hd720 => 'متوازن (720p HD)',
        StudentPlaybackQuality.eco480 => 'توفير الباقة لـ 4G/ADSL (480p)',
      };

  String get shortBadge => switch (this) {
        StudentPlaybackQuality.autoAbr => 'ABR',
        StudentPlaybackQuality.ultra4k => '4K',
        StudentPlaybackQuality.fhd1080 => '1080p',
        StudentPlaybackQuality.hd720 => '720p',
        StudentPlaybackQuality.eco480 => '480p',
      };
}

class LiveKitRoomService extends ChangeNotifier {
  Room? _room;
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
  final List<WhiteboardStrokeEntity> _whiteboardStrokes = [];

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

  ClassroomStageMode get currentStageMode => _currentStageMode;
  List<WhiteboardStrokeEntity> get whiteboardStrokes => List.unmodifiable(_whiteboardStrokes);

  LocalParticipant? get localParticipant => _room?.localParticipant;
  List<RemoteParticipant> get remoteParticipants =>
      _room?.remoteParticipants.values.toList() ?? [];

  final List<ClassroomChatMessage> _messages = [];
  final List<HandRaiseRequest> _raisedHands = [];
  bool _isHandRaised = false;

  List<ClassroomChatMessage> get messages => List.unmodifiable(_messages);
  List<HandRaiseRequest> get raisedHands => List.unmodifiable(_raisedHands);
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
      params: p.cameraParameters,
      maxFrameRate: (p.cameraParameters.encoding?.maxFramerate ?? 30).toDouble(),
    );
  }

  AudioCaptureOptions _buildAudioOptions() {
    return AudioCaptureOptions(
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
      useiOSBroadcastExtension: false,
      captureScreenAudio: true,
      preferCurrentTab: false,
      selfBrowserSurface: 'exclude',
      maxFrameRate: (p.screenShareParameters.encoding?.maxFramerate ?? 30).toDouble(),
      params: p.screenShareParameters,
    );
  }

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
      degradationPreference: DegradationPreference.balanced,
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

  /// Run teacher pre-live upload probe (>= 15 Mbps needed for 4K; auto-falls back below 15 Mbps).
  Future<UploadSpeedTestResult> runPreLiveUploadCheck({
    String? authToken,
    LiveUploadSpeedTestService? probeService,
    StreamingPolicy? policy,
    bool applyRecommendation = true,
  }) async {
    final effectivePolicy = policy ?? _connectionDetails?.streamingPolicy ?? const StreamingPolicy();
    final service = probeService ?? LiveUploadSpeedTestService();
    final result = await service.measureUpload(
      authToken: authToken,
      min4kMbps: effectivePolicy.minUploadMbpsFor4k,
      min1080Mbps: effectivePolicy.minUploadMbpsFor1080,
    );
    _uploadTestResult = result;
    if (applyRecommendation) {
      _qualityPreset = LiveStreamQualityPreset.fromName(result.recommendedPresetName);
    }
    notifyListeners();
    return result;
  }

  /// Connect to the LiveKit SFU cluster using signed RoomConnectionDetails
  Future<bool> connect(RoomConnectionDetails details) async {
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

      // Route remote audio cleanly to loudspeaker on mobile devices
      if (!kIsWeb) {
        try {
          await AudioManager.instance.setSpeakerOutputPreferred(true);
        } catch (e) {
          debugPrint('Speaker output preference warning: $e');
        }
      }

      // 2. Configure Room with H.264/VP8 universal simulcast ABR ladder + Smart Split.
      // dynacast is kept false so remote students receive live teacher video frames
      // immediately upon joining without SFU layer pause stalls.
      final roomOptions = RoomOptions(
        adaptiveStream: true,
        dynacast: false,
        fastPublish: true,
        defaultAudioCaptureOptions: _buildAudioOptions(),
        defaultAudioPublishOptions: const AudioPublishOptions(
          encoding: AudioEncoding.presetMusic,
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

      // Ensure any already-published remote video tracks (if teacher started before student joined)
      // are immediately enabled and stage mode reflects active screen sharing.
      for (final remote in remoteParticipants) {
        for (final pub in remote.videoTrackPublications) {
          try {
            await pub.enable();
          } catch (_) {}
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
      if (details.canPublish) {
        try {
          await _room!.localParticipant?.setCameraEnabled(
            true,
            cameraCaptureOptions: _buildCameraOptions(),
          );
          _isCameraEnabled = true;
        } catch (e) {
          debugPrint('Primary camera init failed, retrying safe 540p fallback: $e');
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

        try {
          await _room!.localParticipant?.setMicrophoneEnabled(
            true,
            audioCaptureOptions: _buildAudioOptions(),
          );
          _isMicrophoneEnabled = true;
        } catch (e) {
          debugPrint('Warning: Microphone could not be initialized automatically: $e');
        }
      }

      _status = ClassroomConnectionStatus.connected;
      notifyListeners();
      return true;
    } catch (e) {
      _status = ClassroomConnectionStatus.error;
      final isTimeout = e is TimeoutException || e.toString().contains('TimeoutException');
      _errorMessage = isTimeout
          ? 'انتهت مهلة الاتصال بخادم البث المباشر (بطء أو انقطاع مؤقت في الشبكة). تأكد من اتصال الإنترنت ثم اضغط "إعادة الاتصال".'
          : 'تعذر الاتصال بقاعة البث المباشر: $e';
      notifyListeners();
      await disconnect();
      return false;
    }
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
      })
      ..on<RoomDisconnectedEvent>((event) {
        _status = ClassroomConnectionStatus.disconnected;
        notifyListeners();
      })
      ..on<ParticipantConnectedEvent>((event) {
        // When new student joins, teacher auto-syncs whiteboard state and stage mode
        if (canPublish) {
          _broadcastCurrentStateToAttendee();
        }
        notifyListeners();
      })
      ..on<ParticipantDisconnectedEvent>((event) {
        notifyListeners();
      })
      ..on<LocalTrackPublishedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo) {
          _isScreenShareEnabled = true;
          _currentStageMode = ClassroomStageMode.screenShare;
        } else if (event.publication.source == TrackSource.camera) {
          _isCameraEnabled = true;
        } else if (event.publication.source == TrackSource.microphone) {
          _isMicrophoneEnabled = true;
        }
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
        notifyListeners();
      })
      ..on<TrackPublishedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo) {
          _currentStageMode = ClassroomStageMode.screenShare;
        }
        notifyListeners();
      })
      ..on<TrackUnpublishedEvent>((event) {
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
        if (event.publication.source == TrackSource.screenShareVideo) {
          _currentStageMode = ClassroomStageMode.screenShare;
        }
        if (event.track is VideoTrack) {
          _applyPlaybackQualityToPublication(event.publication, _studentPlaybackQuality);
        }
        notifyListeners();
      })
      ..on<TrackUnsubscribedEvent>((event) {
        if (event.publication.source == TrackSource.screenShareVideo) {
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
        notifyListeners();
      })
      ..on<DataReceivedEvent>((event) {
        try {
          final jsonString = utf8.decode(event.data);
          final data = jsonDecode(jsonString) as Map<String, dynamic>;
          final type = data['type'] as String?;

          if (type == 'chat_message') {
            final chatMsg = ClassroomChatMessage.fromJson(data);
            _messages.add(chatMsg);
            notifyListeners();
          } else if (type == 'hand_raise' || type == 'raise_hand') {
            final identity = data['participant_identity'] as String? ?? '';
            if (!_raisedHands.any((h) => h.participantIdentity == identity)) {
              _raisedHands.add(HandRaiseRequest.fromJson(data));
              notifyListeners();
            }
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
            notifyListeners();
          } else if (type == 'screen_annotation') {
            _isScreenAnnotationEnabled = data['enabled'] == true;
            notifyListeners();
          } else if (type == 'whiteboard_stroke') {
            // Receive real-time vector stroke from instructor
            final strokeMap = data['stroke'] as Map<String, dynamic>?;
            if (strokeMap != null) {
              final stroke = WhiteboardStrokeEntity.fromJson(strokeMap);
              if (!_whiteboardStrokes.any((s) => s.id == stroke.id)) {
                _whiteboardStrokes.add(stroke);
                notifyListeners();
              }
            }
          } else if (type == 'whiteboard_undo') {
            if (_whiteboardStrokes.isNotEmpty) {
              _whiteboardStrokes.removeLast();
              notifyListeners();
            }
          } else if (type == 'whiteboard_clear') {
            _whiteboardStrokes.clear();
            notifyListeners();
          } else if (type == 'whiteboard_sync') {
            final rawStrokes = data['strokes'] as List<dynamic>? ?? [];
            _whiteboardStrokes.clear();
            for (final s in rawStrokes) {
              if (s is Map<String, dynamic>) {
                _whiteboardStrokes.add(WhiteboardStrokeEntity.fromJson(s));
              }
            }
            notifyListeners();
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
      _isCameraEnabled = nextState;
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

  /// Switch streaming quality preset live (Smart 4K / Full 4K / FHD / HD / Eco).
  /// Updates Room default publish options AND republishes active camera track so new
  /// resolution, bitrate, and simulcast layers actually take effect on the RTP stream.
  Future<void> setQualityPreset(LiveStreamQualityPreset preset) async {
    _qualityPreset = preset;
    notifyListeners();

    final room = _room;
    if (room == null || !canPublish) return;
    final publishOpts = _buildVideoPublishOptions(preset);
    final local = room.localParticipant;
    if (local == null) return;

    if (_isCameraEnabled) {
      try {
        final camPub = local.getTrackPublicationBySource(TrackSource.camera);
        if (camPub != null) {
          await local.removePublishedTrack(camPub.sid);
        }
        final freshCam = await LocalVideoTrack.createCameraTrack(_buildCameraOptions(preset));
        await local.publishVideoTrack(freshCam, publishOptions: publishOpts);
      } catch (e) {
        debugPrint('Quality preset camera republish warning: $e');
      }
    }

    if (_isScreenShareEnabled) {
      try {
        final sharePub = local.getTrackPublicationBySource(TrackSource.screenShareVideo);
        final track = sharePub?.track;
        final targetEnc = preset.screenShareParameters.encoding;
        if (track is LocalVideoTrack && track.sender != null && targetEnc != null) {
          final params = track.sender!.parameters;
          final encodings = params.encodings;
          if (encodings != null && encodings.isNotEmpty) {
            encodings.first.maxBitrate = targetEnc.maxBitrate;
            encodings.first.maxFramerate = targetEnc.maxFramerate;
            await track.sender!.setParameters(params);
          }
        }
      } catch (e) {
        debugPrint('Quality preset screenShare encoding update warning: $e');
      }
    }
  }

  /// Set student-side ABR or manual quality layer preference across subscribed remote video tracks.
  Future<void> setStudentPlaybackQuality(StudentPlaybackQuality quality) async {
    _studentPlaybackQuality = quality;
    notifyListeners();

    for (final participant in remoteParticipants) {
      for (final pub in participant.videoTrackPublications) {
        await _applyPlaybackQualityToPublication(pub, quality);
      }
    }
  }

  Future<void> _applyPlaybackQualityToPublication(
    RemoteTrackPublication pub,
    StudentPlaybackQuality quality,
  ) async {
    try {
      await pub.enable();
      switch (quality) {
        case StudentPlaybackQuality.autoAbr:
          break;
        case StudentPlaybackQuality.ultra4k:
          await pub.setVideoDimensions(LiveStreamQualityPreset.h2160_169);
          await pub.setVideoFPS(pub.source == TrackSource.screenShareVideo ? 15 : 30);
          break;
        case StudentPlaybackQuality.fhd1080:
          await pub.setVideoDimensions(VideoDimensionsPresets.h1080_169);
          await pub.setVideoFPS(pub.source == TrackSource.screenShareVideo ? 15 : 30);
          break;
        case StudentPlaybackQuality.hd720:
          await pub.setVideoDimensions(VideoDimensionsPresets.h720_169);
          await pub.setVideoFPS(pub.source == TrackSource.screenShareVideo ? 15 : 30);
          break;
        case StudentPlaybackQuality.eco480:
          await pub.setVideoQuality(VideoQuality.LOW);
          await pub.setVideoFPS(15);
          break;
      }
    } catch (e) {
      debugPrint('Student playback quality apply warning: $e');
    }
  }

  /// Toggle local microphone track with clean noise-suppression options
  Future<void> toggleMicrophone() async {
    if (_room == null || !canPublish) return;

    final nextState = !_isMicrophoneEnabled;
    try {
      await _room!.localParticipant?.setMicrophoneEnabled(
        nextState,
        audioCaptureOptions: _buildAudioOptions(),
      );
      _isMicrophoneEnabled = nextState;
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

  /// Browsers on phones/tablets have no getDisplayMedia: only the Android app or a computer can share.
  static bool get isScreenShareSupported =>
      !(kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS));

  static bool get _isAndroidApp => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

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
    final attempts = <(ScreenShareCaptureOptions, bool)>[
      if (_isAndroidApp)
        (_buildScreenShareOptions(LiveStreamQualityPreset.highHd).copyWith(captureScreenAudio: false), false)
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
        // The user closed the picker / denied: never re-open it on their behalf.
        if (kind != ScreenShareErrorKind.unknown && kind != ScreenShareErrorKind.network) break;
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

  /// Add a stroke to whiteboard and broadcast to all attendees
  Future<void> addWhiteboardStroke(WhiteboardStrokeEntity stroke, {bool broadcast = true}) async {
    _whiteboardStrokes.add(stroke);
    notifyListeners();

    if (broadcast && _room?.localParticipant != null) {
      try {
        final payload = {
          'type': 'whiteboard_stroke',
          'stroke': stroke.toJson(),
        };
        final bytes = utf8.encode(jsonEncode(payload));
        await _room!.localParticipant!.publishData(
          bytes,
          reliable: true,
          topic: 'whiteboard',
        );
      } catch (e) {
        debugPrint('Error broadcasting whiteboard stroke: $e');
      }
    }
  }

  /// Undo the last whiteboard stroke and broadcast signal
  Future<void> undoWhiteboardStroke({bool broadcast = true}) async {
    if (_whiteboardStrokes.isNotEmpty) {
      _whiteboardStrokes.removeLast();
      notifyListeners();
    }

    if (broadcast && _room?.localParticipant != null) {
      try {
        final payload = {'type': 'whiteboard_undo'};
        final bytes = utf8.encode(jsonEncode(payload));
        await _room!.localParticipant!.publishData(
          bytes,
          reliable: true,
          topic: 'whiteboard',
        );
      } catch (e) {
        debugPrint('Error broadcasting whiteboard undo: $e');
      }
    }
  }

  /// Clear the entire whiteboard canvas and broadcast signal
  Future<void> clearWhiteboard({bool broadcast = true}) async {
    _whiteboardStrokes.clear();
    notifyListeners();

    if (broadcast && _room?.localParticipant != null) {
      try {
        final payload = {'type': 'whiteboard_clear'};
        final bytes = utf8.encode(jsonEncode(payload));
        await _room!.localParticipant!.publishData(
          bytes,
          reliable: true,
          topic: 'whiteboard',
        );
      } catch (e) {
        debugPrint('Error broadcasting whiteboard clear: $e');
      }
    }
  }

  /// Replace whiteboard strokes with a snapshot and broadcast sync
  Future<void> setWhiteboardStrokes(List<WhiteboardStrokeEntity> strokes, {bool broadcast = true}) async {
    _whiteboardStrokes.clear();
    _whiteboardStrokes.addAll(strokes);
    notifyListeners();

    if (broadcast && _room?.localParticipant != null) {
      try {
        final syncPayload = {
          'type': 'whiteboard_sync',
          'strokes': _whiteboardStrokes.map((s) => s.toJson()).toList(),
        };
        await _room!.localParticipant!.publishData(
          utf8.encode(jsonEncode(syncPayload)),
          reliable: true,
          topic: 'whiteboard',
        );
      } catch (e) {
        debugPrint('Error broadcasting whiteboard snapshot restore: $e');
      }
    }
  }

  /// Broadcast full vector history to newly joined attendees
  Future<void> _broadcastCurrentStateToAttendee() async {
    if (_room?.localParticipant == null) return;

    try {
      // 1. Sync stage mode
      final modePayload = {
        'type': 'stage_mode',
        'mode': _currentStageMode.name,
      };
      await _room!.localParticipant!.publishData(
        utf8.encode(jsonEncode(modePayload)),
        reliable: true,
        topic: 'stage_mode',
      );

      // 2. Sync whiteboard strokes if non-empty
      if (_whiteboardStrokes.isNotEmpty) {
        final syncPayload = {
          'type': 'whiteboard_sync',
          'strokes': _whiteboardStrokes.map((s) => s.toJson()).toList(),
        };
        await _room!.localParticipant!.publishData(
          utf8.encode(jsonEncode(syncPayload)),
          reliable: true,
          topic: 'whiteboard',
        );
      }

      // 3. Sync screen annotation overlay state
      if (_isScreenAnnotationEnabled) {
        await _room!.localParticipant!.publishData(
          utf8.encode(jsonEncode({
            'type': 'screen_annotation',
            'enabled': true,
          })),
          reliable: true,
          topic: 'whiteboard',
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

  /// Disconnect and release room resources
  Future<void> disconnect({bool notify = true}) async {
    if (_isScreenShareEnabled) unawaited(ScreenCaptureForegroundService.stop());
    try {
      await _listener?.dispose();
      await _room?.disconnect();
      await _room?.dispose();
    } catch (e) {
      debugPrint('Error disposing LiveKit room: $e');
    } finally {
      _room = null;
      _listener = null;
      _status = ClassroomConnectionStatus.disconnected;
      _connectionDetails = null;
      _isCameraEnabled = false;
      _isMicrophoneEnabled = false;
      _isScreenShareEnabled = false;
      _isScreenAnnotationEnabled = false;
      _currentStageMode = ClassroomStageMode.camera;
      _whiteboardStrokes.clear();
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
    super.dispose();
  }
}
