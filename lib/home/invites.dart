import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';

/// Rooms, spaces and direct chats you've been invited to, newest first.
List<Room> pendingInvites(Client client) =>
    client.rooms.where((r) => r.membership == Membership.invite).toList()
      ..sort((a, b) => inviteTime(b).compareTo(inviteTime(a)));

final _loaded = <String>{};

/// Loads what invites restored from the database are missing: the app
/// starts with only part of each room's state, and member events (yours,
/// carrying who invited you and their message, and the inviter's name) are
/// loaded lazily. Calls [onLoaded] once something new was loaded.
void loadInviteStates(Client client, VoidCallback onLoaded) {
  final me = client.userID;
  if (me == null) return;
  for (final r in client.rooms) {
    if (r.membership != Membership.invite || !_loaded.add(r.id)) continue;
    () async {
      try {
        await r.postLoad();
        Future<void> loadMember(String id) async {
          if (r.getState(EventTypes.RoomMember, id) != null) return;
          final user = await client.database.getUser(id, r);
          if (user != null) r.setState(user);
        }

        await loadMember(me);
        final inviter = inviterId(r);
        if (inviter != null && inviter != me) await loadMember(inviter);
        onLoaded();
      } catch (e) {
        Logs().w('Could not load invite state of ${r.id}', e);
      }
    }();
  }
}

/// When the invite arrived, as far as the stripped invite state tells.
DateTime inviteTime(Room room) {
  final ev = _ownMember(room);
  if (ev is Event) return ev.originServerTs;
  return room.latestEventReceivedTime;
}

StrippedStateEvent? _ownMember(Room room) {
  final me = room.client.userID;
  return me == null ? null : room.getState(EventTypes.RoomMember, me);
}

/// Who sent the invite.
String? inviterId(Room room) => _ownMember(room)?.senderId;

/// The optional message the inviter added to the invite.
String? inviteReason(Room room) {
  final r = _ownMember(room)?.content.tryGet<String>('reason')?.trim();
  return (r == null || r.isEmpty) ? null : r;
}

/// Whether the invite is for a direct chat (`is_direct` on the invite).
bool isDirectInvite(Room room) =>
    _ownMember(room)?.content.tryGet<bool>('is_direct') == true ||
    room.isDirectChat;

/// What kind of invite it is, in a word or two.
String inviteKind(Room room) => room.isSpace
    ? 'Space'
    : isDirectInvite(room)
    ? 'Direct message'
    : 'Room';

/// The invite's headline, e.g. "Alex invited you to Book club" or "Alex wants
/// to chat".
String inviteHeadline(Room room) {
  final id = inviterId(room);
  final name = room.getLocalizedDisplayname();
  if (id == null) return "You've been invited to $name";
  final by = room.unsafeGetUserFromMemoryOrFallback(id).calcDisplayname();
  if (isDirectInvite(room)) return '$by wants to chat';
  return '$by invited you to ${room.isSpace ? 'the space ' : ''}$name';
}

String _error(Object e) => e is MatrixException ? e.errorMessage : '$e';

/// Accepts [room]'s invite. Shows a snackbar and returns false on failure.
Future<bool> acceptInvite(BuildContext context, Room room) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await room.join();
    return true;
  } catch (e) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Could not join: ${_error(e)}')),
    );
    return false;
  }
}

/// Declines [room]'s invite, and with [ignore] also ignores the person who
/// sent it, so their messages and invites are hidden everywhere. Shows a
/// snackbar with the outcome and returns whether the decline worked.
Future<bool> declineInvite(
  BuildContext context,
  Room room, {
  bool ignore = false,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final client = room.client;
  final inviter = inviterId(room);
  final name = room.getLocalizedDisplayname();
  try {
    await room.leave();
  } catch (e) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Could not decline: ${_error(e)}')),
    );
    return false;
  }
  if (ignore && inviter != null && inviter != client.userID) {
    try {
      await client.ignoreUser(inviter, leaveRooms: false);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Declined the invite and ignored '
            '${room.unsafeGetUserFromMemoryOrFallback(inviter).calcDisplayname()}',
          ),
        ),
      );
    } catch (e) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Declined, but could not ignore $inviter: ${_error(e)}',
          ),
        ),
      );
    }
  } else {
    messenger?.showSnackBar(
      SnackBar(content: Text('Declined invite to $name')),
    );
  }
  return true;
}

