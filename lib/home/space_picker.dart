import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Visibility;
import 'package:matrix/matrix.dart' as mx show Visibility;

import '../inbox/inbox_page.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';
import '../widgets/mxc_avatar.dart';
import '../rooms/archived_rooms_page.dart';
import '../rooms/explore_rooms_page.dart';
import '../rooms/invite_dialog.dart';
import 'invites.dart';
import 'spaces.dart';

const _home = '';
const _create = '+create';
const _join = '+join';
const _newChat = '+chat';
const _explore = '+explore';
const _archived = '+archived';
const _search = '+search';
const _inbox = '+inbox';
const _spaceSettings = '+settings';
const _threads = '+threads';
const _invites = '+invites';
const _invitePeople = '+invite-people';

/// The room list's header: the selected space's avatar and name, which open
/// its settings. Beside them, a chevron button opens a menu to switch to Home
/// or another space, create or join a space, or start a new chat.
class SpacePickerHeader extends StatelessWidget {
  final Client client;

  /// Null means Home.
  final String? spaceId;
  final ValueChanged<String?> onSelect;
  final String? subtitle;
  final VoidCallback onNewChat;

  /// Opens a room, e.g. one whose invite was accepted from Pending invites.
  final ValueChanged<Room> onOpenRoom;

  /// Opens the selected space's settings when its name is tapped. On Home the
  /// name opens the switcher instead.
  final ValueChanged<Room> onOpenSpaceSettings;

  /// Opens message search.
  final VoidCallback onSearch;

  /// Opens the inbox (mentions and replies).
  final VoidCallback onInbox;

  /// Whether the room list below shows threads too, and how to switch it.
  /// The button only shows in a space.
  final bool threadsShown;
  final VoidCallback? onToggleThreads;

  /// The collapsed sidebar's header: only the space's avatar, which opens
  /// the switcher.
  final bool collapsed;

  /// The room list shows every chat (Settings › Appearance): "Home" becomes
  /// "All chats", and picking a space filters the list to it.
  final bool allChats;

  const SpacePickerHeader({
    this.collapsed = false,
    this.allChats = false,
    required this.client,
    required this.spaceId,
    required this.onSelect,
    required this.onNewChat,
    required this.onOpenRoom,
    required this.onOpenSpaceSettings,
    required this.onSearch,
    required this.onInbox,
    this.threadsShown = false,
    this.onToggleThreads,
    this.subtitle,
    super.key,
  });

  /// Joined spaces in tree order, with their nesting depth.
  List<(Room, int)> _spaceTree() {
    final out = <(Room, int)>[];
    final seen = <String>{};
    void walk(Room space, int depth) {
      if (!seen.add(space.id)) return;
      out.add((space, depth));
      final subs = client.joinedChildrenOf(space).where((r) => r.isSpace);
      for (final sub in subs) {
        walk(sub, depth + 1);
      }
    }

    for (final s in client.topLevelSpaces) {
      walk(s, 0);
    }
    return out;
  }

  bool _homeUnread() {
    if (allChats) {
      return client.rooms.any((r) => !r.isSpace && r.isUnreadOrInvited);
    }
    final inSpaces = client.roomIdsInSpaces;
    return client.rooms.any(
      (r) =>
          !r.isSpace &&
          (r.isDirectChat || !inSpaces.contains(r.id)) &&
          r.isUnreadOrInvited,
    );
  }

