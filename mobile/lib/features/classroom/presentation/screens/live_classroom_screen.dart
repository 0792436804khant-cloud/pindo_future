import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/security/anti_piracy_shield.dart';
import '../../../../core/security/web_security_bridge.dart';
import '../../../../core/update/app_update_service.dart';
import '../../../auth/data/datasources/auth_local_datasource.dart';
import '../../domain/entities/classroom_stage_mode.dart';
import '../../services/capture_devices.dart';
import '../../services/live_session_recorder.dart';
import '../../services/livekit_room_service.dart';
import '../../services/recording_director.dart';
import '../../services/recording_scene.dart';
import '../../services/hand_raise/hand_raise_bell.dart';
import '../../services/hand_raise/hand_raise_ringer.dart';
import '../../domain/entities/hand_raise_request.dart';
import '../../domain/entities/speaking_mode_state.dart';
import '../../domain/participant_roles.dart';
import '../controllers/classroom_controller.dart';
import '../widgets/capture_devices_dialog.dart';
import '../widgets/classroom_chat_panel.dart';
import '../widgets/classroom_controls_bar.dart';
import '../widgets/classroom_stage_switcher.dart';
import '../widgets/enhanced_dynamic_watermark.dart';
import '../widgets/interactive_whiteboard_canvas.dart';
import '../widgets/raised_hand_banner.dart';
import '../widgets/raised_hands_dialog.dart';
import '../widgets/speaking_panel.dart';
import '../widgets/student_speaking_widgets.dart';
import '../widgets/recording_save_methods_modal.dart';
import '../widgets/video_track_card.dart';
import '../widgets/weak_network_widgets.dart';
import '../widgets/whiteboard/recording_overlay_painter.dart';
import '../widgets/draggable_stage_thumbnail.dart';
import '../widgets/screen_share_unavailable_dialog.dart';
import '../../services/screen_capture_support.dart';

class LiveClassroomScreen extends StatefulWidget {
  final String sessionId;
  final String? roomTitle;
  final ClassroomController controller;

  /// Injected in tests.
  final HandRaiseRinger? handRinger;

  const LiveClassroomScreen({
    super.key,
    required this.sessionId,
    this.roomTitle,
    required this.controller,
    this.handRinger,
  });

  @override
  State<LiveClassroomScreen> createState() => _LiveClassroomScreenState();
}

class _LiveClassroomScreenState extends State<LiveClassroomScreen> {
  bool _isChatOpen = false;
  bool _showSelfScreenPreview = false;
  bool _isFullScreen = false;
  bool _showChromeInFullscreen = true;
  bool _isVideoFillCover = false;
  bool _isLandscapePreferred = false;
  bool _isWebManualRotated = false;
  bool _autoRecordSucceeded = false;
  bool _autoRecordGiveUp = false;
  bool _isStartingAutoRecord = false;
  DateTime? _joinedAtForRec;
  Timer? _autoRecordRetryTimer;
  final LiveSessionRecorder _recorder = LiveSessionRecorder();
  late final RecordingBoardPainter _recordingPainter = RecordingBoardPainter(
    session: widget.controller.whiteboard,
    title: widget.roomTitle ?? 'حصة مباشرة',
  );
  late final RecordingDirector _recordingDirector = RecordingDirector(
    recorder: _recorder,
    whiteboard: widget.controller.whiteboard,
    resolveScene: _recordingScene,
    paintOverlay: _recordingPainter.paint,
  );
  Timer? _recTicker;
  Timer? _chromeHideTimer;

  // Speaking mode (student side).
  StreamSubscription<bool>? _speakingGrantSub;
  bool _grantBannerDismissed = false;
  bool _studentMicBusy = false;
  // Raised hands (teacher side): the ring, and the banner above the class.
  StreamSubscription<HandRaiseRequest>? _handRaiseSub;
  late final HandRaiseRinger _handRinger = widget.handRinger ?? HandRaiseRinger();
  final HandRaiseBell _handBell = HandRaiseBell();
  bool _handRingerReady = false;
  bool _handBannerVisible = false;
  bool _handBusy = false;
  Timer? _handBannerTimer;
  static const Duration _handBannerDuration = Duration(seconds: 25);
  // Speaking mode (teacher side): what this device last told the room about its own recording.
  bool _announcedRecording = false;
  AppLifecycleListener? _lifecycle;
  // A new app version waits until the class ends instead of reloading mid-class.
  VoidCallback? _releaseUpdateHold;

  bool _isRecordingNow() => _recorder.isRecording;

