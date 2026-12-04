import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import '../rooms/room_settings_page.dart';
import '../encryption/encryption_page.dart';
import '../formatting/formatted_body.dart';
import '../formatting/markdown_editing.dart';
import '../formatting/send_formatted.dart';
import '../media/attachment_sender.dart';
import '../media/message_media.dart';
import '../settings/notification_settings.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/message_input.dart';
import '../widgets/mxc_avatar.dart';

const _shownTypes = {
  EventTypes.Message,
  EventTypes.Encrypted, // Still encrypted = we lack the keys to read it.
  EventTypes.Sticker,
};

/// Messages from the same sender this close together share one header.
const _groupGap = Duration(minutes: 7);

/// How far (in pixels) the user must scroll up from the newest message
/// before the "jump to latest" button shows.
const _jumpButtonThreshold = 300.0;

/// A room's header, timeline (newest at the bottom) and composer, sized to
/// sit inside the home layout. Messages in encrypted rooms are decrypted by
/// the SDK before they reach the timeline.
class RoomView extends StatefulWidget {
  final Room room;

  /// Shown before the room name, e.g. a button that opens the drawer.
  final Widget? leading;

  /// Whether the member list is showing, and how to toggle it. Null hides
  /// the button.
  final bool membersShown;
  final VoidCallback? onToggleMembers;

  /// Called after the user leaves or declines the room.
  final VoidCallback onLeft;

  const RoomView({
    required this.room,
    required this.onLeft,
    this.leading,
    this.membersShown = false,
    this.onToggleMembers,
    super.key,
  });

  @override
  State<RoomView> createState() => _RoomViewState();
}

class _RoomViewState extends State<RoomView> {
  final _input = MarkdownEditingController();
  final _scroll = ScrollController();
  Timeline? _timeline;
  bool _loadingHistory = false;

  /// True while the newest messages are scrolled out of view.
  bool _showJumpToLatest = false;

  Room get room => widget.room;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadHistory);
    _scroll.addListener(_updateJumpToLatest);
    if (room.membership != Membership.invite) _loadTimeline();
  }

  void _loadTimeline() {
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
  void _maybeLoadHistory() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
      _loadHistory();
    }
  }

  /// The list is reversed, so offset 0 is the newest message.
  void _updateJumpToLatest() {
    final show = _scroll.position.pixels > _jumpButtonThreshold;
    if (show != _showJumpToLatest) setState(() => _showJumpToLatest = show);
  }

  /// Scrolls to the newest message. From far up, jumps most of the way
  /// first so the animation stays short.
  Future<void> _jumpToLatest() async {
    if (!_scroll.hasClients) return;
    final viewport = _scroll.position.viewportDimension;
    if (_scroll.position.pixels > viewport * 2) _scroll.jumpTo(viewport);
    await _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Future<void> _loadHistory() async {
    final t = _timeline;
    if (t == null || _loadingHistory || !t.canRequestHistory) return;
    _loadingHistory = true;
    try {
      await t.requestHistory();
      t.requestKeys(onlineKeyBackupOnly: false);
    } finally {
      _loadingHistory = false;
    }
  }

  void _send() {
    // Trim blank lines, but keep the first line's indentation (code).
    final text = _input.text.trimRight().replaceFirst(RegExp(r'^(\s*\n)+'), '');
    if (text.trim().isEmpty) return;
    sendMarkdownMessage(room, text);
    _input.clear();
    // Show the user their own message, even if they had scrolled up.
    if (_showJumpToLatest) _jumpToLatest();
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
    widget.onLeft();
  }

  Future<void> _join() async {
    await room.join();
    if (!mounted) return;
    setState(() {});
    _loadTimeline();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final timeline = _timeline;
    final events =
        timeline?.events
            .where((e) => _shownTypes.contains(e.type) && !e.redacted)
            // Skip edits; the original event shows the latest edited text.
            .where((e) => e.relationshipType != RelationshipTypes.edit)
            .map((e) => e.getDisplayEvent(timeline))
            .toList() ??
        [];
    final name = room.getLocalizedDisplayname();

    return ColoredBox(
      color: c.chat,
      child: Column(
        children: [
          _RoomHeader(
            room: room,
            leading: widget.leading,
            membersShown: widget.membersShown,
            onToggleMembers: widget.onToggleMembers,
            onEnableEncryption: _enableEncryption,
            onLeave: _leave,
            onOpenSettings: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    RoomSettingsPage(room: room, onLeft: widget.onLeft),
              ),
            ),
          ),
          Expanded(
            child: room.membership == Membership.invite
                ? _InviteBanner(room: room, onJoin: _join, onDecline: _leave)
                : timeline == null
                ? const Center(child: CircularProgressIndicator())
                : Stack(
                    children: [
                      ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.only(bottom: 8),
                        itemCount: events.length + 1,
                        itemBuilder: (context, i) {
                          if (i == events.length) {
                            if (timeline.canRequestHistory) {
                              // The spinner is on screen, so the user has
                              // reached the top (or the room is short).
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) => _loadHistory(),
                              );
                            }
                            return timeline.canRequestHistory
                                ? const Padding(
                                    padding: EdgeInsets.all(16),
                                    child: Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                  )
                                : _RoomStart(room: room);
                          }
                          final event = events[i];
                          final older = i + 1 < events.length
                              ? events[i + 1]
                              : null;
                          final newDay =
                              older == null ||
                              !_sameDay(
                                older.originServerTs,
                                event.originServerTs,
                              );
                          final grouped =
                              !newDay &&
                              older.senderId == event.senderId &&
                              event.originServerTs.difference(
                                    older.originServerTs,
                                  ) <
                                  _groupGap;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (newDay)
                                _DayDivider(date: event.originServerTs),
                              _MessageRow(event: event, showHeader: !grouped),
                            ],
                          );
                        },
                      ),
                      Positioned(
                        right: 16,
                        bottom: 16,
                        child: _JumpToLatestButton(
                          visible: _showJumpToLatest,
                          onPressed: _jumpToLatest,
                        ),
                      ),
                    ],
                  ),
          ),
          if (room.membership != Membership.invite)
            MessageInput(
              controller: _input,
              onSend: _send,
              hint: 'Message $name',
              onAttach: (kind) => pickAndSendAttachments(context, room, kind),
            ),
        ],
      ),
    );
  }
}

