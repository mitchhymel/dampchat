import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/formatted_body.dart';
import '../media/message_media.dart';
import '../rooms/member_colors.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/side_panel.dart';
import '../widgets/mxc_avatar.dart';
import 'message_text.dart';
import '../widgets/hover_ink.dart';

/// Pins [event] to its room (`m.room.pinned_events`), or unpins it.
Future<void> togglePinned(BuildContext context, Event event) async {
  final messenger = ScaffoldMessenger.of(context);
  final room = event.room;
  final ids = [...room.pinnedEventIds];
  final pinning = !ids.remove(event.eventId);
  if (pinning) ids.add(event.eventId);
  try {
    await room.setPinnedEvents(ids);
    messenger.showSnackBar(
      SnackBar(content: Text(pinning ? 'Message pinned' : 'Message unpinned')),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't change the pinned messages: $e")),
    );
  }
}

/// The room's pinned messages, newest pin first. Tapping one closes the
/// page and jumps to it in the timeline.
class PinnedMessagesPage extends StatefulWidget {
  final Room room;
  final ValueChanged<String> onJumpTo;

  const PinnedMessagesPage({
    required this.room,
    required this.onJumpTo,
    super.key,
  });

  @override
  State<PinnedMessagesPage> createState() => _PinnedMessagesPageState();
}

class _PinnedMessagesPageState extends State<PinnedMessagesPage> {
  final _events = <String, Future<Event?>>{};

  Room get room => widget.room;

  Future<Event?> _load(String id) => _events.putIfAbsent(
    id,
    () => room.getEventById(id).catchError((Object _) => null),
  );

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: sidePanelAppBar(
        context,
        backgroundColor: c.chat,
        title: const Text('Pinned messages'),
        closeTooltip: 'Close pinned messages',
      ),
      // Rebuild when the pins change.
      body: StreamBuilder(
        stream: room.client.onSync.stream.where(
          (s) => s.rooms?.join?.containsKey(room.id) ?? false,
        ),
        builder: (context, _) {
          final ids = room.pinnedEventIds.reversed.toList();
          if (ids.isEmpty) {
            return Center(
              child: Text(
                'No pinned messages yet.\n'
                'Long-press a message and choose Pin.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted),
              ),
            );
          }
          final canUnpin = room.canChangeStateEvent(
            EventTypes.RoomPinnedEvents,
          );
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: ids.length,
            separatorBuilder: (_, _) =>
                Divider(color: c.selected, height: 1, indent: 72),
            itemBuilder: (context, i) => FutureBuilder<Event?>(
              future: _load(ids[i]),
              builder: (context, snap) => PinnedMessageTile(
                id: ids[i],
                event: snap.data,
                loading: snap.connectionState != ConnectionState.done,
                onTap: snap.data == null
                    ? null
                    : () {
                        // As a panel it stays open while the chat scrolls.
                        if (!SidePanelScope.isPanel(context)) {
                          Navigator.pop(context);
                        }
                        widget.onJumpTo(ids[i]);
                      },
                onUnpin: !canUnpin
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await room.setPinnedEvents(
                            [...room.pinnedEventIds]..remove(ids[i]),
                          );
                        } catch (e) {
                          messenger.showSnackBar(
                            SnackBar(content: Text("Couldn't unpin: $e")),
                          );
                        }
                      },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One pinned message: sender, time and its content (text or media).
class PinnedMessageTile extends StatelessWidget {
  final String id;
  final Event? event;
  final bool loading;
  final VoidCallback? onTap;
  final VoidCallback? onUnpin;

  const PinnedMessageTile({
    super.key,
    required this.id,
    required this.event,
    required this.loading,
    required this.onTap,
    required this.onUnpin,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final event = this.event;
    final Widget body;
    if (event == null) {
      body = Text(
        loading ? 'Loading…' : "This message couldn't be loaded.",
        style: TextStyle(color: c.muted, fontStyle: FontStyle.italic),
      );
    } else if (event.redacted || event.type == EventTypes.Encrypted) {
      body = Text(
        eventSnippet(event),
        style: TextStyle(color: c.muted, fontStyle: FontStyle.italic),
      );
    } else if (isMediaEvent(event)) {
      body = Align(
        alignment: Alignment.centerLeft,
        child: MessageMedia(event: event),
      );
    } else {
      body = FormattedBody(event: event, selectable: false);
    }
    final sender = event?.senderFromMemoryOrFallback;
    final name = sender?.calcDisplayname() ?? '';
    return HoverInk(
      borderRadius: BorderRadius.zero,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 56,
              child: sender == null
                  ? null
                  : Align(
                      alignment: Alignment.topLeft,
                      child: MxcAvatar(
                        client: event!.room.client,
                        mxc: sender.avatarUrl,
                        name: name,
                        size: 40,
                      ),
                    ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (event != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text.rich(
                        TextSpan(
                          children: [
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
                            TextSpan(
                              text:
                                  '  ${MaterialLocalizations.of(context).formatCompactDate(event.originServerTs)}',
                              style: TextStyle(color: c.muted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  body,
                ],
              ),
            ),
            if (onUnpin != null)
              IconButton(
                tooltip: 'Unpin',
                icon: Icon(Icons.push_pin, color: c.muted, size: 20),
                onPressed: onUnpin,
              ),
          ],
        ),
      ),
    );
  }
}
