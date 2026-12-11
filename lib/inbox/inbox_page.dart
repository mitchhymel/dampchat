import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../home/room_preview.dart';
import '../messages/message_text.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'inbox.dart';
import 'inbox_match.dart';
import 'saved_messages.dart';
import '../widgets/hover_ink.dart';
import '../widgets/timed_snack_bar.dart';

/// Width of the inbox panel beside the chat on wide layouts.
const inboxPanelWidth = 380.0;

/// A message to open from the inbox: its room, scrolled to it, or its
/// thread.
typedef InboxTarget = ({String roomId, String eventId, String? threadRootId});

/// Opens the inbox full screen (phones, narrower windows). Returns the
/// message the user tapped, if any.
Future<InboxTarget?> openInbox(BuildContext context, Client client) =>
    Navigator.of(context).push<InboxTarget>(
      MaterialPageRoute(builder: (_) => InboxPage(client: client)),
    );

/// The inbox's two lists.
enum InboxTab { activity, saved }

enum _Filter { all, mentions, replies }

/// Two lists: messages that @mention the user or reply to them, newest
/// first, with unread ones marked; and messages the user saved for later.
/// As a page, tapping one pops it; as a panel beside the chat ([onOpen] and
/// [onClose] set), it calls [onOpen] and stays.
class InboxPage extends StatefulWidget {
  final Client client;
  final ValueChanged<InboxTarget>? onOpen;
  final VoidCallback? onClose;

  /// The list showing. Kept between openings; set it before opening the
  /// inbox to open it on a list.
  static final tab = ValueNotifier(InboxTab.activity);