/// Asks whether to decline and also ignore the inviter. Returns null when
/// cancelled.
Future<bool?> confirmDeclineAndIgnore(BuildContext context, Room room) {
  final id = inviterId(room);
  final by = id == null
      ? 'them'
      : room.unsafeGetUserFromMemoryOrFallback(id).calcDisplayname();
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Decline and ignore $by?'),
      content: Text(
        "You won't see messages or invites from $by (${id ?? ''}) anywhere. "
        'You can stop ignoring them later from their profile.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: DampColors.of(context).danger,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Decline and ignore'),
        ),
      ],
    ),
  );
}

/// Facts about an invited room fetched from the server: member count and,
/// for spaces, how many rooms it has. Null fields when the server won't say.
typedef InviteSummary = ({int? members, int? rooms});

final _summaries = <String, Future<InviteSummary>>{};

/// Member and room counts for an invite. Uses the space hierarchy API, which
/// servers answer for rooms you're invited to; falls back to the invite's
/// own summary.
Future<InviteSummary> inviteSummary(Room room) =>
    _summaries.putIfAbsent(room.id, () async {
      final fallback = room.summary.mJoinedMemberCount;
      try {
        final res = await room.client.getSpaceHierarchy(
          room.id,
          maxDepth: 1,
          limit: 50,
        );
        final self = res.rooms.where((r) => r.roomId == room.id).firstOrNull;
        return (
          members: self?.numJoinedMembers ?? fallback,
          rooms: room.isSpace ? self?.childrenState.length : null,
        );
      } catch (_) {
        _summaries.remove(room.id);
        return (members: fallback, rooms: null);
      }
    });

/// An invite's details and its Accept / Decline buttons. [compact] is the
/// row used in the pending invites list; otherwise it's the large card shown
/// when the invited room is opened.
class InviteCard extends StatefulWidget {
  final Room room;
  final bool compact;

  /// Called after the invite was accepted.
  final VoidCallback? onAccepted;

  /// Called after the invite was declined.
  final VoidCallback? onDeclined;

  /// Tapping the row (compact only), e.g. to open the room.
  final VoidCallback? onTap;

  const InviteCard({
    required this.room,
    this.compact = false,
    this.onAccepted,
    this.onDeclined,
    this.onTap,
    super.key,
  });

  @override
  State<InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends State<InviteCard> {
  bool _busy = false;

  Room get room => widget.room;

  Future<void> _accept() async {
    setState(() => _busy = true);
    final ok = await acceptInvite(context, room);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) widget.onAccepted?.call();
  }

