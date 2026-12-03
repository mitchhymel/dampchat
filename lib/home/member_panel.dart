import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';

/// Right-hand list of a room's members, grouped by power level. Large rooms
/// lazy-load members, so the full list is fetched on open.
class MemberPanel extends StatefulWidget {
  final Room room;

  const MemberPanel({required this.room, super.key});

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
      width: 240,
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
          return ListView(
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
                  for (final u in users) _MemberTile(user: u),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  final User user;

  const _MemberTile({required this.user});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = user.calcDisplayname();
    return Tooltip(
      message: user.id,
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        hoverColor: c.hover,
        onTap: () {},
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
