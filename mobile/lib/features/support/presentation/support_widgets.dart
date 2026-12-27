import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/support_api.dart';

abstract final class SupportUi {
  static const Color background = Color(0xFF070B14);
  static const Color sheet = Color(0xFF0F172A);
  static const Color card = Color(0xFF1E293B);
  static const Color cyan = Color(0xFF00E5FF);
  static const Color green = Color(0xFF10B981);
  static const Color amber = Color(0xFFFBBF24);
  static const Color red = Color(0xFFEF4444);

  static InputDecoration field(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38, fontSize: 13.5),
        hintMaxLines: 3,
        counterText: '',
        filled: true,
        fillColor: card,
        contentPadding: const EdgeInsets.all(14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: cyan, width: 1.4)),
      );

  static String date(DateTime? d) {
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
  }
}

/// Picks a picture small enough to send on a weak connection.
Future<PickedPicture?> pickSupportPicture() async {
  final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
  if (picked == null) return null;
  return PickedPicture(await picked.readAsBytes(), picked.name.contains('.') ? picked.name : 'image.jpg');
}

/// A bottom sheet with one question: a reason to choose, words, and (optionally) a picture.
/// Pops with what [onSend] returned; a failure stays on the sheet and keeps what was written.
class SupportFormSheet<T> extends StatefulWidget {
  final String title;
  final String intro;
  final String messageHint;
  final String sendLabel;

  /// Reason keys and their labels.
  final Map<String, String> reasons;

  /// Fewest letters accepted; 0 makes the words optional.
  final int minLength;
  final bool allowPicture;
  final Widget? header;
  final Future<T> Function(String reason, String message, PickedPicture? picture) onSend;

  const SupportFormSheet({
    super.key,
    required this.title,
    required this.intro,
    required this.messageHint,
    required this.reasons,
    required this.onSend,
    this.sendLabel = 'إرسال',
    this.minLength = 5,
    this.allowPicture = true,
    this.header,
  });

  Future<T?> show(BuildContext context) => showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: SupportUi.sheet,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => this,
      );

  @override
  State<SupportFormSheet<T>> createState() => _SupportFormSheetState<T>();
}

class _SupportFormSheetState<T> extends State<SupportFormSheet<T>> {
  final TextEditingController _message = TextEditingController();
  late String? _reason = widget.reasons.length == 1 ? widget.reasons.keys.first : null;
  PickedPicture? _picture;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final picture = await pickSupportPicture();
      if (picture != null && mounted) setState(() => _picture = picture);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر فتح الصور. اسمح للتطبيق بالوصول إليها.');
    }
  }

  Future<void> _send() async {
    final text = _message.text.trim();
    final reason = _reason;
    if (reason == null || text.length < widget.minLength) {
      setState(() => _error = reason == null ? 'اختر السبب أولاً.' : 'اشرح ما حدث بجملة واضحة.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await widget.onSend(reason, text, _picture);
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = supportErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(child: Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold))),
            IconButton(
              tooltip: 'إغلاق',
              icon: const Icon(Icons.close_rounded, color: Colors.white60),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ]),
          Text(widget.intro, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.5)),
          const SizedBox(height: 12),
          if (widget.header != null) ...[widget.header!, const SizedBox(height: 12)],
          for (final MapEntry(:key, :value) in widget.reasons.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: _reason == key ? SupportUi.cyan.withValues(alpha: 0.14) : SupportUi.card,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  key: Key('support_reason_$key'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: _sending ? null : () => setState(() => _reason = key),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    child: Row(children: [
                      Icon(_reason == key ? Icons.radio_button_checked : Icons.radio_button_off,
                          color: _reason == key ? SupportUi.cyan : Colors.white38, size: 20),
                      const SizedBox(width: 10),
                      Expanded(child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 13.5))),
                    ]),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('support_message'),
            controller: _message,
            enabled: !_sending,
            minLines: 3,
            maxLines: 6,
            maxLength: 2000,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: SupportUi.field(widget.messageHint),
          ),
          if (widget.allowPicture) ...[
            const SizedBox(height: 8),
            PictureChoice(picture: _picture, onPick: _sending ? null : _pick, onRemove: () => setState(() => _picture = null)),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_error!, key: const Key('support_error'), style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 13.5)),
            ),
          const SizedBox(height: 14),
          ElevatedButton(
            key: const Key('support_send'),
            onPressed: _sending ? null : _send,
            style: ElevatedButton.styleFrom(
              backgroundColor: SupportUi.cyan,
              foregroundColor: SupportUi.background,
              disabledBackgroundColor: Colors.white12,
              disabledForegroundColor: Colors.white60,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(_sending ? 'جاري الإرسال…' : widget.sendLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
          ),
        ]),
      ),
    );
  }
}

class PictureChoice extends StatelessWidget {
  final PickedPicture? picture;
  final VoidCallback? onPick;
  final VoidCallback onRemove;

  const PictureChoice({super.key, required this.picture, required this.onPick, required this.onRemove});

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: picture == null
            ? TextButton.icon(
                key: const Key('support_picture'),
                onPressed: onPick,
                icon: const Icon(Icons.add_photo_alternate_outlined, color: SupportUi.cyan, size: 20),
                label: const Text('أرفق صورة (اختياري)', style: TextStyle(color: SupportUi.cyan, fontSize: 13)),
              )
            : InputChip(
                avatar: const Icon(Icons.image_outlined, color: Colors.white70, size: 18),
                label: const Text('صورة مرفقة', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                backgroundColor: SupportUi.card,
                deleteIconColor: Colors.white70,
                onDeleted: onRemove,
              ),
      );
}

/// Reports a person or a message. The confirmation is shown only once the server has it.
Future<void> showReportSheet(
  BuildContext context, {
  SupportApi? api,
  int? cohortChatMessageId,
  int? reportedUserId,

  /// The message or person being reported, shown above the reasons.
  String? about,

  /// Added to what the user writes when the server cannot find the message by itself.
  String contextNote = '',
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmation = await SupportFormSheet<String>(
    title: 'إبلاغ الإدارة',
    intro: 'لا يعرف أحد أنك أبلغت. نراجع البلاغ خلال 24 ساعة ونخبرك بالنتيجة.',
    messageHint: 'تفاصيل تساعدنا (اختياري)',
    sendLabel: 'إرسال البلاغ',
    minLength: 0,
    allowPicture: false,
    header: about == null
        ? null
        : Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: SupportUi.card, borderRadius: BorderRadius.circular(12)),
            child: Text(about, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ),
    reasons: const {
      'harassment': 'إهانة أو تنمّر أو تهديد',
      'inappropriate_content': 'محتوى غير لائق',
      'hate_speech': 'كراهية أو تمييز',
      'spam': 'إزعاج أو احتيال',
      'other': 'سبب آخر',
    },
    onSend: (reason, message, _) => (api ?? SupportApi()).report(
      reason: reason,
      details: [contextNote, message].where((t) => t.isNotEmpty).join('\n'),
      cohortChatMessageId: cohortChatMessageId,
      reportedUserId: reportedUserId,
    ),
  ).show(context);
  if (confirmation != null) {
    messenger.showSnackBar(SnackBar(content: Text(confirmation), backgroundColor: SupportUi.green));
  }
}
