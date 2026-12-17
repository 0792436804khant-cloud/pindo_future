import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pindo_future_mobile/features/teachers/data/models/teacher_dashboard_model.dart';

class TeacherStoryViewerModal extends StatefulWidget {
  final List<TeacherStoryItem> stories;
  final TeacherProfileInfo teacherProfile;
  final int initialIndex;

  const TeacherStoryViewerModal({
    super.key,
    required this.stories,
    required this.teacherProfile,
    this.initialIndex = 0,
    this.onDelete,
    this.onViewed,
  });

  /// Shown to the owner only: deletes the story on screen.
  final ValueChanged<TeacherStoryItem>? onDelete;

  /// Called once for each story shown (students' views are counted on the server).
  final ValueChanged<TeacherStoryItem>? onViewed;

  static Future<void> show(
    BuildContext context, {
    required List<TeacherStoryItem> stories,
    required TeacherProfileInfo teacherProfile,
    int initialIndex = 0,
    ValueChanged<TeacherStoryItem>? onDelete,
    ValueChanged<TeacherStoryItem>? onViewed,
  }) {
    if (stories.isEmpty) return Future.value();
    return showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      barrierDismissible: true,
      useSafeArea: false,
      builder: (_) => TeacherStoryViewerModal(
        stories: stories,
        teacherProfile: teacherProfile,
        initialIndex: initialIndex,
        onDelete: onDelete,
        onViewed: onViewed,
      ),
    );
  }

  @override
  State<TeacherStoryViewerModal> createState() => _TeacherStoryViewerModalState();
}

