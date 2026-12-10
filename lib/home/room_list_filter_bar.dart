import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';
import '../widgets/mxc_avatar.dart';
import 'room_list_filter.dart';
import 'spaces.dart';

/// The row of filter pills under the "All chats" header: All, Unread,
/// Favourites, DMs, and a space picker. One is on at a time, and the pick
/// is remembered on this device.
class RoomListFilterBar extends StatelessWidget {
  final Client client;
  final RoomListFilter filter;

  const RoomListFilterBar({
    required this.client,
    required this.filter,
    super.key,
  });

  /// Joined spaces in tree order, with their nesting depth.
  List<(Room, int)> _spaceTree() {
    final out = <(Room, int)>[];
    final seen = <String>{};
    void walk(Room space, int depth) {
      if (!seen.add(space.id)) return;
      out.add((space, depth));
      for (final sub
          in client.joinedChildrenOf(space).where((r) => r.isSpace)) {
        walk(sub, depth + 1);
      }
    }

    for (final s in client.topLevelSpaces) {
      walk(s, 0);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final unreadCount = client.rooms
        .where((r) => !r.isSpace && r.membership != Membership.leave)
        .where((r) => r.isUnreadOrInvited)
        .length;
    final space = filter.spaceIn(client);
    final spaces = _spaceTree();

    Widget pill(String label, RoomListFilter value, {int? count}) =>
        _FilterPill(
          label: label,
          count: count,
          selected: filter == value,
          onTap: () => RoomListFilters.set(value),
        );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          pill('All', RoomListFilter.all),
          pill(
            'Unread',
            RoomListFilter.unread,
            count: unreadCount > 0 ? unreadCount : null,
          ),
          pill('Favourites', RoomListFilter.favourites),
          pill('DMs', RoomListFilter.dms),
          if (spaces.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Show one space',
              position: PopupMenuPosition.under,
              color: c.sidebar,
              constraints: const BoxConstraints(minWidth: 240, maxWidth: 320),
              onSelected: (id) => RoomListFilters.set(
                id == space?.id ? RoomListFilter.all : RoomListFilter.space(id),
              ),
              itemBuilder: (context) => [
                for (final (s, depth) in spaces)
                  PopupMenuItem(
                    value: s.id,
                    child: Padding(
                      padding: EdgeInsets.only(left: depth * 20.0),
                      child: Row(
                        children: [
                          MxcAvatar(
                            client: client,
                            mxc: s.avatar,
                            name: s.getLocalizedDisplayname(),
                            size: 28,
                            radius: 8,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              s.getLocalizedDisplayname(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.text,
                                fontWeight:
                                    s.id == space?.id ||
                                        client.spaceUnread(s).unread
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (s.id == space?.id)
                            Icon(Icons.check, size: 18, color: c.accent)
                          else if (client.spaceUnread(s).unread)
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: c.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
              child: _FilterPill(
                label: space?.getLocalizedDisplayname() ?? 'Spaces',
                selected: space != null,
                trailing: Icons.arrow_drop_down,
                // The menu button handles the tap.
                onTap: null,
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final int? count;
  final IconData? trailing;
  final VoidCallback? onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final fg = selected ? c.onAccent : c.text;
    final body = Container(
      constraints: const BoxConstraints(maxWidth: 170),
      padding: EdgeInsets.fromLTRB(12, 5, trailing == null ? 12 : 6, 5),
      decoration: BoxDecoration(
        color: selected ? c.accent : null,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: selected ? c.accent : c.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 5),
            Text(
              count! > 99 ? '99+' : '$count',
              style: TextStyle(
                color: selected ? c.onAccent : c.accent,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (trailing != null) Icon(trailing, size: 18, color: fg),
        ],
      ),
    );
    if (onTap == null) return ClickCursor(child: body);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        mouseCursor: clickCursor,
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: body,
      ),
    );
  }
}
