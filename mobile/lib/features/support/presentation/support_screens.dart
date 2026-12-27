import 'dart:async';

import 'package:flutter/material.dart';

import '../data/support_api.dart';
import 'support_widgets.dart';

/// What each kind of account asks about; the keys are the server's.
const Map<String, String> studentSupportReasons = {
  'live': 'لا أستطيع الدخول إلى الحصة المباشرة',
  'payment': 'دفعت ولم يتفعل الاشتراك',
  'recording': 'التسجيل لا يعمل',
  'credits': 'رصيد الحصص غير صحيح',
  'sound': 'مشكلة في الصوت أو السبورة',
  'suggestion': 'اقتراح تحسين',
  'other': 'سؤال آخر',
};

const Map<String, String> teacherSupportReasons = {
  'live': 'مشكلة في البث المباشر',
  'recording': 'مشكلة في التسجيل',
  'credits': 'خطأ في الحضور أو رصيد الحصص',
  'payout': 'المستحقات والسحب',
  'cohorts': 'إعداد الأفواج والباقات',
  'suggestion': 'اقتراح تحسين',
  'other': 'سؤال آخر',
};

/// «رسائلي مع الإدارة»: complaints, questions and reports, with their answers.
class SupportInboxScreen extends StatefulWidget {
  final Map<String, String> reasons;
  final SupportApi? api;

  const SupportInboxScreen({super.key, required this.reasons, this.api});

  static Future<void> open(BuildContext context, {required bool teacher}) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SupportInboxScreen(reasons: teacher ? teacherSupportReasons : studentSupportReasons),
      ));

  @override
  State<SupportInboxScreen> createState() => _SupportInboxScreenState();
}

class _SupportInboxScreenState extends State<SupportInboxScreen> {
  late final SupportApi _api = widget.api ?? SupportApi();
  List<SupportConversation>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await _api.list();
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر تحميل رسائلك. تحقّق من الإنترنت ثم اسحب للأسفل.');
    }
  }

  Future<void> _open(SupportConversation c) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SupportConversationScreen(type: c.type, id: c.id, initial: c.messages.isEmpty ? null : c, api: _api),
    ));
    _load();
  }

  Future<void> _ask() async {
    final created = await SupportFormSheet<SupportConversation>(
      title: 'رسالة إلى الإدارة',
      intro: 'يصلك الرد هنا ومعه إشعار.',
      messageHint: 'اشرح ما حدث: اسم الفوج، وقت الحصة، ورسالة الخطأ إن ظهرت.',
      reasons: widget.reasons,
      onSend: (reason, message, picture) => _api.ask(reason, message, picture: picture),
    ).show(context);
    if (created != null && mounted) await _open(created);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: SupportUi.background,
        appBar: AppBar(
          backgroundColor: SupportUi.sheet,
          foregroundColor: Colors.white,
          title: const Text('رسائلي مع الإدارة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('support_new'),
          onPressed: _ask,
          backgroundColor: SupportUi.cyan,
          foregroundColor: SupportUi.background,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('رسالة جديدة', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: items == null && _error == null
                ? const CircularProgressIndicator(color: SupportUi.cyan)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      children: [
                        if (_error != null) _note(_error!),
                        if (_error == null && items!.isEmpty)
                          _note('لا توجد رسائل. اكتب لنا إن واجهت مشكلة في الحصص أو الدفع أو التسجيلات.'),
                        for (final c in items ?? const <SupportConversation>[]) _tile(c),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 14, height: 1.6)),
      );

  Widget _tile(SupportConversation c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          key: Key('support_${c.type}_${c.id}'),
          tileColor: SupportUi.sheet,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: c.waitingForYou ? SupportUi.amber : Colors.white10),
          ),
          leading: Icon(c.type == 'reports' ? Icons.flag_outlined : (c.orderNumber != null ? Icons.receipt_long_outlined : Icons.support_agent_rounded),
              color: SupportUi.cyan),
          title: Text(c.title, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
          subtitle: Text([c.orderNumber, c.lastMessage].nonNulls.join(' • '),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
          trailing: SupportStatus(c),
          onTap: () => _open(c),
        ),
      );
}