class _TeacherStoryViewerModalState extends State<TeacherStoryViewerModal>
    with SingleTickerProviderStateMixin {
  late int _currentIndex;
  late AnimationController _progressController;
  Timer? _timer;
  String? _recentReaction;

  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _electricPurple = Color(0xFF7C4DFF);

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _nextStory();
        }
      });

    _startCurrentStory();
  }

  void _startCurrentStory() {
    _progressController.reset();
    _progressController.forward();
  }

  void _nextStory() {
    if (_currentIndex < widget.stories.length - 1) {
      setState(() {
        _currentIndex++;
        _recentReaction = null;
      });
      _startCurrentStory();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _prevStory() {
    if (_currentIndex > 0) {
      setState(() {
        _currentIndex--;
        _recentReaction = null;
      });
      _startCurrentStory();
    } else {
      _startCurrentStory();
    }
  }

  void _handleReaction(String emoji) {
    setState(() {
      _recentReaction = emoji;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'أرسلت تفاعلاً $emoji للأستاذ ${widget.teacherProfile.name}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        duration: const Duration(seconds: 2),
        backgroundColor: const Color(0xFF1E293B),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _progressController.dispose();
    super.dispose();
  }

  final Set<String> _viewed = {};

  Future<void> _openUrl(String? url) async {
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.stories[_currentIndex];
    if (widget.onViewed != null && _viewed.add(story.id)) {
      widget.onViewed!(story);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: GestureDetector(
          onTapDown: (_) => _progressController.stop(),
          onTapUp: (_) => _progressController.forward(),
          onTapCancel: () => _progressController.forward(),
          child: Stack(
            children: [
              // Background Card
              Positioned.fill(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: LinearGradient(
                      colors: story.isLiveAlert
                          ? [const Color(0xFF881337), const Color(0xFF1E1B4B), const Color(0xFF0F172A)]
                          : [const Color(0xFF1E1B4B), const Color(0xFF0F172A), const Color(0xFF030712)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    border: Border.all(
                      color: story.isLiveAlert
                          ? Colors.redAccent.withValues(alpha: 0.6)
                          : _brightCyan.withValues(alpha: 0.3),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (story.isLiveAlert ? Colors.redAccent : _electricPurple).withValues(alpha: 0.25),
                        blurRadius: 30,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Full Story Image if present (from local bytes or network)
                      if (story.imageBytes != null) ...[
                        Image.memory(
                          story.imageBytes!,
                          fit: BoxFit.cover,
                        ),
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.black.withValues(alpha: 0.65),
                                Colors.black.withValues(alpha: 0.25),
                                Colors.black.withValues(alpha: 0.75),
                              ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                        ),
                      ] else if (story.imageUrl != null) ...[
                        Image.network(
                          story.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox(),
                        ),
                        // Dark overlay gradient for contrast
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.black.withValues(alpha: 0.65),
                                Colors.black.withValues(alpha: 0.25),
                                Colors.black.withValues(alpha: 0.75),
                              ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                        ),
                      ],

                      // Video indicator badge if story is video
                      if (story.mediaType == 'video')
                        Positioned(
                          top: 70,
                          right: 20,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.redAccent.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.videocam_rounded, color: Colors.white, size: 14),
                                SizedBox(width: 4),
                                Text(
                                  'فيديو مسجل',
                                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // Tap Areas: Left for previous, Right for next
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onTap: _prevStory,
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onTap: _nextStory,
                            ),
                          ),
                        ],
                      ),

                      // Content Body
                      Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 80),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (story.tag != null) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: story.isLiveAlert
                                        ? Colors.red.withValues(alpha: 0.25)
                                        : _brightCyan.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: story.isLiveAlert ? Colors.redAccent : _brightCyan,
                                      width: 1.2,
                                    ),
                                  ),
                                  child: Text(
                                    story.tag!,
                                    style: TextStyle(
                                      color: story.isLiveAlert ? Colors.redAccent : _brightCyan,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 24),
                              ],

                              Text(
                                story.text,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  height: 1.6,
                                  letterSpacing: 0.2,
                                ),
                              ),

                              // Real Instagram Link Sticker (🔗)
                              if (story.customLinkUrl != null) ...[
                                const SizedBox(height: 20),
                                GestureDetector(
                                  onTap: () async {
                                    final urlString = story.customLinkUrl!;
                                    try {
                                      final uri = Uri.parse(urlString);
                                      if (await canLaunchUrl(uri)) {
                                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                                      } else {
                                        Clipboard.setData(ClipboardData(text: urlString));
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(content: Text('تم نسخ الرابط للحافظة: $urlString')),
                                          );
                                        }
                                      }
                                    } catch (_) {
                                      Clipboard.setData(ClipboardData(text: urlString));
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('تم نسخ الرابط للحافظة: $urlString')),
                                        );
                                      }
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(24),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.4),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.link_rounded, color: Color(0xFF0F172A), size: 20),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            story.customLinkTitle ?? 'زيارة الرابط 🔗',
                                            style: const TextStyle(
                                              color: Color(0xFF0F172A),
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        const Icon(Icons.arrow_outward_rounded, color: Color(0xFF0F172A), size: 16),
                                      ],
                                    ),
                                  ),
                                ),
                              ],

                              // Real Attached File Badge
                              if (story.mediaType == 'video' && (story.videoUrl ?? '').startsWith('http')) ...[
                                const SizedBox(height: 16),
                                ElevatedButton.icon(
                                  key: const Key('story_play_video'),
                                  onPressed: () => _openUrl(story.videoUrl),
                                  icon: const Icon(Icons.play_circle_fill_rounded, size: 22),
                                  label: const Text('تشغيل الفيديو', style: TextStyle(fontWeight: FontWeight.bold)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.redAccent,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  ),
                                ),
                              ],
                              if (story.fileName != null && story.mediaType == 'file') ...[
                                const SizedBox(height: 16),
                                InkWell(
                                  key: const Key('story_open_file'),
                                  onTap: story.fileUrl == null ? null : () => _openUrl(story.fileUrl),
                                  borderRadius: BorderRadius.circular(16),
                                  child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0F172A).withValues(alpha: 0.85),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: _brightCyan.withValues(alpha: 0.6)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.picture_as_pdf_rounded, color: _brightCyan, size: 22),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          story.fileName!,
                                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (story.fileUrl != null) ...[
                                        const SizedBox(width: 8),
                                        const Icon(Icons.download_rounded, color: _brightCyan, size: 20),
                                      ],
                                    ],
                                  ),
                                ),
                                ),
                              ],

                              if (story.actionButtonText != null) ...[
                                const SizedBox(height: 28),
                                ElevatedButton.icon(
                                  onPressed: () async {
                                    if (story.customLinkUrl != null) {
                                      final uri = Uri.parse(story.customLinkUrl!);
                                      if (await canLaunchUrl(uri)) {
                                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                                        return;
                                      }
                                    }
                                    if (context.mounted) {
                                      Navigator.of(context).pop();
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('جارٍ الانتقال: ${story.actionButtonText}'),
                                          backgroundColor: _electricPurple,
                                        ),
                                      );
                                    }
                                  },
                                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                                  label: Text(
                                    story.actionButtonText!,
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: story.isLiveAlert ? Colors.redAccent : _brightCyan,
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Header Bar: Progress Bars + Teacher Info + Close Button
              Positioned(
                top: 16,
                left: 20,
                right: 20,
                child: Column(
                  children: [
                    // Segmented Progress Bar
                    Row(
                      children: List.generate(widget.stories.length, (idx) {
                        return Expanded(
                          child: Container(
                            height: 3,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(2),
                            ),
                            child: idx < _currentIndex
                                ? Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  )
                                : idx == _currentIndex
                                    ? AnimatedBuilder(
                                        animation: _progressController,
                                        builder: (context, child) {
                                          return FractionallySizedBox(
                                            alignment: Alignment.centerLeft,
                                            widthFactor: _progressController.value,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius: BorderRadius.circular(2),
                                              ),
                                            ),
                                          );
                                        },
                                      )
                                    : const SizedBox(),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 12),

                    // Teacher Header
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: _electricPurple,
                          backgroundImage: widget.teacherProfile.avatarUrl != null
                              ? NetworkImage(widget.teacherProfile.avatarUrl!)
                              : null,
                          child: widget.teacherProfile.avatarUrl == null
                              ? Text(
                                  widget.teacherProfile.name.isNotEmpty
                                      ? widget.teacherProfile.name[0]
                                      : 'أ',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                )
                              : null,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      widget.teacherProfile.name,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Icon(Icons.verified_rounded, color: _brightCyan, size: 15),
                                ],
                              ),
                              Row(
                                children: [
                                  Text(
                                    story.timeAgo,
                                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                                  ),
                                  const SizedBox(width: 8),
                                  const Text('•', style: TextStyle(color: Colors.white38, fontSize: 11)),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.visibility_outlined, size: 12, color: Colors.white60),
                                  const SizedBox(width: 3),
                                  Text(
                                    '${story.viewsCount}',
                                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (widget.onDelete != null)
                          IconButton(
                            key: const Key('story_delete'),
                            tooltip: 'حذف الستوري',
                            onPressed: () {
                              Navigator.of(context).pop();
                              widget.onDelete!(story);
                            },
                            icon: const Icon(Icons.delete_outline_rounded, color: Colors.white70, size: 22),
                          ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Bottom Reactions Bar
              Positioned(
                bottom: 24,
                left: 20,
                right: 20,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildReactionButton('❤️'),
                      _buildReactionButton('🔥'),
                      _buildReactionButton('👏'),
                      _buildReactionButton('🎯'),
                      _buildReactionButton('💡'),
                      if (_recentReaction != null)
                        Text(
                          _recentReaction!,
                          style: const TextStyle(fontSize: 22),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReactionButton(String emoji) {
    return InkWell(
      onTap: () => _handleReaction(emoji),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          emoji,
          style: const TextStyle(fontSize: 22),
        ),
      ),
    );
  }
}
