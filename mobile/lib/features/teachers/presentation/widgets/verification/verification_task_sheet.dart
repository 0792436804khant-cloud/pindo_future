import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../institutions/data/institution_remote_datasource.dart' show institutionErrorMessage;
import '../../../../support/presentation/support_widgets.dart' show SupportUi;

class PickedDocument {
  final Uint8List bytes;
  final String name;

  const PickedDocument(this.bytes, this.name);

  bool get isPdf => name.toLowerCase().endsWith('.pdf');
}

enum DocumentSource { camera, gallery, pdf }

typedef DocumentPicker = Future<PickedDocument?> Function(DocumentSource source);

/// Pictures are made small enough for a weak connection but stay readable.
Future<PickedDocument?> pickDocument(DocumentSource source) async {
  if (source == DocumentSource.pdf) {
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], withData: true);
    final file = picked?.files.firstOrNull;
    return file?.bytes == null ? null : PickedDocument(file!.bytes!, file.name);
  }
  final picked = await ImagePicker().pickImage(
      source: source == DocumentSource.camera ? ImageSource.camera : ImageSource.gallery, imageQuality: 88, maxWidth: 2000);
  if (picked == null) return null;
  return PickedDocument(await picked.readAsBytes(), picked.name.contains('.') ? picked.name : 'document.jpg');
}

/// One verification step: choices, a line of text, a document, or some of them.
/// Closes with true once [onSend] succeeded; a failure stays on the sheet and keeps what was entered.
class VerificationTaskSheet extends StatefulWidget {
  final String title;
  final String intro;
  final Map<String, String> choices;
  final String? initialChoice;
  final String? textLabel;
  final String initialText;
  final TextInputType? keyboard;
  final bool needsDocument;
  final String sendLabel;

  /// What is missing, in words, or null when it can be sent.
  final String? Function(String? choice, String text) check;
  final Future<void> Function(String? choice, String text, PickedDocument? document) onSend;
  final DocumentPicker picker;

  const VerificationTaskSheet({
    super.key,
    required this.title,
    required this.intro,
    this.choices = const {},
    this.initialChoice,
    this.textLabel,
    this.initialText = '',
    this.keyboard,
    this.needsDocument = false,
    this.sendLabel = 'حفظ',
    required this.check,
    required this.onSend,
    this.picker = pickDocument,
  });

  Future<bool> show(BuildContext context) async =>
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: SupportUi.sheet,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => this,
      ) ==
      true;

  @override
  State<VerificationTaskSheet> createState() => _VerificationTaskSheetState();
}

class _VerificationTaskSheetState extends State<VerificationTaskSheet> {
  late final TextEditingController _text = TextEditingController(text: widget.initialText);
  late String? _choice = widget.choices.containsKey(widget.initialChoice) ? widget.initialChoice : null;
  PickedDocument? _document;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick(DocumentSource source) async {
    try {
      final picked = await widget.picker(source);
      if (picked == null || !mounted) return;
      setState(() {
        final tooBig = picked.bytes.length > 8 * 1024 * 1024;
        _error = tooBig ? 'حجم الملف أكبر من 8 ميغابايت.' : null;
        if (!tooBig) _document = picked;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = source == DocumentSource.camera
            ? 'تعذّر فتح الكاميرا. اسمح بها أو اختر صورة من هاتفك.'
            : 'تعذّر فتح الملف. اسمح للتطبيق بالوصول إلى صورك.');
      }
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    final missing =
        widget.check(_choice, text) ?? (widget.needsDocument && _document == null ? 'أضف صورة الوثيقة أولاً.' : null);
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onSend(_choice, text, _document);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = institutionErrorMessage(e);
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
            Expanded(
                child: Text(widget.title,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold))),
            IconButton(
              tooltip: 'إغلاق',
              icon: const Icon(Icons.close_rounded, color: Colors.white60),
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ]),
          Text(widget.intro, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.5)),
          const SizedBox(height: 14),
          if (widget.choices.isNotEmpty) ...[
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final MapEntry(:key, :value) in widget.choices.entries) _choiceChip(key, value),
            ]),
            const SizedBox(height: 14),
          ],
          if (widget.textLabel != null) ...[
            TextField(
              key: const Key('verification_text'),
              controller: _text,
              enabled: !_sending,
              keyboardType: widget.keyboard,
              textDirection: widget.keyboard == TextInputType.phone ? TextDirection.ltr : null,
              maxLength: 200,
              style: const TextStyle(color: Colors.white),
              decoration: SupportUi.field(widget.textLabel!),
            ),
            const SizedBox(height: 14),
          ],
          if (widget.needsDocument) ..._documentPart(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(_error!, key: const Key('verification_error'), style: const TextStyle(color: SupportUi.red, fontSize: 13)),
            ),
          ElevatedButton(
            key: const Key('verification_send'),
            onPressed: _sending ? null : _send,
            style: ElevatedButton.styleFrom(
              backgroundColor: SupportUi.cyan,
              foregroundColor: Colors.black,
              disabledBackgroundColor: SupportUi.card,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: _sending
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: SupportUi.cyan))
                : Text(widget.sendLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ),
        ]),
      ),
    );
  }

  Widget _choiceChip(String key, String label) {
    final selected = _choice == key;
    return Material(
      color: selected ? SupportUi.cyan.withValues(alpha: 0.18) : SupportUi.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? SupportUi.cyan : Colors.white12),
      ),
      child: InkWell(
        key: Key('verification_choice_$key'),
        borderRadius: BorderRadius.circular(12),
        onTap: _sending ? null : () => setState(() => _choice = key),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Text(label, style: TextStyle(color: selected ? SupportUi.cyan : Colors.white, fontSize: 13)),
        ),
      ),
    );
  }

  List<Widget> _documentPart() {
    final document = _document;
    return [
      if (document != null) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: document.isPdf
              ? Container(
                  color: SupportUi.card,
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    const Icon(Icons.picture_as_pdf_rounded, color: SupportUi.red),
                    const SizedBox(width: 10),
                    Expanded(child: Text(document.name, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white))),
                  ]),
                )
              : Image.memory(document.bytes,
                  key: const Key('verification_preview'),
                  height: 180,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox(height: 60, child: Icon(Icons.image_outlined, color: Colors.white38))),
        ),
        const SizedBox(height: 10),
      ],
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
        _sourceButton(DocumentSource.camera, 'صوّرها الآن', Icons.photo_camera_rounded),
        _sourceButton(DocumentSource.gallery, 'من الصور', Icons.photo_library_rounded),
        _sourceButton(DocumentSource.pdf, 'ملف PDF', Icons.picture_as_pdf_rounded),
      ]),
      const SizedBox(height: 14),
    ];
  }

  Widget _sourceButton(DocumentSource source, String label, IconData icon) => OutlinedButton.icon(
        key: Key('verification_${source.name}'),
        onPressed: _sending ? null : () => _pick(source),
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: SupportUi.cyan,
          side: BorderSide(color: SupportUi.cyan.withValues(alpha: 0.5)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
}