class SupportStatus extends StatelessWidget {
  final SupportConversation conversation;

  const SupportStatus(this.conversation, {super.key});

  @override
  Widget build(BuildContext context) {
    final color = conversation.waitingForYou ? SupportUi.amber : (conversation.isOpen ? SupportUi.cyan : SupportUi.green);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
      child: Text(conversation.statusLabel, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.bold)),
    );
  }
}

/// One conversation, opened from the list, a payment or a notification.
class SupportConversationScreen extends StatefulWidget {
  final String type;
  final int id;
  final SupportConversation? initial;
  final SupportApi? api;

  const SupportConversationScreen({super.key, required this.type, required this.id, this.initial, this.api});

  @override
  State<SupportConversationScreen> createState() => _SupportConversationScreenState();
}

class _SupportConversationScreenState extends State<SupportConversationScreen> {
  late final SupportApi _api = widget.api ?? SupportApi();
  final TextEditingController _text = TextEditingController();
  late SupportConversation? _conversation = widget.initial;
  PickedPicture? _picture;
  bool _sending = false;
  bool _failed = false;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    if (_conversation == null) _load();
    // The answer appears while the conversation is open.
    _refresh = Timer.periodic(const Duration(seconds: 20), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (_sending) return;
    if (!quiet) setState(() => _failed = false);
    try {
      final c = await _api.show(widget.type, widget.id);
      if (mounted && !_sending) setState(() => _conversation = c);
    } catch (_) {
      if (mounted && !quiet) setState(() => _failed = true);
    }
  }

  /// Runs one change and shows the conversation the server answers with.
  Future<bool> _change(Future<SupportConversation> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    try {
      final c = await action();
      if (mounted) setState(() => _conversation = c);
      return true;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(supportErrorMessage(e)), backgroundColor: SupportUi.red));
      return false;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _reply() async {
    final text = _text.text.trim();
    if (text.isEmpty && _picture == null) return;
    final sent = await _change(() => _api.reply(widget.type, widget.id, text, picture: _picture));
    if (sent && mounted) {
      setState(() {
        _text.clear();
        _picture = null;
      });
    }
  }

