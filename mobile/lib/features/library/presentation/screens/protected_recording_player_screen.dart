import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/security/anti_piracy_shield.dart';
import '../../../../core/security/web_security_bridge.dart';
import '../../../../core/widgets/glassmorphism.dart';
import '../../../classroom/presentation/widgets/enhanced_dynamic_watermark.dart';
import '../../../classroom/presentation/widgets/protected_web_video_player.dart';
import '../widgets/recording_player_controls.dart';

class ProtectedRecordingPlayerScreen extends StatefulWidget {
  final String title;
  final String? description;
  final String streamUrl;
  final String watermarkText;

  const ProtectedRecordingPlayerScreen({
    super.key,
    required this.title,
    this.description,
    required this.streamUrl,
    required this.watermarkText,
  });

  @override
  State<ProtectedRecordingPlayerScreen> createState() => _ProtectedRecordingPlayerScreenState();
}

class _ProtectedRecordingPlayerScreenState extends State<ProtectedRecordingPlayerScreen> {
  final ProtectedVideoController _videoController = ProtectedVideoController();
  bool _isFullScreen = false;
  bool _isPlayingFallback = true;

  @override
  void dispose() {
    if (_isFullScreen) {
      WebSecurityBridge.setBrowserFullscreen(false);
      if (!kIsWeb) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    }
    _videoController.dispose();
    super.dispose();
  }

  Future<void> _toggleFullScreen() async {
    final nextFull = !_isFullScreen;
    setState(() => _isFullScreen = nextFull);
    if (kIsWeb) {
      await WebSecurityBridge.setBrowserFullscreen(nextFull);
    } else {
      await SystemChrome.setEnabledSystemUIMode(
        nextFull ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
      await SystemChrome.setPreferredOrientations(
        nextFull ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : [DeviceOrientation.portraitUp],
      );
    }
  }

  void _togglePlayPause() {
    setState(() => _isPlayingFallback = !_videoController.isPlaying);
    _videoController.togglePlayPause();
  }

  Widget _buildVideoStage() {
    return ListenableBuilder(
      listenable: _videoController,
      builder: (context, _) {
        return Stack(
          children: [
            // 1. Protected HTML5 video surface (no native browser controls / no download button)
            Positioned.fill(
              child: ProtectedWebVideoPlayer(
                streamUrl: widget.streamUrl,
                isPlaying: _isPlayingFallback,
                controller: _videoController,
                onSecurityViolation: () {
                  setState(() => _isPlayingFallback = false);
                  _videoController.pause();
                },
              ),
            ),

            // 2. Anti-piracy dynamic watermark
            IgnorePointer(
              child: EnhancedDynamicWatermark(
                studentName: widget.watermarkText.isNotEmpty ? widget.watermarkText : 'طالب موثق',
                studentId: 'DRM_${widget.watermarkText.hashCode.abs()}',
                wilaya: 'الجزائر',
              ),
            ),

            // 3. YouTube-style controls (no download / share / picture-in-picture / casting)
            Positioned.fill(
              child: RecordingPlayerControls(
                controller: _videoController,
                isFullScreen: _isFullScreen,
                onToggleFullScreen: _toggleFullScreen,
                onPlayPause: _togglePlayPause,
              ),
            ),

            // 4. Buffering / error
            if (_videoController.hasError)
              Positioned.fill(
                child: Container(
                  color: Colors.black87,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_clock_rounded, color: Colors.amber, size: 42),
                      const SizedBox(height: 10),
                      Text(
                        _videoController.errorMessage ?? 'تعذر تشغيل الفيديو المسجل.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              )
            else if (_videoController.isBuffering)
              const IgnorePointer(
                child: Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF))),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AntiPiracyShield(
      studentName: widget.watermarkText.isNotEmpty ? widget.watermarkText : 'طالب موثق',
      studentId: 'STU_${widget.watermarkText.hashCode.abs()}',
      studentEmail: 'protected@pindofuture.com',
      blockDisplayCapture: true,
      onBreachDetected: () {
        setState(() => _isPlayingFallback = false);
        _videoController.pause();
      },
      child: Scaffold(
        backgroundColor: _isFullScreen ? Colors.black : const Color(0xFF070B14),
        appBar: _isFullScreen
            ? null
            : AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                title: Text(
                  widget.title,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                actions: [
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.5)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.shield_rounded, color: Color(0xFF10B981), size: 13),
                        SizedBox(width: 4),
                        Text(
                          kIsWeb ? 'محمي ببصمة' : 'FLAG_SECURE',
                          style: TextStyle(color: Color(0xFF34D399), fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ],
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
        body: SafeArea(
          top: !_isFullScreen,
          bottom: !_isFullScreen,
          left: !_isFullScreen,
          right: !_isFullScreen,
          child: _isFullScreen
              ? SizedBox.expand(child: _buildVideoStage())
              : LayoutBuilder(
                  builder: (context, constraints) => Column(
                    children: [
                      // 16:9, but never taller than ~2/3 of the window: on a wide computer screen a
                      // full-width 16:9 box was taller than the window and pushed the controls out of
                      // sight. The video is letterboxed inside (object-fit: contain).
                      Container(
                        key: const ValueKey('recording_stage'),
                        color: Colors.black,
                        width: double.infinity,
                        height: playerStageHeight(constraints.maxWidth, constraints.maxHeight),
                        child: _buildVideoStage(),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: ListView(
                            children: [
                              GlassmorphicContainer(
                                padding: const EdgeInsets.all(14),
                                borderRadius: BorderRadius.circular(14),
                                backgroundColor: const Color(0xFF1E1B4B).withValues(alpha: 0.25),
                                borderColor: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                                      ),
                                      child: const Icon(Icons.security_rounded, color: Color(0xFF00E5FF), size: 24),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'مشغل المكتبة المحمي ضد التحميل والتسريب 🛡️',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            kIsWeb
                                                ? 'تم تعطيل أزرار التحميل والمشاركة وAirPlay وتفعيل الحجب الفوري وبصمتك الرقمية (${widget.watermarkText}).'
                                                : 'تم حظر لقطات الشاشة وتسجيل الفيديو عتادياً (FLAG_SECURE). الفيديو موسوم ببصمتك (${widget.watermarkText}).',
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.7),
                                              fontSize: 10.5,
                                              height: 1.35,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                widget.title,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (widget.description != null && widget.description!.isNotEmpty)
                                Text(
                                  widget.description!,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    fontSize: 13,
                                    height: 1.5,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Height of the video area outside full screen: 16:9 of the width, capped at 65% of the
/// available height so the controls and the details below always stay visible.
double playerStageHeight(double width, double availableHeight) {
  final ideal = width * 9 / 16;
  final cap = availableHeight * 0.65;
  return ideal < cap ? ideal : cap;
}
