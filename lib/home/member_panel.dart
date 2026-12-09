import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../messages/user_sheet.dart';
import '../rooms/invite_dialog.dart';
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

  @override
  void initState() {
    super.initState();
    _members = widget.room.requestParticipants();
  }

  @override
  void didUpdateWidget(MemberPanel old) {
    super.didUpdateWidget(old);
    if (old.room.id != widget.room.id) {
      _members = widget.room.requestParticipants();
    }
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
            final group = level >= 100
                ? 'Admins'
                : level >= 50
                ? 'Moderators'
                : m.membership == Membership.invite
                ? 'Invited'
                : 'Members';
            groups.putIfAbsent(group, () => []).add(m);
          }
          const order = ['Admins', 'Moderators', 'Members', 'Invited'];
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
                    _MemberTile(user: u, onOpenRoom: widget.onOpenRoom),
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

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = user.calcDisplayname();
    return Tooltip(
      message: user.id,
      waitDuration: const Duration(milliseconds: 600),
      child: HoverInk(
        borderRadius: BorderRadius.circular(6),
        onTap: () => showUserSheet(
          context,
          room: user.room,
          userId: user.id,
          onOpenRoom: onOpenRoom,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            children: [
              MxcAvatar(
                client: user.room.client,
                mxc: user.avatarUrl,
                name: name,
                size: 32,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}
