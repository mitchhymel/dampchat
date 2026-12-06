import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../rooms/member_colors.dart';
import 'message_text.dart';

/// Above the composer while replying: who's being replied to, the start of
/// their message, and a button to cancel.
class ReplyBar extends StatelessWidget {
  final Event event;
  final VoidCallback onCancel;

  const ReplyBar({required this.event, required this.onCancel, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = event.senderFromMemoryOrFallback.calcDisplayname();
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.selected)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 2, 2, 2),
      child: Row(
        children: [
          Icon(Icons.reply, size: 16, color: c.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Replying to '),
                  TextSpan(
                    text: name,
                    style: TextStyle(
                      color: nameColor(
                        context,
                        event.room,
                        event.senderId,
                        name,
                      ),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(text: '  ${eventSnippet(event)}'),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
          IconButton(
            tooltip: 'Cancel reply',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            color: c.muted,
            onPressed: onCancel,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}
