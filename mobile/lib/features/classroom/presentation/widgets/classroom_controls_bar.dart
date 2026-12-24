import 'package:flutter/material.dart';
import '../../../../core/widgets/glassmorphism.dart';

class ClassroomControlsBar extends StatelessWidget {
  final bool canPublish;

  /// Speaking mode: the teacher opened this student's microphone, so they get a mic button.
  final bool canSpeak;
  final bool isMicEnabled;
  final bool isCameraEnabled;
  final bool isScreenShareEnabled;
  final bool isWhiteboardActive;
  final bool isScreenAnnotationActive;
  final bool isRecording;
  final bool isFullScreen;
  final bool isVideoFillCover;
  final bool needsAudioUnlock;
  final VoidCallback onToggleMic;
  final VoidCallback onToggleCamera;
  final VoidCallback? onSwitchCamera;

  /// Computers: opens the list of cameras and microphones.
  final VoidCallback? onOpenDevices;
  final VoidCallback? onToggleScreenShare;
  final VoidCallback? onToggleWhiteboard;
  final VoidCallback? onToggleScreenAnnotation;
  final VoidCallback? onOpenRecordingSheet;
  final VoidCallback? onToggleFullScreen;
  final VoidCallback? onToggleVideoFit;
  final VoidCallback? onToggleRotation;
  final VoidCallback? onUnlockAudio;
  final VoidCallback onLeaveSession;
  final VoidCallback onToggleChat;
  final int unreadChatCount;
  final bool isHandRaised;
  final VoidCallback? onRaiseHand;
  final int raisedHandsCount;
  final VoidCallback? onOpenRaisedHandsQueue;
  final int participantsCount;

  /// Speaking mode (teacher): opens the students' microphones panel.
  final VoidCallback? onOpenSpeakingPanel;
  final int openMicsCount;
  final int maxOpenMics;

