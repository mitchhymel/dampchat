import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import '../encryption/encryption_page.dart';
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
      // Fetch missing keys from the backup, or ask our other sessions.
      t.requestKeys(onlineKeyBackupOnly: false);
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
      t.requestKeys(onlineKeyBackupOnly: false);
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
        subtitle: event.type == EventTypes.Encrypted
            ? _UndecryptableBody(event: event)
            : Text(
                event.calcLocalizedBody(
                  const MatrixDefaultLocalizations(),
                  hideReply: true,
                ),
              ),
      ),
    );
  }
}

/// Stands in for a message this session can't decrypt yet. Tapping it
/// either sends the user to verify this session (the usual fix for older
/// messages on a new device) or asks other sessions for the key again.
class _UndecryptableBody extends StatelessWidget {
  final Event event;

  const _UndecryptableBody({required this.event});

  Future<void> _onTap(BuildContext context) async {
    final client = event.room.client;
    final messenger = ScaffoldMessenger.of(context);
    final state = await client.getCryptoIdentityState();
    if (!context.mounted) return;
    if (!state.connected) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => EncryptionPage(client: client)));
      return;
    }
    if (!event.canRequestSessionKey) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            "This message's key isn't available to request. It may have "
            'been sent before this account had a key backup.',
          ),
        ),
      );
      return;
    }
    await event.requestKey();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Checked your key backup and asked your other sessions.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontStyle: FontStyle.italic,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return InkWell(
      onTap: () => _onTap(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(Icons.lock_clock, size: 14, color: style.color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                "Waiting for this message's key. Tap to fix.",
                style: style,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
