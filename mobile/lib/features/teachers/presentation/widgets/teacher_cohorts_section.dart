import 'package:flutter/material.dart';

import '../../../auth/domain/entities/user.dart';
import '../../../cohorts/data/free_cohort_api.dart';
import '../../../cohorts/domain/entities/cohort_offers.dart';
import '../../../cohorts/domain/entities/study_cohort_entity.dart';
import '../../../cohorts/presentation/widgets/cohort_preview_sheet.dart';
import '../../../cohorts/presentation/widgets/join_cohort.dart';
import '../../../cohorts/presentation/widgets/my_cohort_sheet.dart';
import '../../data/teacher_page_api.dart';

/// «أفواج الأستاذ»: every cohort open to students, each with its own way in.
class TeacherCohortsSection extends StatefulWidget {
  final int teacherUserId;
  final TeacherPageApi api;
  final FreeCohortApi freeApi;

  /// Who is looking. Only a student can join; others see the cohorts.
  final User? viewer;
  final bool isOwner;

  /// The cohort that led here (search, notification): shown first.
  final int? firstCohortId;

  /// Another value reads everything again.
  final int refreshKey;

  const TeacherCohortsSection({
    super.key,
    required this.teacherUserId,
    required this.api,
    required this.freeApi,
    this.viewer,
    this.isOwner = false,
    this.firstCohortId,
    this.refreshKey = 0,
  });

  @override
  State<TeacherCohortsSection> createState() => _TeacherCohortsSectionState();
}

class _TeacherCohortsSectionState extends State<TeacherCohortsSection> {
  static const Color _cyan = Color(0xFF00E5FF);
  static const Color _green = Color(0xFF10B981);

  List<TeacherCohort>? _cohorts;
  bool _failed = false;
  Set<int> _mine = const {};
  Set<int> _waiting = const {};

