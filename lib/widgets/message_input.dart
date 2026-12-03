import 'package:material_ui/material_ui.dart';

import '../media/attachment_sender.dart';
import '../theme/dampchat_theme.dart';

/// Composer at the bottom of a room. Kept separate so later features
/// (attachments, emotes, replies, threads) have one place to grow.
class MessageInput extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onSend;
  final String hint;

  /// Opens a picker of the given kind and sends what's picked. Null hides
  /// the attach button.
  final void Function(AttachmentKind kind)? onAttach;

  const MessageInput({
    required this.controller,
    required this.onSend,
    this.hint = 'Message',
    this.onAttach,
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
          padding: EdgeInsets.only(left: onAttach == null ? 16 : 4, right: 4),
          child: Row(
            children: [
              if (onAttach != null) _AttachButton(onAttach: onAttach!),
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

/// The round "+" at the left of the composer, like Discord's.
class _AttachButton extends StatelessWidget {
  final void Function(AttachmentKind kind) onAttach;

  const _AttachButton({required this.onAttach});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return PopupMenuButton<AttachmentKind>(
      tooltip: 'Attach',
      onSelected: onAttach,
      position: PopupMenuPosition.over,
      offset: const Offset(0, -110),
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: AttachmentKind.media,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.photo_library_outlined),
            title: Text('Photo or video'),
          ),
        ),
        PopupMenuItem(
          value: AttachmentKind.file,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.attach_file),
            title: Text('File'),
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(color: c.muted, shape: BoxShape.circle),
          child: Icon(Icons.add, size: 18, color: c.input),
        ),
      ),
    );
  }
}
