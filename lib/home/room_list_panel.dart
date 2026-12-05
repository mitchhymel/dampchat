import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../calls/rtc_membership.dart';
import '../rooms/room_settings_page.dart';
import '../settings/appearance_settings.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'room_actions_sheet.dart';
import 'room_preview.dart';
import 'space_picker.dart';
import 'space_threads.dart';
import 'thread_tile.dart';
import 'spaces.dart';

/// The room list for the selected space (or Home): one row per room with
/// its latest message and time, newest activity first, favourites pinned at
/// the top. Long-press or right-click a row for room actions.
class RoomListPanel extends StatelessWidget {
  final Client client;
  final String? spaceId;
  final String? selectedRoomId;
  final ValueChanged<Room> onOpen;

  /// Opens a thread row: its room, with the thread on top.
  final void Function(Room room, Event root) onOpenThread;
  final VoidCallback onNewChat;
  final VoidCallback onOpenSettings;
  final VoidCallback onSearch;

  /// Switches space from the header's picker (null = Home).
  final ValueChanged<String?> onSelectSpace;

  /// Called after the user leaves a room from the actions sheet.
  final ValueChanged<Room> onLeft;

  /// Shown between the space header and the rooms, e.g. the
  /// verify-this-session nudge. Sits below the header so it never ends up
  /// under the phone's status bar.
  final Widget? banner;

  const RoomListPanel({
    required this.client,
    required this.spaceId,
    required this.selectedRoomId,
    required this.onOpen,
    required this.onOpenThread,
    required this.onNewChat,
    required this.onOpenSettings,
    required this.onSearch,
    required this.onSelectSpace,
    required this.onLeft,
    this.banner,
    super.key,
  });

  /// The rooms on the list for [space] (null = Home), in the order shown,
  /// without thread rows. Keyboard room navigation walks this.
  static List<Room> sortedRooms(Client client, Room? space) =>
      roomsFor(client, space)..sort(_compare);

  /// Rooms that belong on the list for [space] (null = Home), unsorted.
  static List<Room> roomsFor(Client client, Room? space) {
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

  /// Invites first, then favourites, then rooms and threads by latest
  /// activity.
  static int _compare(Object a, Object b) {
    int rank(Object e) => switch (e) {
      Room r when r.membership == Membership.invite => 0,
      Room r when r.isFavourite => 1,
      _ => 2,
    };
    DateTime time(Object e) =>
        e is ListedThread ? e.activity : roomActivityTime(e as Room);
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    return time(b).compareTo(time(a));
  }

  void _openSpaceSettings(BuildContext context, Room space) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RoomSettingsPage(
          room: space,
          // Leaving the space shown here goes back to Home.
          onLeft: () => onSelectSpace(null),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppearancePrefs.showSpaceThreads,
    builder: (context, showThreads, _) => _build(context, showThreads),
  );

  Widget _build(BuildContext context, bool showThreads) {
    final c = DampColors.of(context);
    final space = spaceId == null ? null : client.getRoomById(spaceId!);
    final rooms = roomsFor(client, space);
    final threads = SpaceThreads.of(client);
    if (space != null && showThreads) threads.ensure(rooms);
    final loading = client.rooms.isEmpty && client.prevBatch == null;

    return Container(
      color: c.sidebar,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            left: false,
            right: false,
            child: SpacePickerHeader(
              client: client,
              spaceId: space?.id,
              onSelect: onSelectSpace,
              subtitle: space == null ? null : '${rooms.length} rooms',
              threadsShown: showThreads,
              onToggleThreads: () =>
                  AppearancePrefs.setShowSpaceThreads(!showThreads),
              onNewChat: onNewChat,
              onSearch: onSearch,
              onOpenSpaceSettings: (space) =>
                  _openSpaceSettings(context, space),
            ),
          ),
          ?banner,
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : rooms.isEmpty
                ? _EmptyHint(
                    space == null
                        ? 'No chats yet. Start one from the Home menu above.'
                        : "You haven't joined any rooms in this space yet.",
                  )
                // Rebuilds the rows when the density changes in Settings,
                // or a thread arrives.
                : ListenableBuilder(
                    listenable: Listenable.merge([
                      AppearancePrefs.roomListDensity,
                      threads,
                    ]),
                    builder: (context, _) {
                      final density = AppearancePrefs.roomListDensity.value;
                      final entries = <Object>[
                        ...rooms,
                        if (space != null && showThreads)
                          ...threads.threadsOf(rooms),
                      ]..sort(_compare);
                      return ListView.builder(
                        // A fresh list per space, so it opens at the top.
                        key: PageStorageKey('rooms:${space?.id ?? 'home'}'),
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: entries.length,
                        itemBuilder: (context, i) {
                          final entry = entries[i];
                          if (entry is ListedThread) {
                            return ThreadTile(
                              key: ValueKey('thread:${entry.root.eventId}'),
                              thread: entry,
                              compact: density == RoomListDensity.compact,
                              onTap: () => onOpenThread(entry.room, entry.root),
                            );
                          }
                          final room = entry as Room;
                          return RoomTile(
                            key: ValueKey(room.id),
                            room: room,
                            compact: density == RoomListDensity.compact,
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

  /// The original tighter layout; otherwise rows get more padding
  /// (Settings › Appearance).
  final bool compact;

  const RoomTile({
    required this.room,
    this.compact = false,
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

    final compact = widget.compact;
    final preview = roomPreview(room);
    final previewStyle = TextStyle(
      color: unread ? c.text : c.muted,
      fontSize: compact ? 13.5 : 14,
      fontStyle: room.lastEvent?.type == EventTypes.Encrypted
          ? FontStyle.italic
          : FontStyle.normal,
    );

    return Padding(
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 1)
          : const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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
              padding: compact
                  ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: [
                  MxcAvatar(
                    client: room.client,
                    mxc: room.avatar,
                    name: name,
                    size: compact ? 48 : 52,
                    radius: room.isDirectChat ? null : 14,
                  ),
                  SizedBox(width: compact ? 12 : 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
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
                                  fontSize: compact ? 15.5 : 16,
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
                        SizedBox(height: compact ? 3 : 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    if (preview.sender != null)
                                      TextSpan(
                                        text: '${preview.sender}: ',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    TextSpan(text: preview.text),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: previewStyle,
                              ),
                            ),
                            if (!invite && hasOngoingCall(room)) ...[
                              const SizedBox(width: 6),
                              const Tooltip(
                                message: 'Video call in progress',
                                child: Icon(
                                  Icons.videocam,
                                  size: 16,
                                  color: Color(0xFF3BA55C),
                                ),
                              ),
                            ],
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