  @override
  void initState() {
    super.initState();
    _releaseUpdateHold = AppUpdateService.instance.hold();
    widget.controller.addListener(_onClassroomStateChanged);
    widget.controller.roomService.isRecordingProbe = _isRecordingNow;
    _speakingGrantSub = widget.controller.speakingGrantChanges.listen(_onSpeakingGrantChanged);
    _handRaiseSub = widget.controller.handRaises.listen(_onHandRaised);
    _deviceNoticeSub = widget.controller.roomService.captureDevices.notices.listen(_onDeviceNotice);
    if (!kIsWeb) {
      // A phone in the pocket keeps the voice and stops paying for video nobody sees.
      _lifecycle = AppLifecycleListener(
        onPause: () => unawaited(widget.controller.setVideoPaused(true)),
        onResume: () => unawaited(widget.controller.setVideoPaused(false)),
      );
    }
    // Enforce clean vertical portrait orientation immediately on entry for mobile apps
    if (!kIsWeb) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final joined = await widget.controller.joinClassroom(sessionId: widget.sessionId);
      if (joined && mounted) {
        _joinedAtForRec = DateTime.now();
        final warn = widget.controller.uploadWarningMessage;
        if (warn != null && widget.controller.canPublish) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('⚠️ $warn'),
              backgroundColor: const Color(0xFFF59E0B),
              duration: const Duration(seconds: 6),
            ),
          );
        }
        _scheduleAutoRecordRetries();
      }
    });
  }

  /// Last publisher flag the protection shield was built with.
  bool _shieldBuiltForPublisher = false;

  /// Id of the last administration notice shown, so each one appears once.
  int _shownAdminMessageId = 0;
  ScaffoldMessengerState? _bannerMessenger;

  void _showAdminMessage(AdminRoomMessage message) {
    _shownAdminMessageId = message.id;
    final messenger = _bannerMessenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentMaterialBanner();
    messenger.showMaterialBanner(
      MaterialBanner(
        backgroundColor: message.critical ? const Color(0xFFB91C1C) : const Color(0xFF1E3A8A),
        leading: Icon(
          message.critical ? Icons.warning_amber_rounded : Icons.campaign_outlined,
          color: Colors.white,
        ),
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Text(
            'رسالة من إدارة المنصة: ${message.text}',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              messenger.hideCurrentMaterialBanner();
              widget.controller.roomService.dismissAdminMessage();
            },
            child: const Text('حسناً', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _onClassroomStateChanged() {
    if (!mounted) return;
    final controller = widget.controller;
    final notice = controller.roomService.adminMessage;
    if (notice != null && notice.id != _shownAdminMessageId) {
      _showAdminMessage(notice);
    }
    if (controller.canPublish != _shieldBuiltForPublisher) {
      // The shield sits outside the ListenableBuilder: rebuild it when the role becomes known.
      setState(() => _shieldBuiltForPublisher = controller.canPublish);
    }
    if (!controller.canPublish || !controller.isConnected) return;

    if (!_handRingerReady) {
      _handRingerReady = true;
      _handRinger.prepare();
    }

    if (_recorder.isRecording) {
      _recordingDirector.sync();
      return;
    }

    if (!_autoRecordSucceeded &&
        !_autoRecordGiveUp &&
        controller.connectionDetails?.recordingEnabled == true) {
      _maybeStartAutoRecording();
    }
  }

  void _scheduleAutoRecordRetries() {
    _autoRecordRetryTimer?.cancel();
    _maybeStartAutoRecording();
    if (widget.controller.connectionDetails?.recordingEnabled != true) return;
    _autoRecordRetryTimer = Timer.periodic(const Duration(milliseconds: 1200), (timer) {
      if (!mounted || _autoRecordSucceeded || _autoRecordGiveUp || _recorder.isRecording) {
        timer.cancel();
        return;
      }
      final startedAt = _joinedAtForRec;
      if (startedAt != null && DateTime.now().difference(startedAt).inSeconds > 25) {
        _autoRecordGiveUp = true;
        timer.cancel();
        return;
      }
      _maybeStartAutoRecording();
    });
  }

  /// What the recording must show right now: the same stage the students see.
  RecordingScene _recordingScene(Size canvas) {
    final controller = widget.controller;
    final local = controller.localParticipant;
    final camera = controller.cameraTrackFor(local);
    final screen = controller.screenShareTrackFor(local);
    AudioTrack? soundOf(TrackSource source) => local?.audioTrackPublications
        .where((p) => p.source == source)
        .firstOrNull
        ?.track;
    final mic = soundOf(TrackSource.microphone);
    return RecordingScene.resolve(
      canvas: canvas,
      stage: switch (controller.currentStageMode) {
        ClassroomStageMode.camera => RecordingStage.camera,
        ClassroomStageMode.screenShare => RecordingStage.screen,
        ClassroomStageMode.whiteboard => RecordingStage.whiteboard,
      },
      annotating: controller.isScreenAnnotationEnabled,
      penAspect: controller.whiteboard.penAreaAspect,
      cameraTrack: camera != null && !camera.muted ? camera : null,
      screenTrack: screen != null && !screen.muted ? screen : null,
      micTrack: mic,
      screenAudioTrack: soundOf(TrackSource.screenShareAudio),
      micEnabled: mic != null && !mic.muted && controller.isMicrophoneEnabled,
      // Speaking mode: students given the word are part of the class, and of its recording.
      studentAudioTracks: [
        for (final p in controller.remoteParticipants)
          if (isStudentIdentity(p.identity))
            for (final pub in p.audioTrackPublications)
              if (pub.source == TrackSource.microphone && !pub.muted && pub.track != null) pub.track,
      ],
    );
  }

  Future<void> _startRecording({bool captureScreen = false}) {
    // An upright phone films an upright picture, everything else a wide one.
    final media = MediaQuery.of(context);
    final uprightPhone = media.orientation == Orientation.portrait && media.size.shortestSide < 600;
    return _recordingDirector.start(
      portrait: uprightPhone && !captureScreen,
      preferScreenCapture: captureScreen,
    );
  }

  Future<void> _maybeStartAutoRecording() async {
    final controller = widget.controller;
    if (_autoRecordSucceeded ||
        _autoRecordGiveUp ||
        _isStartingAutoRecord ||
        !controller.canPublish ||
        !controller.isConnected) {
      return;
    }
    if (controller.connectionDetails?.recordingEnabled != true || _recorder.isRecording) return;

    final local = controller.localParticipant;
    final hasSource = controller.cameraTrackFor(local) != null ||
        controller.screenShareTrackFor(local) != null ||
        (local?.audioTrackPublications.any((p) => p.track != null) ?? false);
    // Tracks on real devices/browsers may still be initializing — wait for the next notification/retry tick.
    if (!hasSource) return;

    _isStartingAutoRecord = true;

    try {
      await _startRecording();
      _autoRecordSucceeded = true;
      _autoRecordRetryTimer?.cancel();
      _syncRecTicker();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '🔴 بدأ التسجيل التلقائي بجودة ${RecordingLimits.label} — عند إغلاق البث ستُخيَّر بين نقله للمكتبة أو حفظه في جهازك.',
            ),
            backgroundColor: Color(0xFFEF4444),
            duration: Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      _autoRecordGiveUp = true;
      _autoRecordRetryTimer?.cancel();
      debugPrint('Auto recording could not start cleanly: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ملاحظة: تعذر بدء التسجيل التلقائي تلقائياً، يمكنك تشغيله يدوياً من زر التسجيل.'),
            backgroundColor: Color(0xFFF59E0B),
          ),
        );
      }
    } finally {
      _isStartingAutoRecord = false;
    }
  }

  @override
  void dispose() {
    _bannerMessenger?.hideCurrentMaterialBanner();
    _releaseUpdateHold?.call();
    _lifecycle?.dispose();
    widget.controller.removeListener(_onClassroomStateChanged);
    final room = widget.controller.roomService;
    if (room.isRecordingProbe == _isRecordingNow) room.isRecordingProbe = null;
    unawaited(_speakingGrantSub?.cancel());
    unawaited(_deviceNoticeSub?.cancel());
    unawaited(_handRaiseSub?.cancel());
    _handBannerTimer?.cancel();
    _handRinger.dispose();
    _autoRecordRetryTimer?.cancel();
    _recTicker?.cancel();
    _chromeHideTimer?.cancel();
    _recordingDirector.dispose();
    _recordingPainter.dispose();
    _recorder.dispose();
    if (_isFullScreen) {
      WebSecurityBridge.setBrowserFullscreen(false);
    }
    if (!kIsWeb) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    super.dispose();
  }

  StreamSubscription<DeviceNotice>? _deviceNoticeSub;

  /// A camera or microphone was unplugged or plugged in during the class.
  void _onDeviceNotice(DeviceNotice notice) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(notice.text),
        backgroundColor: notice.critical ? const Color(0xFFB91C1C) : const Color(0xFF334155),
        duration: Duration(seconds: notice.critical ? 12 : 6),
      ));
  }

  /// Speaking mode: the teacher opened or closed this student's microphone.
  void _onSpeakingGrantChanged(bool granted) {
    if (!mounted) return;
    setState(() => _grantBannerDismissed = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(granted ? 'سمح لك الأستاذ بالكلام. شغّل مايكك حين تكون جاهزاً.' : 'أغلق الأستاذ مايكك.'),
        backgroundColor: granted ? const Color(0xFF10B981) : const Color(0xFF334155),
        duration: const Duration(seconds: 3),
      ));
  }

  /// A student asks to speak: the teacher hears it even while writing, sharing or reading the chat.
  void _onHandRaised(HandRaiseRequest hand) {
    if (!mounted || !widget.controller.canPublish) return;
    if (_handBell.shouldRing(hand.participantIdentity)) unawaited(_handRinger.ring());
    _handBannerTimer?.cancel();
    _handBannerTimer = Timer(_handBannerDuration, _hideHandBanner);
    setState(() => _handBannerVisible = true);
  }

  void _hideHandBanner() {
    _handBannerTimer?.cancel();
    if (mounted) setState(() => _handBannerVisible = false);
  }

  void _openRaisedHands() {
    final controller = widget.controller;
    showDialog(
      context: context,
      builder: (_) => RaisedHandsDialog(
        listenable: controller,
        raisedHands: () => controller.raisedHands,
        onLowerHand: controller.lowerHand,
        speaking: controller.speaking,
      ),
    );
  }

  Future<void> _openMicForHand(HandRaiseRequest hand) async {
    final speaking = widget.controller.speaking;
    if (speaking == null || _handBusy) return;
    setState(() => _handBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    final error = await speaking.toggle(hand.participantIdentity);
    if (!mounted) return;
    setState(() => _handBusy = false);
    if (error == null) {
      unawaited(widget.controller.lowerHand(hand.participantIdentity));
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(error), backgroundColor: const Color(0xFFEF4444)));
  }

  Widget _buildHandBanner(ClassroomController controller) {
    final hands = controller.raisedHands;
    final speaking = controller.speaking;
    final canOpen = speaking != null &&
        speaking.isAvailable &&
        speaking.isEnabled &&
        !speaking.isFull &&
        studentIdFromIdentity(hands.last.participantIdentity) != null &&
        !speaking.isGranted(hands.last.participantIdentity);
    return RaisedHandBanner(
      hands: hands,
      busy: _handBusy,
      onOpenMic: canOpen ? () => _openMicForHand(hands.last) : null,
      onShowAll: () {
        _hideHandBanner();
        _openRaisedHands();
      },
      onDismiss: _hideHandBanner,
    );
  }

  Future<void> _setStudentMicrophone(bool enabled) async {
    if (_studentMicBusy) return;
    setState(() => _studentMicBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    final error = await widget.controller.setStudentMicrophone(enabled);
    if (!mounted) return;
    setState(() => _studentMicBusy = false);
    if (error != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error), backgroundColor: const Color(0xFFEF4444)));
    }
  }

  void _syncRecTicker() {
    if (_announcedRecording != _recorder.isRecording && widget.controller.canPublish) {
      _announcedRecording = _recorder.isRecording;
      unawaited(widget.controller.announceDeviceRecording(_announcedRecording));
    }
    _recTicker?.cancel();
    if (_recorder.isRecording) {
      _recTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleFullScreen() async {
    final nextFull = !_isFullScreen;
    setState(() {
      _isFullScreen = nextFull;
      _showChromeInFullscreen = true;
      if (nextFull) {
        // Fill screen edges automatically when expanding
        _isVideoFillCover = true;
      }
    });

    if (kIsWeb) {
      await WebSecurityBridge.setBrowserFullscreen(nextFull);
    } else {
      await SystemChrome.setEnabledSystemUIMode(
        nextFull ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    }

    _scheduleFullscreenChromeAutoHide();
  }

  Future<void> _toggleRotation() async {
    if (kIsWeb) {
      setState(() {
        _isWebManualRotated = !_isWebManualRotated;
      });
      return;
    }

    final nextLandscape = !_isLandscapePreferred;
    setState(() {
      _isLandscapePreferred = nextLandscape;
    });
    await SystemChrome.setPreferredOrientations(
      nextLandscape
          ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : [DeviceOrientation.portraitUp],
    );
  }

  void _scheduleFullscreenChromeAutoHide() {
    _chromeHideTimer?.cancel();
    if (_isFullScreen && _showChromeInFullscreen && !_isChatOpen) {
      _chromeHideTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && _isFullScreen && !_isChatOpen) {
          setState(() => _showChromeInFullscreen = false);
        }
      });
    }
  }

  void _onStageTapped() {
    if (!_isFullScreen) return;
    setState(() {
      _showChromeInFullscreen = !_showChromeInFullscreen;
    });
    _scheduleFullscreenChromeAutoHide();
  }

  Future<void> _handleToggleScreenShare(ClassroomController controller) async {
    if (!controller.isScreenShareEnabled && !controller.isScreenShareSupported) {
      // Phone and tablet browsers cannot capture the screen: explain and offer what works here.
      await ScreenShareUnavailableDialog.show(
        context,
        device: screenShareDeviceFrom(browserUserAgent()),
        onOpenWhiteboard: () => controller.setStageMode(ClassroomStageMode.whiteboard),
      );
      return;
    }
    final err = await controller.toggleScreenShare();
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  void _openRecordingModal(ClassroomController controller) {
    RecordingSaveMethodsModal.show(
      context,
      sessionId: widget.sessionId,
      sessionTitle: widget.roomTitle ?? 'حصة مباشرة',
      initialCohortId: controller.connectionDetails?.cohortId,
      recorder: _recorder,
      onStartRecording: ({required captureScreen}) => _startRecording(captureScreen: captureScreen),
      isRecording: _recorder.isRecording,
      onRecordingStateChanged: _syncRecTicker,
    );
  }

  Future<void> _finalizeRecordingAndLeave() async {
    final controller = widget.controller;
    if (_recorder.isRecording && controller.canPublish) {
      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => const AlertDialog(
            backgroundColor: Color(0xFF0F172A),
            content: Row(
              children: [
                CircularProgressIndicator(color: Color(0xFF00E5FF)),
                SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'جارٍ إيقاف التسجيل وتجهيز الفيديو...',
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        );
      }

      LiveRecordingResult? result;
      try {
        result = await _recorder.stop(sessionId: widget.sessionId);
        _syncRecTicker();
      } catch (e) {
        debugPrint('Error stopping live recording: $e');
      } finally {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop(); // Close stopping loader
        }
      }

      if (result != null && result.hasMediaData && mounted) {
        await _showPostRecordingPublishChoiceDialog(result, controller);
        return;
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ملاحظة: لم يتم التقاط بيانات فيديو كافية أثناء الجلسة.'),
            backgroundColor: Color(0xFFF59E0B),
          ),
        );
      }
    }

    await controller.leaveClassroom();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _showPostRecordingPublishChoiceDialog(
    LiveRecordingResult result,
    ClassroomController controller,
  ) async {
    final titleCtrl = TextEditingController(
      text: widget.roomTitle?.trim().isNotEmpty == true
          ? widget.roomTitle!.trim()
          : 'تسجيل الحصة المباشرة',
    );
    int? selectedCohortId = controller.connectionDetails?.cohortId;
    List<Map<String, dynamic>> cohorts = [];
    bool cohortsLoaded = false;
    bool isBusy = false;
    double uploadProgress = 0.0;
    String? feedbackMsg;
    bool feedbackIsError = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            if (!cohortsLoaded) {
              cohortsLoaded = true;
              AuthLocalDataSourceImpl().getToken().then((token) async {
                if (token == null || token.isEmpty) return;
                try {
                  final res = await ApiClient().get('/teacher/cohorts', token: token);
                  final list = (res['data'] as List<dynamic>? ?? [])
                      .whereType<Map<String, dynamic>>()
                      .toList();
                  if (ctx.mounted && list.isNotEmpty) {
                    setDialogState(() {
                      cohorts = list;
                      if (selectedCohortId == null ||
                          !cohorts.any((c) => (c['id'] as num?)?.toInt() == selectedCohortId)) {
                        selectedCohortId = (cohorts.first['id'] as num?)?.toInt();
                      }
                    });
                  }
                } catch (_) {}
              });
            }

            final sizeMb = (result.sizeBytes / (1024 * 1024)).toStringAsFixed(2);
            final durMins = (result.durationSeconds ~/ 60).toString().padLeft(2, '0');
            final durSecs = (result.durationSeconds % 60).toString().padLeft(2, '0');

            return AlertDialog(
              backgroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: const BorderSide(color: Color(0xFF00E5FF), width: 1.1),
              ),
              title: const Row(
                children: [
                  Icon(Icons.notifications_active_rounded, color: Color(0xFF00E5FF), size: 24),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'هل أنت موافق على وضع هذا اللايف في مكتبتك الآن؟',
                      style: TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _recMetaBadge('الجودة: ${result.qualityLabel}', const Color(0xFF00E5FF)),
                          _recMetaBadge('المدة: $durMins:$durSecs', const Color(0xFF10B981)),
                          _recMetaBadge('الحجم: $sizeMb MB', const Color(0xFF7C4DFF)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '• عند الضغط على (نعم): يُرفع التسجيل بنفس الجودة ويُنشر تلقائياً في مكتبتك للتلاميذ المشتركين مع إمكانية تعديله لاحقاً.\n• عند الضغط على (لا): يتم تحميله وحفظه في هاتفك/جهازك الخاص فقط.',
                      style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.5),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      enabled: !isBusy,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'عنوان التسجيل في المكتبة',
                        labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.06),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    if (cohorts.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: selectedCohortId,
                            isExpanded: true,
                            dropdownColor: const Color(0xFF0F172A),
                            style: const TextStyle(color: Colors.white, fontSize: 12.5),
                            items: cohorts
                                .map(
                                  (c) => DropdownMenuItem<int>(
                                    value: (c['id'] as num).toInt(),
                                    child: Text('الفوج: ${c['name']}'),
                                  ),
                                )
                                .toList(),
                            onChanged: isBusy ? null : (v) => setDialogState(() => selectedCohortId = v),
                          ),
                        ),
                      ),
                    ],
                    if (isBusy && uploadProgress > 0) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: uploadProgress,
                          minHeight: 7,
                          backgroundColor: Colors.white12,
                          color: const Color(0xFF10B981),
                        ),
                      ),
                    ],
                    if (feedbackMsg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (feedbackIsError ? Colors.redAccent : const Color(0xFF10B981))
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: feedbackIsError ? Colors.redAccent : const Color(0xFF10B981),
                          ),
                        ),
                        child: Text(
                          feedbackMsg!,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              actions: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ElevatedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () async {
                              setDialogState(() {
                                isBusy = true;
                                uploadProgress = 0.0;
                                feedbackIsError = false;
                                feedbackMsg = 'جارٍ تجهيز الرفع المتقطع للمكتبة (${result.qualityLabel})...';
                              });
                              try {
                                final token = await AuthLocalDataSourceImpl().getToken();
                                if (token == null || token.isEmpty) {
                                  throw Exception('انتهت جلسة الدخول، يرجى إعادة تسجيل الدخول.');
                                }
                                final cleanTitle = titleCtrl.text.trim().isNotEmpty
                                    ? titleCtrl.text.trim()
                                    : (widget.roomTitle ?? 'تسجيل الحصة المباشرة');

                                await ApiClient().uploadChunkedRecording(
                                  sessionId: widget.sessionId,
                                  filename: result.filename,
                                  mimeType: result.mimeType,
                                  totalSizeBytes: result.sizeBytes,
                                  readChunk: (s, e) => _recorder.readSlice(result, s, e),
                                  title: cleanTitle,
                                  description: 'بث مباشر مسجل بجودة ${result.qualityLabel}',
                                  cohortId: selectedCohortId,
                                  durationSeconds: result.durationSeconds,
                                  saveMode: 'live_capture',
                                  isPublished: true,
                                  token: token,
                                  onProgress: (p, sent, total) {
                                    if (ctx.mounted) {
                                      final pct = (p * 100).round();
                                      final sentMb = (sent / (1024 * 1024)).toStringAsFixed(1);
                                      final totMb = (total / (1024 * 1024)).toStringAsFixed(1);
                                      setDialogState(() {
                                        uploadProgress = p;
                                        feedbackMsg = 'جارٍ الرفع إلى مكتبتك: $pct% ($sentMb / $totMb MB)';
                                      });
                                    }
                                  },
                                );
                                await _recorder.discardLocalRecording(result);
                                if (ctx.mounted) Navigator.of(ctx).pop();
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '✅ تم وضع البث في مكتبتك بنجاح بنفس الجودة (${result.qualityLabel}) وإشعار التلاميذ.',
                                      ),
                                      backgroundColor: const Color(0xFF10B981),
                                    ),
                                  );
                                }
                                await controller.leaveClassroom();
                                if (mounted) Navigator.of(context).pop();
                              } catch (e) {
                                if (ctx.mounted) {
                                  final cleanErr = e
                                      .toString()
                                      .replaceFirst(RegExp(r'^(ServerException|NetworkException|Exception):\s*'), '');
                                  setDialogState(() {
                                    isBusy = false;
                                    feedbackIsError = true;
                                    feedbackMsg =
                                        'تعذر الرفع للسحابة الآن ($cleanErr) — يمكنك حفظ النسخة على جهازك أدناه لكي لا تضيع.';
                                  });
                                }
                              }
                            },
                      icon: isBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                            )
                          : const Icon(Icons.cloud_upload_rounded, size: 19),
                      label: Text(
                        isBusy
                            ? 'جارٍ النقل للمكتبة...'
                            : 'نعم — انقله وانشره في مكتبتي الآن (${result.qualityLabel})',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () async {
                              setDialogState(() {
                                isBusy = true;
                                feedbackIsError = false;
                                feedbackMsg = 'جارٍ حفظ التسجيل على جهازك...';
                              });
                              final savedMsg = await _recorder.triggerLocalDownload(result);
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      savedMsg ?? '📱 تم تحميل التسجيل وحفظه على جهازك بنجاح.',
                                    ),
                                    backgroundColor: const Color(0xFF0EA5E9),
                                  ),
                                );
                              }
                              await controller.leaveClassroom();
                              if (mounted) Navigator.of(context).pop();
                            },
                      icon: const Icon(Icons.download_rounded, size: 19, color: Color(0xFF00E5FF)),
                      label: const Text(
                        'لا — احفظه في هاتفي / جهازي فقط',
                        style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF00E5FF)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: isBusy
                          ? null
                          : () async {
                              await _recorder.discardLocalRecording(result);
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              await controller.leaveClassroom();
                              if (mounted) Navigator.of(context).pop();
                            },
                      child: const Text(
                        'خروج بدون حفظ التسجيل',
                        style: TextStyle(color: Colors.white54, fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    titleCtrl.dispose();
  }

  Widget _recMetaBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  void _confirmLeave() {
    final isRecordingNow = _recorder.isRecording && widget.controller.canPublish;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('غلق الحصة المباشرة؟', style: TextStyle(color: Colors.white)),
        content: Text(
          isRecordingNow
              ? 'سيتم إيقاف التسجيل التلقائي (${_recorder.activeQualityLabel}) وعرض إشعار لاختيار نقله إلى مكتبتك أو حفظه في جهازك.'
              : 'هل أنت متأكد من أنك تريد الخروج من غرفة البث المباشر؟',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _finalizeRecordingAndLeave();
            },
            child: Text(
              isRecordingNow ? 'غلق البث وإيقاف التسجيل' : 'مغادرة',
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;

    return PopScope(
      canPop: !(controller.canPublish && _recorder.isRecording),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _confirmLeave();
        }
      },
      child: AntiPiracyShield(
      studentName: controller.connectionDetails?.watermarkText ?? 'طالب موثق',
      studentId: controller.connectionDetails?.identity ?? 'STU_2026',
      studentEmail: 'student@pindofuture.com',
      // Rebuilt with the controller: once the room says this user publishes (teacher), the
      // capture blocking and FLAG_SECURE are lifted so the teacher can share the screen.
      blockDisplayCapture: !controller.canPublish,
      enabled: !controller.canPublish,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final size = MediaQuery.sizeOf(context);
          final isWideHeader = size.width >= 880;
          final showChrome = !_isFullScreen || _showChromeInFullscreen;

          Widget roomContent = Scaffold(
            backgroundColor: _isFullScreen ? Colors.black : const Color(0xFF0A0F1D),
            body: SafeArea(
              top: !_isFullScreen,
              bottom: !_isFullScreen,
              left: !_isFullScreen,
              right: !_isFullScreen,
              child: Stack(
                children: [
                  // 1. Main Classroom Content (tappable in fullscreen to reveal/hide bars)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _isFullScreen ? _onStageTapped : null,
                      child: controller.isLoading
                          ? _buildConnectingView(controller)
                          : controller.isRejoining
                          ? RejoiningView(isTeacher: controller.canPublish, onLeave: _confirmLeave)
                          : controller.state == ClassroomUiState.error
                              ? _buildErrorView(controller)
                              : controller.isConnectedOrReconnecting
                                  ? _buildActiveRoomView(
                                      controller,
                                      isWideHeader: isWideHeader,
                                    )
                                  : controller.state == ClassroomUiState.connected
                                      ? _buildErrorView(controller)
                                      : const SizedBox.shrink(),
                    ),
                  ),

                  // 1.1 Dynamic Anti-Piracy Watermark
                  if (controller.isConnectedOrReconnecting)
                    EnhancedDynamicWatermark(
                      studentName: controller.connectionDetails?.watermarkText ?? 'طالب موثق',
                      studentId: controller.connectionDetails?.identity ?? 'STU_2026',
                      wilaya: 'الجزائر',
                    ),

                  // 2. Compact Single-Row Header Overlay (Hidden automatically in Fullscreen)
                  if (!_isFullScreen)
                    Positioned(
                      top: 8,
                      left: 10,
                      right: 10,
                      child: _buildHeaderOverlay(controller, isWideHeader: isWideHeader),
                    ),

                  // 2.1 Teacher-ONLY Stage Mode Bar on compact screens (never visible to students!)
                  if (!_isFullScreen && controller.isConnectedOrReconnecting && controller.canPublish && !isWideHeader)
                    Positioned(
                      top: 62,
                      left: 10,
                      right: 10,
                      child: Center(
                        child: ClassroomStageSwitcher(
                          currentMode: controller.currentStageMode,
                          isScreenShareActive: controller.isScreenShareEnabled,
                          onModeChanged: (mode) {
                            if (mode == ClassroomStageMode.screenShare && !controller.isScreenShareEnabled) {
                              _handleToggleScreenShare(controller);
                            } else {
                              controller.setStageMode(mode);
                            }
                          },
                        ),
                      ),
                    ),

                  // 2.15 Cellular/Wi-Fi Handoff Reconnecting Indicator
                  if (controller.isReconnecting)
                    Positioned(
                      top: _isFullScreen ? 16 : (controller.canPublish && !isWideHeader ? 106 : 64),
                      left: 16,
                      right: 16,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                'تذبذب في الشبكة — جاري استعادة البث تلقائياً...',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // 2.2 Web Audio Unlock Banner (iOS Safari blocks autoplay audio until tapped)
                  if (kIsWeb && controller.isConnected && !controller.canPlaybackAudio)
                    Positioned(
                      top: _isFullScreen ? 16 : (controller.canPublish && !isWideHeader ? 106 : 64),
                      left: 16,
                      right: 16,
                      child: Center(
                        child: ElevatedButton.icon(
                          onPressed: () => controller.unlockAudioPlayback(),
                          icon: const Icon(Icons.volume_up_rounded, size: 18),
                          label: const Text(
                            'اضغط هنا لتفعيل صوت الأستاذ بوضوح 🔊',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFF59E0B),
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ),

                  // 2.3 Quick Fullscreen Exit Pill when Chrome is hidden in Fullscreen
                  if (_isFullScreen && !showChrome)
                    Positioned(
                      top: 14,
                      right: 14,
                      child: Material(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          onTap: _toggleFullScreen,
                          borderRadius: BorderRadius.circular(20),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.fullscreen_exit_rounded, color: Colors.white, size: 18),
                                SizedBox(width: 4),
                                Text('تصغير', style: TextStyle(color: Colors.white, fontSize: 11)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // 2.4 Speaking mode: the student's "you may speak" prompt, who is speaking, and the
                  // recorded-class notice (everyone hears and records the students who speak).
                  if (controller.isConnectedOrReconnecting)
                    Positioned(
                      bottom: (_isFullScreen ? 14 : 12) + (showChrome ? 74 : 0),
                      left: 12,
                      right: 12,
                      child: IgnorePointer(
                        ignoring: !(controller.isSpeakingGranted && !controller.canPublish),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!controller.canPublish &&
                                controller.isSpeakingGranted &&
                                !controller.isMicrophoneEnabled &&
                                !_grantBannerDismissed) ...[
                              SpeakingGrantBanner(
                                recorded: controller.isClassRecorded,
                                busy: _studentMicBusy,
                                onTurnOn: () => _setStudentMicrophone(true),
                                onDismiss: () => setState(() => _grantBannerDismissed = true),
                              ),
                              const SizedBox(height: 8),
                            ],
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                if (!controller.canPublish && controller.isClassRecorded)
                                  const RecordedClassBadge(),
                                SpeakersNowChip(names: controller.studentsSpeakingNow),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                  // 3. Floating Bottom Controls Bar (Role-separated!)
                  if (controller.isConnectedOrReconnecting && showChrome)
                    Positioned(
                      bottom: _isFullScreen ? 14 : 12,
                      left: 10,
                      right: 10,
                      child: Center(
                        child: ClassroomControlsBar(
                          canPublish: controller.canPublish,
                          canSpeak: controller.isSpeakingGranted,
                          isMicEnabled: controller.isMicrophoneEnabled,
                          isCameraEnabled: controller.isCameraEnabled,
                          isScreenShareEnabled: controller.isScreenShareEnabled,
                          isWhiteboardActive: controller.currentStageMode == ClassroomStageMode.whiteboard,
                          isScreenAnnotationActive: controller.isScreenAnnotationEnabled,
                          isRecording: _recorder.isRecording,
                          isFullScreen: _isFullScreen,
                          isVideoFillCover: _isVideoFillCover,
                          needsAudioUnlock: kIsWeb && !controller.canPlaybackAudio,
                          onToggleMic: controller.canPublish
                              ? controller.toggleMicrophone
                              : () => _setStudentMicrophone(!controller.isMicrophoneEnabled),
                          onToggleCamera: controller.toggleCamera,
                          onSwitchCamera: controller.canPublish && !LiveKitRoomService.canChooseDevices
                              ? controller.switchCamera
                              : null,
                          onOpenDevices: controller.canPublish && LiveKitRoomService.canChooseDevices
                              ? () => showDialog(
                                    context: context,
                                    builder: (_) =>
                                        CaptureDevicesDialog(devices: controller.roomService.captureDevices),
                                  )
                              : null,
                          onToggleScreenShare: controller.canPublish
                              ? () => _handleToggleScreenShare(controller)
                              : null,
                          onToggleWhiteboard: controller.canPublish
                              ? () {
                                  final isWhiteboard = controller.currentStageMode == ClassroomStageMode.whiteboard;
                                  controller.setStageMode(
                                    isWhiteboard ? ClassroomStageMode.camera : ClassroomStageMode.whiteboard,
                                  );
                                }
                              : null,
                          onToggleScreenAnnotation: controller.canPublish
                              ? () => controller.toggleScreenAnnotation()
                              : null,
                          onOpenRecordingSheet: controller.canPublish &&
                                  controller.connectionDetails?.serverRecording != true
                              ? () => _openRecordingModal(controller)
                              : null,
                          onToggleFullScreen: _toggleFullScreen,
                          onToggleVideoFit: () {
                            setState(() => _isVideoFillCover = !_isVideoFillCover);
                          },
                          onToggleRotation: _toggleRotation,
                          onUnlockAudio: () => controller.unlockAudioPlayback(),
                          participantsCount: controller.totalParticipantsCount,
                          onLeaveSession: _confirmLeave,
                          onToggleChat: () {
                            setState(() {
                              _isChatOpen = !_isChatOpen;
                              if (_isChatOpen) _showChromeInFullscreen = true;
                            });
                          },
                          unreadChatCount: controller.messages.length,
                          isHandRaised: controller.isHandRaised,
                          raisedHandsCount: controller.raisedHandsCount,
                          onRaiseHand: () {
                            controller.toggleRaiseHand(
                              participantIdentity: controller.localParticipant?.identity ?? 'student',
                              participantName: controller.localParticipant?.name ?? 'Student',
                            );
                          },
                          onOpenRaisedHandsQueue: controller.canPublish
                              ? () {
                                  _hideHandBanner();
                                  _openRaisedHands();
                                }
                              : null,
                          onOpenSpeakingPanel: controller.speaking?.isAvailable == true
                              ? () {
                                  final speaking = controller.speaking!;
                                  unawaited(speaking.refresh());
                                  showDialog(
                                    context: context,
                                    builder: (_) => SpeakingPanel(
                                      speaking: speaking,
                                      room: controller,
                                      students: () => controller.speakingStudents,
                                    ),
                                  );
                                }
                              : null,
                          openMicsCount: controller.speaking?.openCount ?? 0,
                          maxOpenMics: controller.speaking?.maxOpenMics ?? 6,
                        ),
                      ),
                    ),

                  // 4. Slide-Out Classroom Chat Panel
                  if (controller.isConnectedOrReconnecting && _isChatOpen)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      child: ClassroomChatPanel(
                        controller: controller,
                        currentUserName: controller.localParticipant?.name ??
                            (controller.canPublish ? 'الأستاذ' : 'طالب'),
                        currentUserRole: controller.canPublish ? 'teacher' : 'student',
                        onClose: () => setState(() => _isChatOpen = false),
                      ),
                    ),

                  // 5. A student asks to speak: above everything, the chat included
                  if (controller.isConnectedOrReconnecting &&
                      controller.canPublish &&
                      _handBannerVisible &&
                      controller.raisedHands.isNotEmpty)
                    Positioned(
                      top: _isFullScreen ? 14 : (isWideHeader ? 64 : 108),
                      left: 12,
                      right: 12,
                      child: Center(child: _buildHandBanner(controller)),
                    ),
                ],
              ),
            ),
          );

          if (kIsWeb && _isWebManualRotated) {
            roomContent = RotatedBox(
              quarterTurns: 1,
              child: roomContent,
            );
          }

          return roomContent;
        },
      ),
      ),
    );
  }

  Widget _buildHeaderOverlay(
    ClassroomController controller, {
    required bool isWideHeader,
  }) {
    final isTeacher = controller.canPublish;
    final qualityColor = switch (controller.connectionQuality) {
      ConnectionQuality.excellent => const Color(0xFF10B981),
      ConnectionQuality.good => const Color(0xFF38BDF8),
      ConnectionQuality.poor => const Color(0xFFF59E0B),
      ConnectionQuality.lost => const Color(0xFFEF4444),
      ConnectionQuality.unknown => Colors.white38,
    };

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          // 1. Live status pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.redAccent, width: 0.9),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: qualityColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                const Text(
                  'مباشر',
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // 2. Single-line Room Title (NEVER wraps vertically!)
          Expanded(
            child: Text(
              widget.roomTitle ?? 'الحصة المباشرة',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 12.5,
              ),
            ),
          ),
          const SizedBox(width: 6),

          // 3. Honest Security Shield Badge
          Tooltip(
            message: !kIsWeb
                ? 'الحماية العتادية مفعلة (FLAG_SECURE)'
                : 'بصمة التتبع والحجب التلقائي مفعلة (للحماية القصوى استخدم تطبيق الهاتف)',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.5), width: 0.8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.shield_rounded, color: Color(0xFF10B981), size: 12),
                  if (isWideHeader) ...[
                    const SizedBox(width: 4),
                    const Text(
                      kIsWeb ? 'محمي ببصمة' : 'FLAG_SECURE',
                      style: TextStyle(
                        color: Color(0xFF34D399),
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),

          // 4. Teacher-ONLY Audio Filter + Quality + Inline Stage Switcher (Wide screens)
          if (isTeacher) ...[
            if (_recorder.isRecording) ...[
              GestureDetector(
                onTap: () => _openRecordingModal(controller),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: const Color(0xFFEF4444)),
                  ),
                  child: Text(
                    'REC ${_recorder.elapsedSeconds ~/ 60}:${(_recorder.elapsedSeconds % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ] else if (controller.connectionDetails?.serverRecording == true) ...[
              Tooltip(
                message: 'تُسجَّل الحصة على خادم البث وتُضاف إلى المكتبة بعد انتهائها',
                child: Container(
                  key: const ValueKey('server_recording_badge'),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: const Color(0xFFEF4444)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_done_rounded, color: Colors.white, size: 11),
                      SizedBox(width: 3),
                      Text('REC', style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            // Clean Microphone Noise Filter Menu (Teacher Only)
            PopupMenuButton<String>(
              tooltip: 'تنقية صوت المايكروفون والضوضاء',
              color: const Color(0xFF0F172A),
              onSelected: (val) {
                if (val == 'noise') {
                  controller.toggleNoiseFilter();
                } else if (val == 'agc') {
                  controller.toggleAutoGain();
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem<String>(
                  value: 'noise',
                  child: Row(
                    children: [
                      Icon(
                        controller.isNoiseFilterStrict ? Icons.check_box : Icons.check_box_outline_blank,
                        color: const Color(0xFF10B981),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'عزل الضوضاء والصدى (موصى به)',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'agc',
                  child: Row(
                    children: [
                      Icon(
                        controller.isAutoGainEnabled ? Icons.check_box : Icons.check_box_outline_blank,
                        color: const Color(0xFF38BDF8),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'تضخيم تلقائي (أوقفه عند وجود تشويش)',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.5)),
                ),
                child: const Icon(Icons.graphic_eq_rounded, color: Color(0xFF34D399), size: 15),
              ),
            ),
            const SizedBox(width: 6),
            if (controller.isQualityReduced) ...[
              Tooltip(
                message: 'الإنترنت أو الجهاز تحت ضغط: خفّضنا جودة الصورة مؤقتاً حتى لا يتقطع الصوت، '
                    'وسترتفع تلقائياً عندما يتحسن الاتصال.',
                triggerMode: TooltipTriggerMode.tap,
                child: Container(
                  key: const ValueKey('quality_reduced_badge'),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.trending_down_rounded, color: Color(0xFFFBBF24), size: 14),
                      if (isWideHeader) ...[
                        const SizedBox(width: 3),
                        const Text(
                          'جودة مخفّضة مؤقتاً',
                          style: TextStyle(color: Color(0xFFFBBF24), fontSize: 9.5, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            // Teacher's quality preset
            PopupMenuButton<LiveStreamQualityPreset>(
              tooltip: controller.measuredUploadMbps != null
                  ? 'جودة البث (${controller.activeCodecLabel} • رفع ${controller.measuredUploadMbps!.toStringAsFixed(1)} Mbps)'
                  : 'جودة البث وسرعة الاتصال (${controller.activeCodecLabel})',
              color: const Color(0xFF0F172A),
              onSelected: controller.setQualityPreset,
              itemBuilder: (_) => [
                PopupMenuItem<LiveStreamQualityPreset>(
                  enabled: false,
                  height: 30,
                  child: Text(
                    'الترميز: ${controller.activeCodecLabel}${controller.measuredUploadMbps != null ? ' • الرفع: ${controller.measuredUploadMbps!.toStringAsFixed(1)} Mbps' : ''}',
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5, fontWeight: FontWeight.w600),
                  ),
                ),
                ...LiveStreamQualityPreset.selectable.map(
                  (preset) => PopupMenuItem<LiveStreamQualityPreset>(
                    value: preset,
                    child: Row(
                      children: [
                        Icon(
                          controller.qualityPreset == preset
                              ? Icons.check_circle
                              : Icons.circle_outlined,
                          size: 16,
                          color: const Color(0xFF00E5FF),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            preset.arabicLabel,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.hd_rounded,
                      color: Color(0xFF00E5FF),
                      size: 13,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      controller.qualityPreset.shortBadge,
                      style: const TextStyle(
                        color: Color(0xFF00E5FF),
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (isWideHeader) ...[
              ClassroomStageSwitcher(
                currentMode: controller.currentStageMode,
                isScreenShareActive: controller.isScreenShareEnabled,
                onModeChanged: (mode) {
                  if (mode == ClassroomStageMode.screenShare && !controller.isScreenShareEnabled) {
                    _handleToggleScreenShare(controller);
                  } else {
                    controller.setStageMode(mode);
                  }
                },
              ),
              const SizedBox(width: 6),
            ],
          ] else ...[
            // Student ABR / Manual Quality Override Selector
            PopupMenuButton<StudentPlaybackQuality>(
              tooltip: 'دقة المشاهدة (تلقائي أو يدوي)',
              color: const Color(0xFF0F172A),
              onSelected: controller.setStudentPlaybackQuality,
              itemBuilder: (_) => StudentPlaybackQuality.selectable
                  .map(
                    (q) => PopupMenuItem<StudentPlaybackQuality>(
                      value: q,
                      child: Row(
                        children: [
                          Icon(
                            controller.studentPlaybackQuality == q
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            size: 16,
                            color: const Color(0xFF00E5FF),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              q.arabicLabel,
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.tune_rounded,
                      color: Color(0xFF00E5FF),
                      size: 13,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      controller.studentPlaybackQuality.shortBadge,
                      style: const TextStyle(
                        color: Color(0xFF00E5FF),
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],

          // 5. Fullscreen / Expand Shortcut
          InkWell(
            onTap: _toggleFullScreen,
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.fullscreen_rounded, color: Color(0xFF00E5FF), size: 20),
            ),
          ),
          const SizedBox(width: 4),

          // 6. Leave Shortcut Button
          InkWell(
            onTap: _confirmLeave,
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close, color: Colors.white70, size: 19),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectingView(ClassroomController controller) {
    final statusText = controller.state == ClassroomUiState.requestingToken
        ? 'جاري تجهيز تصريح الدخول الآمن...'
        : controller.usedRelayFallback
            ? 'تفعيل المسار البديل الآمن (TURN/TLS 443) لتجاوز قيود شبكة البيانات...'
            : 'جاري الاتصال بخادم البث المباشر...';

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: Color(0xFF0D9488)),
          const SizedBox(height: 18),
          Text(
            statusText,
            style: const TextStyle(color: Colors.white70, fontSize: 13.5),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView(ClassroomController controller) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent, size: 48),
            const SizedBox(height: 16),
            const Text(
              'تعذر الانضمام إلى قاعة البث المباشر',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              controller.errorMessage ?? 'حدث خطأ أثناء الاتصال بخادم البث، يرجى المحاولة مرة أخرى.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('العودة للوحة التحكم'),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: () => controller.joinClassroom(sessionId: widget.sessionId),
                  child: const Text('إعادة الاتصال'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Participant? _resolveInstructorParticipant(ClassroomController controller) {
    final remotes = controller.remoteParticipants;
    if (remotes.isEmpty) return null;

    for (final p in remotes) {
      if (isHostParticipant(p.identity, canPublish: p.permissions.canPublish)) {
        return p;
      }
    }
    for (final p in remotes) {
      if (controller.cameraTrackFor(p) != null || controller.screenShareTrackFor(p) != null) {
        return p;
      }
    }
    return remotes.first;
  }

  Widget? _whiteboardWidget;
  Object? _whiteboardFor;

  /// The board (or the pen over the video). It listens to the drawing by itself, so the same widget
  /// is kept: a message or an arrival in the class does not go through the board again.
  Widget _whiteboard(ClassroomController controller, {required bool isTeacher, bool screenPen = false}) {
    final wanted = (controller, isTeacher, widget.sessionId, screenPen);
    if (_whiteboardWidget == null || _whiteboardFor != wanted) {
      _whiteboardFor = wanted;
      _whiteboardWidget = InteractiveWhiteboardCanvas(
        controller: controller,
        isTeacher: isTeacher,
        sessionId: widget.sessionId,
        isOverlayMode: screenPen,
        onCloseOverlay: screenPen && isTeacher ? () => controller.toggleScreenAnnotation(enabled: false) : null,
      );
    }
    return _whiteboardWidget!;
  }

  Widget _buildActiveRoomView(
    ClassroomController controller, {
    required bool isWideHeader,
  }) {
    final isTeacher = controller.canPublish;
    final localParticipant = controller.localParticipant;
    final remoteParticipants = controller.remoteParticipants;

    // Resolve stage participant & explicit CAMERA track (never show a peer student on main stage)
    final Participant? stageParticipant = isTeacher
        ? localParticipant
        : _resolveInstructorParticipant(controller);
    final screenSharePub = controller.activeScreenSharePublication;
    final screenShareTrack = screenSharePub?.track as VideoTrack?;
    final VideoTrack? cameraTrack = controller.cameraTrackFor(stageParticipant);
    final VideoTrack? stageVideoTrack = (cameraTrack != null && !cameraTrack.muted)
        ? cameraTrack
        : (screenShareTrack != null && !screenShareTrack.muted ? screenShareTrack : cameraTrack);
    final VideoViewFit activeCameraFit =
        _isVideoFillCover ? VideoViewFit.cover : VideoViewFit.contain;

    final stageMode = controller.currentStageMode;
    Widget stageContent;

    if (stageMode == ClassroomStageMode.whiteboard) {
      // Interactive Whiteboard Stage with PiP Camera
      stageContent = Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: _isFullScreen ? BorderRadius.zero : BorderRadius.circular(14),
              child: _whiteboard(controller, isTeacher: isTeacher),
            ),
          ),
          if (stageParticipant != null && stageVideoTrack != null)
            Positioned.fill(
              child: DraggableStageThumbnail(
                borderColor: const Color(0xFF0D9488),
                child: VideoTrackCard(
                  participant: stageParticipant,
                  videoTrack: stageVideoTrack,
                  isMainStage: false,
                  hideOverlays: true,
                  customLabel: isTeacher ? 'أنت' : stageParticipant.name,
                ),
              ),
            ),
        ],
      );
    } else if (stageMode == ClassroomStageMode.screenShare) {
      final screenSharePub = controller.activeScreenSharePublication;
      final screenShareTrack = screenSharePub?.track as VideoTrack?;
      final isLocalPresenter = isTeacher &&
          screenSharePub != null &&
          screenSharePub.participant.identity == localParticipant?.identity;

      stageContent = Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: (_isFullScreen || kIsWeb) ? BorderRadius.zero : BorderRadius.circular(14),
              child: screenShareTrack != null
                  ? (isLocalPresenter && !_showSelfScreenPreview
                      ? Container(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF0F172A), Color(0xFF1E1B4B)],
                            ),
                            borderRadius: _isFullScreen ? BorderRadius.zero : BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.4)),
                          ),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF00E5FF).withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.cast_connected_rounded, size: 42, color: Color(0xFF00E5FF)),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'أنت تشارك شاشتك الآن للتلاميذ (${controller.qualityPreset.shortBadge})',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'التلاميذ يشاهدون شاشتك الآن بوضوح عالٍ.\nيمكنك تفعيل قلم الشاشة للكتابة والشرح فوق العرض.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.5),
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: () => controller.toggleScreenAnnotation(),
                                    icon: Icon(
                                      controller.isScreenAnnotationEnabled ? Icons.edit_off : Icons.gesture_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      controller.isScreenAnnotationEnabled ? 'إيقاف قلم الشاشة' : 'الكتابة على الشاشة',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF00E5FF),
                                      foregroundColor: const Color(0xFF0A0F1E),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => setState(() => _showSelfScreenPreview = true),
                                    icon: const Icon(Icons.visibility_outlined, size: 16, color: Colors.white70),
                                    label: const Text('معاينة', style: TextStyle(color: Colors.white70, fontSize: 12)),
                                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white24)),
                                  ),
                                  ElevatedButton.icon(
                                    onPressed: () => _handleToggleScreenShare(controller),
                                    icon: const Icon(Icons.stop_screen_share, size: 16),
                                    label: const Text('إيقاف المشاركة', style: TextStyle(fontSize: 12)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFEF4444),
                                      foregroundColor: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        )
                      : Stack(
                          children: [
                            Positioned.fill(
                              child: VideoTrackCard(
                                participant: screenSharePub?.participant ?? stageParticipant ?? localParticipant!,
                                videoTrack: screenShareTrack,
                                isMainStage: true,
                                fullBleed: _isFullScreen,
                                hideOverlays: _isFullScreen && !_showChromeInFullscreen,
                                fit: VideoViewFit.contain,
                                customLabel: isTeacher ? 'معاينة شاشتك' : 'شاشة الأستاذ',
                              ),
                            ),
                            if (isLocalPresenter && _showSelfScreenPreview)
                              Positioned(
                                top: 12,
                                right: 12,
                                child: ElevatedButton.icon(
                                  onPressed: () => setState(() => _showSelfScreenPreview = false),
                                  icon: const Icon(Icons.visibility_off, size: 15),
                                  label: const Text('إخفاء المعاينة', style: TextStyle(fontSize: 11)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.black87,
                                    foregroundColor: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ))
                  : Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: _isFullScreen ? BorderRadius.zero : BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.screen_share, size: 44, color: Color(0xFF38BDF8)),
                          const SizedBox(height: 12),
                          Text(
                            isTeacher
                                ? 'اضغط «بدء مشاركة الشاشة» لاختيار النافذة أو الشاشة.'
                                : 'في انتظار مشاركة الشاشة من الأستاذ...',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70, fontSize: 13.5),
                          ),
                          if (isTeacher) ...[
                            const SizedBox(height: 14),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.screen_share),
                              label: const Text('بدء مشاركة الشاشة الآن'),
                              onPressed: () => _handleToggleScreenShare(controller),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
          if (controller.isScreenAnnotationEnabled)
            Positioned.fill(
              child: _whiteboard(controller, isTeacher: isTeacher, screenPen: true),
            ),
          if (stageParticipant != null && stageVideoTrack != null && screenShareTrack != null)
            Positioned.fill(
              child: DraggableStageThumbnail(
                borderColor: const Color(0xFF2563EB),
                child: VideoTrackCard(
                  participant: stageParticipant,
                  videoTrack: stageVideoTrack,
                  isMainStage: false,
                  hideOverlays: true,
                  customLabel: isTeacher ? 'أنت' : stageParticipant.name,
                ),
              ),
            ),
        ],
      );
    } else {
      // Standard Camera Spotlight Stage
      stageContent = Stack(
        children: [
          Positioned.fill(
            child: stageParticipant != null
                ? VideoTrackCard(
                    participant: stageParticipant,
                    videoTrack: stageVideoTrack,
                    isMainStage: true,
                    fullBleed: _isFullScreen,
                    hideOverlays: _isFullScreen && !_showChromeInFullscreen,
                    fit: activeCameraFit,
                    customLabel: isTeacher ? 'أنت (الأستاذ)' : stageParticipant.name,
                  )
                : Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: _isFullScreen ? BorderRadius.zero : BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(24),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.live_tv_rounded, size: 48, color: Color(0xFF38BDF8)),
                        SizedBox(height: 12),
                        Text(
                          'في انتظار دخول الأستاذ وبدء البث المباشر...',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
          ),
          if (controller.isScreenAnnotationEnabled)
            Positioned.fill(
              child: _whiteboard(controller, isTeacher: isTeacher, screenPen: true),
            ),
        ],
      );
    }

    // On the voice alone, the whiteboard still works; any other stage would be an empty picture.
    if (controller.isVoiceOnly && stageMode != ClassroomStageMode.whiteboard) {
      stageContent = VoiceOnlyStage(
        automatic: controller.isDownlinkReduced,
        onResumeVideo: controller.resumeVideo,
        borderRadius: _isFullScreen ? BorderRadius.zero : BorderRadius.circular(14),
      );
    }

    final stagePadding = _isFullScreen
        ? EdgeInsets.zero
        : EdgeInsets.only(
            top: (isTeacher && !isWideHeader) ? 108 : 62,
            bottom: 78,
            left: 6,
            right: 6,
          );

    return Padding(
      padding: stagePadding,
      child: Column(
        children: [
          // 1. Main Full-Height Broadcast Stage
          Expanded(
            flex: 3,
            child: Stack(
              children: [
                Positioned.fill(child: stageContent),

                if (controller.isVoiceOnly
                    ? stageMode == ClassroomStageMode.whiteboard
                    : controller.isDownlinkReduced)
                  Positioned(
                    // Under the badge that the student's whiteboard shows in this corner.
                    top: stageMode == ClassroomStageMode.whiteboard ? 50 : 10,
                    left: 10,
                    child: WeakNetworkChip(
                      voiceOnly: controller.isVoiceOnly,
                      onResumeVideo: controller.resumeVideo,
                    ),
                  ),

                // Dedicated visible Zoom / Fit-to-Edges Corner Button directly on Stage
                if (!_isFullScreen || _showChromeInFullscreen)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildStageQuickButton(
                          icon: _isVideoFillCover ? Icons.fit_screen_rounded : Icons.aspect_ratio_rounded,
                          tooltip: _isVideoFillCover ? 'عرض الإطار كاملاً' : 'تمديد للأطراف',
                          onTap: () => setState(() => _isVideoFillCover = !_isVideoFillCover),
                        ),
                        const SizedBox(width: 6),
                        _buildStageQuickButton(
                          icon: _isFullScreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                          tooltip: _isFullScreen ? 'تصغير الشاشة' : 'تكبير على كامل الشاشة',
                          onTap: _toggleFullScreen,
                          highlight: true,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // 2. Teacher-ONLY Attendee Filmstrip (Hidden in fullscreen to keep full-bleed clarity)
          if (!_isFullScreen && remoteParticipants.isNotEmpty && isTeacher && stageMode == ClassroomStageMode.camera) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 88,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: remoteParticipants.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final participant = remoteParticipants[index];
                  final videoTrack = participant.videoTrackPublications.firstOrNull?.track as VideoTrack?;

                  return SizedBox(
                    width: 118,
                    child: VideoTrackCard(
                      participant: participant,
                      videoTrack: videoTrack,
                      isMainStage: false,
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStageQuickButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool highlight = false,
  }) {
    return Material(
      color: highlight
          ? const Color(0xFF00E5FF).withValues(alpha: 0.22)
          : Colors.black.withValues(alpha: 0.62),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: highlight ? const Color(0xFF00E5FF).withValues(alpha: 0.7) : Colors.white24,
            ),
          ),
          child: Icon(icon, color: highlight ? const Color(0xFF00E5FF) : Colors.white, size: 19),
        ),
      ),
    );
  }
}
