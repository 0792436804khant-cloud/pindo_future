import 'dart:async';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/network/api_client.dart';
import '../../data/datasources/speaking_mode_remote_datasource.dart';
import '../../domain/entities/classroom_chat_message.dart';
import '../../domain/entities/classroom_stage_mode.dart';
import '../../domain/entities/hand_raise_request.dart';
import '../../domain/entities/room_connection_details.dart';
import '../../domain/participant_roles.dart';
import '../../domain/entities/whiteboard_snapshot_entity.dart';
import '../../domain/entities/whiteboard_stroke_entity.dart';
import '../../domain/usecases/get_room_token_usecase.dart';
import '../../domain/usecases/get_whiteboard_snapshots_usecase.dart';
import '../../domain/usecases/save_whiteboard_snapshot_usecase.dart';
import '../../services/live_upload_speed_test.dart';
import '../../services/livekit_room_service.dart';
import '../../services/rejoin_policy.dart';
import '../../services/whiteboard_session.dart';
import '../../../auth/data/datasources/auth_local_datasource.dart';
import 'speaking_mode_controller.dart';

enum ClassroomUiState {
  initial,
  requestingToken,
  connectingSfu,
  connected,
  leaving,
  error,
}

class ClassroomController extends ChangeNotifier {
  final GetRoomTokenUseCase getRoomTokenUseCase;
  final LiveKitRoomService roomService;
  final SaveWhiteboardSnapshotUseCase? saveWhiteboardSnapshotUseCase;
  final GetWhiteboardSnapshotsUseCase? getWhiteboardSnapshotsUseCase;

  /// Teacher endpoints for students' microphones. Defaults to the real API.
  final SpeakingModeRemoteDataSource? speakingDataSource;

  ClassroomUiState _state = ClassroomUiState.initial;
  RoomConnectionDetails? _connectionDetails;
  String? _errorMessage;

  ClassroomController({
    required this.getRoomTokenUseCase,
    required this.roomService,
    this.saveWhiteboardSnapshotUseCase,
    this.getWhiteboardSnapshotsUseCase,
    this.speakingDataSource,
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? Future<void>.delayed {
    roomService.addListener(_onRoomServiceUpdated);
    roomService.onConnectionLost = () => unawaited(_rejoin());
  }

  final Future<void> Function(Duration) _wait;
  bool _isDisposed = false;

  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  // The class this device is in, to come back to it after a cut. Null once left.
  String? _classSessionId;
  String? _classParticipantName;
  bool _isRejoining = false;

  /// Changes whenever a running rejoin must stop (left, joined by hand, disposed).
  int _rejoinRun = 0;

  /// The class was cut off and the app is bringing this person back by itself.
  bool get isRejoining => _isRejoining;

  Future<void> _rejoin() async {
    final sessionId = _classSessionId;
    if (sessionId == null || _isRejoining || _state != ClassroomUiState.connected) return;
    final run = ++_rejoinRun;
    _isRejoining = true;
    notifyListeners();

    final clock = Stopwatch()..start();
    var refusals = 0;
    var message = 'تعذّر الرجوع إلى الحصة. تأكد من اتصال الإنترنت ثم اضغط «إعادة الاتصال».';
    for (var attempt = 0; clock.elapsed < RejoinPolicy.giveUpAfter; attempt++) {
      await _wait(RejoinPolicy.delayBefore(attempt));
      if (run != _rejoinRun) return;
      try {
        // A new pass each time: the old one may name a media server that is gone.
        final details = await getRoomTokenUseCase(sessionId: sessionId, participantName: _classParticipantName);
        if (run != _rejoinRun) return;
        final joined = await roomService.connect(details, resuming: true);
        if (run != _rejoinRun) {
          if (joined) await roomService.disconnect();
          return;
        }
        if (joined) {
          _connectionDetails = details;
          _isRejoining = false;
          _resumeSpeakingMode(details);
          notifyListeners();
          return;
        }
      } on Failure catch (f) {
        if (run != _rejoinRun) return;
        if (f is ServerFailure && f.isRefusal && ++refusals >= RejoinPolicy.maxRefusals) {
          message = f.message; // For example: the class has ended.
          break;
        }
      } catch (e) {
        debugPrint('Rejoin attempt failed: $e');
        if (run != _rejoinRun) return;
      }
    }

    _isRejoining = false;
    _state = ClassroomUiState.error;
    _errorMessage = message;
    notifyListeners();
  }

  void _resumeSpeakingMode(RoomConnectionDetails details) {
    final speaking = _speaking;
    if (details.isTeacher && speaking != null) {
      unawaited(speaking.refresh());
    } else {
      _startSpeakingMode(details);
    }
  }

  void _onRoomServiceUpdated() {
    notifyListeners();
  }

  SpeakingModeController? _speaking;

  /// Speaking mode for the session's teacher (null for students and before joining).
  SpeakingModeController? get speaking => _speaking;

  /// Students in the room as the microphones panel lists them: raised hands first, then open mics.
  List<SpeakingStudentRow> get speakingStudents {
    final hands = {for (final h in raisedHands) h.participantIdentity};
    final rows = remoteParticipants
        .where((p) => isStudentIdentity(p.identity))
        .map((p) => SpeakingStudentRow(
              identity: p.identity,
              name: p.name.isNotEmpty ? p.name : 'تلميذ',
              isSpeaking: p.isSpeaking,
              isMicOn: p.isMicrophoneEnabled(),
              handRaised: hands.contains(p.identity),
            ))
        .toList();
    int rank(SpeakingStudentRow r) => r.handRaised ? 0 : (_speaking?.isGranted(r.identity) ?? false) ? 1 : 2;
    rows.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.name.compareTo(b.name);
    });
    return rows;
  }