  Future<void> _onPicked(BuildContext context, String value) async {
    switch (value) {
      case _home:
        onSelect(null);
      case _create:
        final id = await _createSpace(context, client);
        if (id != null) onSelect(id);
      case _join:
        final id = await _joinSpace(context, client);
        if (id != null) onSelect(id);
      case _newChat:
        onNewChat();
      case _explore || _archived:
        final id = value == _explore
            ? await showExploreRooms(context, client)
            : await showArchivedRooms(context, client);
        final room = id == null ? null : client.getRoomById(id);
        if (room == null) return;
        if (room.isSpace) {
          onSelect(room.id);
        } else {
          onOpenRoom(room);
        }
      case _search:
        onSearch();
      case _inbox:
        onInbox();
      case _spaceSettings:
        final space = spaceId == null ? null : client.getRoomById(spaceId!);
        if (space != null) onOpenSpaceSettings(space);
      case _threads:
        onToggleThreads?.call();
      case _invites:
        await showPendingInvites(
          context,
          client,
          onOpenRoom: onOpenRoom,
          onSelectSpace: onSelect,
        );
      case _invitePeople:
        final space = spaceId == null ? null : client.getRoomById(spaceId!);
        if (space != null) await showInviteDialog(context, space);
      default:
        onSelect(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final space = spaceId == null ? null : client.getRoomById(spaceId!);
    final title =
        space?.getLocalizedDisplayname() ?? (allChats ? 'All chats' : 'Home');
    final homeIcon = allChats ? Icons.all_inbox : Icons.water_drop;
    final tree = _spaceTree();
    // Unread somewhere other than the space on screen.
    final invites = pendingInvites(client);
    final elsewhereUnread =
        invites.any((r) => r.isSpace) ||
        (spaceId != null && _homeUnread()) ||
        tree.any(
          (e) =>
              e.$2 == 0 &&
              e.$1.id != spaceId &&
              client.spaceUnread(e.$1).unread,
        );

    const menuConstraints = BoxConstraints(minWidth: 280, maxWidth: 340);
    List<PopupMenuEntry<String>> items(BuildContext _) => [
      // The collapsed rail has no room for the header's buttons, so its
      // menu carries them.
      if (collapsed) ...[
        _action(context, _search, Icons.search, 'Search messages'),
        _action(context, _inbox, Icons.inbox_outlined, 'Inbox'),
        if (space != null)
          _action(context, _spaceSettings, Icons.settings, 'Space settings'),
        if (space != null && onToggleThreads != null)
          _action(
            context,
            _threads,
            threadsShown ? Icons.forum : Icons.forum_outlined,
            threadsShown
                ? 'Hide threads in room list'
                : 'Show threads in room list',
          ),
        const PopupMenuDivider(),
      ],
      if (invites.isNotEmpty) ...[
        PopupMenuItem(
          value: _invites,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Badge(
              label: Text('${invites.length}'),
              backgroundColor: c.accent,
              textColor: c.onAccent,
              child: Icon(Icons.mail_outline, color: c.accent),
            ),
            title: const Text('Pending invites'),
            subtitle: Text(_invitesSummary(invites)),
          ),
        ),
        const PopupMenuDivider(),
      ],
      _item(
        context,
        value: _home,
        selected: spaceId == null,
        unread: _homeUnread(),
        leading: HomeSpaceIcon(size: 32, icon: homeIcon),
        label: allChats ? 'All chats' : 'Home',
        sublabel: allChats
            ? 'Every room and direct message'
            : 'Direct messages and other rooms',
      ),
      if (tree.isNotEmpty) const PopupMenuDivider(),
      for (final (s, depth) in tree)
        _item(
          context,
          value: s.id,
          selected: s.id == spaceId,
          unread: client.spaceUnread(s).unread,
          indent: depth * 20.0,
          leading: MxcAvatar(
            client: client,
            mxc: s.avatar,
            name: s.getLocalizedDisplayname(),
            size: 32,
            radius: 9,
          ),
          label: s.getLocalizedDisplayname(),
        ),
      const PopupMenuDivider(),
      if (space != null && canInviteTo(space))
        PopupMenuItem(
          value: _invitePeople,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.person_add_alt_1_outlined, color: c.muted),
            title: Text('Invite people to ${space.getLocalizedDisplayname()}'),
          ),
        ),
      PopupMenuItem(
        value: _create,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.add_circle_outline, color: c.accent),
          title: const Text('Create a space'),
        ),
      ),
      PopupMenuItem(
        value: _join,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.explore_outlined, color: c.muted),
          title: const Text('Join a space'),
        ),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: _newChat,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.edit_square, color: c.muted),
          title: const Text('New chat'),
          subtitle: const Text('Message someone, join or create a room'),
        ),
      ),
      PopupMenuItem(
        value: _explore,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.travel_explore, color: c.muted),
          title: const Text('Explore public rooms'),
        ),
      ),
      PopupMenuItem(
        value: _archived,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.inventory_2_outlined, color: c.muted),
          title: const Text('Archived rooms'),
        ),
      ),
    ];
    final Widget name = Padding(
      // Little vertical padding: a name plus a subtitle at a
      // phone's larger font size needs most of the 56px header.
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (space == null)
            HomeSpaceIcon(size: 32, icon: homeIcon)
          else
            MxcAvatar(
              client: client,
              mxc: space.avatar,
              name: title,
              size: 32,
              radius: 9,
            ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                    height: 1.2,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.muted, fontSize: 12, height: 1.2),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    if (collapsed) {
      return Container(
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.divider)),
        ),
        child: PopupMenuButton<String>(
          tooltip: '$title: switch space',
          position: PopupMenuPosition.under,
          color: c.sidebar,
          constraints: menuConstraints,
          onSelected: (v) => _onPicked(context, v),
          itemBuilder: items,
          child: ClickCursor(
            child: Badge(
              isLabelVisible: elsewhereUnread,
              backgroundColor: c.accent,
              smallSize: 9,
              child: space == null
                  ? HomeSpaceIcon(size: 40, icon: homeIcon)
                  : MxcAvatar(
                      client: client,
                      mxc: space.avatar,
                      name: title,
                      size: 40,
                      radius: 11,
                    ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 56,
      padding: const EdgeInsets.only(left: 8, right: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: Row(
        children: [
          // The avatar and name open the space's settings, like a room's
          // header does. On Home, which has no settings, they open the
          // switcher instead.
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: space == null
                  ? HoverMenuScope(
                      child: PopupMenuButton<String>(
                        tooltip: allChats ? 'Filter by space' : 'Switch space',
                        position: PopupMenuPosition.under,
                        color: c.sidebar,
                        constraints: menuConstraints,
                        onSelected: (v) => _onPicked(context, v),
                        itemBuilder: items,
                        child: ClickCursor(child: name),
                      ),
                    )
                  : Tooltip(
                      message: 'Space settings',
                      waitDuration: const Duration(milliseconds: 600),
                      child: HoverInk(
                        onTap: () => onOpenSpaceSettings(space),
                        child: name,
                      ),
                    ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Switch space',
            position: PopupMenuPosition.under,
            color: c.sidebar,
            constraints: menuConstraints,
            onSelected: (v) => _onPicked(context, v),
            itemBuilder: items,
            icon: Badge(
              isLabelVisible: elsewhereUnread,
              backgroundColor: c.accent,
              smallSize: 8,
              child: Icon(Icons.keyboard_arrow_down, color: c.muted, size: 24),
            ),
          ),
          IconButton(
            tooltip: 'Search messages',
            icon: Icon(Icons.search, color: c.muted, size: 22),
            onPressed: onSearch,
          ),
          InboxButton(client: client, onPressed: onInbox),
          if (space != null && onToggleThreads != null)
            IconButton(
              tooltip: threadsShown
                  ? 'Hide threads in room list'
                  : 'Show threads in room list',
              isSelected: threadsShown,
              icon: Icon(Icons.forum_outlined, color: c.muted, size: 22),
              selectedIcon: Icon(Icons.forum, color: c.accent, size: 22),
              onPressed: onToggleThreads,
            ),
        ],
      ),
    );
  }

  static String _invitesSummary(List<Room> invites) {
    final spaces = invites.where((r) => r.isSpace).length;
    final rooms = invites.length - spaces;
    String n(int count, String word) => '$count $word${count == 1 ? '' : 's'}';
    return [
      if (spaces > 0) n(spaces, 'space'),
      if (rooms > 0) rooms == 1 ? '1 room or chat' : '$rooms rooms or chats',
    ].join(', ');
  }

  PopupMenuItem<String> _action(
    BuildContext context,
    String value,
    IconData icon,
    String label,
  ) => PopupMenuItem(
    value: value,
    child: ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: DampColors.of(context).muted),
      title: Text(label),
    ),
  );

  PopupMenuItem<String> _item(
    BuildContext context, {
    required String value,
    required bool selected,
    required bool unread,
    required Widget leading,
    required String label,
    String? sublabel,
    double indent = 0,
  }) {
    final c = DampColors.of(context);
    return PopupMenuItem(
      value: value,
      child: Padding(
        padding: EdgeInsets.only(left: indent),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontWeight: selected || unread
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                  if (sublabel != null)
                    Text(
                      sublabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            if (unread && !selected)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(left: 8),
                decoration: BoxDecoration(
                  color: c.accent,
                  shape: BoxShape.circle,
                ),
              ),
            if (selected)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(Icons.check, size: 18, color: c.accent),
              ),
          ],
        ),
      ),
    );
  }
}