/// Floating button over the timeline that scrolls back to the newest
/// message. Fades and scales in when [visible].
class _JumpToLatestButton extends StatelessWidget {
  final bool visible;
  final VoidCallback onPressed;

  const _JumpToLatestButton({required this.visible, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedScale(
        scale: visible ? 1 : 0.6,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: 'Jump to latest message',
            backgroundColor: c.accent,
            foregroundColor: c.onAccent,
            onPressed: onPressed,
            child: const Icon(Icons.keyboard_double_arrow_down),
          ),
        ),
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

class _RoomHeader extends StatelessWidget {
  final Room room;
  final Widget? leading;
  final bool membersShown;
  final VoidCallback? onToggleMembers;
  final VoidCallback onEnableEncryption;
  final VoidCallback onLeave;
  final VoidCallback onOpenSettings;

  const _RoomHeader({
    required this.onOpenSettings,
    required this.room,
    required this.leading,
    required this.membersShown,
    required this.onToggleMembers,
    required this.onEnableEncryption,
    required this.onLeave,
  });

  Future<void> _setNotifications(
    BuildContext context,
    PushRuleState state,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await room.setPushRuleState(state);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not change notifications: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final topic = room.topic;
    return Material(
      color: c.chat,
      elevation: 1,
      shadowColor: c.divider,
      child: SafeArea(
        bottom: false,
        left: false,
        right: false,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              if (leading != null) leading! else const SizedBox(width: 16),
              MxcAvatar(
                client: room.client,
                mxc: room.avatar,
                name: room.getLocalizedDisplayname(),
                size: 28,
                radius: room.isDirectChat ? null : 8,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  room.getLocalizedDisplayname(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: room.encrypted
                    ? 'End-to-end encrypted'
                    : 'Not encrypted',
                child: Icon(
                  room.encrypted ? Icons.lock : Icons.lock_open,
                  size: 15,
                  color: room.encrypted ? c.accent : c.muted,
                ),
              ),
              if (room.pushRuleState != PushRuleState.notify) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message:
                      'Notifications: '
                      '${pushRuleStateLabel(room.pushRuleState)}',
                  child: Icon(
                    pushRuleStateIcon(room.pushRuleState),
                    size: 15,
                    color: c.muted,
                  ),
                ),
              ],
              if (topic.isNotEmpty) ...[
                Container(
                  width: 1,
                  height: 22,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  color: c.selected,
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    topic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                ),
              ] else
                const Spacer(),
              if (onToggleMembers != null)
                IconButton(
                  tooltip: membersShown ? 'Hide members' : 'Show members',
                  icon: Icon(
                    Icons.people_alt,
                    color: membersShown ? c.text : c.muted,
                  ),
                  onPressed: onToggleMembers,
                ),
              PopupMenuButton<void>(
                icon: Icon(Icons.more_vert, color: c.muted),
                itemBuilder: (_) => [
                  for (final state in PushRuleState.values)
                    PopupMenuItem(
                      onTap: () => _setNotifications(context, state),
                      child: Row(
                        children: [
                          Icon(
                            pushRuleStateIcon(state),
                            size: 20,
                            color: state == room.pushRuleState
                                ? c.accent
                                : c.muted,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text('Notify: ${pushRuleStateLabel(state)}'),
                          ),
                          if (state == room.pushRuleState)
                            Icon(Icons.check, size: 18, color: c.accent),
                        ],
                      ),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    onTap: onOpenSettings,
                    child: const Text('Room settings'),
                  ),
                  if (!room.encrypted &&
                      room.canChangeStateEvent(EventTypes.Encryption))
                    PopupMenuItem(
                      onTap: onEnableEncryption,
                      child: const Text('Turn on encryption'),
                    ),
                  PopupMenuItem(
                    onTap: onLeave,
                    child: Text(
                      'Leave room',
                      style: TextStyle(color: c.danger),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown above the oldest message once there's no more history to load.
class _RoomStart extends StatelessWidget {
  final Room room;

  const _RoomStart({required this.room});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = room.getLocalizedDisplayname();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MxcAvatar(
            client: room.client,
            mxc: room.avatar,
            name: name,
            size: 64,
          ),
          const SizedBox(height: 12),
          Text(
            room.isDirectChat ? name : 'Welcome to $name',
            style: TextStyle(
              color: c.text,
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            room.isDirectChat
                ? 'This is the beginning of your direct messages with $name.'
                : 'This is the start of #$name.',
            style: TextStyle(color: c.muted),
          ),
        ],
      ),
    );
  }
}

class _DayDivider extends StatelessWidget {
  final DateTime date;

  const _DayDivider({required this.date});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final label = MaterialLocalizations.of(context).formatFullDate(date);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Row(
        children: [
          Expanded(child: Divider(color: c.selected, height: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              label,
              style: TextStyle(
                color: c.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Divider(color: c.selected, height: 1)),
        ],
      ),
    );
  }
}

/// One message. The first in a group shows avatar, name and time; the rest
/// line up under it and reveal their time on hover.
class _MessageRow extends StatefulWidget {
  final Event event;
  final bool showHeader;

  const _MessageRow({required this.event, required this.showHeader});

  @override
  State<_MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<_MessageRow> {
  bool _hover = false;

  String _headerTime(BuildContext context, DateTime ts) {
    final time = TimeOfDay.fromDateTime(ts).format(context);
    final now = DateTime.now();
    if (_sameDay(ts, now)) return 'Today at $time';
    if (_sameDay(ts, now.subtract(const Duration(days: 1)))) {
      return 'Yesterday at $time';
    }
    return '${MaterialLocalizations.of(context).formatCompactDate(ts)} $time';
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final event = widget.event;
    final sender = event.senderFromMemoryOrFallback;
    final name = sender.calcDisplayname();
    final ts = event.originServerTs;

    final body = event.type == EventTypes.Encrypted
        ? _UndecryptableBody(event: event)
        : isMediaEvent(event)
        ? Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: MessageMedia(event: event),
            ),
          )
        : FormattedBody(event: event);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Opacity(
        opacity: event.status.isSent ? 1 : 0.5,
        child: Container(
          // Always set a colour: switching between a colour and null adds
          // or removes a widget, which would rebuild the message (losing
          // revealed spoilers, playing videos and in-progress taps).
          color: _hover
              ? c.hover.withValues(alpha: 0.6)
              : c.hover.withValues(alpha: 0),
          padding: EdgeInsets.fromLTRB(16, widget.showHeader ? 12 : 1, 16, 1),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 56,
                child: widget.showHeader
                    ? Align(
                        alignment: Alignment.topLeft,
                        child: MxcAvatar(
                          client: event.room.client,
                          mxc: sender.avatarUrl,
                          name: name,
                          size: 40,
                        ),
                      )
                    : _hover
                    ? Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          TimeOfDay.fromDateTime(ts).format(context),
                          style: TextStyle(color: c.muted, fontSize: 10.5),
                        ),
                      )
                    : null,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.showHeader)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: DampColors.avatarColor(name),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _headerTime(context, ts),
                              style: TextStyle(color: c.muted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: body),
                        if (event.status.isError)
                          Tooltip(
                            message: 'Failed to send',
                            child: Icon(
                              Icons.error_outline,
                              size: 16,
                              color: c.danger,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InviteBanner extends StatelessWidget {
  final Room room;
  final VoidCallback onJoin;
  final VoidCallback onDecline;

  const _InviteBanner({
    required this.room,
    required this.onJoin,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = room.getLocalizedDisplayname();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MxcAvatar(
              client: room.client,
              mxc: room.avatar,
              name: name,
              size: 72,
            ),
            const SizedBox(height: 16),
            Text(
              "You've been invited to $name",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.text,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: onDecline,
                  child: const Text('Decline'),
                ),
                const SizedBox(width: 12),
                FilledButton(onPressed: onJoin, child: const Text('Join')),
              ],
            ),
          ],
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
      color: DampColors.of(context).muted,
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
