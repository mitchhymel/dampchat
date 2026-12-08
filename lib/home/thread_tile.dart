import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../messages/message_text.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'room_preview.dart';
import 'space_threads.dart';
import '../widgets/hover_ink.dart';

/// A thread row in a space's room list. Unlike a room row it leads with a
/// thread icon (the room's avatar tucked into its corner), its title is the
/// thread's first message, and an accent line names the room it's in.
class ThreadTile extends StatefulWidget {
  final ListedThread thread;
  final bool compact;
  final VoidCallback onTap;

  const ThreadTile({
    required this.thread,
    required this.onTap,
    this.compact = false,
    super.key,
  });

  @override
  State<ThreadTile> createState() => _ThreadTileState();
}

class _ThreadTileState extends State<ThreadTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final compact = widget.compact;
    final thread = widget.thread;
    final room = thread.room;
    final roomName = room.getLocalizedDisplayname();
    final count = thread.info.count;
    final latest = thread.info.latest;
    final me = room.client.userID;
    final latestSender = latest == null
        ? null
        : latest.senderId == me
        ? 'You'
        : latest.senderFromMemoryOrFallback.calcDisplayname();
    final size = compact ? 48.0 : 52.0;

    return Padding(
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 1)
          : const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Material(
        color: _hover ? c.hover : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          mouseCursor: clickCursor,
          borderRadius: BorderRadius.circular(8),
          onTap: widget.onTap,
          onHover: (h) => setState(() => _hover = h),
          child: Padding(
            padding: compact
                ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
                : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: size,
                  height: size,
                  child: Stack(
                    children: [
                      // The thread mark, a little smaller than a room
                      // avatar so the room's avatar fits on its corner.
                      Positioned(
                        left: 0,
                        top: 0,
                        child: Container(
                          width: size - 8,
                          height: size - 8,
                          decoration: BoxDecoration(
                            color: c.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: c.accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Icon(
                            Icons.forum_outlined,
                            color: c.accent,
                            size: compact ? 20 : 22,
                          ),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: c.sidebar,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: MxcAvatar(
                            client: room.client,
                            mxc: room.avatar,
                            name: roomName,
                            size: 22,
                            radius: room.isDirectChat ? null : 6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: compact ? 12 : 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              eventSnippet(thread.root),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.text,
                                fontWeight: FontWeight.w600,
                                fontSize: compact ? 14.5 : 15,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatRoomTimestamp(context, thread.activity),
                            style: TextStyle(color: c.muted, fontSize: 12),
                          ),
                        ],
                      ),
                      SizedBox(height: compact ? 2 : 3),
                      // Which room the thread is in, and its size.
                      Row(
                        children: [
                          Icon(
                            Icons.subdirectory_arrow_right,
                            size: 14,
                            color: c.accent,
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              roomName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.accent,
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          Text(
                            count == 1 ? '  ·  1 reply' : '  ·  $count replies',
                            style: TextStyle(color: c.muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                      if (!compact && latest != null) ...[
                        const SizedBox(height: 3),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '$latestSender: ',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(
                                text: eventSnippet(thread.info.shown ?? latest),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.muted,
                            fontSize: 13.5,
                            fontStyle: latest.type == EventTypes.Encrypted
                                ? FontStyle.italic
                                : FontStyle.normal,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
