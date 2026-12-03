import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../widgets/message_input.dart';

const _shownTypes = {
  EventTypes.Message,
  EventTypes.Encrypted, // Still encrypted = we lack the keys to read it.
  EventTypes.Sticker,
};

/// A room's timeline (newest at the bottom) plus a composer. Messages in
/// encrypted rooms are decrypted by the SDK before they reach the timeline.
class RoomPage extends StatefulWidget {
  final Room room;

  const RoomPage({required this.room, super.key});

  @override
  State<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends State<RoomPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timeline? _timeline;
  bool _loadingHistory = false;

  Room get room => widget.room;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadHistory);
    room.getTimeline(onUpdate: _refresh).then((t) {
      if (!mounted) return t.cancelSubscriptions();
      setState(() => _timeline = t);
      t.setReadMarker();
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timeline?.cancelSubscriptions();
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  /// The list is reversed, so "max extent" is the oldest message.
  Future<void> _maybeLoadHistory() async {
    final t = _timeline;
    if (t == null || _loadingHistory || !t.canRequestHistory) return;
    if (_scroll.position.pixels < _scroll.position.maxScrollExtent - 300) {
      return;
    }
    _loadingHistory = true;
    try {
      await t.requestHistory();
    } finally {
      _loadingHistory = false;
    }
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    room.sendTextEvent(text);
    _input.clear();
  }

  Future<void> _enableEncryption() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn on encryption?'),
        content: const Text(
          'Once on, encryption can not be turned off for this room.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (ok == true) await room.enableEncryption();
  }

  Future<void> _leave() async {
    await room.leave();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final timeline = _timeline;
    final events =
        timeline?.events
            .where((e) => _shownTypes.contains(e.type) && !e.redacted)
            // Skip edits; the original event shows the latest edited text.
            .where((e) => e.relationshipType != RelationshipTypes.edit)
            .toList() ??
        [];

    return Scaffold(
      appBar: AppBar(
        title: Text(room.getLocalizedDisplayname()),
        actions: [
          Tooltip(
            message: room.encrypted ? 'End-to-end encrypted' : 'Not encrypted',
            child: Icon(room.encrypted ? Icons.lock : Icons.lock_open),
          ),
          PopupMenuButton<void>(
            itemBuilder: (_) => [
              if (!room.encrypted &&
                  room.canChangeStateEvent(EventTypes.Encryption))
                PopupMenuItem(
                  onTap: _enableEncryption,
                  child: const Text('Turn on encryption'),
                ),
              PopupMenuItem(onTap: _leave, child: const Text('Leave room')),
            ],
          ),
        ],
      ),
      body: room.membership == Membership.invite
          ? _InviteBanner(room: room, onChanged: _refresh)
          : timeline == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    itemCount: events.length,
                    itemBuilder: (_, i) => _MessageTile(
                      event: events[i].getDisplayEvent(timeline),
                    ),
                  ),
                ),
                const Divider(height: 1),
                MessageInput(controller: _input, onSend: _send),
              ],
            ),
    );
  }
}

class _InviteBanner extends StatelessWidget {
  final Room room;
  final VoidCallback onChanged;

  const _InviteBanner({required this.room, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('You were invited to ${room.getLocalizedDisplayname()}.'),
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton(
                onPressed: () async {
                  await room.leave();
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Decline'),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: () async {
                  await room.join();
                  onChanged();
                },
                child: const Text('Join'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  final Event event;

  const _MessageTile({required this.event});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = TimeOfDay.fromDateTime(event.originServerTs).format(context);
    final undecryptable = event.type == EventTypes.Encrypted;
    final body = undecryptable
        ? 'Unable to decrypt this message yet'
        : event.calcLocalizedBody(
            const MatrixDefaultLocalizations(),
            hideReply: true,
          );

    return Opacity(
      opacity: event.status.isSent ? 1 : 0.5,
      child: ListTile(
        dense: true,
        title: Row(
          children: [
            Expanded(
              child: Text(
                event.senderFromMemoryOrFallback.calcDisplayname(),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (event.status.isError)
              Icon(
                Icons.error_outline,
                size: 14,
                color: theme.colorScheme.error,
              ),
            Text(time, style: theme.textTheme.labelSmall),
          ],
        ),
        subtitle: Text(
          body,
          style: undecryptable
              ? const TextStyle(fontStyle: FontStyle.italic)
              : null,
        ),
      ),
    );
  }
}