  const InboxPage({required this.client, this.onOpen, this.onClose, super.key});

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage>
    with SingleTickerProviderStateMixin {
  _Filter _filter = _Filter.all;
  bool _unreadOnly = false;
  late final TabController _tabs = TabController(
    length: InboxTab.values.length,
    vsync: this,
    initialIndex: InboxPage.tab.value.index,
  );

  Inbox get inbox => Inbox.of(widget.client);
  SavedMessages get saved => SavedMessages.of(widget.client);
  bool get _isPanel => widget.onClose != null;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_tabChanged);
    InboxPage.tab.addListener(_tabAsked);
  }

  @override
  void dispose() {
    InboxPage.tab.removeListener(_tabAsked);
    _tabs.dispose();
    super.dispose();
  }

  void _tabChanged() {
    InboxPage.tab.value = InboxTab.values[_tabs.index];
    setState(() {});
  }

  void _tabAsked() {
    final i = InboxPage.tab.value.index;
    if (_tabs.index != i) _tabs.animateTo(i);
  }

  void _openTarget(InboxTarget target) {
    final onOpen = widget.onOpen;
    if (onOpen == null) {
      Navigator.of(context).pop(target);
    } else {
      onOpen(target);
    }
  }

  void _open(InboxItem item) {
    inbox.markRead(item);
    _openTarget((
      roomId: item.room.id,
      eventId: item.eventId,
      threadRootId: item.threadRootId,
    ));
  }

  void _openSaved(SavedMessage m) => _openTarget((
    roomId: m.roomId,
    eventId: m.eventId,
    threadRootId: m.threadRootId,
  ));

  Future<void> _done(SavedMessage m) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final removed = await saved.remove(m.eventId);
      if (removed == null) return;
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          timedSnackBar(
            content: const Text('Done: removed from saved'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => saved.restore(removed).ignore(),
            ),
          ),
        );
    } catch (e) {
      messenger?.showSnackBar(
        timedSnackBar(content: Text("Couldn't update your saved messages: $e")),
      );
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
      listenable: Listenable.merge([inbox, saved]),
      builder: (context, _) {
        final items = inbox.items.where(_shown).toList();
        final unread = inbox.unreadCount;
        final savedCount = saved.count;
        final onActivity = _tabs.index == InboxTab.activity.index;
        Widget tabLabel(String text, int n, Color badge) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text),
            if (n > 0) ...[
              const SizedBox(width: 6),
              Badge(backgroundColor: badge, label: Text(n > 99 ? '99+' : '$n')),
            ],
          ],
        );
        return Scaffold(
          backgroundColor: c.chat,
          appBar: AppBar(
            backgroundColor: c.sidebar,
            automaticallyImplyLeading: !_isPanel,
            toolbarHeight: _isPanel ? 48 : null,
            titleSpacing: _isPanel ? 16 : 0,
            title: Text(
              'Inbox',
              style: TextStyle(
                color: c.text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            actions: [
              if (onActivity)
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
            bottom: TabBar(
              controller: _tabs,
              labelColor: c.text,
              unselectedLabelColor: c.muted,
              indicatorColor: c.accent,
              dividerColor: c.divider,
              mouseCursor: clickCursor,
              tabs: [
                Tab(
                  height: 40,
                  child: tabLabel('Mentions & replies', unread, c.danger),
                ),
                Tab(height: 40, child: tabLabel('Saved', savedCount, c.accent)),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabs,
            children: [
              _activity(context, items),
              _SavedList(saved: saved, onOpen: _openSaved, onDone: _done),
            ],
          ),
        );
      },
    );
  }

  Widget _activity(BuildContext context, List<InboxItem> items) {
    final c = DampColors.of(context);
    return Column(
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

/// The saved-for-later list: oldest-first would bury new saves, so newest
/// saved first. Opening one keeps it here; "Done" takes it off.
class _SavedList extends StatelessWidget {
  final SavedMessages saved;
  final ValueChanged<SavedMessage> onOpen;
  final ValueChanged<SavedMessage> onDone;

  const _SavedList({
    required this.saved,
    required this.onOpen,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final items = saved.items;
    if (items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        children: [
          Icon(Icons.bookmark_border, size: 40, color: c.muted),
          const SizedBox(height: 12),
          Text(
            'Nothing saved for later',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            "Can't get to a message right now? Choose Save for later from "
            'its menu and it waits here until you mark it done.',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final m = items[i];
        return _SavedTile(
          key: ValueKey(m.eventId),
          saved: saved,
          message: m,
          onTap: () => onOpen(m),
          onDone: () => onDone(m),
        );
      },
    );
  }
}

class _SavedTile extends StatefulWidget {
  final SavedMessages saved;
  final SavedMessage message;
  final VoidCallback onTap;
  final VoidCallback onDone;

  const _SavedTile({
    required this.saved,
    required this.message,
    required this.onTap,
    required this.onDone,
    super.key,
  });

  @override
  State<_SavedTile> createState() => _SavedTileState();
}

class _SavedTileState extends State<_SavedTile> {
  late Future<Event?> _event = widget.saved.eventFor(widget.message);

  @override
  void didUpdateWidget(_SavedTile old) {
    super.didUpdateWidget(old);
    if (old.message.eventId != widget.message.eventId) {
      _event = widget.saved.eventFor(widget.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final m = widget.message;
    final client = widget.saved.client;
    final room = client.getRoomById(m.roomId);
    return FutureBuilder<Event?>(
      future: _event,
      builder: (context, snap) {
        final event = snap.data;
        final loading = snap.connectionState != ConnectionState.done;
        final sender = event?.senderFromMemoryOrFallback;
        final name = sender?.calcDisplayname() ?? '';
        final String text;
        if (event != null) {
          text = eventSnippet(event).replaceAll(RegExp(r'\s+'), ' ');
        } else if (loading) {
          text = 'Loading…';
        } else if (room == null) {
          text = "You're no longer in this room.";
        } else {
          text = "This message couldn't be loaded. It may have been deleted.";
        }
        final where = room?.getLocalizedDisplayname() ?? 'Unknown room';
        return InkWell(
          mouseCursor: clickCursor,
          onTap: room == null ? null : widget.onTap,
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
                      mxc: sender?.avatarUrl ?? room?.avatar,
                      name: name.isEmpty ? where : name,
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
                        child: Icon(Icons.bookmark, size: 13, color: c.accent),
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
                            child: Text(
                              name.isEmpty ? where : name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.text,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (event != null)
                            Text(
                              formatRoomTimestamp(
                                context,
                                event.originServerTs,
                              ),
                              style: TextStyle(color: c.muted, fontSize: 12),
                            ),
                        ],
                      ),
                      Text(
                        [
                          where,
                          if (m.threadRootId != null) 'thread',
                          'saved ${_ago(m.savedAt)}',
                        ].join(' · '),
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
                          color: event == null ? c.muted : c.text,
                          fontSize: 14,
                          fontStyle: event == null && !loading
                              ? FontStyle.italic
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Done: remove from saved',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onDone,
                  icon: Icon(Icons.check_circle_outline, color: c.muted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "just now", "5 min ago", "3 h ago", "2 d ago", then a date.
String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays < 14) return '${d.inDays} d ago';
  return 'on ${t.year}-${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';
}

/// The inbox button: an inbox icon with the unread count, and a bookmark
/// dot with the number of messages saved for later and not yet done.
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
    final saved = SavedMessages.of(client);
    return ListenableBuilder(
      listenable: Listenable.merge([inbox, saved]),
      builder: (context, _) {
        final n = inbox.unreadCount;
        final s = saved.count;
        final tip = [if (n > 0) '$n unread', if (s > 0) '$s saved for later'];
        return IconButton(
          tooltip: tip.isEmpty ? 'Inbox' : 'Inbox: ${tip.join(', ')}',
          onPressed: onPressed,
          icon: Badge(
            isLabelVisible: n > 0,
            backgroundColor: c.danger,
            label: Text(n > 99 ? '99+' : '$n'),
            child: Badge(
              isLabelVisible: s > 0,
              backgroundColor: c.accent,
              alignment: AlignmentDirectional.bottomEnd,
              offset: const Offset(4, -2),
              padding: const EdgeInsets.symmetric(horizontal: 3),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.bookmark, size: 9, color: c.onAccent),
                  Text(s > 99 ? '99+' : '$s'),
                ],
              ),
              child: Icon(Icons.inbox_outlined, color: c.muted, size: size),
            ),
          ),
        );
      },
    );
  }
}
