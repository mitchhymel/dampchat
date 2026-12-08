import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../home/room_preview.dart';
import '../messages/message_text.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'inbox.dart';
import 'inbox_match.dart';
import '../widgets/hover_ink.dart';

/// Width of the inbox panel beside the chat on wide layouts.
const inboxPanelWidth = 380.0;

/// Opens the inbox full screen (phones, narrower windows). Returns the item
/// the user tapped, if any.
Future<InboxItem?> openInbox(BuildContext context, Client client) =>
    Navigator.of(context).push<InboxItem>(
      MaterialPageRoute(builder: (_) => InboxPage(client: client)),
    );

enum _Filter { all, mentions, replies }

/// Messages that @mention the user or reply to them, newest first, with
/// unread ones marked. As a page, tapping one pops it; as a panel beside the
/// chat ([onOpen] and [onClose] set), it calls [onOpen] and stays.
class InboxPage extends StatefulWidget {
  final Client client;
  final ValueChanged<InboxItem>? onOpen;
  final VoidCallback? onClose;

  const InboxPage({required this.client, this.onOpen, this.onClose, super.key});

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  _Filter _filter = _Filter.all;
  bool _unreadOnly = false;

  Inbox get inbox => Inbox.of(widget.client);
  bool get _isPanel => widget.onClose != null;

  void _open(InboxItem item) {
    inbox.markRead(item);
    final onOpen = widget.onOpen;
    if (onOpen == null) {
      Navigator.of(context).pop(item);
    } else {
      onOpen(item);
    }
  }