  SpeakingModeRemoteDataSource get _speakingApi =>
      speakingDataSource ??
      SpeakingModeRemoteDataSourceImpl(
        apiClient: ApiClient(),
        tokenProvider: () => AuthLocalDataSourceImpl().getToken(),
      );

  /// Speaking mode (student): whether the teacher let this student speak right now.
  bool get isSpeakingGranted => roomService.isSpeakingGranted;
  Stream<bool> get speakingGrantChanges => roomService.speakingGrantChanges;
  Future<String?> setStudentMicrophone(bool enabled) => roomService.setStudentMicrophone(enabled);

  /// The class is recorded (server or teacher's device): everyone sees «هذه الحصة مسجلة».
  bool get isClassRecorded => roomService.isClassRecorded;
  Future<void> announceDeviceRecording(bool active) => roomService.announceDeviceRecording(active);

  /// Names of the students speaking right now (this device's student included).
  List<String> get studentsSpeakingNow {
    final names = <String>[
      for (final p in remoteParticipants)
        if (isStudentIdentity(p.identity) && p.isSpeaking) p.name.isNotEmpty ? p.name : 'تلميذ',
    ];
    final local = localParticipant;
    if (local != null && !canPublish && isMicrophoneEnabled && local.isSpeaking) names.insert(0, 'أنت');
    return names;
  }

  /// A student's app asks the server to re-apply their open microphone after (re)connecting. The
  /// server's webhook does it too; this covers a late or lost webhook.
  Future<void> syncSpeaking() async {
    final details = _connectionDetails;
    if (details == null || details.canPublish || !details.speaking.enabled) return;
    try {
      await _speakingApi.sync(details.sessionId);
    } catch (e) {
      debugPrint('Speaking sync failed: $e');
    }
  }

  void _startSpeakingMode(RoomConnectionDetails details) {
    _stopSpeakingMode();
    if (!details.isTeacher) {
      roomService.onReconnected = () => unawaited(syncSpeaking());
      unawaited(syncSpeaking());
      return;
    }
    final speaking = SpeakingModeController(
      dataSource: _speakingApi,
      sessionId: details.sessionId,
      initialSettings: details.speaking,
    )..addListener(_onRoomServiceUpdated);
    _speaking = speaking;
    unawaited(speaking.refresh());
    speaking.startMeasuring(() => [
          for (final p in remoteParticipants)
            if (isStudentIdentity(p.identity) && p.isSpeaking) p.identity,
        ]);
  }

  void _stopSpeakingMode() {
    roomService.onReconnected = null;
    _speaking?.removeListener(_onRoomServiceUpdated);
    _speaking?.dispose();
    _speaking = null;
  }

  ClassroomUiState get state => _state;
  RoomConnectionDetails? get connectionDetails => _connectionDetails;
  String? get errorMessage => _errorMessage;

  bool get isLoading =>
      _state == ClassroomUiState.requestingToken ||
      _state == ClassroomUiState.connectingSfu;
  bool get isConnected =>
      _state == ClassroomUiState.connected && roomService.isConnected;
  bool get isReconnecting =>
      _state == ClassroomUiState.connected && roomService.isReconnecting;
  bool get isConnectedOrReconnecting => isConnected || isReconnecting;
  bool get usedRelayFallback => roomService.usedRelayFallback;

  Room? get room => roomService.room;
  LocalParticipant? get localParticipant => roomService.localParticipant;
  List<RemoteParticipant> get remoteParticipants => roomService.remoteParticipants;
  int get totalParticipantsCount => 1 + remoteParticipants.length;

