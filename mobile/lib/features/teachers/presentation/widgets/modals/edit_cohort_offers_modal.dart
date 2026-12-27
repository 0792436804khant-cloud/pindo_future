import 'package:flutter/material.dart';

import '../../../../../core/errors/exceptions.dart';
import '../../../../cohorts/presentation/widgets/cohort_offers_editor.dart';
import '../../../data/models/teacher_dashboard_model.dart';

/// The teacher changes what an open cohort sells and at what price.
class EditCohortOffersModal extends StatefulWidget {
  final TeacherCohortItem cohort;
  final Future<void> Function(int cohortId, Map<String, dynamic> payload) onSave;

  const EditCohortOffersModal({super.key, required this.cohort, required this.onSave});

  static Future<void> show(
    BuildContext context, {
    required TeacherCohortItem cohort,
    required Future<void> Function(int cohortId, Map<String, dynamic> payload) onSave,
  }) =>
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF0F172A),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => EditCohortOffersModal(cohort: cohort, onSave: onSave),
      );

  @override
  State<EditCohortOffersModal> createState() => _EditCohortOffersModalState();
}

class _EditCohortOffersModalState extends State<EditCohortOffersModal> {
  late final _offers = CohortOffersController(
    offers: widget.cohort.offers,
    extraIsPaid: widget.cohort.extraSessionsIsPaid,
    extraPriceDzd: widget.cohort.extraSessionPriceDzd.round(),
  );
  bool _saving = false;
  String? _failure;

  @override
  void dispose() {
    _offers.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_offers.error != null || _offers.extraError != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _saving = true;
      _failure = null;
    });
    try {
      await widget.onSave(widget.cohort.id, {..._offers.toPayload(), ..._offers.extraPayload()});
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(
        content: Text(_offers.someFree ? 'تم الحفظ. العرض المجاني يُفتح للتلاميذ بموافقة الإدارة.' : 'تم حفظ العروض والأسعار.',
            textDirection: TextDirection.rtl),
        backgroundColor: const Color(0xFF10B981),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failure = e is ServerException ? e.message : 'تعذر الحفظ. تأكد من الإنترنت ثم حاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('العروض والأسعار',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                Text(widget.cohort.name, style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
                const SizedBox(height: 14),
                CohortOffersEditor(controller: _offers, withExtraSessions: true),
                const SizedBox(height: 8),
                const Text(
                  'المشتركون الحاليون لا يتغير عليهم شيء حتى التجديد. ومن رأى السعر القديم ودفعه يُقبل منه خلال 3 أيام.',
                  style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.5),
                ),
                if (_failure != null) ...[
                  const SizedBox(height: 8),
                  Text(_failure!, style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12.5)),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  key: const Key('offers_save'),
                  onPressed: _saving ? null : _save,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
