import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';

/// Composer at the bottom of a room. Kept separate so later features
/// (attachments, emotes, replies, threads) have one place to grow.
class MessageInput extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onSend;
  final String hint;

  const MessageInput({
    required this.controller,
    required this.onSend,
    this.hint = 'Message',
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Container(
          decoration: BoxDecoration(
            color: c.input,
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 6,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  style: TextStyle(color: c.text, fontSize: 15),
                  cursorColor: c.accent,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(color: c.muted),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Send',
                icon: Icon(Icons.send_rounded, color: c.muted),
                onPressed: onSend,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
