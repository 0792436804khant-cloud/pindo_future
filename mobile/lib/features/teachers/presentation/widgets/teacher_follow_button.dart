import 'package:flutter/material.dart';

import '../../../cohorts/data/free_cohort_api.dart';
import '../../data/teacher_page_api.dart';

/// «متابعة»: the student hears about each new cohort of this teacher.
class TeacherFollowButton extends StatefulWidget {
  final String teacherId;
  final bool following;
  final TeacherPageApi api;

  /// The new state and the number of followers.
  final void Function(bool following, int followers) onChanged;

  const TeacherFollowButton({
    super.key,
    required this.teacherId,
    required this.following,
    required this.api,
    required this.onChanged,
  });

  @override
  State<TeacherFollowButton> createState() => _TeacherFollowButtonState();
}

class _TeacherFollowButtonState extends State<TeacherFollowButton> {
  bool _sending = false;

  Future<void> _toggle() async {
    final messenger = ScaffoldMessenger.of(context);
    final follow = !widget.following;
    setState(() => _sending = true);
    try {
      final followers = await widget.api.setFollowing(widget.teacherId, follow);
      if (!mounted) return;
      widget.onChanged(follow, followers);
      messenger.showSnackBar(SnackBar(
        content: Text(
          follow ? 'تتابع هذا الأستاذ الآن. يصلك إشعار عند فتح فوج جديد.' : 'ألغيت متابعة هذا الأستاذ.',
          textDirection: TextDirection.rtl,
        ),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(FreeCohortApi.errorText(e), textDirection: TextDirection.rtl)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final following = widget.following;
    return ElevatedButton.icon(
      key: const Key('follow_teacher'),
      style: ElevatedButton.styleFrom(
        backgroundColor: following ? const Color(0xFF1E293B) : const Color(0xFF00E5FF),
        foregroundColor: following ? Colors.white : const Color(0xFF070B14),
        disabledBackgroundColor: Colors.white12,
        disabledForegroundColor: Colors.white54,
        side: following ? const BorderSide(color: Colors.white30) : null,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: _sending ? null : _toggle,
      icon: Icon(following ? Icons.notifications_active_rounded : Icons.person_add_alt_1_rounded, size: 20),
      label: Text(following ? 'تتابعه • اضغط للإلغاء' : 'متابعة الأستاذ',
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold)),
    );
  }
}
