import 'package:flutter/material.dart';

import '../../../../institutions/presentation/widgets/institution_ui.dart';
import '../../../data/teacher_verification_api.dart';
import '../../controllers/teacher_verification_controller.dart';
import 'verification_task_sheet.dart';

const _green = Color(0xFF22C55E);
const _amber = Color(0xFFF59E0B);
const _red = Color(0xFFEF4444);

/// The teacher's verification steps, in the look of the schools' starting steps.
/// Nothing here is needed to teach; the card says so.
class TeacherVerificationCard extends StatelessWidget {
  final TeacherVerificationController controller;
  final VoidCallback onOpenProfile;
  final VoidCallback? onOpenCohorts;
  final DocumentPicker picker;

  const TeacherVerificationCard({
    super.key,
    required this.controller,
    required this.onOpenProfile,
    this.onOpenCohorts,
    this.picker = pickDocument,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        if (state == null || state.tasks.isEmpty) return const SizedBox.shrink();
        final required = state.tasks.where((t) => t.required).toList();
        final optional = state.tasks.where((t) => !t.required).toList();
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: InstitutionUi.box(
            key: const Key('teacher_verification_card'),
            border: _color(state).withValues(alpha: 0.4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(state.isVerified ? Icons.verified_rounded : Icons.verified_user_outlined, color: _color(state), size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(state.isVerified ? 'حسابك موثّق' : 'توثيق حسابي',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                ),
                Text('${state.done} من ${state.tasks.length}',
                    style: const TextStyle(color: InstitutionUi.accent, fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: state.done / state.tasks.length,
                  minHeight: 8,
                  backgroundColor: Colors.white10,
                  valueColor: const AlwaysStoppedAnimation(InstitutionUi.accent),
                ),
              ),
              const SizedBox(height: 12),
              _note(state),
              const SizedBox(height: 12),
              _heading('ضروري للتوثيق'),
              for (final task in required) _row(context, state, task),
              const SizedBox(height: 8),
              _heading('اختياري، كما يناسبك'),
              for (final task in optional) _row(context, state, task),
            ]),
          ),
        );
      },
    );
  }

  static Color _color(TeacherVerificationState state) => state.isVerified
      ? _green
      : state.isRejected
          ? _red
          : _amber;

  Widget _note(TeacherVerificationState state) {
    final text = switch (state.status) {
      'verified' => 'تظهر شارة التوثيق بجانب اسمك عند التلاميذ.',
      'pending' => 'استلمنا رقمك وبطاقتك. تراجعهما الإدارة ويصلك إشعار بالنتيجة، وتواصل عملك كالمعتاد.',
      'rejected' => 'طلبت الإدارة تصحيحاً: ${state.rejectionReason ?? 'راجع معلوماتك وأرسلها من جديد.'}',
      _ => 'استعمل التطبيق عادياً الآن، وأكمل هذه الخطوات متى شئت. بعد التوثيق تظهر شارة بجانب اسمك.',
    };
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(color: _color(state).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5)),
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text(text, style: const TextStyle(color: Colors.white60, fontSize: 12, fontWeight: FontWeight.w600)),
      );

  Widget _row(BuildContext context, TeacherVerificationState state, VerificationTask task) {
    final action = _action(context, state, task);
    return InkWell(
      key: Key('verification_task_${task.key}'),
      onTap: action,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
        child: Row(children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: task.done ? InstitutionUi.accent : Colors.transparent,
              border: Border.all(color: task.done ? InstitutionUi.accent : Colors.white30, width: 1.5),
            ),
            child: task.done ? const Icon(Icons.check_rounded, size: 16, color: Colors.black) : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(task.title, style: TextStyle(color: task.done ? Colors.white70 : Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
              Text(task.done ? _saved(state, task) : task.hint, style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.4)),
            ]),
          ),
          if (action != null) ...[
            const SizedBox(width: 6),
            task.done
                ? const Text('تغيير', style: TextStyle(color: Colors.white54, fontSize: 12))
                : const Icon(Icons.chevron_right_rounded, color: InstitutionUi.accent),
          ],
        ]),
      ),
    );
  }

  /// What was sent, so the teacher can check it without opening it.
  static String _saved(TeacherVerificationState state, VerificationTask task) => switch (task.key) {
        // Isolated, so a number starting with + keeps its order inside Arabic text.
        'phone' => '\u2066${state.phone ?? ''}\u2069',
        'id_document' => 'أُرسلت: ${state.idTypes[state.idType] ?? 'الوثيقة'}',
        'kind' => state.kindLabel ?? 'تم',
        'proof' => 'أُرسلت: ${state.proofTypes[state.proofType] ?? 'الوثيقة'}',
        _ => 'تم',
      };

  VoidCallback? _action(BuildContext context, TeacherVerificationState state, VerificationTask task) => switch (task.key) {
        'phone' => () => _open(context, _phoneSheet(state), 'حُفظ رقمك.'),
        'id_document' => state.canChangeId ? () => _open(context, _idSheet(state), 'وصلت بطاقتك.') : null,
        'kind' => () => _open(context, _kindSheet(state), 'حُفظ اختيارك.'),
        'proof' => () => _open(context, _proofSheet(state), 'وصلت وثيقتك.'),
        'profile' => task.done ? null : onOpenProfile,
        'cohort' => task.done ? null : onOpenCohorts,
        _ => null,
      };

  Future<void> _open(BuildContext context, VerificationTaskSheet sheet, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    final wasPending = controller.state?.isPending ?? false;
    if (!await sheet.show(context)) return;
    final sentNow = !wasPending && (controller.state?.isPending ?? false);
    messenger.showSnackBar(SnackBar(content: Text(sentNow ? '$done اكتمل ملفك، وستراجعه الإدارة.' : done)));
  }

  VerificationTaskSheet _phoneSheet(TeacherVerificationState state) => VerificationTaskSheet(
        title: 'رقم هاتفك',
        intro: 'تتصل بك الإدارة عند الحاجة فقط. لا يظهر للتلاميذ ولا للأولياء.',
        textLabel: 'مثال: 0550123456',
        initialText: state.phone ?? '',
        keyboard: TextInputType.phone,
        check: (_, text) => text.isEmpty ? 'اكتب رقم هاتفك.' : null,
        onSend: (_, text, __) => controller.savePhone(text),
      );

  VerificationTaskSheet _idSheet(TeacherVerificationState state) => VerificationTaskSheet(
        title: 'صورة بطاقة هويتك',
        intro: 'اختر الوثيقة ثم صوّرها كاملة وواضحة. تراها الإدارة فقط للتأكد من هويتك.',
        choices: state.idTypes,
        initialChoice: state.idType ?? state.idTypes.keys.firstOrNull,
        needsDocument: true,
        sendLabel: 'إرسال للإدارة',
        picker: picker,
        check: (choice, _) => choice == null ? 'اختر نوع الوثيقة.' : null,
        onSend: (choice, _, document) => controller.sendDocument('id', choice!, document!.bytes, document.name),
      );

  VerificationTaskSheet _kindSheet(TeacherVerificationState state) => VerificationTaskSheet(
        title: 'عرّفنا بنفسك',
        intro: 'اختر ما يناسبك. لا يُشترط أن تكون أستاذاً مرسّماً، وكل الاختيارات مقبولة.',
        choices: state.kinds,
        initialChoice: state.kind,
        textLabel: 'تفاصيل إن أردت (مثال: 5 سنوات خبرة)',
        initialText: state.kindDetails ?? '',
        check: (choice, text) => choice == null
            ? 'اختر ما يناسبك من القائمة.'
            : choice == 'other' && text.isEmpty
                ? 'اكتب لنا من أنت في جملة قصيرة.'
                : null,
        onSend: (choice, text, _) => controller.saveKind(choice!, text),
      );

  VerificationTaskSheet _proofSheet(TeacherVerificationState state) => VerificationTaskSheet(
        title: 'شهادة أو وثيقة',
        intro: 'أضفها إن كانت عندك. ليست شرطاً للتوثيق، وتراها الإدارة فقط.',
        choices: state.proofTypes,
        initialChoice: state.proofType,
        needsDocument: true,
        sendLabel: 'إرسال',
        picker: picker,
        check: (choice, _) => choice == null ? 'اختر نوع الوثيقة.' : null,
        onSend: (choice, _, document) => controller.sendDocument('proof', choice!, document!.bytes, document.name),
      );
}

/// One line on the home tab while something essential is missing; it leads to the card.
class TeacherVerificationReminder extends StatelessWidget {
  final TeacherVerificationController controller;
  final VoidCallback onOpen;

  const TeacherVerificationReminder({super.key, required this.controller, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        if (state == null || state.tasks.isEmpty || !state.needsTeacher) return const SizedBox.shrink();
        final color = TeacherVerificationCard._color(state);
        final missing = state.tasks.where((t) => t.required && !t.done).map((t) => t.title).join(' و');
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Material(
            color: color.withValues(alpha: 0.12),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16), side: BorderSide(color: color.withValues(alpha: 0.4))),
            child: InkWell(
              key: const Key('verification_reminder'),
              borderRadius: BorderRadius.circular(16),
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Row(children: [
                  Icon(Icons.verified_user_outlined, color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(state.isRejected ? 'ملف التوثيق يحتاج إلى تصحيح' : 'وثّق حسابك متى شئت',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                      Text(state.isRejected || missing.isEmpty ? 'اضغط لترى المطلوب.' : 'بقي: $missing',
                          style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: color),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