  Future<void> _pick() async {
    try {
      final picture = await pickSupportPicture();
      if (picture != null && mounted) setState(() => _picture = picture);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر فتح الصور. اسمح للتطبيق بالوصول إليها.')));
      }
    }
  }

  Future<void> _withdraw() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: SupportUi.sheet,
          title: const Text('إغلاق الرسالة؟', style: TextStyle(color: Colors.white, fontSize: 17)),
          content: const Text('اختر هذا إذا حُلّت المشكلة. لن تراجعها الإدارة بعد ذلك.', style: TextStyle(color: Colors.white70)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نعم، حُلّت المشكلة')),
          ],
        ),
      ),
    );
    if (yes == true && mounted) await _change(() => _api.withdraw(widget.id));
  }

  @override
  Widget build(BuildContext context) {
    final c = _conversation;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: SupportUi.background,
        appBar: AppBar(
          backgroundColor: SupportUi.sheet,
          foregroundColor: Colors.white,
          title: Text(c?.title ?? 'رسائلي مع الإدارة', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          actions: [
            if (c != null && c.canWithdraw)
              TextButton(
                key: const Key('support_withdraw'),
                onPressed: _sending ? null : _withdraw,
                child: const Text('حُلّت المشكلة', style: TextStyle(color: SupportUi.cyan, fontSize: 12.5)),
              ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: c == null
                ? (_failed
                    ? TextButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh_rounded, color: SupportUi.cyan),
                        label: const Text('تعذّر فتح الرسالة. أعد المحاولة', style: TextStyle(color: SupportUi.cyan)),
                      )
                    : const CircularProgressIndicator(color: SupportUi.cyan))
                : Column(children: [
                    Expanded(
                      child: ListView(
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (!c.isOpen) _outcome(c),
                          for (final m in c.messages.reversed) _bubble(m),
                          _facts(c),
                        ],
                      ),
                    ),
                    if (c.isOpen) _composer(),
                  ]),
          ),
        ),
      ),
    );
  }

  Widget _facts(SupportConversation c) {
    final lines = [
      if (c.orderTitle?.isNotEmpty ?? false) c.orderTitle!,
      if (c.orderNumber != null) 'رقم الوصل: ${c.orderNumber}',
      if (c.orderAmount != null) 'المبلغ: ${c.orderAmount!.toStringAsFixed(0)} دج',
      if (c.reportedText != null) 'الرسالة المُبلَّغ عنها: «${c.reportedText}»',
      if (c.details != null) c.details!,
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: SupportUi.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SupportStatus(c),
        for (final line in lines)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(line, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4))),
      ]),
    );
  }

  Widget _outcome(SupportConversation c) {
    final lines = [
      if (c.decisionNote != null) c.decisionNote!,
      if (c.addedDays > 0) 'أُضيف إلى اشتراكك ${c.addedDays} يوم تعويضاً عن الوقت الضائع.',
      if (c.addedSessions > 0) 'أُضيف إلى رصيدك ${c.addedSessions} حصة.',
      if (c.refundAmount != null)
        'أُرجع إليك ${c.refundAmount!.toStringAsFixed(0)} دج${c.refundReference == null ? '' : '، رقم العملية: ${c.refundReference}'}.',
    ];
    return Container(
      key: const Key('support_outcome'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SupportUi.green.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SupportUi.green.withValues(alpha: 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c.statusLabel, style: const TextStyle(color: Color(0xFF6EE7B7), fontSize: 14, fontWeight: FontWeight.bold)),
        for (final line in lines)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(line, style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.5))),
      ]),
    );
  }

  Widget _bubble(SupportMessage m) => Align(
        alignment: m.fromStaff ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          constraints: const BoxConstraints(maxWidth: 320),
          decoration: BoxDecoration(
            color: m.fromStaff ? const Color(0xFF2E1065) : const Color(0xFF1E3A8A),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(m.fromStaff ? 'الإدارة' : 'أنت',
                style: TextStyle(color: m.fromStaff ? SupportUi.amber : SupportUi.cyan, fontSize: 12, fontWeight: FontWeight.bold)),
            if (m.imageUrl != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: InkWell(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => GestureDetector(onTap: () => Navigator.pop(ctx), child: InteractiveViewer(child: Image.network(m.imageUrl!))),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(m.imageUrl!,
                        height: 180,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Text('تعذّر عرض الصورة', style: TextStyle(color: Colors.white54, fontSize: 12.5))),
                  ),
                ),
              ),
            if (m.body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: SelectableText(m.body, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.5)),
              ),
            const SizedBox(height: 4),
            Text(SupportUi.date(m.createdAt), style: const TextStyle(color: Colors.white38, fontSize: 11)),
          ]),
        ),
      );

  Widget _composer() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_picture != null) PictureChoice(picture: _picture, onPick: null, onRemove: () => setState(() => _picture = null)),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              IconButton(
                tooltip: 'أرفق صورة',
                onPressed: _sending ? null : _pick,
                icon: const Icon(Icons.add_photo_alternate_outlined, color: SupportUi.cyan),
              ),
              Expanded(
                child: TextField(
                  key: const Key('support_reply'),
                  controller: _text,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  style: const TextStyle(color: Colors.white, fontSize: 14.5),
                  decoration: SupportUi.field('اكتب رسالة…'),
                ),
              ),
              IconButton(
                key: const Key('support_reply_send'),
                tooltip: 'إرسال',
                onPressed: _sending ? null : _reply,
                icon: _sending
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: SupportUi.cyan))
                    : const Icon(Icons.send_rounded, color: SupportUi.cyan),
              ),
            ]),
          ]),
        ),
      );
}
