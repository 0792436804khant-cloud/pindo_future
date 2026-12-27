import 'package:flutter/material.dart';

/// Shared look of the free-cohort sheets.
class FreeUi {
  static const green = Color(0xFF34D399);
  static const amber = Color(0xFFFBBF24);
  static const red = Color(0xFFFCA5A5);
  static const surface = Color(0xFF0F172A);
  static const body = TextStyle(color: Colors.white70, fontSize: 13, height: 1.5);

  static Future<T?> sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: child),
            ),
          ),
        ),
      );

  static Widget title(BuildContext context, String title, {String? subtitle}) => Row(children: [
        const Icon(Icons.volunteer_activism_rounded, color: green),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
            if (subtitle != null) Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
          ]),
        ),
        IconButton(
          tooltip: 'إغلاق',
          icon: const Icon(Icons.close, color: Colors.white60),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ]);

  static Widget note(String text, Color color, {IconData icon = Icons.info_outline_rounded, Key? key}) => Container(
        key: key,
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5))),
        ]),
      );

  static InputDecoration field(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.06),
        counterStyle: const TextStyle(color: Colors.white38),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  static void toast(ScaffoldMessengerState messenger, String text, {bool failed = false}) =>
      messenger.showSnackBar(SnackBar(
        content: Text(text, textDirection: TextDirection.rtl),
        backgroundColor: failed ? const Color(0xFFB91C1C) : const Color(0xFF047857),
      ));

  /// An optional text; null when cancelled, empty when nothing was written.
  static Future<String?> askText(BuildContext context,
          {required String title, required String hint, required String action, int maxLength = 300}) =>
      showDialog<String>(
        context: context,
        builder: (_) => _TextDialog(title: title, hint: hint, action: action, maxLength: maxLength),
      );
}

class _TextDialog extends StatefulWidget {
  final String title;
  final String hint;
  final String action;
  final int maxLength;

  const _TextDialog({required this.title, required this.hint, required this.action, required this.maxLength});

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          title: Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 17)),
          content: TextField(
            key: const Key('free_dialog_text'),
            controller: _text,
            maxLines: 3,
            maxLength: widget.maxLength,
            style: const TextStyle(color: Colors.white),
            decoration: FreeUi.field(widget.hint),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
            FilledButton(
              key: const Key('free_dialog_ok'),
              onPressed: () => Navigator.of(context).pop(_text.text.trim()),
              child: Text(widget.action),
            ),
          ],
        ),
      );
}