  bool get canPublish => roomService.canPublish;
  bool get isCameraEnabled => roomService.isCameraEnabled;
  bool get isMicrophoneEnabled => roomService.isMicrophoneEnabled;
  bool get isScreenShareEnabled => roomService.isScreenShareEnabled;
  bool get isScreenAnnotationEnabled => roomService.isScreenAnnotationEnabled;
  bool get isNoiseFilterStrict => roomService.isNoiseFilterStrict;
  bool get isAutoGainEnabled => roomService.isAutoGainEnabled;
  bool get canPlaybackAudio => roomService.canPlaybackAudio;
  CameraPosition get cameraPosition => roomService.cameraPosition;
  ConnectionQuality get connectionQuality => roomService.connectionQuality;
  LiveStreamQualityPreset get qualityPreset => roomService.qualityPreset;
  bool get isQualityReduced => roomService.isQualityReduced;
  StudentPlaybackQuality get studentPlaybackQuality => roomService.studentPlaybackQuality;
  double? get measuredUploadMbps => roomService.measuredUploadMbps;
  String? get uploadWarningMessage => roomService.uploadWarningMessage;
  String get activeCodecLabel => roomService.activeCodecLabel;
  ClassroomStageMode get currentStageMode => roomService.currentStageMode;
  TrackPublication? get activeScreenSharePublication => roomService.activeScreenSharePublication;
  List<WhiteboardStrokeEntity> get whiteboardStrokes => roomService.whiteboardStrokes;

  /// Live whiteboard (pages, paper, undo/redo, live strokes). Widgets listen to it directly so
  /// drawing never rebuilds the whole classroom screen.
  WhiteboardSession get whiteboard => roomService.whiteboard;
  bool get isScreenShareSupported => LiveKitRoomService.isScreenShareSupported;

  VideoTrack? cameraTrackFor(Participant? participant) => roomService.cameraTrackFor(participant);
  VideoTrack? screenShareTrackFor(Participant? participant) => roomService.screenShareTrackFor(participant);

  List<ClassroomChatMessage> get messages => roomService.messages;
  List<HandRaiseRequest> get raisedHands => roomService.raisedHands;
  Stream<HandRaiseRequest> get handRaises => roomService.handRaises;
  bool get isHandRaised => roomService.isHandRaised;
  int get raisedHandsCount => roomService.raisedHandsCount;

  Future<void> sendChatMessage({
    required String message,
    required String senderName,
    required String senderRole,
  }) =>
      roomService.sendChatMessage(
        message: message,
        senderName: senderName,
        senderRole: senderRole,
      );

  Future<void> toggleRaiseHand({
    required String participantIdentity,
    required String participantName,
  }) =>
      roomService.toggleRaiseHand(
        participantIdentity: participantIdentity,
        participantName: participantName,
      );

  Future<void> lowerHand(String participantIdentity) =>
      roomService.lowerHand(participantIdentity);

