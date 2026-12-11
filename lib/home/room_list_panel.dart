import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../presence/presence.dart';

import '../calls/rtc_membership.dart';
import '../formatting/formatted_body.dart';
import '../inbox/inbox_page.dart';
import '../messages/drafts.dart';
import '../profile/own_profile.dart';
import '../profile/profile_page.dart';
import '../rooms/room_settings_page.dart';
import '../settings/appearance_settings.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/motion.dart';
import '../widgets/hover_ink.dart';
import '../widgets/mxc_avatar.dart';
import 'reaction_preview.dart';
import 'room_actions_sheet.dart';
import 'room_list_filter.dart';
import 'room_list_filter_bar.dart';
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
  final VoidCallback onInbox;

  /// Switches space from the header's picker (null = Home).
  final ValueChanged<String?> onSelectSpace;

  /// Called after the user leaves a room from the actions sheet.
  final ValueChanged<Room> onLeft;

  /// Shown between the space header and the rooms, e.g. the
  /// verify-this-session nudge. Sits below the header so it never ends up
  /// under the phone's status bar.
  final Widget? banner;

  /// Opens a room's or space's settings somewhere else (beside the chat on
  /// wide layouts). Null pushes the settings page.
  final ValueChanged<Room>? onOpenRoomSettings;

  /// Shows only room avatars in a narrow rail (wide layouts).
  final bool collapsed;

  /// Collapses or expands the sidebar; null where it can't (phones).
  final VoidCallback? onToggleCollapsed;

  const RoomListPanel({
    this.collapsed = false,
    this.onToggleCollapsed,
    this.onOpenRoomSettings,
    required this.client,
    required this.spaceId,
    required this.selectedRoomId,
    required this.onOpen,
    required this.onOpenThread,
    required this.onNewChat,
    required this.onOpenSettings,
    required this.onSearch,
    required this.onInbox,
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
  /// With "All chats" on, the header's filter decides instead of [space].
  static List<Room> roomsFor(Client client, Room? space) =>
      (AppearancePrefs.allChats.value
              ? RoomListFilters.filter.value.rooms(client)
              : _roomsFor(client, space))
          .where((r) => !_replacedAndJoined(r))
          .toList();

  /// An upgraded room whose replacement the user is in: the new one takes
  /// its place in the list (its history is linked from the new room).
  static bool _replacedAndJoined(Room r) {
    if (!r.isExtinct) return false;
    final next = r.extinctInformations?.replacementRoom;
    return next != null &&
        r.client.getRoomById(next)?.membership == Membership.join;
  }

  static List<Room> _roomsFor(Client client, Room? space) {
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
    final open = onOpenRoomSettings;
    if (open != null) return open(space);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RoomSettingsPage(
          room: space,
          // Leaving the space shown here goes back to Home.
          onLeft: () => _selectSpace(null),
        ),
      ),
    );
  }

  VoidCallback? _settingsFor(Room room) {
    final open = onOpenRoomSettings;
    return open == null ? null : () => open(room);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      AppearancePrefs.showSpaceThreads,
      AppearancePrefs.allChats,
      AppearancePrefs.showSpaceTags,
      RoomListFilters.filter,
    ]),
    builder: (context, _) =>
        _build(context, AppearancePrefs.showSpaceThreads.value),
  );

  bool get _allChats => AppearancePrefs.allChats.value;

  /// The space whose rooms are listed: the one picked in the header, or
  /// with "All chats" on, the one the filter narrows to.
  Room? get _space => _allChats
      ? RoomListFilters.filter.value.spaceIn(client)
      : spaceId == null
      ? null
      : client.getRoomById(spaceId!);

  /// The header's space switcher. With "All chats" on it filters the list
  /// to a space (or back to everything) instead of switching.
  void _selectSpace(String? id) {
    if (!_allChats) return onSelectSpace(id);
    RoomListFilters.set(
      id == null ? RoomListFilter.all : RoomListFilter.space(id),
    );
  }

  String _emptyText(Room? space) {
    if (!_allChats) {
      return space == null
          ? 'No chats yet. Start one from the Home menu above.'
          : "You haven't joined any rooms in this space yet.";
    }
    return switch (RoomListFilters.filter.value.kind) {
      RoomListFilterKind.all => 'No chats yet. Start one from the menu above.',
      RoomListFilterKind.unread => "You're all caught up.",
      RoomListFilterKind.favourites =>
        'No favourites yet. Long-press or right-click a chat to add one.',
      RoomListFilterKind.dms => 'No direct messages yet.',
      RoomListFilterKind.space =>
        "You haven't joined any rooms in this space yet.",
    };
  }

  Widget _build(BuildContext context, bool showThreads) {
    if (collapsed) return _buildRail(context, showThreads);
    final c = DampColors.of(context);
    final space = _space;
    final allChats = _allChats;
    final filter = RoomListFilters.filter.value;
    final rooms = roomsFor(client, space);
    // Under Unread, the chat you just opened (and so read) stays put until
    // you move on, rather than vanishing from under you.
    if (allChats &&
        filter.kind == RoomListFilterKind.unread &&
        selectedRoomId != null &&
        !rooms.any((r) => r.id == selectedRoomId)) {
      final open = client.getRoomById(selectedRoomId!);
      if (open != null && open.membership != Membership.leave) rooms.add(open);
    }
    // All chats mixes spaces, so each row can say which space it's from
    // (not needed once the list is narrowed to one space).
    final spaceTags =
        allChats && space == null && AppearancePrefs.showSpaceTags.value
        ? client.topSpaceOfRooms()
        : const <String, Room>{};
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
              allChats: allChats,
              spaceId: space?.id,
              onSelect: _selectSpace,
              subtitle: space == null ? null : '${rooms.length} rooms',
              threadsShown: showThreads,
              onToggleThreads: () =>
                  AppearancePrefs.setShowSpaceThreads(!showThreads),
              onNewChat: onNewChat,
              onOpenRoom: onOpen,
              onSearch: onSearch,
              onInbox: onInbox,
              onOpenSpaceSettings: (space) =>
                  _openSpaceSettings(context, space),
            ),
          ),
          if (allChats) RoomListFilterBar(client: client, filter: filter),
          ?banner,
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : rooms.isEmpty
                ? _EmptyHint(_emptyText(space))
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
                        key: PageStorageKey(
                          allChats
                              ? 'rooms:all:${filter.encode()}'
                              : 'rooms:${space?.id ?? 'home'}',
                        ),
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
                            spaceTag: spaceTags[room.id],
                            alignForSpaces: spaceTags.isNotEmpty,
                            compact: density == RoomListDensity.compact,
                            selected: room.id == selectedRoomId,
                            onTap: () => onOpen(room),
                            onLongPress: () => showRoomActionsSheet(
                              context,
                              room,
                              onOpen: () => onOpen(room),
                              onLeft: () => onLeft(room),
                              onOpenSettings: _settingsFor(room),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
          _UserCard(
            client: client,
            onOpenSettings: onOpenSettings,
            onCollapse: onToggleCollapsed,
          ),
        ],
      ),
    );
  }

  /// The collapsed sidebar: the space switcher, then one avatar per room
  /// with its unread badge, then expand and settings.
  Widget _buildRail(BuildContext context, bool showThreads) {
    final c = DampColors.of(context);
    final space = _space;
    final rooms = sortedRooms(client, space);
    return Container(
      color: c.sidebar,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            left: false,
            right: false,
            child: SpacePickerHeader(
              collapsed: true,
              allChats: _allChats,
              client: client,
              spaceId: space?.id,
              onSelect: _selectSpace,
              threadsShown: showThreads,
              onToggleThreads: () =>
                  AppearancePrefs.setShowSpaceThreads(!showThreads),
              onNewChat: onNewChat,
              onOpenRoom: onOpen,
              onSearch: onSearch,
              onInbox: onInbox,
              onOpenSpaceSettings: (space) =>
                  _openSpaceSettings(context, space),
            ),
          ),
          Expanded(
            child: ListView.builder(
              key: PageStorageKey(
                _allChats
                    ? 'rail:all:${RoomListFilters.filter.value.encode()}'
                    : 'rail:${space?.id ?? 'home'}',
              ),
              padding: const EdgeInsets.symmetric(vertical: 6),
              itemCount: rooms.length,
              itemBuilder: (context, i) {
                final room = rooms[i];
                return RoomRailTile(
                  key: ValueKey(room.id),
                  room: room,
                  selected: room.id == selectedRoomId,
                  onTap: () => onOpen(room),
                  onLongPress: () => showRoomActionsSheet(
                    context,
                    room,
                    onOpen: () => onOpen(room),
                    onLeft: () => onLeft(room),
                    onOpenSettings: _settingsFor(room),
                  ),
                );
              },
            ),
          ),
          Container(
            color: c.rail.withValues(alpha: 0.55),
            child: SafeArea(
              top: false,
              left: false,
              right: false,
              child: Column(
                children: [
                  if (onToggleCollapsed != null)
                    IconButton(
                      tooltip: 'Expand sidebar',
                      icon: Icon(
                        Icons.keyboard_double_arrow_right,
                        color: c.muted,
                        size: 22,
                      ),
                      onPressed: onToggleCollapsed,
                    ),
                  InboxButton(client: client, onPressed: onInbox, size: 20),
                  IconButton(
                    tooltip: 'Settings',
                    icon: Icon(Icons.settings, size: 20, color: c.muted),
                    onPressed: onOpenSettings,
                  ),
                  _RailProfileButton(client: client),
                  const SizedBox(height: 6),
                ],
              ),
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

  /// The space the room is in, shown behind the room's picture (the
  /// all-chats list).
  final Room? spaceTag;

  /// Leaves room for a space behind the picture even when this room has
  /// none, so names line up down the list.
  final bool alignForSpaces;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// The original tighter layout; otherwise rows get more padding
  /// (Settings › Appearance).
  final bool compact;

  const RoomTile({
    required this.room,
    this.spaceTag,
    this.alignForSpaces = false,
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
    final drafts = DraftStore.of(room.client);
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
            mouseCursor: clickCursor,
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
                  Builder(
                    builder: (context) {
                      final full = compact ? 48.0 : 52.0;
                      final space = widget.spaceTag;
                      // With a space, the room's picture shrinks to the
                      // bottom-right and the space's peeks out behind it.
                      final size = space == null
                          ? full
                          : (full * _roomInStack).roundToDouble();
                      Widget avatar = MxcAvatar(
                        client: room.client,
                        mxc: room.avatar,
                        name: name,
                        size: size,
                        radius: room.isDirectChat ? null : 14 * size / full,
                      );
                      final other = room.directChatMatrixID;
                      if (room.isDirectChat && other != null) {
                        avatar = AvatarWithPresence(
                          client: room.client,
                          userId: other,
                          size: size,
                          child: avatar,
                        );
                      }
                      final slot = full + (widget.alignForSpaces ? 8 : 0);
                      if (space == null) {
                        return SizedBox(
                          width: slot,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: avatar,
                          ),
                        );
                      }
                      final rowColor = widget.selected
                          ? c.selected
                          : _hover
                          ? c.hover
                          : Colors.transparent;
                      return SpaceStackedAvatar(
                        space: space,
                        width: slot,
                        height: full,
                        ring: Color.alphaBlend(rowColor, c.sidebar),
                        // Follows the picture's shape: round for people.
                        ringRadius: room.isDirectChat
                            ? null
                            : 14 * size / full + 2,
                        child: avatar,
                      );
                    },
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
                              child: ListenableBuilder(
                                listenable: Listenable.merge([
                                  drafts,
                                  ReactionPreviews.of(room.client),
                                ]),
                                builder: (context, _) {
                                  // The open room's composer already shows
                                  // its draft.
                                  final draft = invite || widget.selected
                                      ? null
                                      : drafts.forRoom(room.id);
                                  if (draft != null) {
                                    return _DraftPreview(
                                      text: draft.preview,
                                      style: previewStyle.copyWith(
                                        fontStyle: FontStyle.normal,
                                      ),
                                    );
                                  }
                                  final preview = roomPreview(room);
                                  final emote = preview.emoteMxc;
                                  return Text.rich(
                                    TextSpan(
                                      children: [
                                        if (preview.sender != null)
                                          TextSpan(
                                            text: preview.colon
                                                ? '${preview.sender}: '
                                                : '${preview.sender} ',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        TextSpan(text: preview.text),
                                        if (emote != null)
                                          WidgetSpan(
                                            alignment:
                                                PlaceholderAlignment.middle,
                                            child: Tooltip(
                                              message: preview.emoteAlt ?? '',
                                              child: InlineMxcImage(
                                                client: room.client,
                                                mxc: Uri.parse(emote),
                                                height: compact ? 18 : 20,
                                                alt: preview.emoteAlt ?? '',
                                              ),
                                            ),
                                          ),
                                        if (preview.after.isNotEmpty)
                                          TextSpan(text: preview.after),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: previewStyle,
                                  );
                                },
                              ),
                            ),
                            if (!invite && hasOngoingCall(room)) ...[
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Video call in progress',
                                child: Icon(
                                  Icons.videocam,
                                  size: 16,
                                  color: DampColors.of(context).success,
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
                            // Badges pop in and out as messages arrive
                            // or get read, instead of blinking.
                            AnimatedSwitcher(
                              duration: Motion.of(context, Motion.quick),
                              transitionBuilder: (child, animation) =>
                                  ScaleTransition(
                                    scale: animation,
                                    child: FadeTransition(
                                      opacity: animation,
                                      child: child,
                                    ),
                                  ),
                              child: invite
                                  ? Padding(
                                      key: const ValueKey('invite'),
                                      padding: const EdgeInsets.only(left: 6),
                                      child: Icon(
                                        Icons.mail_outline,
                                        size: 17,
                                        color: c.accent,
                                      ),
                                    )
                                  : count > 0
                                  ? Padding(
                                      // Same key as the count changes, so
                                      // the number updates in place.
                                      key: const ValueKey('count'),
                                      padding: const EdgeInsets.only(left: 6),
                                      child: CountBadge(
                                        count: count,
                                        color: badgeColor,
                                        textColor: badgeColor == c.accent
                                            ? c.onAccent
                                            : Colors.white,
                                      ),
                                    )
                                  : unread
                                  ? Padding(
                                      key: const ValueKey('dot'),
                                      padding: const EdgeInsets.only(left: 6),
                                      child: Container(
                                        width: 9,
                                        height: 9,
                                        decoration: BoxDecoration(
                                          color: muted ? c.muted : c.accent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(
                                      key: ValueKey('none'),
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
        ),
      ),
    );
  }
}

/// "✎ Draft: what was typed", in place of the latest message, for a room
/// with an unsent message in its composer.
class _DraftPreview extends StatelessWidget {
  final String text;
  final TextStyle style;

  const _DraftPreview({required this.text, required this.style});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(
                Icons.edit_outlined,
                size: (style.fontSize ?? 14) + 1,
                color: c.danger,
              ),
            ),
          ),
          TextSpan(
            text: 'Draft: ',
            style: TextStyle(color: c.danger, fontWeight: FontWeight.w700),
          ),
          TextSpan(text: text),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// A room's unread count pill.
class CountBadge extends StatelessWidget {
  final int count;
  final Color color;
  final Color textColor;

  const CountBadge({
    super.key,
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
  final VoidCallback? onCollapse;

  const _UserCard({
    required this.client,
    required this.onOpenSettings,
    this.onCollapse,
  });

  @override
  State<_UserCard> createState() => _UserCardState();
}

class _UserCardState extends State<_UserCard> {
  late final OwnProfile _profile = OwnProfile.of(widget.client);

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
        // Grows with Settings › Appearance › Text size.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: ListenableBuilder(
            listenable: _profile,
            builder: (context, _) {
              final name = _profile.displayName ?? client.userID?.localpart;
              return Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: 'Your profile',
                      waitDuration: const Duration(milliseconds: 600),
                      // Inset so the rounded hover highlight doesn't touch
                      // the row's edges.
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 0, 4),
                        child: HoverInk(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => openProfile(context, client),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                            child: Row(
                              children: [
                                MxcAvatar(
                                  client: client,
                                  mxc: _profile.avatarUrl,
                                  name: name ?? userId,
                                  size: 34,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                        style: TextStyle(
                                          color: c.muted,
                                          fontSize: 12,
                                        ),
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
                  ),
                  IconButton(
                    tooltip: 'Settings',
                    icon: Icon(Icons.settings, size: 20, color: c.muted),
                    onPressed: widget.onOpenSettings,
                  ),
                  if (widget.onCollapse != null)
                    IconButton(
                      tooltip: 'Collapse sidebar',
                      icon: Icon(
                        Icons.keyboard_double_arrow_left,
                        size: 22,
                        color: c.muted,
                      ),
                      onPressed: widget.onCollapse,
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

/// Your own avatar at the bottom of the collapsed sidebar; opens your
/// profile.
class _RailProfileButton extends StatelessWidget {
  final Client client;

  const _RailProfileButton({required this.client});

  @override
  Widget build(BuildContext context) {
    final profile = OwnProfile.of(client);
    return ListenableBuilder(
      listenable: profile,
      builder: (context, _) => IconButton(
        tooltip: 'Your profile',
        onPressed: () => openProfile(context, client),
        icon: MxcAvatar(
          client: client,
          mxc: profile.avatarUrl,
          name: profile.displayName ?? client.userID?.localpart ?? '',
          size: 30,
        ),
      ),
    );
  }
}

/// A room in the collapsed sidebar: its avatar with a selection pill on the
/// left and its unread count or dot on the corner. Hover shows the name.
class RoomRailTile extends StatefulWidget {
  final Room room;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const RoomRailTile({
    required this.room,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    super.key,
  });

  @override
  State<RoomRailTile> createState() => _RoomRailTileState();
}

class _RoomRailTileState extends State<RoomRailTile> {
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
    final badgeColor = highlights > 0 || (room.isDirectChat && count > 0)
        ? c.danger
        : muted
        ? c.selected
        : c.accent;

    final Widget? badge = invite
        ? Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
            child: Icon(Icons.mail, size: 11, color: c.onAccent),
          )
        : count > 0
        ? CountBadge(
            count: count,
            color: badgeColor,
            textColor: badgeColor == c.accent ? c.onAccent : Colors.white,
          )
        : unread
        ? Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: muted ? c.muted : c.accent,
              shape: BoxShape.circle,
              border: Border.all(color: c.sidebar, width: 2),
            ),
          )
        : null;

    return Tooltip(
      message: name,
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 300),
      child: SizedBox(
        height: 56,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Selection / unread pill on the left edge, Discord style.
            Positioned(
              left: 0,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 4,
                height: widget.selected
                    ? 36
                    : _hover
                    ? 20
                    : unread
                    ? 8
                    : 0,
                decoration: BoxDecoration(
                  color: c.text,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(4),
                  ),
                ),
              ),
            ),
            GestureDetector(
              onSecondaryTapUp: (_) => widget.onLongPress(),
              child: InkWell(
                mouseCursor: clickCursor,
                borderRadius: BorderRadius.circular(14),
                onTap: widget.onTap,
                onLongPress: widget.onLongPress,
                onHover: (h) => setState(() => _hover = h),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: widget.selected ? c.selected : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Opacity(
                    opacity: unread || widget.selected || _hover ? 1 : 0.8,
                    child: MxcAvatar(
                      client: room.client,
                      mxc: room.avatar,
                      name: name,
                      size: 44,
                      radius: room.isDirectChat ? null : 13,
                    ),
                  ),
                ),
              ),
            ),
            if (badge != null)
              Positioned(
                right: 8,
                bottom: 4,
                child: IgnorePointer(child: badge),
              ),
          ],
        ),
      ),
    );
  }
}

/// How big the room's picture is when its space sits behind it, as a share
/// of the usual size.
const _roomInStack = 0.78;

/// A room's picture with its space's picture peeking out behind it, up and
/// to the left (the all-chats list). A ring in the row's colour keeps the
/// two apart.
class SpaceStackedAvatar extends StatelessWidget {
  final Room space;
  final double width;
  final double height;
  final Color ring;

  /// The ring's corner radius; null makes it a circle.
  final double? ringRadius;
  final Widget child;

  const SpaceStackedAvatar({
    this.ringRadius,
    required this.space,
    required this.width,
    required this.height,
    required this.ring,
    required this.child,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final name = space.getLocalizedDisplayname();
    final spaceSize = (height * 0.66).roundToDouble();
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: Tooltip(
              message: 'In $name',
              waitDuration: const Duration(milliseconds: 500),
              child: MxcAvatar(
                client: space.client,
                mxc: space.avatar,
                name: name,
                size: spaceSize,
                radius: spaceSize * 0.28,
              ),
            ),
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: ring,
                shape: ringRadius == null
                    ? BoxShape.circle
                    : BoxShape.rectangle,
                borderRadius: ringRadius == null
                    ? null
                    : BorderRadius.circular(ringRadius!),
              ),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