/// Home's stand-in avatar: the app's drop on the accent colour.
class HomeSpaceIcon extends StatelessWidget {
  final double size;
  final IconData icon;

  const HomeSpaceIcon({
    required this.size,
    this.icon = Icons.water_drop,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.accent,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, color: c.onAccent, size: size * 0.6),
    );
  }
}

Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String label,
  required String action,
  String? hint,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(labelText: label, hintText: hint),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: Text(action),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}

/// Creates a private space and returns its ID.
Future<String?> _createSpace(BuildContext context, Client client) async {
  final messenger = ScaffoldMessenger.of(context);
  final name = await _askText(
    context,
    title: 'Create a space',
    label: 'Space name',
    action: 'Create',
  );
  if (name == null || name.isEmpty) return null;
  try {
    return await client.createSpace(
      name: name,
      visibility: mx.Visibility.private,
      waitForSync: true,
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not create the space: $e')),
    );
    return null;
  }
}

/// Joins a space by address or ID and returns its ID.
Future<String?> _joinSpace(BuildContext context, Client client) async {
  final messenger = ScaffoldMessenger.of(context);
  final address = await _askText(
    context,
    title: 'Join a space',
    label: 'Space address',
    hint: '#space:example.org',
    action: 'Join',
  );
  if (address == null || address.isEmpty) return null;
  try {
    if (!context.mounted) return null;
    return await joinByAddress(context, client, address);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not join: $e')));
    return null;
  }
}