  /// Request token from Laravel and connect directly to LiveKit SFU
  Future<bool> joinClassroom({
    required String sessionId,
    String? participantName,
  }) async {
    _rejoinRun++;
    _isRejoining = false;
    // Joining again by hand after a cut continues the same class: nothing drawn or said is lost.
    final resuming = _classSessionId == sessionId;
    _state = ClassroomUiState.requestingToken;
    _errorMessage = null;
    notifyListeners();

    try {
      // 1. Fetch token and room grants from Laravel API
      final details = await getRoomTokenUseCase(
        sessionId: sessionId,
        participantName: participantName,
      );
      _connectionDetails = details;

      // 1.5 For hosts (teachers), measure the real upload before connecting and start with a
      // quality it can sustain.
      if (details.canPublish && !resuming) {
        try {
          final authToken = await AuthLocalDataSourceImpl().getToken();
          await roomService
              .runPreLiveUploadCheck(
                authToken: authToken,
                applyRecommendation: true,
              )
              .timeout(const Duration(seconds: 5));
        } catch (_) {
          // Never stall classroom WebRTC join if pre-live speed probe times out
        }
      }

      // 2. Connect to LiveKit WebRTC SFU Gateway
      _state = ClassroomUiState.connectingSfu;
      notifyListeners();

      final success = await roomService.connect(details, resuming: resuming);
      if (success) {
        _classSessionId = sessionId;
        _classParticipantName = participantName;
        _state = ClassroomUiState.connected;
        _startSpeakingMode(details);
        notifyListeners();
        return true;
      } else {
        _state = ClassroomUiState.error;
        _errorMessage = roomService.errorMessage ?? 'Could not establish connection to SFU.';
        notifyListeners();
        return false;
      }
    } on Failure catch (f) {
      _state = ClassroomUiState.error;
      _errorMessage = f.message;
      notifyListeners();
      return false;
    } catch (e) {
      _state = ClassroomUiState.error;
      _errorMessage = 'Unexpected error joining classroom: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> toggleCamera() async => await roomService.toggleCamera();
  Future<void> switchCamera() async => await roomService.switchCamera();
  Future<void> toggleMicrophone() async => await roomService.toggleMicrophone();
  Future<void> toggleNoiseFilter() async => await roomService.toggleNoiseFilter();
  Future<void> toggleAutoGain() async => await roomService.toggleAutoGain();
  Future<void> unlockAudioPlayback() async => await roomService.unlockAudioPlayback();
  Future<String?> toggleScreenShare() async => await roomService.toggleScreenShare();
  Future<void> toggleScreenAnnotation({bool? enabled}) async =>
      await roomService.toggleScreenAnnotation(enabled: enabled);
  Future<void> setQualityPreset(LiveStreamQualityPreset preset) async =>
      await roomService.setQualityPreset(preset);
  Future<void> setVideoPaused(bool paused) async => await roomService.setVideoPaused(paused);
  Future<void> setStudentPlaybackQuality(StudentPlaybackQuality quality) async =>
      await roomService.setStudentPlaybackQuality(quality);

  /// Student: following with the voice and the whiteboard only.
  bool get isVoiceOnly => roomService.isVoiceOnly;

  /// Student: the app lightened the video by itself because the line is weak.
  bool get isDownlinkReduced => roomService.isDownlinkReduced;
  Future<void> resumeVideo() => roomService.resumeVideo();
  Future<UploadSpeedTestResult> runPreLiveUploadCheck({
    LiveUploadSpeedTestService? probeService,
  }) async {
    final authToken = await AuthLocalDataSourceImpl().getToken();
    return roomService.runPreLiveUploadCheck(
      authToken: authToken,
      probeService: probeService,
    );
  }
  Future<void> setStageMode(ClassroomStageMode mode) async => await roomService.setStageMode(mode);

  Future<void> addWhiteboardStroke(WhiteboardStrokeEntity stroke) async =>
      await roomService.addWhiteboardStroke(stroke);
  Future<void> undoWhiteboardStroke({bool annotation = false}) async =>
      await roomService.undoWhiteboardStroke(annotation: annotation);
  Future<void> clearWhiteboard({int? page}) async => await roomService.clearWhiteboard(page: page);

  /// Persist current whiteboard vector canvas state to backend API
  Future<WhiteboardSnapshotEntity?> saveWhiteboardSnapshot({
    String? sessionId,
    required String title,
    String? token,
  }) async {
    final effectiveSessionId = sessionId ?? _connectionDetails?.sessionId;
    if (effectiveSessionId == null || saveWhiteboardSnapshotUseCase == null) {
      return null;
    }

    try {
      final snapshot = await saveWhiteboardSnapshotUseCase!(
        sessionId: effectiveSessionId,
        title: title,
        // The annotation layer drawn over the camera / shared screen is not part of the board.
        strokes: whiteboardStrokes.where((s) => s.page != kAnnotationLayerPage).toList(),
        token: token,
      );
      return snapshot;
    } catch (e) {
      debugPrint('Error saving whiteboard snapshot: $e');
      return null;
    }
  }

  /// Retrieve revision history of slides/snapshots for current session
  Future<List<WhiteboardSnapshotEntity>> loadWhiteboardHistory({
    String? sessionId,
    String? token,
  }) async {
    final effectiveSessionId = sessionId ?? _connectionDetails?.sessionId;
    if (effectiveSessionId == null || getWhiteboardSnapshotsUseCase == null) {
      return [];
    }

    try {
      return await getWhiteboardSnapshotsUseCase!.getHistory(
        sessionId: effectiveSessionId,
        token: token,
      );
    } catch (e) {
      debugPrint('Error loading whiteboard history: $e');
      return [];
    }
  }

  /// Restore whiteboard canvas to a previous snapshot slide
  Future<void> restoreWhiteboardSnapshot(WhiteboardSnapshotEntity snapshot) async {
    await roomService.setWhiteboardStrokes(snapshot.vectorData);
  }

  /// Leave classroom and disconnect from SFU
  Future<void> leaveClassroom() async {
    _rejoinRun++;
    _isRejoining = false;
    _classSessionId = null;
    _state = ClassroomUiState.leaving;
    notifyListeners();

    // Last batch of speaking time before the room closes.
    try {
      await _speaking?.stopMeasuring().timeout(const Duration(seconds: 4));
    } catch (_) {}

    await roomService.disconnect();

    _stopSpeakingMode();
    _connectionDetails = null;
    _state = ClassroomUiState.initial;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _rejoinRun++;
    roomService.onConnectionLost = null;
    _stopSpeakingMode();
    roomService.removeListener(_onRoomServiceUpdated);
    roomService.dispose();
    super.dispose();
  }
}