  User? get _student => !widget.isOwner && widget.viewer?.isStudent == true ? widget.viewer : null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TeacherCohortsSection old) {
    super.didUpdateWidget(old);
    if (old.refreshKey != widget.refreshKey || old.teacherUserId != widget.teacherUserId) _load();
  }

  Future<void> _load() async {
    _loadMyPlace();
    try {
      final cohorts = await widget.api.cohortsOf(widget.teacherUserId);
      final first = cohorts.where((c) => c.cohort.id == widget.firstCohortId);
      if (!mounted) return;
      setState(() {
        _cohorts = [...first, ...cohorts.where((c) => c.cohort.id != widget.firstCohortId)];
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Where the student already is or has asked. Without an answer the buttons offer to join, and the
  /// server refuses what cannot be done twice.
  Future<void> _loadMyPlace() async {
    if (_student == null) return;
    try {
      final mine = await widget.api.myCohortIds();
      if (mounted) setState(() => _mine = mine);
    } catch (_) {}
    try {
      final requests = await widget.freeApi.mine();
      if (mounted) setState(() => _waiting = {for (final r in requests) if (r.isWaiting) r.cohortId});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final cohorts = _cohorts;
    return Column(
      key: const Key('teacher_cohorts'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Icon(Icons.groups_rounded, color: _cyan, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              cohorts == null || cohorts.isEmpty ? 'أفواج الأستاذ' : 'أفواج الأستاذ (${cohorts.length})',
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ]),
        if (_student != null && (cohorts?.isNotEmpty ?? false))
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('اختر الفوج الذي يناسبك وانضم إليه مباشرة من هنا.',
                style: TextStyle(color: Colors.white60, fontSize: 12.5)),
          ),
        const SizedBox(height: 12),
        if (cohorts != null && cohorts.isNotEmpty)
          for (final c in cohorts) _card(c)
        else if (_failed)
          _box(
            const Key('teacher_cohorts_error'),
            Icons.wifi_off_rounded,
            'تعذّر تحميل أفواج الأستاذ. تحقّق من اتصال الإنترنت.',
            TextButton.icon(
              onPressed: () {
                setState(() => _failed = false);
                _load();
              },
              icon: const Icon(Icons.refresh_rounded, color: _cyan),
              label: const Text('إعادة المحاولة', style: TextStyle(color: _cyan, fontWeight: FontWeight.bold)),
            ),
          )
        else if (cohorts == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator(color: _cyan)),
          )
        else
          _box(
            const Key('teacher_cohorts_empty'),
            Icons.groups_outlined,
            widget.isOwner
                ? 'لا يوجد لديك فوج مفتوح للتلاميذ الآن.'
                : _student != null
                    ? 'لا يوجد فوج مفتوح عند هذا الأستاذ الآن. تابع صفحته ليصلك إشعار عند فتح فوج جديد.'
                    : 'لا يوجد فوج مفتوح عند هذا الأستاذ الآن.',
          ),
      ],
    );
  }

  Widget _box(Key key, IconData icon, String text, [Widget? action]) => Container(
        key: key,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: const Color(0xFF111A2E),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(children: [
          Icon(icon, color: Colors.white30, size: 40),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.5)),
          if (action != null) action,
        ]),
      );

  Widget _card(TeacherCohort item) {
    final c = item.cohort;
    final first = c.id == widget.firstCohortId;
    return Container(
      key: Key('teacher_cohort_${c.id}'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111A2E),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: first ? _cyan : Colors.white.withValues(alpha: 0.14), width: first ? 1.6 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text(c.name, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold, height: 1.35)),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: _green.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
            child: Text(c.offers.priceLabel,
                style: const TextStyle(color: Color(0xFF34D399), fontSize: 12.5, fontWeight: FontWeight.bold)),
          ),
        ]),
        if (item.institutionName != null) ...[
          const SizedBox(height: 6),
          Row(children: [
            const Icon(Icons.apartment_rounded, color: Colors.white54, size: 15),
            const SizedBox(width: 5),
            Expanded(
              child: Text(item.institutionName!,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
            ),
          ]),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (c.subject.isNotEmpty) cohortBadge(c.subject, const Color(0xFFF472B6)),
          if (c.academicLevel.isNotEmpty) cohortBadge(c.academicLevel, const Color(0xFF60A5FA)),
          if ((c.stream ?? '').isNotEmpty) cohortBadge(c.stream!, const Color(0xFFA78BFA)),
          if (c.isFree)
            cohortBadge('الدخول بطلب', const Color(0xFF38BDF8))
          else ...[
            for (final offer in c.offers.choices)
              cohortBadge(
                '${CohortOffers.shortNameOf(offer)}: ${c.offers.priceOf(offer) == 0 ? 'مجاني' : '${c.offers.priceOf(offer)} دج'}',
                const Color(0xFFFBBF24),
              ),
            if (c.offers.live != null || c.offers.bundle != null)
              cohortBadge('${c.includedSessionsCount} حصص في الدورة', const Color(0xFF38BDF8)),
          ],
        ]),
        const SizedBox(height: 10),
        Text(
          c.isFull ? 'الفوج ممتلئ الآن' : 'متبقي ${c.availableSeats} مقعد',
          style: TextStyle(
              color: c.isFull ? const Color(0xFFF87171) : const Color(0xFF34D399), fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Row(children: [
          OutlinedButton(
            key: Key('teacher_cohort_details_${c.id}'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF38BDF8),
              side: BorderSide(color: const Color(0xFF38BDF8).withValues(alpha: 0.55)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            ),
            onPressed: () => _mine.contains(c.id) ? _openMine(c) : showCohortPreview(context, c),
            child: const Text('التفاصيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 10),
          Expanded(child: _way(item)),
        ]),
      ]),
    );
  }

  /// What a member finds: their subscription, the next classes, the library and the chat.
  void _openMine(StudyCohortEntity c) => showMyCohort(
        context,
        cohortId: c.id,
        cohortName: c.name,
        description: c.description,
        apiClient: widget.api.client,
        tokenProvider: widget.api.token,
        // The subscription ended since the page was opened: the buttons offer to come back.
        onNotMember: () {
          if (!mounted) return;
          _load();
          showCohortPreview(context, c);
        },
      );

  /// The way into the cohort for the person who is looking.
  Widget _way(TeacherCohort item) {
    final c = item.cohort;
    final student = _student;
    if (student == null) {
      return Text(
        widget.isOwner ? 'هكذا يراه التلاميذ' : 'ينضم التلميذ من حسابه',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white54, fontSize: 12.5),
      );
    }
    final inside = _mine.contains(c.id);
    final waiting = c.isFree && _waiting.contains(c.id);
    final (label, icon) = inside
        ? ('ادخل إلى فوجك', Icons.check_circle_rounded)
        : waiting
            ? ('طلبك ينتظر الرد', Icons.hourglass_top_rounded)
            : c.isFull
                ? ('الفوج ممتلئ', Icons.block_rounded)
                : c.isFree
                    ? ('طلب الدخول', Icons.group_add_rounded)
                    : ('انضم إلى الفوج', Icons.group_add_rounded);
    return ElevatedButton.icon(
      key: Key('teacher_cohort_join_${c.id}'),
      style: ElevatedButton.styleFrom(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        disabledBackgroundColor: Colors.white12,
        disabledForegroundColor: Colors.white54,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
      ),
      icon: Icon(icon, size: 18),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
      onPressed: inside
          ? () => _openMine(c)
          : c.isFull && !waiting
              ? null
              : () => joinCohort(
                    context,
                    cohort: c,
                    student: student,
                    freeApi: widget.freeApi,
                    ownerName: item.institutionName,
                    onChanged: () {
                      if (mounted) _load();
                    },
                  ),
    );
  }
}