  bool _shown(InboxItem item) {
    if (_unreadOnly && inbox.isRead(item)) return false;
    return switch (_filter) {
      _Filter.all => true,
      _Filter.mentions => item.reason == InboxReason.mention,
      _Filter.replies => item.reason != InboxReason.mention,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final items = inbox.items.where(_shown).toList();
        final unread = inbox.unreadCount;
        return Scaffold(
          backgroundColor: c.chat,
          appBar: AppBar(
            backgroundColor: c.sidebar,
            automaticallyImplyLeading: !_isPanel,
            toolbarHeight: _isPanel ? 48 : null,
            titleSpacing: _isPanel ? 16 : 0,
            title: Text(
              unread == 0 ? 'Inbox' : 'Inbox ($unread unread)',
              style: TextStyle(
                color: c.text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Mark all as read',
                icon: const Icon(Icons.done_all),
                onPressed: unread == 0 ? null : inbox.markAllRead,
              ),
              if (_isPanel)
                IconButton(
                  tooltip: 'Close inbox',
                  icon: const Icon(Icons.keyboard_double_arrow_right),
                  onPressed: widget.onClose,
                ),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FilterBar(
                filter: _filter,
                unreadOnly: _unreadOnly,
                onFilter: (f) => setState(() => _filter = f),
                onUnreadOnly: (v) => setState(() => _unreadOnly = v),
              ),
              Divider(height: 1, color: c.divider),
              Expanded(
                child: ListView.builder(
                  itemCount: items.length + 2,
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return _Status(inbox: inbox, shown: items.length);
                    }
                    if (i == items.length + 1) return _Footer(inbox: inbox);
                    final item = items[i - 1];
                    return _InboxTile(
                      key: ValueKey(item.eventId),
                      item: item,
                      read: inbox.isRead(item),
                      onTap: () => _open(item),
                      onToggleRead: () => inbox.isRead(item)
                          ? inbox.markUnread(item)
                          : inbox.markRead(item),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FilterBar extends StatelessWidget {
  final _Filter filter;
  final bool unreadOnly;
  final ValueChanged<_Filter> onFilter;
  final ValueChanged<bool> onUnreadOnly;

  const _FilterBar({
    required this.filter,
    required this.unreadOnly,
    required this.onFilter,
    required this.onUnreadOnly,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    Widget choice(_Filter f, String label) => ChoiceChip(
      mouseCursor: clickCursor,
      label: Text(label),
      selected: filter == f,
      showCheckmark: false,
      onSelected: (_) => onFilter(f),
    );
    return Container(
      color: c.sidebar,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          choice(_Filter.all, 'All'),
          choice(_Filter.mentions, 'Mentions'),
          choice(_Filter.replies, 'Replies'),
          FilterChip(
            mouseCursor: clickCursor,
            label: const Text('Unread only'),
            selected: unreadOnly,
            onSelected: onUnreadOnly,
          ),
        ],
      ),
    );
  }
}

/// How many items, and what's still loading.
class _Status extends StatelessWidget {
  final Inbox inbox;
  final int shown;

  const _Status({required this.inbox, required this.shown});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final loading = inbox.loading;
    final String text;
    if (shown == 0 && !loading) {
      text = inbox.items.isEmpty
          ? 'Nothing here yet. When someone @mentions you or replies to one '
                'of your messages, it shows up here.'
          : 'Nothing matches these filters.';
    } else if (loading) {
      text = inbox.historyLoading
          ? 'Looking further back: ${inbox.historyDone} of '
                '${inbox.historyTotal} rooms'
          : 'Checking your rooms…';
    } else {
      return const SizedBox(height: 4);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: TextStyle(color: c.muted, fontSize: 13)),
          ),
          if (loading)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }
}

/// "Look further back", and how far it has looked.
class _Footer extends StatelessWidget {
  final Inbox inbox;

  const _Footer({required this.inbox});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    if (!inbox.canLoadMore) return const SizedBox(height: 24);
    final until = inbox.searchedBackTo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        children: [
          Text(
            until == null
                ? 'Shows what this device has, plus recent notifications '
                      'from your server.'
                : 'Looked back to '
                      '${MaterialLocalizations.of(context).formatMediumDate(until)}.',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
          TextButton.icon(
            icon: const Icon(Icons.history),
            onPressed: inbox.loadMore,
            label: const Text('Look further back'),
          ),
        ],
      ),
    );
  }
}

class _InboxTile extends StatelessWidget {
  final InboxItem item;
  final bool read;
  final VoidCallback onTap;
  final VoidCallback onToggleRead;

  const _InboxTile({
    required this.item,
    required this.read,
    required this.onTap,
    required this.onToggleRead,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final event = item.event;
    final room = item.room;
    final client = room.client;
    final sender = event.senderFromMemoryOrFallback;
    final name = sender.calcDisplayname();
    final text = (item.editedBody ?? eventSnippet(event)).replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final (icon, what) = switch (item.reason) {
      InboxReason.mention => (Icons.alternate_email, 'mentioned you'),
      InboxReason.reply => (Icons.reply, 'replied to you'),
      InboxReason.threadReply => (
        Icons.forum_outlined,
        'replied in your thread',
      ),
    };
    return Material(
      color: read ? Colors.transparent : c.accent.withValues(alpha: 0.07),
      child: InkWell(
        mouseCursor: clickCursor,
        onTap: onTap,
        onLongPress: onToggleRead,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  MxcAvatar(
                    client: client,
                    mxc: sender.avatarUrl,
                    name: name,
                    size: 36,
                  ),
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: c.chat,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 13, color: c.accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: name,
                                  style: TextStyle(
                                    color: read ? c.muted : c.text,
                                    fontWeight: read
                                        ? FontWeight.w600
                                        : FontWeight.w800,
                                  ),
                                ),
                                TextSpan(
                                  text: ' $what',
                                  style: TextStyle(
                                    color: read ? c.muted : c.text,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatRoomTimestamp(context, event.originServerTs),
                          style: TextStyle(
                            color: read ? c.muted : c.accent,
                            fontSize: 12,
                            fontWeight: read
                                ? FontWeight.w400
                                : FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      item.threadRootId == null
                          ? room.getLocalizedDisplayname()
                          : '${room.getLocalizedDisplayname()} · thread',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      text,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: read ? c.muted : c.text,
                        fontSize: 14,
                        fontWeight: read ? FontWeight.w400 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: read ? 'Mark as unread' : 'Mark as read',
                visualDensity: VisualDensity.compact,
                onPressed: onToggleRead,
                icon: read
                    ? Icon(Icons.circle_outlined, size: 12, color: c.divider)
                    : Icon(Icons.circle, size: 12, color: c.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The inbox button: an inbox icon with the unread count.
class InboxButton extends StatelessWidget {
  final Client client;
  final VoidCallback onPressed;
  final double size;

  const InboxButton({
    required this.client,
    required this.onPressed,
    this.size = 22,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final inbox = Inbox.of(client);
    return ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final n = inbox.unreadCount;
        return IconButton(
          tooltip: n == 0 ? 'Inbox' : 'Inbox: $n unread',
          onPressed: onPressed,
          icon: Badge(
            isLabelVisible: n > 0,
            backgroundColor: c.danger,
            label: Text(n > 99 ? '99+' : '$n'),
            child: Icon(Icons.inbox_outlined, color: c.muted, size: size),
          ),
        );
      },
    );
  }
}