  Future<void> _decline({bool ignore = false}) async {
    if (ignore) {
      final sure = await confirmDeclineAndIgnore(context, room);
      if (sure != true || !mounted) return;
    }
    setState(() => _busy = true);
    final ok = await declineInvite(context, room, ignore: ignore);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) widget.onDeclined?.call();
  }

  Widget _buttons(DampColors c) {
    final canIgnore = inviterId(room) != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton(
          onPressed: _busy ? null : _decline,
          child: const Text('Decline'),
        ),
        if (canIgnore)
          PopupMenuButton<void>(
            enabled: !_busy,
            tooltip: 'More decline options',
            icon: Icon(Icons.arrow_drop_down, color: c.muted),
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: () => _decline(ignore: true),
                child: Row(
                  children: [
                    Icon(Icons.block, size: 20, color: c.danger),
                    const SizedBox(width: 12),
                    const Text('Decline and ignore sender'),
                  ],
                ),
              ),
            ],
          )
        else
          const SizedBox(width: 10),
        FilledButton(
          onPressed: _busy ? null : _accept,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isDirectInvite(room) ? 'Accept' : 'Join'),
        ),
      ],
    );
  }

  Widget _inviter(DampColors c, {required double size}) {
    final id = inviterId(room);
    if (id == null) return const SizedBox.shrink();
    final user = room.unsafeGetUserFromMemoryOrFallback(id);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MxcAvatar(
          client: room.client,
          mxc: user.avatarUrl,
          name: user.calcDisplayname(),
          size: size,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            id,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: c.muted, fontSize: 12.5),
          ),
        ),
      ],
    );
  }

  Widget _facts(DampColors c, {required TextAlign align}) =>
      FutureBuilder<InviteSummary>(
        future: inviteSummary(room),
        builder: (context, snap) {
          final s = snap.data;
          final parts = [
            inviteKind(room),
            if (room.encrypted) 'Encrypted',
            if (s?.members case final n?) '$n member${n == 1 ? '' : 's'}',
            if (s?.rooms case final n?) '$n room${n == 1 ? '' : 's'}',
          ];
          return Text(
            parts.join(' · '),
            textAlign: align,
            style: TextStyle(color: c.muted, fontSize: 12.5),
          );
        },
      );

  Widget _reason(DampColors c) {
    final reason = inviteReason(room);
    if (reason == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: c.accent, width: 3)),
        color: c.input,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '“$reason”',
        style: TextStyle(color: c.text, fontStyle: FontStyle.italic),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = room.getLocalizedDisplayname();
    final topic = room.topic.trim();
    final radius = room.isSpace
        ? 9.0
        : isDirectInvite(room)
        ? null
        : 8.0;

    if (widget.compact) {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MxcAvatar(
                client: room.client,
                mxc: room.avatar,
                name: name,
                size: 44,
                radius: radius,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      inviteHeadline(room),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.text, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    _facts(c, align: TextAlign.start),
                    _reason(c),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: _buttons(c)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MxcAvatar(
                client: room.client,
                mxc: room.avatar,
                name: name,
                size: 80,
                radius: radius == null ? null : radius * 2,
              ),
              const SizedBox(height: 16),
              Text(
                inviteHeadline(room),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.text,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              _inviter(c, size: 20),
              const SizedBox(height: 6),
              _facts(c, align: TextAlign.center),
              if (topic.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  topic,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.muted),
                ),
              ],
              _reason(c),
              const SizedBox(height: 20),
              _buttons(c),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lists every pending invite (spaces, rooms and direct chats) with Accept
/// and Decline. Accepting a space switches to it; accepting a room opens it.
/// Tapping a room or chat invite opens it to see the full invite.
Future<void> showPendingInvites(
  BuildContext context,
  Client client, {
  required ValueChanged<Room> onOpenRoom,
  required ValueChanged<String> onSelectSpace,
}) {
  final narrow = MediaQuery.sizeOf(context).width < 600;
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) {
      void close() => Navigator.of(dialogContext).pop();
      final list = _PendingInvitesList(
        client: client,
        onAccepted: (room) {
          close();
          room.isSpace ? onSelectSpace(room.id) : onOpenRoom(room);
        },
        onOpen: (room) {
          close();
          onOpenRoom(room);
        },
      );
      if (narrow) {
        return Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: close,
              ),
              title: const Text('Pending invites'),
            ),
            body: list,
          ),
        );
      }
      return AlertDialog(
        title: const Text('Pending invites'),
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        content: SizedBox(width: 480, height: 520, child: list),
        actions: [TextButton(onPressed: close, child: const Text('Close'))],
      );
    },
  );
}

class _PendingInvitesList extends StatelessWidget {
  final Client client;
  final ValueChanged<Room> onAccepted;
  final ValueChanged<Room> onOpen;

  const _PendingInvitesList({
    required this.client,
    required this.onAccepted,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return StreamBuilder(
      stream: client.onSync.stream,
      builder: (context, _) {
        final invites = pendingInvites(client);
        if (invites.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No pending invites.',
                style: TextStyle(color: c.muted),
              ),
            ),
          );
        }
        final spaces = invites.where((r) => r.isSpace).toList();
        final others = invites.where((r) => !r.isSpace).toList();
        Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
          child: Text(
            text,
            style: TextStyle(
              color: c.muted,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        );
        Widget card(Room r) => InviteCard(
          key: ValueKey(r.id),
          room: r,
          compact: true,
          onAccepted: () => onAccepted(r),
          onTap: r.isSpace ? null : () => onOpen(r),
        );
        return ListView(
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            if (spaces.isNotEmpty) ...[
              header('SPACES — ${spaces.length}'),
              for (final r in spaces) card(r),
            ],
            if (others.isNotEmpty) ...[
              header('ROOMS AND CHATS — ${others.length}'),
              for (final r in others) card(r),
            ],
          ],
        );
      },
    );
  }
}
