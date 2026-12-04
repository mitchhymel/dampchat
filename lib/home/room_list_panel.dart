import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'room_actions_sheet.dart';
import 'room_preview.dart';
import 'spaces.dart';

/// The room list for the selected space (or Home): one row per room with
/// its latest message and time, newest activity first, favourites pinned at
/// the top. Long-press or right-click a row for room actions.
class RoomListPanel extends StatelessWidget {
  final Client client;
  final String? spaceId;
  final String? selectedRoomId;
  final ValueChanged<Room> onOpen;
  final VoidCallback onNewChat;
  final VoidCallback onOpenSettings;

  /// Called after the user leaves a room from the actions sheet.
  final ValueChanged<Room> onLeft;

  const RoomListPanel({
    required this.client,
    required this.spaceId,
    required this.selectedRoomId,
    required this.onOpen,
    required this.onNewChat,
    required this.onOpenSettings,
    required this.onLeft,
    super.key,
  });

  /// Rooms that belong on this list, unsorted.
  List<Room> _rooms(Room? space) {
    if (space == null) {
      // Home: direct chats, invites, and rooms that sit in no space.
      final inSpaces = client.roomIdsInSpaces;
      return client.rooms
          .where((r) => !r.isSpace && r.membership != Membership.leave)
          .where((r) => r.isDirectChat || !inSpaces.contains(r.id))
          .toList();
    }
    return client.roomsInSpaceTree(space);
  }

  static int _compare(Room a, Room b) {
    // Invites first, then favourites, then by latest activity.
    int rank(Room r) => r.membership == Membership.invite
        ? 0
        : r.isFavourite
        ? 1
        : 2;
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    return roomActivityTime(b).compareTo(roomActivityTime(a));
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final space = spaceId == null ? null : client.getRoomById(spaceId!);
    final title = space?.getLocalizedDisplayname() ?? 'Home';
    final rooms = _rooms(space)..sort(_compare);
    final loading = client.rooms.isEmpty && client.prevBatch == null;

    return Container(
      color: c.sidebar,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            left: false,
            right: false,
            child: _PanelHeader(
              title: title,
              subtitle: space == null ? null : '${rooms.length} rooms',
              onNewChat: onNewChat,
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : rooms.isEmpty
                ? _EmptyHint(
                    space == null
                        ? 'No chats yet. Start one with the + button.'
                        : "You haven't joined any rooms in this space yet.",
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: rooms.length,
                    itemBuilder: (context, i) {
                      final room = rooms[i];
                      return RoomTile(
                        key: ValueKey(room.id),
                        room: room,
                        selected: room.id == selectedRoomId,
                        onTap: () => onOpen(room),
                        onLongPress: () => showRoomActionsSheet(
                          context,
                          room,
                          onOpen: () => onOpen(room),
                          onLeft: () => onLeft(room),
                        ),
                      );
                    },
                  ),
          ),
          _UserCard(client: client, onOpenSettings: onOpenSettings),
        ],
      ),
    );
  }
}

class _PanelHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback onNewChat;

  const _PanelHeader({
    required this.title,
    required this.subtitle,
    required this.onNewChat,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      height: 56,
      padding: const EdgeInsets.only(left: 16, right: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Start or join a chat',
            icon: Icon(Icons.edit_square, color: c.muted, size: 22),
            onPressed: onNewChat,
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
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: DampColors.of(context).muted, fontSize: 14),
      ),
    );
  }
}

/// A room row: avatar, name, latest message and its time, plus unread and
/// favourite markers. Unread rooms are bold and bright.
class RoomTile extends StatefulWidget {
  final Room room;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const RoomTile({
    required this.room,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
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
    final invite = room.membership == Membership.invite;
    final unread = room.isUnreadOrInvited;
    final muted = room.pushRuleState == PushRuleState.dontNotify;
    final count = room.notificationCount;
    final highlights = room.highlightCount;
    final hasEvent = room.lastEvent != null;

    final badgeColor = highlights > 0 || (room.isDirectChat && count > 0)
        ? c.danger
        : muted
        ? c.selected
        : c.accent;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Material(
        color: widget.selected
            ? c.selected
            : _hover
            ? c.hover
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: GestureDetector(
          // Right-click on desktop and web opens the same actions sheet.
          onSecondaryTapUp: (_) => widget.onLongPress(),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onHover: (h) => setState(() => _hover = h),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  MxcAvatar(
                    client: room.client,
                    mxc: room.avatar,
                    name: name,
                    size: 48,
                    radius: room.isDirectChat ? null : 14,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (room.encrypted) ...[
                              Icon(Icons.lock, size: 13, color: c.muted),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.text,
                                  fontWeight: unread
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  fontSize: 15.5,
                                ),
                              ),
                            ),
                            if (hasEvent && !invite) ...[
                              const SizedBox(width: 8),
                              Text(
                                formatRoomTimestamp(
                                  context,
                                  roomActivityTime(room),
                                ),
                                style: TextStyle(
                                  color: unread && !muted ? c.accent : c.muted,
                                  fontSize: 12,
                                  fontWeight: unread
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                roomPreviewText(room),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: unread ? c.text : c.muted,
                                  fontSize: 13.5,
                                  fontStyle:
                                      room.lastEvent?.type ==
                                          EventTypes.Encrypted
                                      ? FontStyle.italic
                                      : FontStyle.normal,
                                ),
                              ),
                            ),
                            if (muted) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.notifications_off_outlined,
                                size: 15,
                                color: c.muted,
                              ),
                            ],
                            if (room.isFavourite) ...[
                              const SizedBox(width: 6),
                              Icon(Icons.star, size: 15, color: c.muted),
                            ],
                            if (invite) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.mail_outline,
                                size: 17,
                                color: c.accent,
                              ),
                            ] else if (count > 0) ...[
                              const SizedBox(width: 6),
                              _CountBadge(
                                count: count,
                                color: badgeColor,
                                textColor: badgeColor == c.accent
                                    ? c.onAccent
                                    : Colors.white,
                              ),
                            ] else if (unread) ...[
                              const SizedBox(width: 6),
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: muted ? c.muted : c.accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  final int count;
  final Color color;
  final Color textColor;

  const _CountBadge({
    required this.count,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: textColor,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Bottom-of-panel card with the user's avatar and name, plus a settings
/// button.
class _UserCard extends StatefulWidget {
  final Client client;
  final VoidCallback onOpenSettings;

  const _UserCard({required this.client, required this.onOpenSettings});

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
                  IconButton(
                    tooltip: 'Settings',
                    icon: Icon(Icons.settings, size: 20, color: c.muted),
                    onPressed: widget.onOpenSettings,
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
