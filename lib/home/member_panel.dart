import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../messages/user_sheet.dart';
import '../presence/presence.dart';
import '../rooms/invite_dialog.dart';
import '../rooms/kick_dialog.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import '../widgets/hover_ink.dart';

/// Width of the member list beside the chat.
const memberPanelWidth = 240.0;

/// Right-hand list of a room's members, grouped by power level. Large rooms
/// lazy-load members, so the full list is fetched on open.
class MemberPanel extends StatefulWidget {
  final Room room;

  /// Opens a room, e.g. a direct chat from a member's profile sheet.
  final ValueChanged<String>? onOpenRoom;

  /// Collapses the panel (shown beside the chat). Null hides the header's
  /// close button, e.g. in a drawer.
  final VoidCallback? onClose;

  const MemberPanel({
    required this.room,
    this.onOpenRoom,
    this.onClose,
    super.key,
  });

  @override
  State<MemberPanel> createState() => _MemberPanelState();
}

class _MemberPanelState extends State<MemberPanel> {
  late Future<List<User>> _members;
  StreamSubscription<Object>? _sub;

  @override
  void initState() {
    super.initState();
    _members = widget.room.requestParticipants();
    _subscribe();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _members = widget.room.requestParticipants());
  }

  @override
  void didUpdateWidget(MemberPanel old) {
    super.didUpdateWidget(old);
    if (old.room.id != widget.room.id) {
      _members = widget.room.requestParticipants();
      _sub?.cancel();
      _subscribe();
    }
  }

  /// Joins, leaves, kicks and role changes update the list as they arrive.
  void _subscribe() {
    final room = widget.room;
    _sub = room.client.onRoomState.stream
        .where(
          (u) =>
              u.roomId == room.id &&
              (u.state.type == EventTypes.RoomMember ||
                  u.state.type == EventTypes.RoomPowerLevels),
        )
        .listen((_) {
          if (!mounted) return;
          setState(() => _members = Future.value(room.getParticipants()));
        });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      width: memberPanelWidth,
      color: c.sidebar,
      child: FutureBuilder<List<User>>(
        future: _members,
        initialData: widget.room.getParticipants(),
        builder: (context, snap) {
          final members = [...?snap.data]
            ..sort(
              (a, b) => a.calcDisplayname().toLowerCase().compareTo(
                b.calcDisplayname().toLowerCase(),
              ),
            );
          final groups = <String, List<User>>{};
          for (final m in members) {
            final level = widget.room.getPowerLevelByUserId(m.id).level;
            final group = m.membership == Membership.knock
                ? 'Asking to join'
                : level >= 100
                ? 'Admins'
                : level >= 50
                ? 'Moderators'
                : m.membership == Membership.invite
                ? 'Invited'
                : 'Members';
            groups.putIfAbsent(group, () => []).add(m);
          }
          const order = [
            'Asking to join',
            'Admins',
            'Moderators',
            'Members',
            'Invited',
          ];
          final list = ListView(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
            children: [
              for (final g in order)
                if (groups[g] case final users?) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
                    child: Text(
                      '${g.toUpperCase()} — ${users.length}',
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  for (final u in users)
                    u.membership == Membership.knock
                        ? _KnockTile(user: u, onDone: _refresh)
                        : _MemberTile(user: u, onOpenRoom: widget.onOpenRoom),
                ],
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        'Members — ${members.length}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (canInviteTo(widget.room))
                      IconButton(
                        tooltip: 'Invite people',
                        icon: Icon(
                          Icons.person_add_alt_1_outlined,
                          color: c.muted,
                        ),
                        onPressed: () => showInviteDialog(context, widget.room),
                      ),
                    if (widget.onClose != null)
                      IconButton(
                        tooltip: 'Hide members',
                        icon: Icon(
                          Icons.keyboard_double_arrow_right,
                          color: c.muted,
                        ),
                        onPressed: widget.onClose,
                      ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
              Divider(height: 1, color: c.divider),
              Expanded(child: list),
            ],
          );
        },
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  final User user;
  final ValueChanged<String>? onOpenRoom;

  const _MemberTile({required this.user, this.onOpenRoom});

  void _profile(BuildContext context) => showUserSheet(
    context,
    room: user.room,
    userId: user.id,
    onOpenRoom: onOpenRoom,
  );

  /// Right-click / long-press menu: profile, and removing them when your
  /// power level allows it.
  Future<void> _menu(BuildContext context, Offset at) async {
    final room = user.room;
    final c = DampColors.of(context);
    final canKick = canKickUser(room, user.id, user.membership);
    final invited = user.membership == Membership.invite;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        at & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(
          value: 'profile',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.person_outline),
            title: Text('View profile'),
          ),
        ),
        if (canKick)
          PopupMenuItem(
            value: 'kick',
            child: ListTile(
              dense: true,
              leading: Icon(Icons.person_remove_outlined, color: c.danger),
              title: Text(
                invited
                    ? 'Cancel invite'
                    : 'Remove from ${room.isSpace ? 'space' : 'room'}',
                style: TextStyle(color: c.danger),
              ),
            ),
          ),
      ],
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'profile':
        _profile(context);
      case 'kick':
        await confirmKick(
          context,
          room: room,
          userId: user.id,
          name: user.calcDisplayname(),
          membership: user.membership,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = user.calcDisplayname();
    return Tooltip(
      message: user.id,
      waitDuration: const Duration(milliseconds: 600),
      child: HoverInk(
        borderRadius: BorderRadius.circular(6),
        onTap: () => _profile(context),
        onSecondaryTapUp: (d) => _menu(context, d.globalPosition),
        onLongPress: () {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null) return;
          _menu(context, box.localToGlobal(box.size.center(Offset.zero)));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            children: [
              AvatarWithPresence(
                client: user.room.client,
                userId: user.id,
                size: 32,
                child: MxcAvatar(
                  client: user.room.client,
                  mxc: user.avatarUrl,
                  name: name,
                  size: 32,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: user.membership == Membership.invite
                            ? c.muted
                            : c.text,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    // Their status message, when the server has shared it.
                    PresenceBuilder(
                      client: user.room.client,
                      userId: user.id,
                      builder: (context, p) {
                        final status = p?.statusMsg?.trim();
                        if (status == null || status.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.muted, fontSize: 12),
                        );
                      },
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

/// Someone asking to join (a knock), with buttons to let them in (an
/// invite) or turn them down (a kick), when the user's role allows.
class _KnockTile extends StatelessWidget {
  final User user;
  final VoidCallback onDone;

  const _KnockTile({required this.user, required this.onDone});

  Future<void> _act(BuildContext context, {required bool approve}) async {
    final messenger = ScaffoldMessenger.of(context);
    final room = user.room;
    try {
      if (approve) {
        await room.invite(user.id);
      } else {
        await room.client.kick(room.id, user.id);
      }
      onDone();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not ${approve ? 'let them in' : 'deny'}: $e'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final room = user.room;
    final name = user.calcDisplayname();
    final reason = user.content.tryGet<String>('reason');
    return HoverInk(
      borderRadius: BorderRadius.circular(6),
      onTap: () => showUserSheet(context, room: room, userId: user.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          children: [
            MxcAvatar(
              client: room.client,
              mxc: user.avatarUrl,
              name: name,
              size: 32,
            ),
            const SizedBox(width: 10),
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
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (reason != null && reason.isNotEmpty)
                    Text(
                      reason,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            if (room.canInvite)
              IconButton(
                tooltip: 'Let in',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.check_circle_outline, color: c.success),
                onPressed: () => _act(context, approve: true),
              ),
            if (room.canKick)
              IconButton(
                tooltip: 'Deny',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.cancel_outlined, color: c.danger),
                onPressed: () => _act(context, approve: false),
              ),
          ],
        ),
      ),
    );
  }
}
