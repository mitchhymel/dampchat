import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'spaces.dart';

/// The column next to the rail: rooms of the selected space (or Home), with
/// the signed-in user's card pinned to the bottom.
class RoomListPanel extends StatelessWidget {
  final Client client;
  final String? spaceId;
  final String? selectedRoomId;
  final ValueChanged<Room> onOpen;
  final VoidCallback onNewChat;
  final VoidCallback onOpenEncryption;

  const RoomListPanel({
    required this.client,
    required this.spaceId,
    required this.selectedRoomId,
    required this.onOpen,
    required this.onNewChat,
    required this.onOpenEncryption,
    super.key,
  });

  List<Widget> _homeSections(BuildContext context) {
    final inSpaces = client.roomIdsInSpaces;
    final rooms = client.rooms.where((r) => !r.isSpace).toList();
    final invites = rooms
        .where((r) => r.membership == Membership.invite)
        .toList();
    final joined = rooms.where((r) => r.membership == Membership.join);
    final dms = joined.where((r) => r.isDirectChat).toList();
    // Rooms outside every space have nowhere else to live, so Home holds them.
    final loose = joined
        .where((r) => !r.isDirectChat && !inSpaces.contains(r.id))
        .toList();
    return [
      if (invites.isNotEmpty) ...[
        const _SectionHeader('Invites'),
        for (final r in invites) _tile(r),
      ],
      _SectionHeader('Direct messages', onAdd: onNewChat),
      if (dms.isEmpty)
        const _EmptyHint('No direct messages yet.')
      else
        for (final r in dms) _tile(r),
      if (loose.isNotEmpty) ...[
        const _SectionHeader('Rooms'),
        for (final r in loose) _tile(r),
      ],
    ];
  }

  List<Widget> _spaceSections(Room space) {
    final children = client.joinedChildrenOf(space);
    final rooms = children.where((r) => !r.isSpace).toList();
    final subspaces = children.where((r) => r.isSpace).toList();
    return [
      if (rooms.isEmpty && subspaces.isEmpty)
        const _EmptyHint("You haven't joined any rooms in this space yet."),
      if (rooms.isNotEmpty) ...[
        const _SectionHeader('Rooms'),
        for (final r in rooms) _tile(r),
      ],
      // Subspaces show as categories, one level deep.
      for (final sub in subspaces) ...[
        _SectionHeader(sub.getLocalizedDisplayname()),
        for (final r in client.joinedChildrenOf(sub).where((r) => !r.isSpace))
          _tile(r),
      ],
    ];
  }

  Widget _tile(Room room) => RoomTile(
    room: room,
    selected: room.id == selectedRoomId,
    onTap: () => onOpen(room),
  );

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final space = spaceId == null ? null : client.getRoomById(spaceId!);
    final title = space?.getLocalizedDisplayname() ?? 'Home';

    return Container(
      color: c.sidebar,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            left: false,
            right: false,
            child: _PanelHeader(title: title),
          ),
          Expanded(
            child: client.rooms.isEmpty && client.prevBatch == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                    children: space == null
                        ? _homeSections(context)
                        : _spaceSections(space),
                  ),
          ),
          _UserCard(client: client, onOpenEncryption: onOpenEncryption),
        ],
      ),
    );
  }
}

class _PanelHeader extends StatelessWidget {
  final String title;

  const _PanelHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: c.text,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String label;
  final VoidCallback? onAdd;

  const _SectionHeader(this.label, {this.onAdd});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
          if (onAdd != null)
            InkWell(
              onTap: onAdd,
              borderRadius: BorderRadius.circular(4),
              child: Tooltip(
                message: 'Start a chat',
                child: Icon(Icons.add, size: 18, color: c.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final String text;

  const _EmptyHint(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Text(
        text,
        style: TextStyle(color: DampColors.of(context).muted, fontSize: 13),
      ),
    );
  }
}

/// A room row. Group rooms get a channel-style "#" (with a lock when
/// encrypted); direct chats get the other person's avatar. Unread rooms are
/// bright, read ones are muted.
class RoomTile extends StatefulWidget {
  final Room room;
  final bool selected;
  final VoidCallback onTap;

  const RoomTile({
    required this.room,
    required this.selected,
    required this.onTap,
    super.key,
  });

  @override
  State<RoomTile> createState() => _RoomTileState();
}

class _RoomTileState extends State<RoomTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final room = widget.room;
    final name = room.getLocalizedDisplayname();
    final unread = room.isUnreadOrInvited;
    final bright = widget.selected || unread || _hover;
    final mentions = room.isDirectChat
        ? room.notificationCount
        : room.highlightCount;

    final Widget leading;
    if (room.isDirectChat) {
      leading = MxcAvatar(
        client: room.client,
        mxc: room.avatar,
        name: name,
        size: 32,
      );
    } else {
      leading = SizedBox(
        width: 24,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(Icons.tag, size: 22, color: c.muted),
            if (room.encrypted)
              Positioned(
                right: -3,
                bottom: -2,
                child: Icon(Icons.lock, size: 11, color: c.muted),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: widget.selected
                ? c.selected
                : _hover
                ? c.hover
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: widget.onTap,
              onHover: (h) => setState(() => _hover = h),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: room.isDirectChat ? 5 : 7,
                ),
                child: Row(
                  children: [
                    leading,
                    SizedBox(width: room.isDirectChat ? 10 : 6),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: bright ? c.text : c.muted,
                          fontWeight: unread && !widget.selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (room.membership == Membership.invite)
                      Icon(Icons.mail_outline, size: 16, color: c.accent)
                    else if (mentions > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: c.danger,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          mentions > 99 ? '99+' : '$mentions',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // Unread dot hanging off the left edge of the panel.
          if (unread && !widget.selected)
            Positioned(
              left: -10,
              top: 0,
              bottom: 0,
              child: Center(
                child: Container(
                  width: 4,
                  height: 8,
                  decoration: BoxDecoration(
                    color: c.text,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bottom-of-panel card with the user's avatar and name, plus a settings
/// menu (encryption, sign out).
class _UserCard extends StatefulWidget {
  final Client client;
  final VoidCallback onOpenEncryption;

  const _UserCard({required this.client, required this.onOpenEncryption});

  @override
  State<_UserCard> createState() => _UserCardState();
}

class _UserCardState extends State<_UserCard> {
  late final Future<Profile> _profile = widget.client.fetchOwnProfile();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final client = widget.client;
    final userId = client.userID ?? '';
    return Container(
      color: c.rail.withValues(alpha: 0.55),
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: SizedBox(
          height: 56,
          child: FutureBuilder<Profile>(
            future: _profile,
            builder: (context, snap) {
              final profile = snap.data;
              final name = profile?.displayName ?? client.userID?.localpart;
              return Row(
                children: [
                  const SizedBox(width: 8),
                  MxcAvatar(
                    client: client,
                    mxc: profile?.avatarUrl,
                    name: name ?? userId,
                    size: 34,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name ?? userId,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.text,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          userId,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<void>(
                    tooltip: 'Settings',
                    icon: Icon(Icons.settings, size: 20, color: c.muted),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        onTap: widget.onOpenEncryption,
                        child: const Text('Encryption'),
                      ),
                      PopupMenuItem(
                        onTap: client.logout,
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
