import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:pindo_future_mobile/features/support/presentation/support_widgets.dart';
import '../../domain/entities/classroom_chat_message.dart';
import '../controllers/classroom_controller.dart';

class ClassroomChatPanel extends StatefulWidget {
  final ClassroomController controller;
  final String currentUserName;
  final String currentUserRole;
  final VoidCallback onClose;

  const ClassroomChatPanel({
    super.key,
    required this.controller,
    required this.currentUserName,
    required this.currentUserRole,
    required this.onClose,
  });

  @override
  State<ClassroomChatPanel> createState() => _ClassroomChatPanelState();
}

class _ClassroomChatPanelState extends State<ClassroomChatPanel> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Follows what is written: Arabic from the right, French and English from the left.
  TextDirection get _inputDirection {
    final text = _textController.text;
    return text.trim().isEmpty || Bidi.startsWithRtl(text, false) || !Bidi.hasAnyLtr(text)
        ? TextDirection.rtl
        : TextDirection.ltr;
  }

  void _onInputChanged() {
    if (_inputDirection != _shownDirection) setState(() => _shownDirection = _inputDirection);
  }

  TextDirection _shownDirection = TextDirection.rtl;

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onInputChanged);
  }

  void _sendMessage() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;

    widget.controller.sendChatMessage(
      message: text,
      senderName: widget.currentUserName,
      senderRole: widget.currentUserRole,
    );

    _textController.clear();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.controller.messages;
    final panelWidth = MediaQuery.sizeOf(context).width.clamp(260.0, 340.0);

    return Container(
      width: panelWidth,
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A), // Dark slate canvas
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 15,
            offset: const Offset(-4, 0),
          ),
        ],
        border: const Border(
          left: BorderSide(color: Color(0xFF334155), width: 1),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, panel) => Column(
          children: [
            // 1. Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                border: Border(bottom: BorderSide(color: Color(0xFF334155))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.forum_outlined, color: Color(0xFF38BDF8), size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    'محادثة الحصة',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF334155),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${messages.length}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70, size: 20),
                    onPressed: widget.onClose,
                    tooltip: 'إغلاق المحادثة',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),

            // 2. Message History
            Expanded(
              child: messages.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.chat_bubble_outline, size: 40, color: Colors.grey.shade600),
                            const SizedBox(height: 10),
                            const Text(
                              'لا توجد رسائل بعد',
                              style: TextStyle(color: Colors.white54, fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'اكتب أول رسالة',
                              style: TextStyle(color: Colors.white30, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(12),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final msg = messages[index];
                        return _buildMessageBubble(msg);
                      },
                    ),
            ),

            // 3. Message Input Field
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                border: Border(top: BorderSide(color: Color(0xFF334155))),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('class-chat-input'),
                      controller: _textController,
                      onSubmitted: (_) => _sendMessage(),
                      // Grows with the text, so everything written stays in view. Enter still sends.
                      minLines: 1,
                      maxLines: panel.maxHeight < 320 ? 2 : 5,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.send,
                      textCapitalization: TextCapitalization.sentences,
                      textDirection: _shownDirection,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: 'اكتب سؤالك أو تعليقك...',
                        hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                        filled: true,
                        fillColor: const Color(0xFF0F172A),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: const BorderSide(color: Color(0xFF334155)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: const BorderSide(color: Color(0xFF334155)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: const BorderSide(color: Color(0xFF38BDF8)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: _sendMessage,
                    icon: const Icon(Icons.send_rounded),
                    color: const Color(0xFF38BDF8),
                    tooltip: 'إرسال',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(ClassroomChatMessage msg) {
    final isTeacher = msg.isTeacher;
    final isMe = msg.isMine;

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: isMe
            ? null
            : () => showReportSheet(
                  context,
                  about: '${msg.senderName}: ${msg.message}',
                  // Messages of a live class have no number on the server: they are quoted.
                  contextNote: 'رسالة في محادثة الحصة ${msg.sessionId}، كتبها ${msg.senderName}: «${msg.message}»',
                ),
        child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        constraints: const BoxConstraints(maxWidth: 270),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isMe
              ? const Color(0xFF2563EB) // Primary blue for me
              : (isTeacher ? const Color(0xFF4C1D95) : const Color(0xFF1E293B)), // Purple for teacher, slate for student
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isTeacher ? const Color(0xFF8B5CF6) : const Color(0xFF334155),
            width: isTeacher ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Sender Bar
            if (!isMe)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    msg.senderName,
                    style: TextStyle(
                      color: isTeacher ? const Color(0xFFA78BFA) : const Color(0xFF38BDF8),
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                  if (isTeacher) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B5CF6),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'INSTRUCTOR',
                        style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ],
              ),
            if (!isMe) const SizedBox(height: 3),

            // Message Body
            Text(
              msg.message,
              style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3),
            ),
            const SizedBox(height: 4),

            // Timestamp
            Align(
              alignment: Alignment.bottomRight,
              child: Text(
                '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}',
                style: const TextStyle(color: Colors.white38, fontSize: 9),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