  const ClassroomControlsBar({
    super.key,
    required this.canPublish,
    this.canSpeak = false,
    required this.isMicEnabled,
    required this.isCameraEnabled,
    this.isScreenShareEnabled = false,
    this.isWhiteboardActive = false,
    this.isScreenAnnotationActive = false,
    this.isRecording = false,
    this.isFullScreen = false,
    this.isVideoFillCover = true,
    this.needsAudioUnlock = false,
    required this.onToggleMic,
    required this.onToggleCamera,
    this.onSwitchCamera,
    this.onOpenDevices,
    this.onToggleScreenShare,
    this.onToggleWhiteboard,
    this.onToggleScreenAnnotation,
    this.onOpenRecordingSheet,
    this.onToggleFullScreen,
    this.onToggleVideoFit,
    this.onToggleRotation,
    this.onUnlockAudio,
    required this.onLeaveSession,
    required this.onToggleChat,
    this.unreadChatCount = 0,
    this.isHandRaised = false,
    this.onRaiseHand,
    this.raisedHandsCount = 0,
    this.onOpenRaisedHandsQueue,
    this.participantsCount = 1,
    this.onOpenSpeakingPanel,
    this.openMicsCount = 0,
    this.maxOpenMics = 6,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: GlassmorphicContainer(
        borderRadius: BorderRadius.circular(26),
        blurSigma: 0.0, // Avoid continuous BackdropFilter blur compositing over WebRTC <video>
        borderWidth: 1.1,
        borderColor: Colors.white.withValues(alpha: 0.2),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF1E293B).withValues(alpha: 0.92),
            const Color(0xFF0F172A).withValues(alpha: 0.96),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 0. Web/iOS Safari Audio Unblock Button (Visible only if audio playback is blocked)
              if (needsAudioUnlock && onUnlockAudio != null) ...[
                _buildCircularButton(
                  icon: Icons.volume_up_rounded,
                  isActive: true,
                  activeColor: const Color(0xFFF59E0B),
                  inactiveColor: const Color(0xFF334155),
                  tooltip: 'تفعيل صوت الحصة',
                  onPressed: onUnlockAudio!,
                ),
                const SizedBox(width: 8),
              ],

              // ================= TEACHER TOOLS ONLY =================
              if (canPublish) ...[
                _buildCircularButton(
                  icon: isMicEnabled ? Icons.mic : Icons.mic_off,
                  isActive: isMicEnabled,
                  activeColor: const Color(0xFF10B981),
                  inactiveColor: const Color(0xFFEF4444),
                  tooltip: isMicEnabled ? 'كتم المايكروفون' : 'تفعيل المايكروفون',
                  onPressed: onToggleMic,
                ),
                const SizedBox(width: 8),
                _buildCircularButton(
                  icon: isCameraEnabled ? Icons.videocam : Icons.videocam_off,
                  isActive: isCameraEnabled,
                  activeColor: const Color(0xFF10B981),
                  inactiveColor: const Color(0xFFEF4444),
                  tooltip: isCameraEnabled ? 'إيقاف الكاميرا' : 'تشغيل الكاميرا',
                  onPressed: onToggleCamera,
                ),
                const SizedBox(width: 8),
                if (onSwitchCamera != null && isCameraEnabled) ...[
                  _buildCircularButton(
                    icon: Icons.cameraswitch_rounded,
                    isActive: false,
                    activeColor: const Color(0xFF00E5FF),
                    inactiveColor: const Color(0xFF334155),
                    tooltip: 'تبديل الكاميرا (أمامية / خلفية)',
                    onPressed: onSwitchCamera!,
                  ),
                  const SizedBox(width: 8),
                ],
                if (onOpenDevices != null) ...[
                  _buildCircularButton(
                    icon: Icons.settings_input_component_rounded,
                    isActive: false,
                    activeColor: const Color(0xFF00E5FF),
                    inactiveColor: const Color(0xFF334155),
                    tooltip: 'الأجهزة: اختيار الكاميرا والمايك',
                    onPressed: onOpenDevices!,
                  ),
                  const SizedBox(width: 8),
                ],
                if (onToggleScreenShare != null) ...[
                  _buildCircularButton(
                    icon: isScreenShareEnabled ? Icons.stop_screen_share : Icons.screen_share,
                    isActive: isScreenShareEnabled,
                    activeColor: const Color(0xFF2563EB),
                    inactiveColor: const Color(0xFF334155),
                    tooltip: isScreenShareEnabled ? 'إيقاف مشاركة الشاشة' : 'مشاركة الشاشة',
                    onPressed: onToggleScreenShare!,
                  ),
                  const SizedBox(width: 8),
                ],
                if (onToggleWhiteboard != null) ...[
                  _buildCircularButton(
                    icon: Icons.draw,
                    isActive: isWhiteboardActive,
                    activeColor: const Color(0xFF0D9488),
                    inactiveColor: const Color(0xFF334155),
                    tooltip: isWhiteboardActive ? 'إغلاق السبورة الكاملة' : 'السبورة البيضاء',
                    onPressed: onToggleWhiteboard!,
                  ),
                  const SizedBox(width: 8),
                ],
                if (onToggleScreenAnnotation != null) ...[
                  _buildCircularButton(
                    icon: Icons.gesture_rounded,
                    isActive: isScreenAnnotationActive,
                    activeColor: const Color(0xFF00E5FF),
                    inactiveColor: const Color(0xFF334155),
                    tooltip: isScreenAnnotationActive ? 'إيقاف القلم على الشاشة' : 'الرسم على الشاشة مباشرة',
                    onPressed: onToggleScreenAnnotation!,
                  ),
                  const SizedBox(width: 8),
                ],
                if (onOpenRecordingSheet != null) ...[
                  _buildCircularButton(
                    icon: isRecording ? Icons.stop_circle_outlined : Icons.fiber_manual_record_rounded,
                    isActive: isRecording,
                    activeColor: const Color(0xFFEF4444),
                    inactiveColor: const Color(0xFF334155),
                    tooltip: isRecording ? 'جارٍ التسجيل • اضغط للحفظ' : 'تسجيل الحصة',
                    onPressed: onOpenRecordingSheet!,
                  ),
                  const SizedBox(width: 8),
                ],
                if (onOpenRaisedHandsQueue != null) ...[
                  Badge(
                    isLabelVisible: raisedHandsCount > 0,
                    label: Text('$raisedHandsCount'),
                    backgroundColor: const Color(0xFFF59E0B),
                    child: _buildCircularButton(
                      icon: Icons.front_hand,
                      isActive: raisedHandsCount > 0,
                      activeColor: const Color(0xFFF59E0B),
                      inactiveColor: const Color(0xFF334155),
                      tooltip: 'طلبات رفع اليد ($raisedHandsCount)',
                      onPressed: onOpenRaisedHandsQueue!,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (onOpenSpeakingPanel != null) ...[
                  Badge(
                    key: const Key('controls-speaking-badge'),
                    isLabelVisible: openMicsCount > 0,
                    label: Text('$openMicsCount/$maxOpenMics', textDirection: TextDirection.ltr),
                    backgroundColor: const Color(0xFF10B981),
                    child: _buildCircularButton(
                      icon: Icons.record_voice_over_rounded,
                      isActive: openMicsCount > 0,
                      activeColor: const Color(0xFF10B981),
                      inactiveColor: const Color(0xFF334155),
                      tooltip: 'مايكات التلاميذ ($openMicsCount/$maxOpenMics)',
                      onPressed: onOpenSpeakingPanel!,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                _buildVerticalDivider(),
                const SizedBox(width: 8),
              ],

              // ================= STUDENT TOOLS ONLY =================
              if (!canPublish && canSpeak) ...[
                _buildCircularButton(
                  icon: isMicEnabled ? Icons.mic : Icons.mic_off,
                  isActive: isMicEnabled,
                  activeColor: const Color(0xFF10B981),
                  inactiveColor: const Color(0xFF334155),
                  tooltip: isMicEnabled ? 'كتم مايكي' : 'تشغيل مايكي',
                  onPressed: onToggleMic,
                ),
                const SizedBox(width: 8),
              ],
              if (!canPublish && onRaiseHand != null) ...[
                _buildCircularButton(
                  icon: Icons.front_hand,
                  isActive: isHandRaised,
                  activeColor: const Color(0xFFF59E0B),
                  inactiveColor: const Color(0xFF334155),
                  tooltip: isHandRaised ? 'خفض اليد' : 'رفع اليد للمشاركة',
                  onPressed: onRaiseHand!,
                ),
                const SizedBox(width: 8),
              ],

              // ================= SHARED INTERACTION & VIEWPORT TOOLS =================
              Badge(
                isLabelVisible: unreadChatCount > 0,
                label: Text('$unreadChatCount'),
                backgroundColor: const Color(0xFF38BDF8),
                child: _buildCircularButton(
                  icon: Icons.chat_bubble_outline,
                  isActive: false,
                  activeColor: const Color(0xFF38BDF8),
                  inactiveColor: const Color(0xFF334155),
                  tooltip: 'الدردشة المباشرة',
                  onPressed: onToggleChat,
                ),
              ),
              const SizedBox(width: 8),

              if (onToggleVideoFit != null) ...[
                _buildCircularButton(
                  icon: isVideoFillCover ? Icons.fit_screen_rounded : Icons.aspect_ratio_rounded,
                  isActive: isVideoFillCover,
                  activeColor: const Color(0xFF0D9488),
                  inactiveColor: const Color(0xFF334155),
                  tooltip: isVideoFillCover ? 'عرض الإطار كاملاً بدون قص' : 'تمديد البث لملء الأطراف',
                  onPressed: onToggleVideoFit!,
                ),
                const SizedBox(width: 8),
              ],

              if (onToggleRotation != null) ...[
                _buildCircularButton(
                  icon: Icons.screen_rotation_rounded,
                  isActive: false,
                  activeColor: const Color(0xFF38BDF8),
                  inactiveColor: const Color(0xFF334155),
                  tooltip: 'تدوير الشاشة (عمودي / أفقي)',
                  onPressed: onToggleRotation!,
                ),
                const SizedBox(width: 8),
              ],

              if (onToggleFullScreen != null) ...[
                _buildCircularButton(
                  icon: isFullScreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                  isActive: isFullScreen,
                  activeColor: const Color(0xFF00E5FF),
                  inactiveColor: const Color(0xFF334155),
                  tooltip: isFullScreen ? 'تصغير الشاشة' : 'تكبير البث لملء الشاشة',
                  onPressed: onToggleFullScreen!,
                ),
                const SizedBox(width: 8),
              ],

              // Participants Counter Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.groups, color: Colors.white70, size: 15),
                    const SizedBox(width: 5),
                    Text(
                      '$participantsCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),

              _buildVerticalDivider(),
              const SizedBox(width: 8),

              // Leave Classroom Button
              _buildCircularButton(
                icon: Icons.call_end,
                isActive: true,
                activeColor: const Color(0xFFEF4444),
                inactiveColor: const Color(0xFFEF4444),
                tooltip: 'مغادرة الحصة',
                onPressed: onLeaveSession,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVerticalDivider() {
    return Container(
      width: 1,
      height: 26,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }

  Widget _buildCircularButton({
    required IconData icon,
    required bool isActive,
    required Color activeColor,
    required Color inactiveColor,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return GlassmorphicScaleButton(
      tooltip: tooltip,
      pressedScale: 0.88,
      onPressed: onPressed,
      builder: (context, isPressed, isHovered) {
        final Color baseColor = isActive ? activeColor : inactiveColor;
        final bool isRedLeave = icon == Icons.call_end;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: isActive
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      baseColor.withValues(alpha: 0.95),
                      baseColor.withValues(alpha: 0.75),
                    ],
                  )
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: isHovered ? 0.20 : 0.12),
                      const Color(0xFF334155).withValues(alpha: isHovered ? 0.70 : 0.50),
                    ],
                  ),
            border: Border.all(
              color: isActive
                  ? Colors.white.withValues(alpha: 0.38)
                  : Colors.white.withValues(alpha: isHovered ? 0.30 : 0.18),
              width: 1.2,
            ),
            boxShadow: [
              if (isActive || isRedLeave)
                BoxShadow(
                  color: baseColor.withValues(alpha: isHovered ? 0.55 : 0.40),
                  blurRadius: isHovered ? 14 : 10,
                  offset: const Offset(0, 2),
                )
              else
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
            ],
          ),
          child: Icon(
            icon,
            color: Colors.white,
            size: 20,
          ),
        );
      },
    );
  }
}
